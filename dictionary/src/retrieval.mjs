import { continuous, variations } from "./language.mjs"

export const termScale = 31

export function lowerBound(sorted, target) {
  let lo = 0
  let hi = sorted.length
  while (lo < hi) {
    const mid = (lo + hi) >>> 1
    if (sorted[mid] < target) lo = mid + 1
    else hi = mid
  }
  return lo
}

export function posting(index, term) {
  const offset = lowerBound(index.keys, term)
  return index.keys[offset] === term ? index.values[offset] : undefined
}

export function tokenize(locale) {
  if (!["ja", "zh", "th", "ko"].includes(locale)) return text => text.split(" ")
  const segmenter = new Intl.Segmenter(locale, { granularity: "word" })
  return text => {
    const words = []
    for (const item of segmenter.segment(text)) if (item.isWordLike) words.push(item.segment)
    return words
  }
}

const isName = kind => kind === "name" || kind === "alias" || kind === "regionName"
const selectiveIdf = 3.5
const inverseFrequency = (total, count) => Math.log((total + 1) / (count + 0.5))

function expand(dictionary, word, surface, eligible) {
  const { pack } = dictionary
  const forms = new Map([[word, 1]])
  if (Object.hasOwn(pack.lemmas, word)) forms.set(pack.lemmas[word], 0.94)
  for (const form of variations(word, dictionary.locale)) {
    if (form.length >= 2 && !dictionary.stop.has(form) && !forms.has(form)) forms.set(form, 0.8)
  }
  const native = word !== surface && !pack.han && Object.hasOwn(pack.spellings, surface) && pack.spellings[surface]
  const expansions = []
  for (const [form, confidence] of forms) {
    const row = posting(pack.parts, form)
    if (!row) continue
    const idf = inverseFrequency(pack.parts.documents, row.length / 3)
    const direct = new Map(dictionary.exact(form))
    if (idf >= selectiveIdf) {
      let id = 0
      for (let i = 0; i < row.length; i += 3) {
        id += row[i]
        if (row[i + 2]) eligible.add(id)
      }
    } else {
      for (const [id, kind] of direct) if (isName(kind)) eligible.add(id)
    }
    expansions.push({ form, row, idf, direct, confidence })
  }
  return { expansions, native }
}

function wordMatches({ expansions, native }, eligible, seen, token) {
  const matches = new Map()
  let frequency = 0
  for (const { form, row, idf, direct, confidence } of expansions) {
    let id = 0
    for (let i = 0; i < row.length; i += 3) {
      id += row[i]
      const strength = row[i + 2] / termScale
      if (!strength || native && !native.includes(id)) continue
      if (seen[id] !== token) {
        seen[id] = token
        frequency++
      }
      if (!eligible.has(id)) continue
      const value = strength * confidence * idf
      if (value > (matches.get(id)?.value ?? 0)) {
        matches.set(id, { form, value, strength, idf, confidence, kind: direct.get(id) })
      }
    }
  }
  return { matches, frequency }
}

function phraseSupport(dictionary, words, surfaceOf, eligible, compact) {
  const boosts = new Map()
  const cue = (phrase, boost) => {
    if (!dictionary.agreesWithSpelling(phrase, surfaceOf(phrase))) return
    for (const [id] of dictionary.exact(phrase)) {
      eligible.add(id)
      boosts.set(id, Math.max(boosts.get(id) ?? 0, boost))
    }
  }
  const separator = compact ? "" : " "
  for (let start = 0; start + 1 < words.length; start++) {
    for (let length = 2; length <= 4 && start + length <= words.length; length++) {
      cue(words.slice(start, start + length).join(separator), length)
    }
    if (start + 2 < words.length) cue(words[start] + separator + words[start + 2], 1.5)
  }
  return boosts
}

function supported(candidate, dictionary, words, text, coverage, unknown) {
  const { terms, anchors, named, idf, strength, phrase, weight } = candidate
  if (new Set(terms).size !== terms.length) return false
  if (terms.length >= 2) {
    return phrase || weight >= 4 && idf >= selectiveIdf && coverage >= 0.25
  }
  const word = terms[0]
  if (unknown > 1 || unknown && /^(.)\1+$/u.test(word)) return false
  if (words.length >= 3 && !named && (word.length < 5 || coverage < 0.3)) return false
  if (dictionary.descriptors.has(word) || /\d/.test(text)) return false
  if (word.length < (/\p{Script=Han}/u.test(word) ? 2 : 3)) return false
  if (anchors) return named || idf >= selectiveIdf && (candidate.exact || strength >= 0.65)
  return idf >= 5.3 && coverage >= 0.3 && word.length >= 4 &&
    (strength >= 0.68 || word.length >= 6 && strength >= 0.45)
}

