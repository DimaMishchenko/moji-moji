import { createHash } from "node:crypto"
import { existsSync, mkdirSync, mkdtempSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { join, relative } from "node:path"
import { fileURLToPath } from "node:url"
import { gzipSync } from "node:zlib"
import { catalog, editorialKinds, glyphs, inheritance, languages, locales, readEntries, release, rows, split } from "./entries.mjs"
import { wordIndex } from "./relevance.mjs"
import { textSymbols } from "./symbols.mjs"
import { notices } from "./bundle.mjs"
import { kaomojiPack, overlappingSearchTerms } from "./kaomoji.mjs"
import { loadPack } from "./load.mjs"
import { family as familyKey, normalized, profiles } from "./family.mjs"
import { flagDesign, flagPatterns, languageFields } from "./design.mjs"
import { packFormat, points } from "../src/dictionary.mjs"
import { pigments } from "../src/flags.mjs"
import { exactInput, hanForm, normalize as commonForm, notation as symbolKey, phraseForms, spelling } from "../src/language.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const out = join(root, "build")

function languageTable(name) {
  return Object.fromEntries(rows("language/" + name + ".tsv").map(([locale, ...fields]) => [locale, fields]))
}

const fillers = languageTable("fillers")
const context = languageTable("context")
const frames = languageTable("frames")
const negation = languageTable("negation")
const tones = languageTable("tones")
const qualifiers = languageTable("qualifiers")
const descriptors = languageTable("descriptors")
const flagMarkers = languageTable("flags")
const flagForms = rows("language/flag-forms.tsv")
const flagAliases = rows("language/flag-names.tsv")
const flagDetails = languageFields(rows("language/flag-details.tsv"))
const counts = languageFields(rows("language/counts.tsv"))
const localized = rows("unicode/labels.tsv.gz")
const exposure = new Map(rows("ranking/exposure.tsv"))
const pages = new Map(rows("ranking/pages.tsv"))

function frequency(emoji, group) {
  const historical = Math.log2(1 + (exposure.get(emoji) ?? 0) / 100000)
  if (!pages.has(emoji)) return emoji.includes("‍") && group !== "Flags" ? 1 : Math.round(historical)
  if (group === "Symbols" && emoji.includes("\ufe0f")) return Math.round(historical)
  const web = Math.min(5, Math.log2(1 + pages.get(emoji) / 1000000))
  return Math.round((historical + web) / 2)
}

const support = new Map()
for (const [emoji, term, count, lift] of rows("ranking/support.tsv")) {
  if (!support.has(emoji)) support.set(emoji, new Map())
  const weight = Math.log2(lift) + Math.log2(count / 75) * 0.8
  support.get(emoji).set(term, Math.min(12, Math.round(weight)))
}
const groups = Object.fromEntries(catalog.map(([, , group, subgroup]) => [subgroup, group]))

function topicMembership() {
  const classes = new Map(rows("topics/groups.tsv"))
  const changes = new Map(rows("topics/properties.tsv"))
  const tagNames = rows("topics/en.tsv").map(([name]) => name).slice(2)
  const index = Object.fromEntries([...tagNames, ...pigments].map(name => [name, []]))
  if ([...classes.keys()].some(name => !Object.hasOwn(groups, name))) throw new Error("Unknown topic subgroup")
  for (const [id, [glyph, base, , subgroup]] of catalog.entries()) {
    if (glyph !== base) continue
    const tags = new Set(classes.get(subgroup)?.split(" "))
    for (const change of changes.get(glyph)?.split(" ") ?? []) {
      if (change.startsWith("-")) {
        if (!tags.delete(change.slice(1))) throw new Error("Unknown property removal " + glyph + " " + change)
      } else tags.add(change)
    }
    changes.delete(glyph)
    for (const tag of tags) {
      if (!Object.hasOwn(index, tag)) throw new Error("Unknown topic " + glyph + " " + tag)
      index[tag].push(id)
    }
  }
  if (changes.size || Object.values(index).some(ids => !ids.length)) throw new Error("Incomplete topic membership")
  return index
}

const members = topicMembership()

const featureNames = rows("appearance/en.tsv").map(([key]) => key)

function visualFeatures() {
  const members = Object.create(null)
  const seen = new Set()
  const known = new Set([...featureNames, ...pigments])
  for (const [glyph, main, secondary, ...rest] of rows("appearance.tsv")) {
    const id = glyphs.get(glyph)
    if (catalog[id]?.[1] !== glyph || !main || rest.length || seen.has(glyph)) throw new Error("Invalid visual entry " + glyph)
    seen.add(glyph)
    const keys = new Set()
    for (const [level, group] of [main, secondary].entries()) {
      if (!group) continue
      for (const key of group.split(" ")) {
        if (keys.has(key) || !known.has(key)) throw new Error("Invalid visual feature " + key + " for " + glyph)
        keys.add(key)
        const lists = members[key] ??= [[], []]
        lists[level].push(id)
      }
    }
  }
  for (const key of known) if (!members[key]) throw new Error("Unused visual feature " + key)
  return members
}

const visualIndex = visualFeatures()

function appearance(locale, normalize) {
  const rowsForLocale = rows("appearance/" + locale + ".tsv")
  if (rowsForLocale.length !== featureNames.length) throw new Error("Incomplete appearance vocabulary in " + locale)
  const words = Object.create(null)
  const written = Object.create(null)
  for (const [i, [key, values, ...rest]] of rowsForLocale.entries()) {
    if (key !== featureNames[i] || !values || rest.length) throw new Error("Invalid appearance vocabulary " + locale + " " + key)
    for (const term of values.split("|")) {
      const word = normalize(term)
      const surface = spelling(term)
      if (!word || term.trim() !== term || term !== term.normalize("NFC") || (written[surface] && written[surface] !== key)) {
        throw new Error("Invalid visual term in " + locale + " " + key + " " + term)
      }
      written[surface] = key
      words[word] ??= key
    }
  }
  for (const [surface, key] of Object.entries(written)) {
    if (words[normalize(surface)] !== key) words[surface] = key
  }
  return { words, members: visualIndex }
}

function searchTopics(locale, normalize) {
  const labels = Object.create(null)
  const available = rows("topics/" + locale + ".tsv")
  const expected = ["general", "link", ...Object.keys(members).filter(key => !pigments.includes(key))]
  if (available.length !== expected.length) throw new Error("Missing topic labels in " + locale)
  for (const [i, [tag, names, ...rest]] of available.entries()) {
    if (expected[i] !== tag || !names || rest.length) throw new Error("Malformed topic " + tag + " in " + locale)
    for (const name of names.split("|")) {
      const key = normalize(name)
      if (!key || name !== name.trim() || (labels[key] && labels[key] !== tag)) {
        throw new Error("Conflicting topic label " + locale + " " + name + " " + tag + " " + labels[key])
      }
      labels[key] = tag
    }
  }
  return { labels, members }
}
const shortcodes = rows("shortcodes.tsv")
const common = rows("language/common.tsv")
const regions = rows("regions.tsv")
const territories = rows("unicode/territories.tsv")
const hanVariants = Object.fromEntries(rows("unicode/han.tsv"))
const components = rows("language/components.tsv")
const inflections = rows("language/inflections.tsv")
const phraseGroups = rows("language/phrasings.tsv")
const [placeHeader, ...places] = rows("places.tsv")
const patterns = flagPatterns(rows("flag-designs.tsv"), catalog, places)
const unique = array => [...new Set(array)]

function phrasings(locale, normalize) {
  const rules = Object.create(null)
  for (const [language, position, list, ...rest] of phraseGroups) {
    if (!languages.includes(language)) throw new Error("Unknown language " + language)
    if (language !== locale) continue
    const forms = split(list).map(normalize)
    if (rest.length || !["start", "word", "degree"].includes(position) || forms.length < 2 || forms.length > 8
        || forms.some(form => !form) || forms.length !== new Set(forms).size) throw new Error("Invalid phrasing " + list)
    for (const form of forms) {
      const tokens = form.split(" ")
      const options = rules[tokens[0]] ??= []
      if (options.some(([scope, words]) => scope === position && words.join(" ") === form)) {
        throw new Error("Conflicting phrase forms " + language + " " + form)
      }
      if (position === "degree" && tokens.some(word => normalize(negation[locale][0]).split(" ").includes(word))) {
        throw new Error("Cannot drop negation " + language + " " + form)
      }
      options.push([position, tokens, position === "degree" ? [""] : forms.filter(term => term !== form)])
    }
  }
  for (const options of Object.values(rules)) options.sort((a, b) => b[1].length - a[1].length)
  return Object.keys(rules).length ? rules : undefined
}

function sharedLanguage(exact, entries) {
  const meanings = new Set(["name", "keyword", "alias", "sense", "intent", "slang", "usage"])
  const evidence = new Map()
  for (const expressions of exact.values()) {
    if (expressions.size < 2 || expressions.size > 18) continue
    const ids = [...expressions].filter(([, kind]) => meanings.has(kind)).map(([id]) => id)
    if (ids.length < 2) continue
    const weight = 1 / Math.sqrt(ids.length - 1)
    for (let i = 0; i < ids.length - 1; i++) {
      const a = ids[i]
      if (!evidence.has(a)) evidence.set(a, new Map())
      const counts = evidence.get(a)
      for (const b of ids.slice(i + 1)) {
        if ((entries[a].family ?? a) === (entries[b].family ?? b)) continue
        const pair = counts.get(b) ?? { terms: 0, weight: 0 }
        pair.terms++
        pair.weight += weight
        counts.set(b, pair)
      }
    }
  }
  const nearby = Object.create(null)
  for (const [a, counts] of evidence) {
    for (const [b, pair] of counts) {
      if (pair.terms < 3 || pair.weight < 2) continue
      const left = nearby[a] ??= []
      const right = nearby[b] ??= []
      left.push(b)
      right.push(a)
    }
  }
  for (const list of Object.values(nearby)) list.sort((a, b) => a - b)
  return nearby
}

function wordSpellings(written, keys) {
  const choices = Object.create(null)
  for (const [term, forms] of written) {
    if (term.includes(" ") || forms.size < 2) continue
    for (const [i, form] of [...forms.keys()].sort().entries()) choices[form] = i + 1
  }
  if (!Object.keys(choices).length) return undefined
  const phrases = keys.map(term => {
    const forms = written.get(term)
    if (!term.includes(" ") || forms?.size !== 1) return null
    const words = forms.keys().next().value.split(" ")
    const pattern = words.map(word => choices[word] ?? 0)
    return pattern.some(Boolean) ? pattern : null
  })
  return { choices, phrases }
}

function dictionaryMap(items) {
  const map = Object.create(null)
  for (const [emoji, term] of items) {
    if (!glyphs.has(emoji) || !term || Object.hasOwn(map, term)) throw new Error("Invalid mapping " + term + " " + emoji)
    map[term] = glyphs.get(emoji)
  }
  return map
}

function exactReadings(records, keyOf) {
  const readings = Object.create(null)
  let previous = -1
  for (const [glyph, expressions, ...rest] of records) {
    const id = glyphs.get(glyph)
    if (catalog[id]?.[1] !== glyph || !expressions || rest.length || id <= previous) {
      throw new Error("Expected unique base emoji in catalog order at " + glyph)
    }
    previous = id
    const seen = new Set()
    for (const term of expressions.split("|")) {
      const key = keyOf(term)
      if (!key || term.trim() !== term || term.normalize("NFC") !== term || seen.has(term)) {
        throw new Error("Invalid exact reading " + glyph + " " + term)
      }
      seen.add(term)
      const ids = readings[key] ??= []
      if (!ids.includes(id)) ids.push(id)
    }
  }
  return readings
}

const aliases = exactReadings(common, term => symbolKey(term) ?? spelling(term))

function completions(index, entries, kinds) {
  const output = Object.create(null)
  const words = []
  for (const [offset, word] of index.keys.entries()) {
    if (word.includes(" ") || word.length <= 2) continue
    const row = index.values[offset]
    let score = -Infinity
    for (let i = 0; i < row.length; i += 3) {
      const value = points[kinds[row[i + 1]]] + row[i + 2] + entries[row[i]].common * 3
      score = Math.max(score, value)
    }
    words.push({ word, offset, score })
  }
  function group(start, end, size) {
    for (let i = start; i < end;) {
      const prefix = words[i].word.slice(0, size)
      let next = i + 1
      while (next < end && words[next].word.startsWith(prefix)) next++
      const first = i + (words[i].word === prefix ? 1 : 0)
      if (next - first > 48) {
        const score = row => row.score - Math.min(16, 2 * (row.word.length - size))
        output[prefix] = words.slice(first, next).sort((a, b) => score(b) - score(a) || a.offset - b.offset)
          .slice(0, 48).map(row => row.offset)
        group(first, next, size + 1)
      }
      i = next
    }
  }
  group(0, words.length, 2)
  return output
}

const codes = dictionaryMap(shortcodes.flatMap(([g, terms]) => split(terms).map(code => [g, ":" + code + ":"])))
for (const [emoji, base, , , , title] of catalog) {
  if (emoji !== base || !/^[a-z0-9]+(?: [a-z0-9]+)+$/i.test(title)) continue
  const code = ":" + title.toLowerCase().replaceAll(" ", "_") + ":"
  codes[code] ??= glyphs.get(emoji)
}
for (const [code, id] of Object.entries(codes)) {
  if (code.startsWith(":-") || code.startsWith(":flag_")) continue
  const separated = code.replaceAll("-", "_")
  codes[separated] ??= id
  codes[separated.replaceAll("_", "")] ??= id
}
const emoticons = dictionaryMap(rows("language/emoticons.tsv"))
const symbols = dictionaryMap(rows("language/symbols.tsv"))
for (const [emoji, id] of glyphs) {
  const hourIndex = emoji.codePointAt(0) - 0x1f550
  if (hourIndex < 0 || hourIndex >= 24) continue
  for (const half of [0, 12]) {
    const hour = (hourIndex + 1) % 12 + half
    const minutes = hourIndex < 12 ? ":00" : ":30"
    symbols[hour + minutes] = id
    symbols[String(hour).padStart(2, "0") + minutes] = id
  }
}
const keycaps = dictionaryMap(catalog
  .filter(row => row[3] === "keycap" && row[5].startsWith("keycap: "))
  .map(([emoji, , , , , name]) => [emoji, name.split(": ")[1]]))
const canonical = new Map(catalog.map(([emoji], i) => [normalized(emoji), i]))
const visualSeries = new Map()
for (const [label, members] of rows("series.tsv")) {
  for (const emoji of members.split(" ")) {
    const row = catalog[glyphs.get(emoji)]
    if (!row || row[0] !== row[1] || !label || visualSeries.has(emoji)) throw new Error("Invalid series member " + emoji)
    visualSeries.set(emoji, label)
  }
}

const color = "(?:red|orange|yellow|green|blue|light blue|purple|brown|black|white|grey|pink)"
const colorSeries = new RegExp("^" + color + " (?:large |medium |medium-small |small )?(square|circle|heart|book)$")

function series(name, emoji) {
  const shape = name.match(colorSeries)?.[1]
  if (shape) return shape
  if (/^[🕐-🕧]$/u.test(emoji)) return "clock"
  if (/^[🌑-🌘]$/u.test(emoji)) return "moon"
  if (/^(large|small) (orange|blue) diamond$/.test(name)) return "diamond"
  return visualSeries.get(emoji)
}

function byLanguage(locale) {
  const han = locale === "zh" ? hanVariants : undefined
  const normalize = term => hanForm(commonForm(term), han)
  const words = text => normalize(text).split(" ")
  const stop = new Set(words(fillers[locale][0]))
  const negators = unique(words(negation[locale][0]))
  const negativeSpellings = unique(negation[locale][0].split(" ").map(term => hanForm(spelling(term), han)))
  if (negators.some(word => stop.has(word))) throw new Error("Cannot ignore negation in " + locale)
  const wording = phrasings(locale, normalize)
  const carriers = frames[locale].map((list, side) => {
    const forms = split(list).map(normalize).flatMap(term =>
      [term, ...phraseForms(term, wording, side ? "suffix" : "prefix")])
    return unique(forms).sort((a, b) => b.length - a.length)
  })
  const local = rows("unicode/" + locale + ".tsv.gz")
  if (local.length !== catalog.length) throw new Error("Incomplete " + locale + " catalog")
  const parents = Object.fromEntries(inheritance.filter(([tag]) => tag.startsWith(locale + "-")))
  const titles = Object.create(null)
  for (const [tag, glyph, name] of localized) {
    if (!tag.startsWith(locale + "-")) continue
    const id = glyphs.get(glyph)
    if (!parents[tag] || !name || id === undefined || ![local[id][1], ...split(local[id][3])].includes(name)) {
      throw new Error("Missing regional name " + tag + " " + glyph + " " + name)
    }
    const names = titles[tag] ??= []
    if (names.length && names.at(-1)[0] >= id) throw new Error("Unexpected label order " + tag + " " + glyph)
    names.push([id, name])
  }
  const details = Object.create(null)
  const sources = Object.create(null)
  const entries = catalog.map(([emoji, baseGlyph, group, subgroup, version, name], id) => {
    const [glyph, title, keywords, regionNames, regionKeywords] = local[id]
    if (glyph !== emoji || !title || !glyphs.has(baseGlyph)) throw new Error("Mismatched catalog " + emoji)
    const base = glyphs.get(baseGlyph)
    const entry = { emoji, name: title, base, subgroup, version }
    if (base === id) {
      const family = canonical.get(familyKey(emoji))
      const sequence = series(name, emoji)
      if (sequence) entry.series = sequence
      entry.common = frequency(emoji, group)
      if (family !== id && family !== undefined) {
        entry.family = family
        entry.common -= 3
      }
      details[emoji] = { name: [title], keyword: split(keywords), regionName: split(regionNames), regionKeyword: split(regionKeywords) }
      if (locale === "en" && title !== name) details[emoji].regionName.push(name)
      if (subgroup.endsWith("-flag")) {
        const names = [title, ...details[emoji].regionName].map(n => n.split(/[:：]/).at(-1).trim())
        details[emoji].alias = unique(names)
        if (subgroup === "country-flag") {
          const code = [...emoji].map(c => String.fromCharCode(c.codePointAt(0) - 0x1f1e6 + 65)).join("")
          const prefix = title.split(/[:：]/)[0].trim()
          for (const name of names) details[emoji].alias.push(name + " " + prefix)
          codes[":flag_" + code.toLowerCase() + ":"] = id
          codes[":flag-" + code.toLowerCase() + ":"] = id
        }
      }
    }
    return entry
  })

  for (const [language, emoji, names] of territories) {
    if (language === locale) details[emoji].alias = unique([...details[emoji].alias, ...split(names)])
  }
  function assign(emoji, kind, term, source) {
    const associated = details[emoji][kind] ??= []
    if (!associated.includes(term)) associated.push(term)
    if (source) {
      const links = (sources[emoji] ??= Object.create(null))[term] ??= []
      if (!links.includes(source)) links.push(source)
    }
  }
  const notes = readEntries(locale, assign)

  function add(emoji, kind, terms) {
    if (!terms || !Object.hasOwn(details, emoji)) throw new Error("Missing terms or glyph for " + emoji)
    const fields = details[emoji]
    fields[kind] = unique([...(fields[kind] ?? []), ...split(terms)])
  }
  for (const [emoji, local, english, appearance] of regions) {
    add(emoji, "endonym", local)
    if (locale === "en") {
      add(emoji, "related", english)
      add(emoji, "visual", appearance)
    }
  }
  for (const [tag, emoji, kind, terms] of flagAliases) {
    if (tag !== locale) continue
    if (catalog[glyphs.get(emoji)]?.[2] !== "Flags" || !["alias", "sense"].includes(kind)) {
      throw new Error("Invalid flag name " + emoji + " " + kind)
    }
    add(emoji, kind, terms)
  }
  for (const [tag, emoji, terms] of components) {
    if (tag === locale) add(emoji, "alias", terms)
  }
  for (const [offset, terms] of tones[locale].entries()) {
    add(String.fromCodePoint(0x1f3fb + offset), "alias", terms)
  }
  const column = placeHeader.indexOf(locale)
  if (column !== -1) {
    for (const row of places) add(row[0], "place", row[column])
  } else {
    for (const [emoji, terms] of rows("language/" + locale + "-places.tsv")) add(emoji, "place", terms)
  }
  if (locale === "en") {
    for (const [emoji, names] of shortcodes) {
      details[emoji].shortcode = split(names).filter(code => code.length >= 3 && !/^[+-]/.test(code))
    }
  }

  const regional = Object.create(null)
  const regionalTerms = Object.create(null)
  const regionalNotes = Object.create(null)
  const ordinary = new Map()
  const regionOnly = new Map()
  for (const tag of Object.keys(parents)) {
    if (!locales.includes(tag)) continue
    const records = regionalTerms[tag] = Object.create(null)
    const readings = regional[tag] = Object.create(null)
    const notes = readEntries(tag, (emoji, kind, term, source) => {
      const id = glyphs.get(emoji)
      const key = symbolKey(term) || normalize(term) || term
      if (!ordinary.has(id)) ordinary.set(id, new Set(Object.values(details[emoji]).flat().map(normalize)))
      assign(emoji, kind, term, source)
      const list = records[emoji] ??= []
      if (!list.includes(term)) list.push(term)
      const ids = readings[key] ??= []
      if (!ids.includes(id)) ids.push(id)
      if (!ordinary.get(id).has(key)) {
        if (!regionOnly.has(key)) regionOnly.set(key, new Set())
        regionOnly.get(key).add(id)
      }
    })
    if (Object.keys(notes).length) regionalNotes[tag] = notes
  }

  const restricted = rows("colloquial/" + locale + ".tsv")
  const explicit = exactReadings(restricted, term => exactInput(term, hanForm(spelling(term), han)))
  const sensitive = exactReadings(restricted, normalize)
  for (const [glyph] of restricted) {
    const id = glyphs.get(glyph)
    const ordinaryTerm = term => !sensitive[normalize(term)]?.includes(id)
    const fields = details[glyph]
    for (const [kind, terms] of Object.entries(fields)) {
      if (kind === "name" || kind === "regionName") continue
      fields[kind] = terms.filter(ordinaryTerm)
    }
    for (const term of Object.keys(sources[glyph] ?? {})) {
      if (!ordinaryTerm(term)) delete sources[glyph][term]
    }
    for (const terms of Object.values(regionalTerms)) {
      if (terms[glyph]) terms[glyph] = terms[glyph].filter(ordinaryTerm)
    }
  }
  const exact = new Map()
  const tightNames = Object.create(null)
  const parts = new Map()
  const written = new Map()
  const notation = Object.create(null)
  function recordSpelling(normalized, raw, id) {
    if (!written.has(normalized)) written.set(normalized, new Map())
    const variants = written.get(normalized)
    if (!variants.has(raw)) variants.set(raw, new Set())
    variants.get(raw).add(id)
  }
  function index(map, term, id, value, weight) {
    if (sensitive[term]?.includes(id) && value !== "name" && value !== "regionName") return
    if (!map.has(term)) map.set(term, new Map())
    const matches = map.get(term)
    if (!matches.has(id) || weight(value) > weight(matches.get(id))) matches.set(id, value)
  }
  for (const [emoji, fields] of Object.entries(details)) {
    const id = glyphs.get(emoji)
    for (const [kind, expressions] of Object.entries(fields)) {
      for (const expression of expressions) {
        const normalized = normalize(expression)
        if (/(^| )undefined( |$)/u.test(normalized)) throw new Error("Malformed annotation " + expression)
        const symbol = symbolKey(expression)
        if (!normalized || symbol ||
            (Object.hasOwn(symbols, expression) && /[^A-Z]/.test(expression))) {
          if (editorialKinds.has(kind) || (symbol && !Object.hasOwn(symbols, expression))) {
            const ids = notation[symbol ?? expression] ??= []
            if (!ids.includes(id)) ids.push(id)
          }
          continue
        }
        index(exact, normalized, id, kind, k => points[k])
        const raw = hanForm(spelling(expression), han)
        recordSpelling(normalized, raw, id)
        const components = normalized.split(" ")
        if (components.length >= 2 && (kind === "name" || kind === "regionName") && normalized.length <= 60) {
          const key = components.join("")
          const titles = tightNames[key] ??= []
          if (!titles.includes(normalized)) titles.push(normalized)
        }
        if (components.length === 1 || kind === "place" || kind === "related" || kind === "endonym") continue
        let start = 0
        while (start + 2 < components.length && stop.has(components[start])) start++
        if (start && editorialKinds.has(kind)) {
          index(exact, components.slice(start).join(" "), id, "shortened", k => points[k])
        }
        const content = components.filter(word => !stop.has(word))
        if (content.length > 1 && components.length > content.length) {
          index(exact, content.join(" "), id, "condensed", k => points[k])
        }
        if (kind === "name" || kind === "regionName") {
          for (let n = 2; n < components.length; n++) {
            for (let start = 0; start + n <= components.length; start++) {
              const span = components.slice(start, start + n)
              if (stop.has(span[0]) || stop.has(span.at(-1)) || negators.includes(span[0])) continue
              index(exact, span.join(" "), id, "namePart", k => points[k])
            }
          }
        }
        const quality = kind === "name" ? 105 : kind === "regionName" ? 101 : kind === "alias" ? 97
          : kind === "technical" || kind === "visual" ? 87 : kind === "shortcode" ? 84 : 79
        const weight = quality - Math.min(20, (components.length - 2) * 4)
        const writtenWords = raw.split(" ")
        for (const [i, word] of components.entries()) {
          if (stop.has(word) || (word.length === 1 && /[a-z]/.test(word))) continue
          if (weight >= 90) recordSpelling(word, writtenWords[i], id)
          index(parts, word, id, weight, n => n)
        }
      }
    }
  }
  const kinds = Object.keys(points)
  function exactPostings() {
    const keys = [...exact.keys()].sort()
    const values = keys.map(term => {
      const all = [...exact.get(term)]
      const strong = all.filter(([, kind]) => kind !== "condensed")
      const pairs = strong.length ? strong : all
      const identity = pairs.find(([, kind]) => kind === "name")
      const primaryGroup = identity && groups[entries[identity[0]].subgroup]
      const topics = new Map()
      for (const [id] of pairs) {
        const { subgroup, family } = entries[id]
        if (family !== undefined) continue
        const group = groups[subgroup]
        topics.set(group, (topics.get(group) ?? 0) + 1)
      }
      const dominant = Math.max(0, ...topics.values())
      for (const pair of pairs) {
        const [id, kind] = pair
        const entry = entries[id]
        const part = parts.get(term)?.get(id) ?? 0
        const inName = part >= 97 && words(entry.name).includes(term)
        const inHeading = locale === "en" && words(entry.subgroup).includes(term)
        const observed = locale === "en" ? support.get(entry.emoji)?.get(term) ?? 0 : 0
        const fields = details[entry.emoji]
        const cldr = kind === "keyword" || kind === "name" || kind === "regionName"
          || fields.keyword.some(t => normalize(t) === term)
        const reinforced = cldr && (editorialKinds.has(kind) ||
          (kind === "keyword" && [...editorialKinds].some(k => fields[k]?.some(t => normalize(t) === term))))
        const contextual = kind === "keyword" && !inName && !inHeading
        const size = topics.get(groups[entry.subgroup]) ?? 0
        const incidental = (contextual && dominant > 4 * Math.max(1, size)) ||
          (kind === "keyword" && primaryGroup && groups[entry.subgroup] !== primaryGroup && size === 1)
        const attested = cldr ? Math.min(contextual ? 6 : 9, observed) : Math.max(0, Math.min(7, observed - 4))
        const sameSubject = identity && entries[identity[0]].subgroup === entry.subgroup
        const title = inName ? Math.max(0, 16 - words(entry.name).length * 4) + (sameSubject ? 8 : 0) : 0
        const alias = part === 97 && !inName ? 4 : 0
        const primary = inName && ["circle", "square", "heart"].includes(entry.series) ? 12 : 0
        const significant = term.includes(" ") ? term.split(" ").filter(word => !stop.has(word)
          && (!/^[a-z]{1,2}$/.test(word) || negators.includes(word))) : []
        const grounded = significant.some(word => exact.get(word)?.has(id))
        const described = !["slang", "intent", "usage"].includes(kind) && significant.some(word => words(entry.name).includes(word)
          && (exact.get(word)?.size ?? 0) < 30)
        const extra = attested + title + alias + primary + (described ? 7 : grounded ? 4 : 0) + (inHeading ? 7 : 0)
          + (reinforced ? 5 : 0) - (incidental ? 11 : contextual && !reinforced ? 2 : 0)
        const local = pairs.length > 1 && regionOnly.get(term)?.has(id) ? 10 : 0
        if (extra !== local) pair.push(extra - local)
      }
      return pairs.flatMap(([id, kind, extra = 0]) => [id, kinds.indexOf(kind), extra])
    })
    return { keys, values }
  }

  const toneWords = tones[locale].flatMap((column, offset) => {
    const emoji = String.fromCodePoint(0x1f3fb + offset)
    const fields = details[emoji]
    return unique([...fields.name, ...fields.regionName, ...fields.alias, ...split(column)].map(normalize))
      .filter(Boolean).map(term => [term, emoji])
  }).sort((a, b) => b[0].length - a[0].length)
  const spellings = Object.create(null)
  for (const [term, forms] of written) {
    if (forms.size < 2) continue
    const distinct = new Set([...forms.values()].flatMap(ids => [...ids]))
    for (const [form, ids] of forms) {
      if (ids.size < distinct.size) spellings[form] = [...ids]
    }
  }
  const lemmas = Object.create(null)
  for (const [tag, root, forms] of inflections) {
    if (tag !== locale) continue
    for (const form of split(forms)) {
      const term = normalize(form)
      if (Object.hasOwn(lemmas, term) && lemmas[term] !== normalize(root)) throw new Error("Ambiguous inflection " + tag + " " + form)
      lemmas[term] = normalize(root)
    }
  }
  const flagNames = Object.create(null)
  for (const [language, emoji, names] of flagForms) {
    if (language !== locale) continue
    const id = glyphs.get(emoji)
    if (!entries[id]?.subgroup.endsWith("-flag")) throw new Error("Unknown territory " + emoji)
    for (const name of split(names)) {
      const key = normalize(name)
      if (Object.hasOwn(flagNames, key) && flagNames[key] !== id) {
        throw new Error("Conflicting flag descriptor " + name)
      }
      flagNames[key] = id
    }
    details[emoji].flagDescriptor = unique([...(details[emoji].flagDescriptor ?? []), ...split(names)])
  }
  const markers = flagMarkers[locale].map(list => split(list).map(term => [normalize(term), /['’]$/.test(term)])
    .sort((a, b) => b[0].length - a[0].length))
  for (const mappings of Object.values(regional)) {
    for (const term of Object.keys(mappings)) {
      if (!(exact.get(term)?.size > 1)) delete mappings[term]
    }
  }
  const indexed = exactPostings()
  const [singleWords, expressions] = descriptors[locale]
  const text = textSymbols(locale, normalize, stop, kinds, details)
  const pack = {
    format: packFormat, regional, kinds, unicode: release.emoji, locale, groups, entries, codes, emoticons, symbols, keycaps,
    textSymbols: text.pack,
    aliases, explicit, completions: completions(indexed, entries, kinds),
    context: unique(hanForm(spelling(context[locale][0]), han).split(" ")),
    tones: toneWords, fillers: [...stop], negators, negativeSpellings,
    descriptors: unique([...words(singleWords), ...split(expressions).map(normalize)]),
    frames: carriers, topics: searchTopics(locale, normalize), appearance: appearance(locale, normalize),
    notation, profiles: profiles(catalog), han, markers, flagNames,
    design: flagDesign(patterns, rows("language/design/" + locale + ".tsv"), flagMarkers[locale].flatMap(split),
      flagDetails.get(locale), counts.get(locale), normalize),
    qualifiers: qualifiers[locale].flatMap((column, i) => unique(split(column).map(normalize)).map(term => [term, i]))
      .sort((a, b) => b[0].length - a[0].length),
    parents, titles, spellings, lemmas, phrasings: wording, tightNames,
    nearby: sharedLanguage(exact, entries),
    wordSpellings: wordSpellings(written, indexed.keys),
    exact: indexed, parts: wordIndex(locale, stop, exact, parts)
  }
  const descriptions = { locale, unicode: pack.unicode, details, textSymbols: text.details, sources, notes, regionalNotes, regionalTerms }
  const revision = createHash("sha256").update(JSON.stringify(pack)).update(JSON.stringify(descriptions)).digest("hex")
  return { pack: { ...pack, revision }, descriptions: { ...descriptions, revision } }
}

function write(stage, name, value) {
  const compressed = gzipSync(JSON.stringify(value), { level: 9 })
  writeFileSync(join(stage, name + ".json.gz"), compressed)
  return compressed.length
}

function build() {
  const requested = new Set(process.argv.slice(2))
  const selected = requested.size ? [...requested] : languages
  for (const locale of selected) {
    if (!languages.includes(locale)) throw new Error("Unsupported locale " + locale)
  }
  mkdirSync(out, { recursive: true })
  if (!requested.size) {
    const expected = new Set(languages.flatMap(tag => [tag + ".json.gz", tag + ".entries.json.gz"]))
    const stale = readdirSync(out).filter(name => /^.{2,3}(\.entries)?\.json\.gz$/i.test(name) && !expected.has(name))
    if (stale.length) throw new Error("Unexpected language packs in build/: " + stale.join(", "))
  }
  const stage = mkdtempSync(join(out, ".compile-"))
  try {
    writeFileSync(join(stage, "NOTICES.txt"), notices())
    function* emojiPacks() {
      for (const locale of languages) {
        if (!selected.includes(locale)) {
          const cached = existsSync(join(out, locale + ".json.gz"))
          yield cached ? loadPack(locale) : byLanguage(locale).pack
          continue
        }
        const { pack, descriptions } = byLanguage(locale)
        const bytes = write(stage, locale, pack)
        write(stage, locale + ".entries", descriptions)
        console.log(locale, pack.entries.length, "names,", pack.exact.keys.length, "keys,", Math.round(bytes / 1024), "KiB")
        yield pack
      }
    }
    const kaomoji = kaomojiPack(locale => phrasings(locale, spelling))
    kaomoji.sharedTerms = overlappingSearchTerms(kaomoji.markers, emojiPacks())
    write(stage, "kaomoji", kaomoji)
    console.log(kaomoji.faces.length, "kaomoji,", kaomoji.index.keys.length, "lookup keys")
    for (const name of readdirSync(stage)) renameSync(join(stage, name), join(out, name))
    console.log("Wrote", selected.length, "packs to", relative(process.cwd(), out))
  } finally {
    rmSync(stage, { recursive: true, force: true })
  }
}

build()
