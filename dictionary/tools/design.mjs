import { pigments, refinements, shapes } from "../src/flags.mjs"
import { continuous, spelling } from "../src/language.mjs"

function descriptors(motifs, palette) {
  const elements = Object.create(null)
  const symbols = []
  for (const token of motifs.split(" ")) {
    const [shape, detail, amount, extra] = token.split(":")
    if (!shapes.includes(shape) || symbols.includes(shape) || extra !== undefined) throw new Error("Invalid motif " + token)
    symbols.push(shape)
    if (detail) {
      const colors = detail.split("+")
      if (!colors.every(color => palette.includes(color))) throw new Error("Missing detail color " + token)
      elements[shape] = colors
    }
    if (shape === "stars") {
      const counts = amount?.split("+").map(Number)
      if (!counts?.every(n => Number.isInteger(n) && n > 1)) throw new Error("Invalid star count " + token)
      elements.counts = counts
    } else if (amount) throw new Error("Unexpected count " + token)
  }
  for (const [specific, general] of Object.entries(refinements)) {
    if (symbols.includes(specific) && !symbols.includes(general)) throw new Error("Missing " + general + " for " + specific)
  }
  return [symbols, elements]
}

export function flagPatterns(rows, catalog, places) {
  const cities = new Map()
  for (const [emoji] of places) cities.set(emoji, (cities.get(emoji) ?? 0) + 1)
  const ids = new Map()
  for (const [id, [emoji, base, group]] of catalog.entries()) {
    if (group === "Flags" && emoji === base) ids.set(emoji, id)
  }
  const seen = new Set()
  const records = new Set()
  let previous = -1
  const patterns = []
  for (const row of rows) {
    const [emoji, colors, motifs] = row
    const id = ids.get(emoji)
    if (row.length !== 3 || id === undefined || id < previous || records.has(row.join("\t"))) {
      throw new Error("Invalid flag or order " + row)
    }
    const palette = colors.split(" ")
    if (!palette.every(color => pigments.includes(color))) throw new Error("Invalid flag colors " + row)
    const [symbols, details] = descriptors(motifs, palette)
    seen.add(id)
    records.add(row.join("\t"))
    const weight = Math.log2(1 + (cities.get(emoji) ?? 0)) / 6
    patterns.push([id, palette, symbols, details, Math.round(weight * 100) / 100])
    previous = id
  }
  if (seen.size !== ids.size) throw new Error("Expected designs for all " + ids.size + " flags")
  return patterns
}

export function languageFields([header, ...rows]) {
  const table = new Map()
  for (const [tag, ...terms] of rows) {
    if (table.has(tag) || terms.length !== header.length - 1 || terms.includes("")) throw new Error("Invalid row for " + tag)
    table.set(tag, Object.fromEntries(terms.map((value, i) => [header[i + 1], value])))
  }
  return table
}

export function flagDesign(patterns, rows, markers, details, counts, normalize) {
  const expected = [...pigments, ...shapes.slice(0, shapes.indexOf("plain") + 1), "join"]
  const words = Object.create(null)
  const exceptions = Object.create(null)
  const numbers = []
  const forms = new Map()
  const add = (input, key, replace = false) => {
    const term = normalize(input)
    if (!term || input.trim() !== input) throw new Error("Invalid flag term " + input)
    const surface = spelling(input)
    if (forms.has(surface) && forms.get(surface) !== key && !replace) throw new Error("Duplicate flag term " + input)
    forms.set(surface, key)
    if (replace || !Object.hasOwn(words, term)) words[term] = key
    if (words[term] !== key) exceptions[surface] = key
    else delete exceptions[surface]
  }
  if (rows.at(-1)?.[0] === "plural") expected.push("plural")
  if (rows.length !== expected.length) throw new Error("Incomplete flag vocabulary")
  for (const marker of markers) add(marker, "flag")
  for (const [i, row] of rows.entries()) {
    const [key, values] = row
    if (key !== expected[i] || row.length !== 2) throw new Error("Expected " + expected[i] + " before " + row)
    for (const word of values.split("|")) add(word, key)
  }
  const { position, ...features } = details
  if (!["before", "after"].includes(position)) throw new Error("Unknown adjective position")
  for (const [key, values] of Object.entries(features)) {
    if (key !== "on" && !shapes.includes(key)) throw new Error("Unknown detail " + key)
    for (const word of values.split("|")) add(word, key, true)
  }
  for (const [number, values] of Object.entries(counts)) {
    if (number === "1") continue
    for (const word of [number, ...values.split("|")]) {
      const token = normalize(word)
      if (!words[token] || words[token] === "join") add(word, Number(number), true)
      if (continuous.test(token) || word === number) numbers.push([token, Number(number)])
    }
  }
  numbers.sort((a, b) => b[0].length - a[0].length)
  for (const [word, type] of Object.entries(words)) {
    if (type !== "stars" || !continuous.test(word)) continue
    const number = numbers.find(([token]) => word.includes(token))
    if (number) words[word] = [number[1], "stars"]
  }
  const longest = Math.max(...Object.keys(words).map(key => key.length))
  return { words, exceptions, longest, patterns, after: position === "after" }
}
