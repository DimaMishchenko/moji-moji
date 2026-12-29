import { createHash } from "node:crypto"
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { join, resolve } from "node:path"
import { fileURLToPath } from "node:url"
import { parseArgs, promisify } from "node:util"
import { brotliCompress, brotliDecompressSync } from "node:zlib"
import { normalize, packFormat } from "../src/dictionary.mjs"
import { spelling } from "../src/language.mjs"
import { notices } from "./bundle.mjs"
import { languages } from "./entries.mjs"
import { loadKaomojiPack, loadPack } from "./load.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: { out: { type: "string" }, check: { type: "boolean" }, help: { type: "boolean", short: "h" } }
})
if (values.help) {
  console.log("node tools/swift-pack.mjs [--check] [--out DIRECTORY] [en ja …]")
  process.exit(0)
}

function writer() {
  let bytes = Buffer.alloc(65536)
  let offset = 0
  function reserve(length) {
    if (offset + length <= bytes.length) return
    const next = Buffer.alloc(Math.max(bytes.length * 2, offset + length))
    bytes.copy(next)
    bytes = next
  }
  function byte(n) {
    reserve(1)
    offset = bytes.writeUInt8(n, offset)
  }
  function signed(n) {
    reserve(1)
    offset = bytes.writeInt8(n, offset)
  }
  function short(n) {
    reserve(2)
    offset = bytes.writeUInt16LE(n, offset)
  }
  function count(n) {
    reserve(4)
    offset = bytes.writeUInt32LE(n, offset)
  }
  function writeText(value, length) {
    const size = Buffer.byteLength(value)
    length(size)
    reserve(size)
    offset += bytes.write(value, offset, size)
  }
  const text = value => writeText(value, short)
  function list(items, emit) {
    count(items.length)
    for (const item of items) emit(item)
  }
  function map(object, emit, key = text) {
    list(Object.entries(object), ([name, value]) => {
      key(name)
      emit(value, name)
    })
  }
  function index({ keys, values }) {
    if (keys.length !== values.length) throw new Error("Missing posting rows")
    if (keys.some((key, i) => !key || key.includes("\0") || (i && keys[i - 1] >= key))) {
      throw new Error("Expected sorted, nonempty posting keys")
    }
    count(keys.length)
    writeText(keys.join("\0"), count)
    let pairs = 0
    for (const row of values) {
      if (!row.length || row.length % 3 || !row.every(Number.isInteger)) {
        throw new Error("Expected integer posting triples")
      }
      short(row.length / 3)
      pairs += row.length / 3
    }
    reserve(pairs * 4)
    let ids = offset
    let fields = ids + pairs * 2
    let scores = fields + pairs
    for (const row of values) {
      for (let i = 0; i < row.length; i += 3) {
        ids = bytes.writeUInt16LE(row[i], ids)
        fields = bytes.writeUInt8(row[i + 1], fields)
        scores = bytes.writeInt8(row[i + 2], scores)
      }
    }
    offset = scores
  }
  const texts = items => list(items, text)
  const ids = items => list(items, short)
  const phrasings = rules => map(rules ?? {}, forms => list(forms, ([scope, tokens, options]) => {
    text(scope)
    texts(tokens)
    texts(options)
  }))
  const finish = () => bytes.subarray(0, offset)
  return { byte, signed, short, count, text, texts, ids, list, map, index, phrasings, finish }
}

function kaomoji(pack) {
  const { byte, short, text, texts, list, map, ids, index, phrasings, finish } = writer()
  texts(pack.keys)
  texts(pack.restricted)
  text(pack.catalogSymbol)
  map(pack.markers, short)
  texts(pack.sharedTerms)
  list(Object.entries(pack.labels), ([locale, names]) => {
    text(locale)
    texts(names)
    const wording = pack.phrasing[locale.split("-")[0]]
    texts(wording.stop)
    list(wording.frames, texts)
    phrasings(wording.rules)
  })
  list(pack.faces, face => {
    text(face.text)
    ids(face.meanings)
    short(face.section)
    byte(Number(face.wide))
  })
  index(pack.index)
  return finish()
}

function catalog(pack) {
  const { signed, short, text, texts, ids, list, map, finish } = writer()
  const optionalID = id => short(id == null ? 0 : id + 1)
  if (!pack.entries.length || pack.entries.length > 65535) throw new Error("Invalid catalog size")
  text(pack.unicode)
  texts(pack.kinds)
  map(pack.groups, text)
  list(pack.entries, entry => {
    text(entry.emoji)
    short(entry.base)
    text(entry.subgroup)
    text(entry.version)
    text(entry.series ?? "")
    signed(entry.common ?? 0)
    optionalID(entry.family)
  })
  map(pack.codes, short)
  map(pack.emoticons, short)
  map(pack.symbols, short)
  map(pack.keycaps, short)
  map(pack.aliases, ids)
  list(pack.profiles, profile => list(profile, optionalID))
  map(pack.topics.members, ids)
  map(pack.appearance.members, groups => list(groups, ids))
  list(pack.design.patterns, ([id, palette, symbols, details, weight]) => {
    const { counts, ...colors } = details
    short(id)
    texts(palette)
    texts(symbols)
    map(colors, texts)
    ids(counts ?? [])
    const hundredths = Math.round(weight * 100)
    if (hundredths / 100 !== weight) throw new Error("Expected flag weight in hundredths")
    short(hundredths)
  })
  list(pack.textSymbols.entries, ([glyph, subgroup]) => {
    text(glyph)
    text(subgroup)
  })
  return finish()
}

