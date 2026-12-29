import { continuous, spelling, unwrap, variations } from "./language.mjs"
import { lowerBound, posting } from "./retrieval.mjs"

export function symbolEntries(pack, regions) {
  const traditional = regions.includes("zh-Hant")
  return pack.entries.map(([glyph, subgroup, label], id) => ({
    emoji: glyph, base: glyph, name: traditional ? pack.traditional[id] : label,
    group: "Text Symbols", subgroup, version: ""
  }))
}

function symbolWords(dictionary, raw, prefix, fuzzy, symbolsOnly) {
  const { index, notation } = dictionary.pack.textSymbols
  const hits = new Map()
  function add(id, score, kind, match, via) {
    if (score > (hits.get(id)?.score ?? 0)) hits.set(id, { score, kind, match, via })
  }
  const exact = raw.normalize("NFC").replace(/[\ufe0e\ufe0f]/g, "")
  const literal = Object.hasOwn(notation, exact) ? exact : exact.toLowerCase()
  if (Object.hasOwn(notation, literal)) {
    for (const id of notation[literal]) add(id, 105, "technical", raw)
    return hits
  }

  const text = dictionary.normalize(raw)
  if (!text) return hits
  function match(key, penalty = 0, via) {
    const row = posting(index, key)
    if (!row) return
    for (let i = 0; i < row.length; i += 3) {
      const kind = dictionary.pack.kinds[row[i + 1]]
      if (kind === "namePart" && via && (via !== "prefix" || text.length < 4)) continue
      add(row[i], row[i + 2] - penalty, kind, key, via)
    }
  }
  const written = spelling(raw)
  if (written !== text) match(written)
  if (!symbolsOnly && dictionary.stop.has(text)) return hits
  match(text)
  if (hits.size || Object.hasOwn(dictionary.pack.explicit, written)) return hits
  const term = unwrap(text, dictionary.pack.frames)
  if (term !== text) match(term, 2)
  if (!term || hits.size || term.split(" ").every(word => dictionary.context.has(word))) return hits
  if (term.includes(" ")) {
    const words = term.split(" ").filter(word => !dictionary.stop.has(word))
    if (words.length && words.length <= 12) {
      const counts = new Map()
      for (const word of words) {
        const row = posting(index, word)
        if (!row) break
        for (let i = 0; i < row.length; i += 3) counts.set(row[i], (counts.get(row[i]) ?? 0) + 1)
      }
      for (const [id, count] of counts) if (count === words.length) add(id, 55, "combined", term)
    }
  } else if (term.length >= 3) {
    for (const form of variations(term, dictionary.locale, { standalone: true })) {
      if (!dictionary.stop.has(form)) match(form, 10, "inflection")
    }
  }
  if (!hits.size && prefix && (term.length >= 3 || continuous.test(term))) {
    let i = lowerBound(index.keys, term)
    for (const end = i + 64; i < end && index.keys[i]?.startsWith(term); i++) {
      const key = index.keys[i]
      match(key, 24 + Math.min(20, key.length - term.length), "prefix")
    }
  }
  if (!hits.size && fuzzy && !term.includes(" ") && term.length >= 5 && term.length <= 25) {
    dictionary.corrections(dictionary.symbolTypos, term, (word, cost) => {
      if (word.length >= 5 && (cost <= 29 || term.length >= 7)) match(word, cost + 10, "correction")
    })
  }
  return hits
}

export function withSymbols(dictionaries, query, options, emoji) {
  const [primary] = dictionaries
  const raw = query.trim()
  const limit = options.limit ?? 6
  if (!raw || /^[:：﹕]/u.test(raw)) return emoji
  const glyph = primary.literalGlyph(raw)
  const symbol = primary.lookupSymbol(glyph)
  const first = emoji[0]?.kind
  if (symbol && (options.scope === "symbols" || glyph.endsWith("\ufe0e") || !primary.direct.has(glyph))) {
    const mapped = ["symbol", "notation", "emoticon"].includes(first) ? emoji : []
    const hit = { ...symbol, kind: "textSymbol", score: 250, match: raw, matchedLocale: primary.region }
    return [...mapped, hit].slice(0, limit)
  }
  if (["emoji", "tone", "sensitive", "keycap", "emoticon"].includes(first)) return emoji
  const guesses = emoji.length > 0 && emoji.every(hit => hit.via === "prefix" || hit.via === "correction")
  const punctuation = !["symbol", "notation"].includes(first) && /[\p{P}\p{S}]/u.test(raw)
  if (emoji.length >= limit && !guesses && !punctuation) return emoji
  const prefix = options.prefix !== false && !emoji.some(hit => !hit.via)
  const matches = new Map()
  for (const dictionary of dictionaries) {
    const hits = symbolWords(dictionary, raw, prefix, options.fuzzy !== false && !emoji.length && dictionary === primary,
      options.scope === "symbols")
    for (const [id, hit] of hits) {
      if (hit.score > (matches.get(id)?.score ?? 0)) matches.set(id, { ...hit, matchedLocale: dictionary.region })
    }
  }
  if (!matches.size) return emoji
  if (guesses || punctuation) {
    for (const hit of matches.values()) {
      if (hit.via) continue
      if (guesses && ["name", "regionName", "alias", "technical"].includes(hit.kind) ||
          punctuation && hit.kind === "technical" && hit.match === raw) {
        emoji = []
        break
      }
    }
  }
  const ceiling = emoji.at(-1)?.score ?? Infinity
  const symbols = [...matches].sort(([a, x], [b, y]) => y.score - x.score || a - b).slice(0, limit - emoji.length)
    .map(([id, hit]) => ({ ...primary.textSymbols[id], ...hit, score: Math.min(ceiling, hit.score) }))
  return emoji.concat(symbols)
}
