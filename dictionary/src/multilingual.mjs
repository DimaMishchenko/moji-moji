import { variations } from "./language.mjs"
import { validSearch } from "./dictionary.mjs"
import { withSymbols } from "./symbols.mjs"

const approximateKinds = new Set(["word", "shortened", "condensed"])
const exactKinds = new Set(["emoji", "notation", "keycap", "symbol", "emoticon", "shortcode", "tone", "sensitive"])
const strong = hit => hit && !hit.via && !approximateKinds.has(hit.kind)

function isInflection(dictionary, term, match) {
  if (term.includes(" ")) return false
  const form = dictionary.normalize(match)
  if (term === form || form.length < 2) return false
  const lemmas = dictionary.pack.lemmas
  return lemmas[term] === form || [...variations(term, dictionary.locale, { standalone: true, includeRepetitions: false })]
    .some(candidate => candidate === form || lemmas[candidate] === form)
}

export function searchLanguages(dictionaries, query, options = {}) {
  if (!dictionaries.length) throw new RangeError("Choose at least one dictionary")
  if (!validSearch(query, options)) return []
  const emoji = options.scope === "symbols" ? [] : searchEmoji(dictionaries, query, options)
  return options.scope === "emoji" ? emoji : withSymbols(dictionaries, query, options, emoji)
}

function searchEmoji(dictionaries, query, options) {
  const [primary] = dictionaries
  const local = primary.rankQuery(query, options, true)
  const annotate = (results, source) => results.map(hit => ({
    ...hit, matchedLocale: source.region,
    name: source === primary ? hit.name : primary.lookup(hit.emoji)?.name ?? hit.name
  }))
  const output = annotate(local, primary)
  const first = local[0]
  if (dictionaries.length === 1 ||
      exactKinds.has(first?.kind) || /^[:：﹕]/u.test(query.trimStart())) return output
  const stem = primary.normalize(query)
  if (!stem) return output
  const weak = !strong(first) || first.kind === "common" && !primary.exact(stem).length
  const complete = options.prefix !== false && stem.length >= 2 && /\p{L}/u.test(stem)
  const sensitive = options.includeSensitive !== false && (!first || weak && first.via === "related" && stem.includes(" "))
  if (!weak && !complete) return output
  const limit = options.limit ?? 6
  const secondary = []
  const enabled = new Set([primary.region])
  for (const other of dictionaries.slice(1)) {
    if (enabled.has(other.region)) continue
    enabled.add(other.region)
    const term = other.normalize(query)
    const hits = other.rankQuery(query, { ...options, prefix: complete, fuzzy: false, includeSensitive: sensitive }, true)
    const top = hits[0]
    if (weak && strong(top)) {
      const literal = ["sensitive", "name", "regionName"].includes(top.kind)
      const shortPrefix = first?.via === "prefix" && stem.length <= 3
      if (literal || !first && isInflection(other, term, top.match)) return annotate(hits, other)
      if (!shortPrefix && other.exact(term).some(([, kind]) =>
          !approximateKinds.has(kind) && kind !== "namePart")) return annotate(hits, other)
    }
    if (!complete) continue
    const candidates = hits.filter(hit => hit.via === "prefix" || strong(hit) &&
      !exactKinds.has(hit.kind) && hit.kind !== "common" && other.normalize(hit.match) === term)
    if (!candidates.length) continue
    secondary.push(annotate(candidates, other))
  }
  if (!output.length && secondary.length) output.push(...secondary.shift())
  if (!secondary.length) return output
  let inserted = 0
  for (let rank = 0; rank < limit && inserted < 2; rank++) {
    for (const rows of secondary) {
      const row = rows[rank]
      if (!row) continue
      const slot = Math.min(output.length, inserted === 0 ? 2 : 5)
      const existing = output.findIndex(hit => hit.base === row.base)
      if (existing >= 0 && (existing <= slot || strong(output[existing]) || row.score <= output[existing].score)) continue
      if (existing < 0 && output.length >= limit && row.via === "prefix" &&
          row.score < Math.min(100, output[limit - 1].score)) continue
      if (existing >= 0) output.splice(existing, 1)
      output.splice(slot, 0, row)
      if (++inserted === 2) break
    }
    if (!secondary.some(rows => rows.length > rank + 1)) break
  }
  return output.slice(0, limit)
}