function language(pack) {
  const { byte, short, count, text, texts, ids, list, map, index, phrasings, finish } = writer()
  const tokens = value => texts([value].flat().map(String))
  text(pack.locale)
  text(pack.revision)
  texts(pack.entries.map(entry => entry.name))
  map(pack.explicit, ids)
  map(pack.completions, rows => list(rows, count))
  map(pack.regional, terms => map(terms, ids))
  texts(pack.context)
  list(pack.tones, ([term, tone]) => {
    text(term)
    text(tone)
  })
  texts(pack.fillers)
  texts(pack.negators)
  texts(pack.negativeSpellings)
  texts(pack.descriptors)
  list(pack.frames, texts)
  map(pack.topics.labels, text)
  map(pack.appearance.words, text)
  map(pack.notation, ids)
  map(pack.han ?? {}, text)
  list(pack.markers, side => list(side, ([term, attached]) => {
    text(term)
    byte(Number(attached))
  }))
  map(pack.flagNames, short)
  map(pack.design.words, tokens)
  map(pack.design.exceptions, tokens)
  short(pack.design.longest)
  byte(Number(pack.design.after))
  list(pack.qualifiers, ([term, i]) => {
    text(term)
    byte(i)
  })
  map(pack.parents, text)
  map(pack.titles, titles => list(titles, ([id, name]) => {
    short(id)
    text(name)
  }))
  map(pack.spellings, ids)
  map(pack.lemmas, text)
  phrasings(pack.phrasings)
  map(pack.tightNames, texts)
  map(pack.nearby, ids, short)
  map(pack.wordSpellings?.choices ?? {}, byte)
  const phrases = pack.wordSpellings?.phrases ?? []
  list(phrases.flatMap((row, i) => row ? [i] : []), i => {
    count(i)
    list(phrases[i], byte)
  })
  short(pack.parts.documents)
  index(pack.exact)
  index(pack.parts)
  texts(pack.textSymbols.entries.map(row => row[2]))
  texts(pack.textSymbols.traditional)
  map(pack.textSymbols.notation, ids)
  index(pack.textSymbols.index)
  return finish()
}

function vocabulary(pack, entries) {
  const { text, texts, count, byte, finish } = writer()
  const weights = new Map()
  const occurrences = new Map()
  function add(word, weight) {
    if (word && !word.includes(" ") && (weights.get(word) ?? 0) < weight) weights.set(word, weight)
  }
  for (const word of pack.parts.keys) add(word, 2)
  for (const term of pack.exact.keys) {
    if (!term.includes(" ")) {
      add(term, 5)
      continue
    }
    for (const word of term.split(" ")) {
      if (!word) continue
      occurrences.set(word, (occurrences.get(word) ?? 0) + 1)
      if (!weights.has(word)) weights.set(word, 0)
    }
  }
  for (const word of Object.keys(pack.lemmas)) add(word, 5)
  for (const word of Object.keys(pack.spellings)) add(word, 6)
  for (const fields of Object.values(entries.details)) {
    const title = normalize(fields.name[0])
    if (title) weights.set(title, 7)
    for (const terms of Object.values(fields)) {
      for (const term of terms) {
        if (/[^\x00-\x7f]/.test(term) && !term.includes(" ")) add(spelling(term), 5)
      }
    }
  }
  for (const title of [...pack.textSymbols.entries.map(row => row[2]), ...pack.textSymbols.traditional]) {
    const key = normalize(title)
    if (key.includes(" ") && !weights.has(key)) weights.set(key, 4)
  }
  const words = [...weights.keys()].sort()
  text(pack.locale)
  texts(Object.keys(pack.explicit))
  count(words.length)
  for (const word of words) {
    text(word)
    const frequency = Math.floor(Math.log2(1 + (occurrences.get(word) ?? 0)))
    byte((frequency << 3) | weights.get(word))
  }
  const { keys, values } = pack.textSymbols.index
  const partial = pack.kinds.indexOf("namePart")
  texts(keys.filter((_, i) => values[i].some((kind, j) => j % 3 === 1 && kind !== partial)))
  return finish()
}