export function retrieve(dictionary, text, surfaceOf, rank) {
  if (!text || text.length > 128 || /\d+ +\d+ +\d+/.test(text)) return []
  const { pack } = dictionary
  const compact = continuous.test(text)
  const raw = dictionary.splitWords(text)
  if (raw.length < 2 || raw.length > 20 || dictionary.onlyContext(raw, surfaceOf)) return []
  if (compact ? pack.negators.some(word => text.includes(word)) : raw.some(word => pack.negators.includes(word))) return []
  const words = [...new Set(raw.filter(word => !dictionary.stop.has(word) && !dictionary.context.has(surfaceOf(word))
    && !/^\d+$/.test(word) && !/^[\p{Script=Hiragana}ー]$/u.test(word)))]
  if (!words.length || words.length > 10) return []
  if (words.length === 2) {
    const subjects = words.filter(word => !dictionary.descriptors.has(word))
    if (subjects.length === 1 && dictionary.exact(subjects[0]).some(([, kind]) => isName(kind))) return []
  }
  const eligible = new Set()
  const tokens = words.map(word => expand(dictionary, word, surfaceOf(word), eligible))
  const phrases = phraseSupport(dictionary, words, surfaceOf, eligible, compact)
  if (!eligible.size) return []
  const candidates = new Map()
  const seen = new Uint8Array(dictionary.entries.length)
  let unknown = 0
  let total = 0
  for (const [i, token] of tokens.entries()) {
    const { matches, frequency } = wordMatches(token, eligible, seen, i + 1)
    if (!frequency) unknown++
    const idf = frequency ? inverseFrequency(pack.parts.documents, frequency) : 4
    total += idf
    for (const [id, hit] of matches) {
      let candidate = candidates.get(id)
      if (!candidate) {
        candidate = {
          weight: 0, terms: [], strength: 0, idf: 0, exact: 0, covers: 0,
          named: false, anchors: 0, phrase: phrases.get(id) ?? 0
        }
        candidates.set(id, candidate)
      }
      candidate.weight += hit.value
      candidate.strength = Math.max(candidate.strength, hit.strength)
      candidate.terms.push(hit.form)
      candidate.idf = Math.max(candidate.idf, hit.idf)
      candidate.covers += idf
      if (hit.confidence === 1) candidate.exact++
      if (hit.kind && hit.kind !== "shortcode" && hit.kind !== "place") candidate.anchors++
      if (isName(hit.kind)) candidate.named = true
    }
  }
  const list = []
  for (const [id, candidate] of candidates) {
    const entry = dictionary.entries[id]
    if (entry.subgroup === "alphanum" || ["Flags", "Component"].includes(pack.groups[entry.subgroup])) continue
    const coverage = candidate.covers / total
    if (!supported(candidate, dictionary, words, text, coverage, unknown)) continue
    const { terms, weight, phrase, anchors, named } = candidate
    const relevance = weight + Math.max(0, phrase - 1) * 1.8 + entry.common * 0.3 + Number(named) * 0.6 + anchors * 0.7
    if (relevance < 4) continue
    const row = rank(id, { score: 0, kind: "bm25", match: terms.join(" + "), via: "related" })
    if (row) list.push({
      ...row, terms, score: relevance, coverage,
      strong: named || terms.length >= 2, exact: candidate.exact > 0
    })
  }
  list.sort((a, b) => b.score - a.score || a.id - b.id)
  const distinct = []
  for (const row of list) {
    if (row.score < list[0].score * 0.75 || distinct.length === 2) break
    if (!distinct.some(hit => hit.family === row.family)) distinct.push(row)
  }
  return distinct
}

function fusionWeight(top, leader, runnerUp) {
  if (top.via !== "related" || isName(top.kind) || top.match === leader.match) return 0.3
  if (top.match.split(" + ").length > leader.terms.length) return 0.3
  const clearLead = leader.score - (runnerUp?.score ?? 0) >= 0.7
  const confident = leader.terms.length >= 2 || leader.exact && leader.coverage >= 0.35
  return leader.strong && clearLead && confident ? 1.1 : 0.75
}

export function fuse(original, extra) {
  const top = original[0]
  if (!top) return extra
  if (["slang", "intent", "usage", "sense"].includes(top.kind) && top.match.includes(" ")) {
    const phrase = top.match.split(" ")
    if (extra[0].terms.every(term => phrase.includes(term))) return original
  }
  const weight = fusionWeight(top, extra[0], extra[1])
  const merged = new Map(original.map((row, i) => [row.family, { ...row, score: 100 / (1 + i) }]))
  for (const [i, row] of extra.entries()) {
    const previous = merged.get(row.family)
    const points = 100 * weight / (1 + i)
    if (previous) previous.score += points
    else if (row.strong || row.score >= 5.5) merged.set(row.family, { ...row, score: points })
  }
  if (top.via === "related" && merged.size > 2) {
    for (const [family, row] of merged) {
      if (row.via !== "related" || row.score >= 55 || row.match === top.match || isName(row.kind)) continue
      if (!extra.some(hit => hit.family === family)) merged.delete(family)
    }
  }
  return [...merged.values()].sort((a, b) => b.score - a.score || a.id - b.id)
}
