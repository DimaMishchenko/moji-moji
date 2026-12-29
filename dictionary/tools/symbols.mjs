import { readdirSync } from "node:fs"
import { languages, table, terms } from "./entries.mjs"
import { normalized } from "./family.mjs"
import { tokenize } from "../src/retrieval.mjs"
import { spelling } from "../src/language.mjs"

const locales = ["en", ...languages.filter(language => language !== "en"), "zh-Hant"]
const groups = new Map()
for (const [group, ...columns] of table("symbols/groups.tsv", ["subgroup", ...locales])) {
  if (!group || groups.has(group) || columns.length !== locales.length || !columns.every(Boolean)) {
    throw new Error("Invalid text symbol group " + group)
  }
  groups.set(group, columns.map(cell => terms(cell, group)))
}
const names = table("symbols/names.tsv", ["symbol", "subgroup", "unicode", ...locales])
const identifiers = new Map()
const weights = { name: 100, regionName: 95, alias: 92, technical: 90, visual: 86, sense: 84, intent: 82, keyword: 78 }

for (const [id, [glyph, group, standard, ...labels]] of names.entries()) {
  if ([...glyph].length !== 1 || identifiers.has(glyph) ||
      !groups.has(group) || !standard || labels.length !== locales.length || labels.some(name => !name?.trim() || name !== name.trim())) {
    throw new Error("Invalid text symbol " + glyph)
  }
  identifiers.set(glyph, id)
}

function vocabulary() {
  const entries = names.map(() => [])
  const casing = new Map()
  const caseSensitive = new Set()
  const header = ["symbols", "kind", "shared", ...locales]
  for (const file of readdirSync(new URL("../data/symbols/", import.meta.url)).sort()) {
    if (file === "names.tsv" || file === "groups.tsv" || !file.endsWith(".tsv")) continue
    for (const [i, row] of table("symbols/" + file, header).entries()) {
      const [glyphs, kind, ...cells] = row
      const where = file + ":" + (i + 2)
      if (!glyphs || new Set(glyphs).size !== [...glyphs].length || !["alias", "visual", "technical", "sense", "intent"].includes(kind)
          || !cells.some(Boolean) || row.length > header.length) throw new Error("Invalid symbol terms in " + where)
      const words = cells.map(cell => terms(cell, where))
      if (kind === "technical") {
        for (const term of words[0]) {
          const key = term.toLowerCase()
          if (casing.has(key) && casing.get(key) !== term) caseSensitive.add(key)
          casing.set(key, term)
        }
      }
      for (const glyph of glyphs) {
        const id = identifiers.get(glyph)
        if (id === undefined) throw new Error("Unknown symbol " + glyph + " in " + where)
        entries[id].push([kind, words, glyphs.startsWith(glyph)])
      }
    }
  }
  return { entries, caseSensitive }
}

const { entries: expressions, caseSensitive } = vocabulary()

export function textSymbols(locale, normalize, stop, kinds, emojiDetails) {
  const column = locales.indexOf(locale)
  const traditional = []
  const details = Object.create(null)
  const notation = Object.create(null)
  const postings = new Map()
  const split = tokenize(locale)
  const emoji = new Map(Object.entries(emojiDetails).map(([glyph, data]) => [normalized(glyph), data]))

  function post(term, id, kind, score) {
    if (!term) return
    if (!postings.has(term)) postings.set(term, new Map())
    const matches = postings.get(term)
    if ((matches.get(id)?.[2] ?? 0) < score) matches.set(id, [id, kinds.indexOf(kind), score])
  }

  const entries = names.map(([symbol, subgroup, standard, ...labels], id) => {
    const name = labels[column]
    const fields = { name: [name], regionName: [] }
    const primary = new Set()
    const shorthand = new Set()
    function add(kind, term, preferred = false) {
      if (term === name || !term) return
      if (preferred) primary.add(term)
      const values = fields[kind] ??= []
      if (!values.includes(term)) values.push(term)
    }
    if (locale === "zh") {
      traditional.push(labels.at(-1))
      add("regionName", labels.at(-1))
    }
    add("regionName", labels[0])
    add("regionName", standard)
    for (const [kind, cells, preferred] of expressions[id]) {
      for (const term of cells[0]) {
        add(kind, term, preferred)
        if (kind === "technical") shorthand.add(term)
      }
      for (const term of cells[column + 1] ?? []) add(kind, term, preferred)
      if (locale === "zh") for (const term of cells[locales.length] ?? []) add(kind, term, preferred)
    }
    const equivalent = emoji.get(symbol)
    const glyph = equivalent ? symbol + "\ufe0e" : symbol
    if (equivalent) {
      for (const term of [...equivalent.name, ...equivalent.keyword]) add("keyword", term)
    }
    const category = groups.get(subgroup)
    for (const term of category[column]) add("keyword", term)
    if (locale === "zh") for (const term of category.at(-1)) add("keyword", term)
    for (const [kind, terms] of Object.entries(fields)) {
      for (const term of terms) {
        const key = normalize(term)
        const notationOnly = !key || (shorthand.has(term) && /[^\p{L}\p{M}\p{N} ]/u.test(term))
        if (notationOnly || caseSensitive.has(term.toLowerCase())) {
          const ids = notation[term.normalize("NFC")] ??= []
          if (!ids.includes(id)) ids.push(id)
        }
        if (notationOnly) continue
        const score = weights[kind] + (primary.has(term) ? 2 : 0)
        post(key, id, kind, score)
        const written = spelling(term)
        if (written !== key) post(written, id, kind, score + 1)
        if (kind !== "name" && kind !== "regionName" && kind !== "alias") continue
        const words = split(key)
        for (const word of words) {
          if (!stop.has(word) && !/^[a-z0-9]$/.test(word)) {
            post(word, id, "namePart", weights[kind] - 25 - Math.min(12, words.length))
          }
        }
      }
    }
    details[glyph] = fields
    return [glyph, subgroup, name]
  })
  const keys = [...postings.keys()].sort()
  const values = keys.map(key => [...postings.get(key).values()].flat())
  return { pack: { entries, traditional, notation, index: { keys, values } }, details }
}