function details(pack) {
  const { text, map, finish } = writer()
  text(pack.locale)
  text(pack.revision)
  map({ ...pack.details, ...pack.textSymbols }, (details, emoji) => {
    const local = regions => Object.fromEntries(
      Object.entries(regions).flatMap(([tag, rows]) => rows[emoji] ? [[tag, rows[emoji]]] : []))
    text(JSON.stringify({
      details, sources: pack.sources[emoji] ?? {}, note: pack.notes[emoji],
      regionalNotes: local(pack.regionalNotes), regionalTerms: local(pack.regionalTerms)
    }))
  })
  return finish()
}

const brotli = promisify(brotliCompress)
const maxBytes = 32 * 1024 * 1024

function header(bytes) {
  if (bytes.length > maxBytes) throw new Error("Swift pack exceeds 32 MiB before compression")
  const data = Buffer.alloc(8)
  data.write("EDP3")
  data.writeUInt32LE(bytes.length, 4)
  return data
}

function current(name, bytes) {
  const path = join(directory(name), name)
  if (!existsSync(path)) return false
  const file = readFileSync(path)
  if (!name.endsWith(".edp")) return file.equals(bytes)
  if (!file.subarray(0, 8).equals(header(bytes))) return false
  try {
    return brotliDecompressSync(file.subarray(8), { maxOutputLength: maxBytes }).equals(bytes)
  } catch {
    return false
  }
}

const out = resolve(values.out ?? join(root, "Sources/EmojiDictionary/Resources"))
const descriptions = resolve(values.out ?? join(root, "Sources/EmojiDictionaryDescriptions/Resources"))
const directory = name => name.endsWith(".entries.edp") ? descriptions : out
const destinations = new Set([out, descriptions])
const locales = [...new Set(positionals.length ? positionals : languages)]
const resources = new Map()
let shared, fingerprint
for (const locale of locales) {
  if (!languages.includes(locale)) throw new Error("Unknown language " + locale)
  const pack = loadPack(locale)
  if (pack.format !== packFormat || pack.locale !== locale || !pack.revision) {
    throw new Error("Rebuild " + locale + " with node tools/build.mjs")
  }
  const common = catalog(pack)
  if (shared && !common.equals(shared)) throw new Error("Catalog mismatch for " + locale)
  shared = common
  fingerprint ??= createHash("sha256").update(shared).digest()
  const entries = loadPack(locale, ".entries")
  const bases = pack.entries.filter((entry, id) => entry.base === id)
  if (entries.revision !== pack.revision || entries.locale !== locale || entries.unicode !== pack.unicode
      || bases.length !== Object.keys(entries.details).length
      || bases.some(entry => entries.details[entry.emoji]?.name?.[0] !== entry.name)
      || pack.textSymbols.entries.length !== Object.keys(entries.textSymbols).length
      || pack.textSymbols.entries.some(([glyph, , name]) => entries.textSymbols[glyph]?.name?.[0] !== name)) {
    throw new Error("Entry pack mismatch for " + locale)
  }
  resources.set(locale + ".edp", Buffer.concat([fingerprint, language(pack)]))
  resources.set(locale + ".words.edp", Buffer.concat([fingerprint, vocabulary(pack, entries)]))
  resources.set(locale + ".entries.edp", Buffer.concat([fingerprint, details(entries)]))
}
resources.set("catalog.edp", Buffer.concat([fingerprint, shared]))
resources.set("kaomoji.edp", Buffer.concat([fingerprint, kaomoji(loadKaomojiPack())]))
resources.set("NOTICES.txt", Buffer.from(notices()))
const changed = [...resources.keys()].filter(name => !current(name, resources.get(name)))
if (values.check && changed.length) throw new Error("Regenerate " + changed.join(", ") + " with node tools/swift-pack.mjs")
if (changed.includes("catalog.edp") || (values.check && !positionals.length)) {
  for (const dir of destinations) {
    if (!existsSync(dir)) continue
    const extra = readdirSync(dir).filter(name => name.endsWith(".edp") && (!resources.has(name) || directory(name) !== dir))
    if (extra.length) throw new Error("Unmatched Swift resources in " + dir + ": " + extra.join(", "))
  }
}
if (changed.length) {
  for (const dir of destinations) mkdirSync(dir, { recursive: true })
  const stage = mkdtempSync(join(out, ".pack-"))
  try {
    const files = await Promise.all(changed.map(async name => {
      const bytes = resources.get(name)
      return name.endsWith(".edp") ? Buffer.concat([header(bytes), await brotli(bytes)]) : bytes
    }))
    for (const [i, name] of changed.entries()) writeFileSync(join(stage, name), files[i])
    for (const name of changed) renameSync(join(stage, name), join(directory(name), name))
  } finally {
    rmSync(stage, { recursive: true, force: true })
  }
}
console.log(values.check ? "Verified" : "Packed", locales.length, "languages for Swift in", ...destinations)
