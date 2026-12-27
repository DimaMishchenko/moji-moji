import { tokenize, termScale } from "../src/retrieval.mjs"

function fieldOf(kind) {
  if (kind === "name" || kind === "regionName") return 0
  if (kind === "alias" || kind === "endonym") return 1
  if (kind === "keyword" || kind === "regionKeyword") return 2
  return 3
}

function countTerms(locale, stop, expressions, fieldWeights) {
  const split = tokenize(locale)
  const documents = new Map()
  const totals = fieldWeights.map(() => 0)
  for (const [expression, entries] of expressions) {
    const terms = split(expression).filter(word => !stop.has(word))
    if (!terms.length) continue
    for (const [id, kind] of entries) {
      if (["namePart", "shortened", "condensed"].includes(kind)) continue
      const field = fieldWeights.length === 1 ? 0 : fieldOf(kind)
      if (!documents.has(id)) documents.set(id, { lengths: fieldWeights.map(() => 0), terms: new Map() })
      const doc = documents.get(id)
      doc.lengths[field] += terms.length
      totals[field] += terms.length
      for (const term of terms) {
        if (!doc.terms.has(term)) doc.terms.set(term, fieldWeights.map(() => 0))
        doc.terms.get(term)[field]++
      }
    }
  }
  const average = totals.map(total => total / documents.size || 1)
  return { documents, average }
}

export function wordIndex(locale, stop, expressions, parts, {
  fieldWeights = [3, 2, 1.5, 1], lengthPenalty = 0.25, saturationConstant = 1.2
} = {}) {
  if (![1, 4].includes(fieldWeights.length) || !fieldWeights.every(weight => weight > 0) ||
      !(lengthPenalty >= 0 && lengthPenalty <= 1) || !(saturationConstant > 0)) throw new RangeError("Invalid BM25 parameters")
  const { documents, average } = countTerms(locale, stop, expressions, fieldWeights)
  const index = new Map()
  for (const [id, doc] of documents) {
    const weights = fieldWeights.map((weight, i) =>
      weight / (1 - lengthPenalty + lengthPenalty * doc.lengths[i] / average[i]))
    for (const [term, counts] of doc.terms) {
      const tf = counts.reduce((sum, count, i) => sum + count * weights[i], 0)
      const saturation = tf / (tf + saturationConstant)
      if (!index.has(term)) index.set(term, new Map())
      index.get(term).set(id, Math.max(1, Math.round(termScale * saturation)))
    }
  }
  const keys = [...new Set([...parts.keys(), ...index.keys()])].sort()
  const values = keys.map(term => {
    const matches = index.get(term)
    const partials = parts.get(term)
    const ids = new Set([...(matches?.keys() ?? []), ...(partials?.keys() ?? [])])
    const row = []
    let previous = 0
    for (const id of [...ids].sort((a, b) => a - b)) {
      row.push(id - previous, partials?.get(id) ?? 0, matches?.get(id) ?? 0)
      previous = id
    }
    return row
  })
  return { documents: documents.size, keys, values }
}
