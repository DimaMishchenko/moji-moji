import { readFileSync, readdirSync } from "node:fs"
import { gunzipSync } from "node:zlib"

export const split = text => text ? text.split("|") : []

export function rows(path) {
  const bytes = readFileSync(new URL("../data/" + path, import.meta.url))
  const text = (path.endsWith(".gz") ? gunzipSync(bytes) : bytes).toString("utf8")
  const lines = text.split(/\r?\n/)
  if (lines.at(-1) === "") lines.pop()
  return lines.map(line => line.split("\t"))
}

export function table(file, header) {
  const [names, ...records] = rows(file)
  if (names?.join("\t") !== header.join("\t")) throw new Error("Unexpected columns in " + file)
  return records
}

function reference(value) {
  if (!/^https:\/\//.test(value) || /[\s\p{Cc}<>"]/u.test(value)) return false
  const url = URL.canParse(value) && new URL(value)
  return url && !url.username && !url.password
}

const fields = ["alias", "visual", "sense", "intent", "slang", "technical"]
const columns = ["emoji", ...fields, "note", "references"]
export const editorialKinds = new Set([...fields, "usage"])
export const release = JSON.parse(readFileSync(new URL("../data/releases.json", import.meta.url), "utf8"))
export const catalog = rows("unicode/catalog.tsv")
export const glyphs = new Map(catalog.map(([emoji], id) => [emoji, id]))
export const locales = readdirSync(new URL("../data/entries/", import.meta.url))
  .filter(name => name.endsWith(".tsv")).map(name => name.slice(0, -4)).sort()
export const languages = rows("language/fillers.tsv").map(([locale]) => locale).sort()
export const inheritance = rows("unicode/parents.tsv")
const supported = new Set([...languages, ...inheritance.map(([locale]) => locale)])
for (const locale of locales) {
  if (!supported.has(locale)) throw new Error("Unrecognized entry locale " + locale)
}
const usage = table("usage.tsv", ["locale", "emoji", "terms", "reference"])

for (const [locale] of usage) {
  if (!locales.includes(locale)) throw new Error("Unrecognized locale in usage.tsv " + locale)
}

export function validateBase(emoji, where) {
  const id = glyphs.get(emoji)
  if (id === undefined || catalog[id][1] !== emoji) throw new Error(where + " Unrecognized base " + emoji)
  return id
}

export function terms(words, where) {
  if (!words) return []
  const items = words.split("|")
  for (const term of items) {
    if (!term || term !== term.trim() || /[\p{Cc}\p{Cs}\ufffd\u200b\u200e\u200f\u202a-\u202e\u2066-\u2069]/u.test(term)) {
      throw new Error(where + " Invalid term " + term)
    }
  }
  if (new Set(items).size !== items.length) throw new Error(where + " Repeated term")
  return items
}

export function readEntries(locale, visit) {
  const file = "entries/" + locale + ".tsv"
  const notes = Object.create(null)
  let last = -1
  for (const [i, row] of table(file, columns).entries()) {
    const where = file + ":" + (i + 2)
    const emoji = row[0]
    const id = validateBase(emoji, where)
    if (id <= last) throw new Error(where + " Repeated or out of order " + emoji)
    last = id
    if (row.length > columns.length || !row.slice(1).some(Boolean)) throw new Error(where + " Invalid entry")
    for (const [j, kind] of fields.entries()) {
      for (const term of terms(row[j + 1], where)) visit(emoji, kind, term)
    }
    const text = row[fields.length + 1]
    const links = row[fields.length + 2]
    if (!text && !links) continue
    if (!text || text !== text.trim() || /[\p{Cc}\p{Cs}\ufffd]/u.test(text)) throw new Error(where + " Invalid note")
    const references = split(links)
    if (!references.every(reference) || new Set(references).size !== references.length) {
      throw new Error(where + " Expected distinct HTTPS references")
    }
    notes[emoji] = { text, references }
  }
  for (const [i, [tag, emoji, words, url, ...rest]] of usage.entries()) {
    if (tag !== locale) continue
    const where = "usage.tsv:" + (i + 2)
    validateBase(emoji, where)
    if (!words || !reference(url) || rest.length) throw new Error(where + " Expected terms and an HTTPS reference")
    for (const term of terms(words, where)) visit(emoji, "usage", term, url)
  }
  return notes
}
