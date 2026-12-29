import { contrast } from "./contrast.mjs"
import { lowerBound, posting, tokenize, retrieve, fuse } from "./retrieval.mjs"
import { matchFlagDesign, pigments } from "./flags.mjs"
import { symbolEntries, withSymbols } from "./symbols.mjs"
import { continuous, exactInput, unspaced, fold, hanForm, localeTag, normalize, notation, numberForms, phraseForms, spelling, unwrap, variations } from "./language.mjs"

export { normalize }

export const packFormat = 11

export const points = {
  name: 140, regionName: 122, namePart: 131, shortened: 106, condensed: 104, alias: 134, usage: 126, sense: 120, technical: 121,
  slang: 114, visual: 121, intent: 116, keyword: 116, regionKeyword: 111,
  shortcode: 109, related: 116, place: 99, endonym: 122
}

const visualModifiers = new Set([...pigments, "one", "two", "three", "four", "five", "wide", "small",
  "up", "down", "left", "right", "across", "closed", "open", "together"])

const modifiers = /[🏻-🏿]/gu
const baseForm = value => value.replace(/[\uFE0E\uFE0F]/g, "")
const literal = value => value.normalize("NFC").toLowerCase().trim().replace(/\s+/gu, " ")

function sameSuffix(a, b, i, j) {
  while (i < a.length) if (a[i++] !== b[j++]) return false
  return true
}

function correctionCost(a, b, title = false) {
  if (a.length > b.length) return correctionCost(b, a, title)
  if (a.length < 3 || b.length - a.length > 1) return 0
  let i = 0
  while (i < a.length && a[i] === b[i]) i++
  if (a.length !== b.length) {
    if (!sameSuffix(a, b, i, i + 1)) return 0
    if (b[i] === b[i - 1]) return 19
    return a.length >= (title ? 3 : 4) ? 29 : 0
  }
  if (i === a.length) return 0
  if (a[i] === b[i + 1] && a[i + 1] === b[i] && sameSuffix(a, b, i + 2, i + 2)) return 22
  if (!title && a.length >= 6 && i >= 1 && a.at(-1) === b.at(-1)) {
    if (a.replace(/(.)\1/g, "$1") === b.replace(/(.)\1/g, "$1")) return 36
    let end = a.length - 1
    while (end > i && a[end] === b[end]) end--
    if (end - i === 2) {
      const segment = a.slice(i, end + 1)
      const other = b.slice(i, end + 1)
      if (segment.split("").sort().join("") === other.split("").sort().join("")) return 35
    }
  }
  return a.length >= (title ? 4 : 5) && sameSuffix(a, b, i + 1, i + 1) ? 34 : 0
}

const titleScripts = /[\p{Script=Han}\p{Script=Hangul}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Arabic}\p{Script=Bengali}\p{Script=Devanagari}]/u

function codepoints(query) {
  if (!/^(?:U\+)?[\dA-F]{4,6}(?:[ -](?:U\+)?[\dA-F]{4,6})*$/i.test(query)) return ""
  const codes = query.split(/[ -]/).map(code => parseInt(code.replace(/^U\+/i, ""), 16))
  return codes.every(code => code <= 0x10ffff) ? String.fromCodePoint(...codes) : ""
}

function toneKey(tones) {
  const list = [...tones.matchAll(modifiers)].map(m => m[0])
  return [...new Set(list)].join("")
}

function nativeWords(written, normalized) {
  if (written === normalized) return term => term
  const tokens = normalized.split(" ")
  const forms = written.split(" ")
  return term => {
    if (term === normalized) return written
    let pos = 0
    const result = []
    for (const token of term.split(" ")) {
      const index = tokens.indexOf(token, pos)
      if (index < 0) return term
      result.push(forms[index])
      pos = index + 1
    }
    return result.join(" ")
  }
}

function best(map, id, score, kind, match, via) {
  if (score > (map.get(id)?.score ?? 0)) map.set(id, { score, kind, match, via })
}

function correctionIndex(words) {
  const index = new Map()
  for (const word of words) {
    if (word.length < 3 || word.length > 26 || word.includes(" ")) continue
    for (const group of [word[0] + word.length, word.slice(-2) + ":" + word.length]) {
      if (!index.has(group)) index.set(group, [])
      index.get(group).push(word)
    }
  }
  return index
}

export function validSearch(query, { limit = 6, maxVersion = Infinity, tone = "", scope = "all" }) {
  return typeof query === "string" && query.length <= 512 && Number.isInteger(limit) && limit >= 1
    && typeof maxVersion === "number" && maxVersion > 0 && typeof tone === "string"
    && /^[🏻-🏿]{0,2}$/u.test(tone) && ["all", "emoji", "symbols"].includes(scope)
}

export class EmojiDictionary {
  constructor(pack, locale = pack?.locale) {
    if (pack?.format !== packFormat || !pack.revision) throw new TypeError("Expected emoji dictionary format " + packFormat)
    this.pack = pack
    this.locale = pack.locale
    this.unicode = pack.unicode
    this.region = localeTag(locale, this.locale, pack.parents)
    this.entries = pack.entries
    this.regions = []
    if (this.region !== this.locale) {
      this.entries = pack.entries.slice()
      for (let tag = this.region; tag && tag !== this.locale; tag = pack.parents[tag]) {
        if (this.regions.includes(tag)) throw new TypeError("Cyclic locale inheritance")
        this.regions.push(tag)
      }
      for (const tag of this.regions.slice().reverse()) {
        for (const [id, name] of pack.titles[tag] ?? []) this.entries[id] = { ...this.entries[id], name }
      }
    }
    this.readings = this.regions.map(tag => pack.regional[tag]).filter(Boolean)
    this.direct = new Map()
    this.names = new Map()
    this.profiles = new Map()
    for (const profile of pack.profiles) {
      for (const id of profile) if (Number.isInteger(id)) this.profiles.set(id, profile)
    }
    this.families = new Map()
    this.regional = new Map()
    const regionalVariant = (name, id) => {
      if (id === pack.entries[id].base || name === this.entries[id].name) return
      const term = literal(name)
      if (!this.regional.has(term)) this.regional.set(term, [])
      this.regional.get(term).push(id)
    }
    for (const titles of Object.values(pack.titles)) {
      for (const [id, name] of titles) regionalVariant(name, id)
    }
    this.splitWords = tokenize(this.locale)
    this.stop = new Set(pack.fillers)
    this.context = new Set([...pack.fillers, ...pack.context])
    this.descriptors = new Set(pack.descriptors)
    this.topicWords = new Map(Object.entries(pack.topics.labels))
    for (const [word, type] of Object.entries(pack.design.words)) {
      if (!pigments.includes(type)) continue
      this.descriptors.add(word)
      this.topicWords.set(word, type)
    }
    this.visualWords = new Map(Object.entries(pack.appearance.words))
    for (const [word, type] of this.topicWords) {
      if (pigments.includes(type) && !this.visualWords.has(word)) this.visualWords.set(word, type)
    }
    this.longestFeature = Math.max(...[...this.visualWords.keys()].map(term => term.length))
    this.longestTopic = Math.max(...[...this.topicWords.keys()].map(term => term.length))
    this.prefixes = pack.exact.keys
    this.codeKeys = Object.keys(pack.codes).sort()
    this.joinedTitles = Object.keys(pack.tightNames).sort()
    this.wholeWords = this.prefixes.filter(word => !word.includes(" "))
    this.typos = correctionIndex(this.wholeWords)
    this.textSymbols = symbolEntries(pack.textSymbols, this.regions)
    this.symbolIDs = new Map(this.textSymbols.map((entry, id) => [baseForm(entry.emoji).normalize("NFC"), id]))
    this.symbolTypos = correctionIndex(pack.textSymbols.index.keys)
    this.scriptTitles = new Map()
    for (const [id, entry] of this.entries.entries()) {
      if (id === entry.base && titleScripts.test(entry.name)) {
        const name = this.normalize(entry.name)
        if (!name.includes(" ")) {
          const units = this.clusters(name)
          if (units.length >= (this.locale === "ko" ? 2 : 3) && units.length <= 24) {
            if (!this.scriptTitles.has(units.length)) this.scriptTitles.set(units.length, [])
            this.scriptTitles.get(units.length).push({ units, id, name })
          }
        }
      }
      this.direct.set(baseForm(entry.emoji), id)
      this.names.set(literal(entry.name), id)
      if (id === entry.base) continue
      regionalVariant(pack.entries[id].name, id)
      if (!this.families.has(entry.base)) this.families.set(entry.base, new Map())
      const family = this.families.get(entry.base)
      family.set(toneKey(entry.emoji), id)
    }
  }

  normalize(term) {
    return hanForm(normalize(term), this.pack.han)
  }

  clusters(text) {
    if (!/\p{M}/u.test(text)) return [...text]
    this.segmenter ??= new Intl.Segmenter(this.locale, { granularity: "grapheme" })
    return Array.from(this.segmenter.segment(text), row => row.segment)
  }

  recoverTitle(scores, text, prefix, fuzzy) {
    if (!this.scriptTitles.size || text.length < (this.locale === "ko" ? 2 : 3) || text.length > 80 || text.includes(" ") || !titleScripts.test(text)
        || posting(this.pack.exact, text) || this.hasPart(text) || this.stop.has(text)) return
    const input = this.clusters(text)
    if (input.length < (this.locale === "ko" ? 2 : 3) || input.length > 25) return
    const protectedWords = continuous.test(text) ? this.pack.negators.filter(term => text.includes(term)) : []
    const maximum = prefix ? Math.min(24, input.length * 2) : input.length + 1
    for (let size = input.length - 1; size <= maximum; size++) {
      for (const { units, id, name } of this.scriptTitles.get(size) ?? []) {
        if (prefix && size > input.length && name.startsWith(text)) {
          best(scores, id, points.name - 12 - (size - input.length), "name", name, "prefix")
          continue
        }
        if (!fuzzy || size > input.length + 1 || protectedWords.some(term => !name.includes(term))) continue
        let cost = correctionCost(units, input, true)
        if (!cost && this.locale === "ko" && input.length <= 4) {
          cost = correctionCost(name.normalize("NFD"), text.normalize("NFD"), true)
        }
        if (!cost && size === 3 && input.length === 3 && name.length >= 4 &&
            ![...scores.values()].some(hit => hit.via === "correction")) {
          cost = correctionCost(name, text, true)
        }
        if (!cost) continue
        best(scores, id, points.name + (cost <= 22 ? 16 : 6) - cost, "name", name, "correction")
      }
    }
  }

  completionTerms(stem) {
    if (Object.hasOwn(this.pack.completions, stem)) return this.pack.completions[stem].map(i => this.prefixes[i])
    let i = lowerBound(this.wholeWords, stem)
    if (this.wholeWords[i] === stem) i++
    const start = i
    while (this.wholeWords[i]?.startsWith(stem)) i++
    return this.wholeWords.slice(start, i)
  }

  completeTitle(scores, text) {
    if (text.length >= 3 && text.length <= 32 && !text.includes(" ") && scores.size < 8) {
      let i = lowerBound(this.joinedTitles, text)
      for (let end = i + 32; i < end && this.joinedTitles[i]?.startsWith(text); i++) {
        const key = this.joinedTitles[i]
        if (key === text || key.length > 2 * text.length) continue
        for (const term of this.pack.tightNames[key]) {
          if (term.indexOf(" ") >= text.length) continue
          for (const [id, kind, extra] of this.exact(term)) {
            if (kind !== "name" && kind !== "regionName") continue
            best(scores, id, points[kind] + extra - 25 - key.length + text.length, kind, term, "prefix")
          }
        }
      }
    }
    if (text.length < 3 || text.length > 24 || !/^[\p{Script=Latin}\p{Script=Cyrillic}]+$/u.test(text)
        || this.stop.has(text) || this.pack.negators.includes(text)) return
    if (posting(this.pack.exact, text) || Object.hasOwn(this.pack.lemmas, text)) return
    for (const term of this.completionTerms(text)) {
      const missing = term.length - text.length
      if (missing < 1 || missing > text.length) continue
      for (const [id, kind, extra] of this.exact(term)) {
        if (kind !== "name") continue
        best(scores, id, points.name + extra - 10 - missing * 2, kind, term, "prefix")
      }
    }
  }

  exact(term) {
    const row = posting(this.pack.exact, term)
    if (!row) return []
    const matches = []
    for (let i = 0; i < row.length; i += 3) {
      const id = row[i]
      let bonus = 0
      if (row.length > 3 && this.readings.length) {
        const index = this.readings.findIndex(map => Object.hasOwn(map, term) && map[term].includes(id))
        if (index >= 0) bonus = index === 0 ? 22 : 14
      }
      matches.push([id, this.pack.kinds[row[i + 1]], row[i + 2] + bonus])
    }
    return matches
  }

  lookup(glyph) {
    const id = this.direct.get(baseForm(glyph))
    if (id === undefined || glyph.endsWith("\ufe0e")) {
      const symbol = this.lookupSymbol(glyph)
      if (symbol || id === undefined) return symbol
    }
    return this.info(id)
  }

  lookupSymbol(glyph) {
    const key = glyph.endsWith("\ufe0e") ? glyph.slice(0, -1) : glyph
    return this.textSymbols[this.symbolIDs.get(key.normalize("NFC"))]
  }

  literalGlyph(query) {
    return (codepoints(query) || query).normalize("NFC")
  }

  describe(glyph, supplement) {
    const info = this.lookup(glyph)
    if (!info) return undefined
    const symbol = info.group === "Text Symbols"
    const records = symbol ? supplement?.textSymbols : supplement?.details
    if (supplement?.revision !== this.pack.revision || supplement.locale !== this.locale
        || supplement.unicode !== this.unicode || !records?.[info.base]) {
      throw new TypeError("Expected the matching " + this.locale + " entries pack")
    }
    let terms = records[info.base]
    const baseName = symbol ? info.name : this.entries[this.direct.get(baseForm(info.base))].name
    if (terms.name[0] !== baseName) {
      const other = [terms.name[0], ...terms.regionName.filter(label => label !== baseName)]
      terms = { ...terms, name: [baseName], regionName: other }
    }
    const region = this.regions.find(tag => supplement.regionalNotes[tag]?.[info.base])
    const note = region ? supplement.regionalNotes[region][info.base] : supplement.notes[info.base]
    const local = new Set(this.regions.flatMap(tag => supplement.regionalTerms[tag]?.[info.base] ?? []))
    if (local.size) {
      terms = Object.fromEntries(Object.entries(terms).map(([field, entries]) => [
        field, [...entries.filter(word => local.has(word)), ...entries.filter(word => !local.has(word))]
      ]))
    }
    return {
      ...info, terms, sources: supplement.sources[info.base] ?? {}, regionalTerms: [...local],
      note, noteLocale: region ?? this.locale
    }
  }

  info(id) {
    const entry = this.entries[id]
    return {
      emoji: entry.emoji, name: entry.name, base: this.entries[entry.base].emoji,
      subgroup: entry.subgroup, group: this.pack.groups[entry.subgroup], version: entry.version
    }
  }

  variants(glyph) {
    if (glyph.endsWith("\ufe0e") && this.lookupSymbol(glyph)) return []
    const id = this.direct.get(baseForm(glyph))
    if (id === undefined) return []
    const base = this.entries[id].base
    return [base, ...(this.families.get(base)?.values() ?? [])].map(index => this.info(index))
  }

  splitTone(text) {
    const cjk = unspaced.test(text)
    let rest = text
    const found = []
    for (const [term, tone] of this.pack.tones) {
      while (found.length < 2) {
        const index = cjk ? rest.indexOf(term) : (" " + rest + " ").indexOf(" " + term + " ")
        if (index < 0) break
        found.push([index, tone])
        rest = rest.slice(0, index) + " ".repeat(term.length) + rest.slice(index + term.length)
      }
      if (found.length === 2) break
    }
    return {
      text: rest.trim().replace(/ +/g, " "),
      tones: toneKey(found.sort((a, b) => a[0] - b[0]).map(pair => pair[1]).join(""))
    }
  }

  segment(word) {
    if (!unspaced.test(word) || posting(this.pack.exact, word) || word.length > 80) return [word]
    const forms = [...variations(word, this.locale)].filter(form => posting(this.pack.exact, form))
    if (forms.length) return [word]
    const parts = []
    let unknown = ""
    for (let i = 0; i < word.length;) {
      let token = ""
      for (let size = Math.min(20, word.length - i); size > 0; size--) {
        const part = word.slice(i, i + size)
        if (posting(this.pack.exact, part) || this.descriptors.has(part) || this.stop.has(part) || this.pack.negators.includes(part)) {
          token = part
          break
        }
      }
      if (!token) {
        unknown += word[i++]
        continue
      }
      if (unknown) parts.push(unknown)
      unknown = ""
      parts.push(token)
      i += token.length
    }
    if (unknown) parts.push(unknown)
    return parts
  }

  hasPart(word) {
    const row = posting(this.pack.parts, word)
    if (!row) return false
    for (let i = 1; i < row.length; i += 3) if (row[i]) return true
    return false
  }

  terms(word, prefix, fuzzy, compound) {
    const hits = new Map()
    const consider = (term, penalty, partial, via, restricted = false) => {
      for (const [id, kind, extra] of this.exact(term)) {
        if (restricted && !["name", "regionName", "alias"].includes(kind)) continue
        best(hits, id, points[kind] + extra - penalty, kind, term, via)
      }
      const parts = partial && posting(this.pack.parts, term)
      if (!parts) return
      let id = 0
      for (let i = 0; i < parts.length; i += 3) {
        id += parts[i]
        const strength = parts[i + 1]
        if (strength && (compound || strength >= 90)) best(hits, id, strength - penalty, "word", term)
      }
    }
    consider(word, 0, true)
    const hasFull = posting(this.pack.exact, word)
    if ((!hasFull || compound) && Object.hasOwn(this.pack.lemmas, word)) consider(this.pack.lemmas[word], 3, true)
    if (!hasFull || compound) {
      for (const form of variations(word, this.locale, { standalone: !compound })) {
        if (!this.stop.has(form)) consider(form, 11, compound)
        if (Object.hasOwn(this.pack.lemmas, form)) consider(this.pack.lemmas[form], 13, compound)
      }
    } else if (word.length >= 4 && [...hits.values()].every(hit =>
        ["keyword", "regionKeyword", "word", "slang"].includes(hit.kind))) {
      for (const form of variations(word, this.locale, { standalone: true, includeRepetitions: false })) {
        if (!this.stop.has(form)) consider(form, 15, false, undefined, true)
      }
    }
    const approximate = !hasFull && !hits.size
    if (prefix && (approximate || !compound) && word.length >= 2) {
      for (const term of this.completionTerms(word)) {
        consider(term, 22 + Math.min(16, (term.length - word.length) * 2), false, "prefix")
      }
    }
    if (prefix && word.length >= 3 && !compound && !hits.size) {
      const { keys, values } = this.pack.parts
      let i = lowerBound(keys, word)
      for (let end = i + 48; i < end && keys[i]?.startsWith(word); i++) {
        const term = keys[i]
        if (term === word || term.length - word.length > 5) continue
        let id = 0
        const row = values[i]
        for (let j = 0; j < row.length; j += 3) {
          id += row[j]
          if (row[j + 1] >= 97) best(hits, id, row[j + 1] - 14 - term.length + word.length, "word", term, "prefix")
        }
      }
    }
    if (prefix && fuzzy && approximate && !compound && !hits.size && word.length >= 4 &&
        word.length <= 16 && /^[\p{Script=Latin}\p{Script=Cyrillic}]+$/u.test(word)) {
      for (let i = 1; i < word.length; i++) {
        if (word[i - 1] === word[i]) continue
        const swapped = word.slice(0, i - 1) + word[i] + word[i - 1] + word.slice(i + 1)
        for (const term of this.completionTerms(swapped)) {
          if (term.length <= word.length * 2) consider(term, 36 + term.length - word.length, false, "correction", true)
        }
      }
    }
    if (this.locale === "en" && fuzzy && approximate && word.length >= 5 && word.includes("f")) {
      consider(word.replace("f", "ph"), 25, false, "correction", true)
    }
    if (fuzzy && approximate && word.length >= 3 && word.length <= 25 && !this.hasPart(word) &&
        /^[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Bengali}\p{Script=Devanagari}\p{M}]+$/u.test(word)) {
      this.corrections(this.typos, word, (candidate, cost, suffix) => {
        const strict = cost >= 35 || cost >= 29 && (word.length <= 4 || suffix)
        consider(candidate, cost, false, "correction", strict)
      })
    }
    return hits
  }

  corrections(index, word, consider) {
    for (let n = word.length - 1; n <= word.length + 1; n++) {
      const groups = [word[0] + n]
      if (word.length >= 4) groups.push(word.slice(-2) + ":" + n)
      for (const [position, group] of groups.entries()) {
        for (const candidate of index.get(group) ?? []) {
          if (position && candidate[0] === word[0]) continue
          const cost = correctionCost(candidate, word)
          if (cost) consider(candidate, cost, position > 0)
        }
      }
    }
  }

  spellings(hits, word, surface) {
    if (!Object.hasOwn(this.pack.spellings, surface)) return
    const matches = new Set(this.pack.spellings[surface])
    for (const [id, hit] of hits) {
      if (matches.has(id)) hit.score += this.pack.han ? 6 : 12
      else if (word !== surface && !this.pack.han) hits.delete(id)
    }
  }

  agreesWithSpelling(term, surface) {
    const forms = this.pack.wordSpellings
    if (!forms || surface === term || !term.includes(" ")) return true
    const offset = lowerBound(this.prefixes, term)
    const pattern = forms.phrases[offset]
    if (!pattern || this.prefixes[offset] !== term) return true
    const tokens = term.split(" ")
    const written = surface.split(" ")
    return pattern.every((expected, i) => {
      if (!expected || written[i] === tokens[i] || !Object.hasOwn(forms.choices, written[i])) return true
      return forms.choices[written[i]] === expected
    })
  }

  spacing(text, phrase) {
    if (text.length < 5 || text.length > 58 || !/^[\p{L}\p{M} ]+$/u.test(text)) return
    const words = text.split(" ")
    const eligible = word => word.length >= 2 && !this.stop.has(word) && !this.pack.negators.includes(word)
    if (words.length === 2 && words.every(eligible)) {
      phrase(words.join(""), 17, "spacing", true)
      return
    }
    if (words.length !== 1) return
    if (Object.hasOwn(this.pack.tightNames, text)) {
      for (const term of this.pack.tightNames[text]) phrase(term, 21, "spacing", true)
    }
    for (let i = 2; i < text.length - 1; i++) {
      const first = text.slice(0, i)
      const second = text.slice(i)
      if (!eligible(first) || !eligible(second)) continue
      phrase(first + " " + second, 18, "spacing")
    }
  }

  supportPhrase(scores, text, surface) {
    if (!scores.size || scores.size >= 6 || text.length > 72) return
    if ([...scores.values()].some(hit => hit.match === text && ["name", "regionName", "alias"].includes(hit.kind))) return
    const direct = [...scores.entries()].filter(([, hit]) => hit.match === text && !hit.via &&
      ["intent", "sense", "slang", "usage"].includes(hit.kind))
    if (!direct.length) return
    const words = text.split(" ")
    if (words.length < 2 || words.length > 8 || words.some(word => this.pack.negators.includes(word))) return
    const clues = new Set(words.filter(word => word.length > 1 && !this.context.has(surface(word)) &&
      !this.stop.has(word) && !this.descriptors.has(word)))
    if (!clues.size || clues.size > 4) return
    const anchors = direct.sort((a, b) => b[1].score - a[1].score).slice(0, 3)
    const neighbors = new Set(anchors.flatMap(([id]) => this.pack.nearby[id] ?? []))
    if (!neighbors.size) return
    const candidates = new Map()
    for (const word of clues) {
      const entries = this.exact(word)
      if (!entries.some(([id]) => scores.has(id)) && clues.size > 1) continue
      const spelling = surface(word)
      const native = spelling !== word && Object.hasOwn(this.pack.spellings, spelling) && this.pack.spellings[spelling]
      for (const [id, kind, extra] of entries) {
        if (scores.has(id) || !neighbors.has(id) || native && !native.includes(id)) continue
        if (!["name", "regionName", "alias", "intent", "sense", "slang", "usage", "visual"].includes(kind)) continue
        const score = points[kind] + extra
        if (score < 116) continue
        const prior = candidates.get(id)
        if (prior) {
          prior.score = Math.max(prior.score, score)
          prior.terms.push(word)
        } else candidates.set(id, { score, terms: [word], kind })
      }
    }
    const ceiling = Math.min(...direct.map(([, hit]) => hit.score)) - 14
    for (const [id, { score, terms, kind }] of candidates) {
      if (terms.length * 3 < clues.size) continue
      const strength = 88 + (score - 116) * 0.6 + terms.length * 7
      best(scores, id, Math.min(ceiling, strength), kind, terms.join(" + "), "related")
    }
  }

  compoundNoun(scores, text) {
    if (this.locale !== "de" && this.locale !== "nl") return
    if (text.length < 7 || text.length > 34 || text.includes(" ")) return
    if ([...scores.values()].some(hit => !hit.via && hit.kind !== "intent" && hit.kind !== "word")) return
    const terms = word => this.exact(word).filter(([, kind]) =>
      ["name", "alias", "regionName", "keyword", "technical", "sense"].includes(kind))
    for (let split = 3; split <= text.length - 3; split++) {
      const a = text.slice(0, split)
      if (this.stop.has(a) || this.context.has(a) || this.descriptors.has(a)) continue
      const left = terms(a)
      for (const join of ["", "s", "n", "en", "es", "er"]) {
        if (!text.startsWith(join, split)) continue
        const b = text.slice(split + join.length)
        if (b.length < 3 || this.stop.has(b) || this.context.has(b)) continue
        if (join && a.length >= 4 && b.length >= 4) {
          for (const [id, kind, extra] of terms(a + b)) {
            if (["name", "alias", "regionName"].includes(kind)) best(scores, id, points[kind] + extra - 10, kind, a + b, "related")
          }
        }
        if (!left.length) continue
        const right = terms(b)
        if (!right.length) continue
        const together = left.filter(([id]) => right.some(([other]) => id === other))
        if (together.length) {
          for (const [id, kind, extra] of together) best(scores, id, 126 + extra, kind, a + " + " + b, "related")
        } else if (a.length >= 4 && b.length >= 4 && left.length <= 6 && right.length <= 16) {
          for (const [id, kind, extra] of left) {
            if (left.length > 1 && !["name", "alias", "regionName", "technical"].includes(kind)) continue
            best(scores, id, 103 + Math.min(extra, 8), kind, a, "related")
          }
        }
      }
    }
  }

  relatedIntents(scores, word) {
    if (scores.size >= 6) return
    const entries = this.exact(word)
    const related = new Set()
    for (const [id] of entries) {
      if (!scores.has(id)) continue
      for (const other of this.pack.nearby[id] ?? []) related.add(other)
    }
    if (!related.size) return
    const ceiling = Math.min(...[...scores.values()].map(item => item.score)) - 10
    for (const [id, kind, extra] of entries) {
      if (!related.has(id) || scores.has(id) || !["name", "alias", "sense", "visual", "usage", "slang"].includes(kind)) continue
      best(scores, id, Math.min(ceiling, points[kind] + extra), kind, word, "related")
    }
  }

  pluralReadings(scores, forms, head, phrase, fullIntent) {
    if (!forms.length) return
    const italian = this.locale === "it" && scores.size > 0
    const readings = [...scores.values()].filter(hit => ["alias", "usage", "sense", "slang", "technical", "intent"].includes(hit.kind))
    const original = new Set(scores.keys())
    const inferred = fullIntent ? 3 : original.size >= 4 ? 18 : 28
    for (const form of forms) {
      if (form.length < 3 || this.stop.has(form)) continue
      const key = head + form
      if (italian) {
        phrase(key, 14, undefined, true)
        continue
      }
      const candidates = this.exact(key)
      const literalGroup = candidates.length <= 12 && candidates.filter(([id]) =>
        this.normalize(this.entries[id].name).split(" ").includes(form)).length >= 0.75 * candidates.length
      const related = candidates.some(([id, kind]) => original.has(id) &&
        (literalGroup || !["regionKeyword", "keyword"].includes(kind)))
      if (!readings.length || (related && readings.length < 3)) {
        phrase(key, inferred)
        continue
      }
      const neighbors = new Set()
      const topics = new Set()
      for (const id of original) {
        topics.add(this.entries[id].subgroup)
        for (const other of this.pack.nearby[id] ?? []) neighbors.add(other)
      }
      for (const [id, kind, extra] of candidates) {
        const title = kind === "name" || kind === "regionName"
        const alternative = readings.length < 3 && (kind === "alias" || topics.has(this.entries[id].subgroup))
        if (title || alternative || neighbors.has(id) || original.has(id)) {
          const bonus = related ? inferred : title || readings.length < 2 ? 11 : 0
          best(scores, id, points[kind] + extra + bonus, kind, key)
        }
      }
    }
  }

  repairPhrase(scores, words, phrase) {
    if (words.length < 2 || words.length > 5 || words.join(" ").length > 58) return
    const unknown = words.filter(word => !this.stop.has(word) && !posting(this.pack.exact, word) && !this.hasPart(word))
    if (unknown.length !== 1) return
    const word = unknown[0]
    if (word.length < 3 || word.length > 22 || /^[0-9]+$/u.test(word) || unspaced.test(word)) return
    const offset = words.indexOf(word)
    const keys = new Map()
    const consider = (term, cost) => {
      if (!cost || this.stop.has(term) || this.pack.negators.includes(term)) return
      const copy = words.slice()
      copy[offset] = term
      const key = copy.join(" ")
      if (posting(this.pack.exact, key)) keys.set(key, cost)
    }
    for (let size = word.length - 1; size <= word.length + 1; size++) {
      for (const group of [word[0] + size, word.slice(-2) + ":" + size]) {
        for (const candidate of this.typos.get(group) ?? []) {
          consider(candidate, correctionCost(candidate, word, true))
        }
      }
    }
    if (offset > 0) {
      const prefix = words.slice(0, offset).join(" ") + " "
      const start = lowerBound(this.prefixes, prefix)
      for (let i = start; i < start + 80 && this.prefixes[i]?.startsWith(prefix); i++) {
        const tokens = this.prefixes[i].split(" ")
        if (tokens.length === words.length) consider(tokens[offset], correctionCost(tokens[offset], word, true))
      }
    }
    for (const [key, cost] of keys) {
      const direct = this.exact(key).some(([, kind]) => ["name", "regionName", "alias", "technical", "visual"].includes(kind))
      if (direct || !scores.size && keys.size === 1) phrase(key, 17 - cost, "correction")
    }
  }

  phraseHead(key, entries) {
    const words = key.split(" ")
    if (words.length !== 2) return
    const last = ["en", "de", "nl", "ko", "bn", "hi", "tr"].includes(this.locale)
    if (!last && !["es", "it", "fr", "pt", "ar", "id", "vi", "fil"].includes(this.locale)) return
    const meanings = word => this.exact(word)
      .filter(([id, kind]) => ["name", "alias", "regionName"].includes(kind) && entries.some(([other]) => id === other))
      .map(([id]) => id)
    if (words.some(word => this.context.has(word) || this.descriptors.has(word))) return
    const other = meanings(words[last ? 0 : 1])
    if (!other.length) return
    return new Set(meanings(words[last ? 1 : 0]).filter(id => !other.includes(id)))
  }

  *inflectedPhrases(words) {
    const changes = []
    for (const [i, word] of words.entries()) {
      const root = Object.hasOwn(this.pack.lemmas, word) && this.pack.lemmas[word]
      if (!root && this.context.has(word)) continue
      const forms = new Set(root ? [root] : [])
      for (const form of variations(word, this.locale)) forms.add(form)
      const valid = []
      for (const form of forms) {
        if (form === word || this.stop.has(form) || this.pack.negators.includes(form)) continue
        if (!this.hasPart(form) && !posting(this.pack.exact, form)) continue
        const copy = words.slice()
        copy[i] = form
        yield copy.join(" ")
        valid.push(form)
        if (valid.length >= 5) break
      }
      if (valid.length) changes.push([i, valid])
    }
    if (changes.length !== 2) return
    const [[first, a], [second, b]] = changes
    const pair = words.slice()
    for (const x of a) {
      for (const y of b) {
        pair[first] = x
        pair[second] = y
        yield pair.join(" ")
      }
    }
  }

  match(text, prefix, fuzzy, surfaceOf = term => term) {
    const scores = new Map()
    const negative = word => {
      if (!this.pack.negators.includes(word)) return false
      const surface = surfaceOf(word)
      return surface === word || this.pack.negativeSpellings.includes(surface) || !Object.hasOwn(this.pack.spellings, surface)
    }
    const phrase = (key, bonus, via, titleOnly = false) => {
      const entries = this.exact(key)
      if (!entries.length) return false
      let specific = false
      const surface = surfaceOf(key)
      if (!this.agreesWithSpelling(key, surface)) return false
      const ids = Object.hasOwn(this.pack.spellings, surface) ? this.pack.spellings[surface] : null
      const head = entries.length > 1 && key.includes(" ") ? this.phraseHead(key, entries) : null
      for (const [id, kind, extra = 0] of entries) {
        if (titleOnly && !["name", "regionName", "alias"].includes(kind)) continue
        const precise = ids?.includes(id)
        if (ids && surface !== key && !precise && !this.pack.han) continue
        const native = precise ? this.pack.han ? 6 : 12 : 0
        const identity = head?.has(id) && ["intent", "sense", "visual", "technical"].includes(kind) ? 7 : 0
        best(scores, id, points[kind] + bonus + extra + native + identity, kind, key, via)
        if (kind !== "shortened" && kind !== "condensed") specific = true
      }
      return specific
    }
    const writtenPhrase = (key, bonus) => {
      if (phrase(key, bonus)) return true
      if (!this.pack.phrasings) return false
      let found = false
      for (const form of phraseForms(key, this.pack.phrasings)) {
        if (phrase(form, bonus - 6)) found = true
      }
      return found
    }
    const completePhrase = (key, titleOnly) => {
      let i = lowerBound(this.prefixes, key)
      for (let end = i + 40; i < end && this.prefixes[i]?.startsWith(key); i++) {
        const term = this.prefixes[i]
        if (term.length === key.length || term[key.length] === " ") continue
        phrase(term, -Math.min(16, term.length - key.length), "prefix", titleOnly)
      }
    }
    if (!writtenPhrase(text, 32) && text.includes(" ") && /(\p{L})\1{2}/u.test(text)) {
      const shorter = text.replace(/(\p{L})\1{2,}/gu, "$1")
      const doubled = text.replace(/(\p{L})\1{2,}/gu, "$1$1")
      if (writtenPhrase(shorter, 27) || writtenPhrase(doubled, 26)) return scores
      text = text.split(" ").map(word => {
        const single = word.replace(/(\p{L})\1{2,}/gu, "$1")
        if (word === single || posting(this.pack.exact, word)) return word
        const pair = word.replace(/(\p{L})\1{2,}/gu, "$1$1")
        return (posting(this.pack.exact, pair) || this.stop.has(pair)) ? pair : single
      }).join(" ")
    }
    const reduced = unwrap(text, this.pack.frames)
    const framed = reduced !== text
    if (scores.size && (framed || text.includes(" "))) {
      const explicit = [...scores.values()].some(hit => !["intent", "shortened", "condensed"].includes(hit.kind))
      if (explicit) return scores
      const content = reduced.split(" ").filter(word => !this.stop.has(word))
      if (!content.length) return scores
      if (!framed || scores.size > 1) {
        if (content.length === 1 && !negative(content[0])) this.relatedIntents(scores, content[0])
        return scores
      }
    }
    const fullIntent = framed && [...scores.values()].some(hit => hit.kind === "intent")
    const subjectBonus = fullIntent ? 6 : scores.size ? 16 : 22
    if (framed && writtenPhrase(reduced, subjectBonus) && reduced.includes(" ")) return scores
    if (fuzzy && !scores.size) {
      this.spacing(reduced, phrase)
      if (scores.size) return scores
    }
    const raw = reduced.split(" ").flatMap(word => this.segment(word))
    if (raw.length > 32) return scores
    if (!scores.size && raw.length > 1 && this.onlyContext(raw, surfaceOf)) return scores
    if (prefix && !scores.size && raw.length > 1 && this.stop.has(raw.at(-1)) &&
        !raw.some(negative)) {
      completePhrase(reduced, true)
      if (scores.size) return scores
    }
    for (let i = 0; i + 2 < raw.length && this.stop.has(raw[i]) && !scores.size; i++) {
      writtenPhrase(raw.slice(i + 1).join(" "), 20)
      const verb = raw[i + 1]
      if (!scores.size && Object.hasOwn(this.pack.lemmas, verb) && !negative(verb)) {
        writtenPhrase([this.pack.lemmas[verb], ...raw.slice(i + 2)].join(" "), 14)
      }
      if (scores.size) return scores
    }
    const words = [...new Set(raw.filter(word => !this.stop.has(word)))]
    if (!words.length) return scores
    const filtered = words.join(" ")
    if (reduced !== filtered) phrase(filtered, framed ? subjectBonus : 18)
    const compound = words.length > 1
    if (!compound && Object.hasOwn(this.pack.lemmas, filtered) &&
        [...scores.values()].every(hit => ["keyword", "regionKeyword"].includes(hit.kind))) {
      phrase(this.pack.lemmas[filtered], 23)
    } else if (!scores.size || (!compound && ![...scores.values()].some(hit => hit.kind === "name"))) {
      const last = words.at(-1)
      this.pluralReadings(scores, numberForms(last, this.locale), filtered.slice(0, -last.length), phrase, fullIntent)
    }
    if (compound && scores.size) return scores
    if (words.some(negative)) {
      const fragments = []
      for (const tokens of [raw, ...phraseForms(reduced, this.pack.phrasings).map(form => form.split(" "))]) {
        const start = tokens.findIndex(negative)
        if (start >= 0 && start + 1 < tokens.length) fragments.push(tokens.slice(start))
      }
      for (const fragment of fragments) {
        if (phrase(fragment.join(" "), 15)) return scores
      }
      for (const fragment of fragments) {
        const content = fragment.filter(word => !this.stop.has(word))
        if (content.length > 1 && phrase(content.join(" "), 12)) return scores
      }
      const first = raw.findIndex(negative)
      const last = raw.findLastIndex(negative)
      if (first > 0) {
        for (let size = Math.min(8, raw.length - 1); size >= 2; size--) {
          for (let i = Math.max(0, last + 1 - size); i + size <= raw.length && i < first; i++) {
            const span = raw.slice(i, i + size)
            if (span.every(word => negative(word) || this.stop.has(word))) continue
            const key = span.join(" ")
            if (this.exact(key).some(([, kind]) => !["condensed", "shortened"].includes(kind)) &&
                phrase(key, 9, "related")) return scores
          }
        }
      }
      const position = words.findIndex(negative)
      if (position > 1 && position < words.length - 1 && !words.slice(position + 1).some(negative)) {
        const subject = words.slice(0, position).join(" ")
        if (phrase(subject, 6, "related", true)) return scores
      }
      for (let start = 0; start < words.length - 1; start++) {
        if (!negative(words[start])) continue
        for (let end = words.length - 1; end > start + 1; end--) {
          const part = words.slice(start, end).join(" ")
          if (!this.exact(part).some(([, kind]) => !["condensed", "shortened"].includes(kind))) continue
          if (phrase(part, -6)) return scores
        }
      }
      return scores
    }
    const last = words.at(-1)
    const incomplete = () => last.length < 3 || !posting(this.pack.exact, last) ||
      (last.length === 3 && !this.exact(last).some(([, kind]) => ["name", "regionName", "alias"].includes(kind)))
    if (prefix && compound && incomplete()) {
      for (const key of new Set([reduced, filtered, text])) {
        completePhrase(key)
        if (scores.size) return scores
      }
    }
    const columns = words.map((word, i) => {
      const partial = prefix && i + 1 === words.length && raw.at(-1) === word
      const hits = this.terms(word, partial, fuzzy, compound)
      this.spellings(hits, word, surfaceOf(word))
      return hits
    })
    if (!compound) {
      const direct = scores.size > 0
      for (const [id, hit] of columns[0]) {
        if (direct && hit.kind === "word") continue
        best(scores, id, hit.score, hit.kind, hit.match, hit.via)
      }
      return scores
    }
    const candidates = new Map()
    let total = 0
    for (const hits of columns) {
      const weight = 1 + 3 / Math.sqrt(hits.size + 2)
      total += weight
      for (const [id, hit] of hits) {
        if (!candidates.has(id)) candidates.set(id, { weight: 0, score: 0, anchors: 0, titles: 0, matches: [] })
        const value = candidates.get(id)
        value.weight += weight
        value.score += weight * hit.score
        if (hit.kind !== "word" && hit.score >= 100) value.anchors++
        if (hit.kind === "word" && hit.score >= 97) value.titles++
        value.matches.push(hit.match)
      }
    }
    const valid = [...candidates].filter(([, hit]) =>
      (hit.anchors || hit.titles >= 2) && hit.matches.length >= 2 && hit.weight / total >= 0.64)
    const complete = valid.some(([, hit]) => hit.matches.length === words.length)
    const thorough = valid.some(([, hit]) => hit.anchors + hit.titles === words.length)
    for (const [id, candidate] of valid) {
      if (complete && candidate.matches.length < words.length) continue
      if (thorough && candidate.anchors + candidate.titles < words.length) continue
      const coverage = candidate.weight / total
      const score = candidate.score / candidate.weight + 74 * (coverage - 0.8)
        - 9 * (candidate.matches.length - candidate.anchors - candidate.titles)
      if (score >= 88) best(scores, id, score, "combined", candidate.matches.join(" + "))
    }
    if (fuzzy && !thorough && !scores.size) {
      this.repairPhrase(scores, raw, phrase)
      if (!scores.size && raw.length !== words.length) this.repairPhrase(scores, words, phrase)
      if (scores.size) return scores
    }
    if (raw.length <= 8 && !thorough) {
      for (const sequence of raw.length === words.length ? [raw] : [raw, words]) {
        for (const form of this.inflectedPhrases(sequence)) {
          const matches = this.exact(form)
          const identity = matches.some(([, kind]) => ["name", "regionName", "alias"].includes(kind))
          if (!identity && (scores.size || !matches.some(([, kind]) => !["condensed", "shortened"].includes(kind)))) continue
          if (!identity && !sequence.some(word => Object.hasOwn(this.pack.lemmas, word))) continue
          if (phrase(form, 14)) {
            for (const [id, hit] of scores) {
              if (hit.kind === "combined" && hit.score < 112) scores.delete(id)
            }
            return scores
          }
        }
      }
    }
    if (raw.length >= 3 && !thorough) {
      let identityScore = 0
      for (const sequence of [raw, words]) {
        for (let n = Math.min(sequence.length - 1, 6); n >= 2; n--) {
          let found = false
          for (let i = 0; i + n <= sequence.length; i++) {
            const span = sequence.slice(i, i + n)
            const sub = span.join(" ")
            const forms = [sub]
            if (n === 2) {
              const endings = posting(this.pack.exact, sub)
                ? numberForms(span[1], this.locale) : variations(span[1], this.locale)
              for (const tail of endings) forms.push(span[0] + " " + tail)
            }
            for (const form of forms) {
              const matches = this.exact(form)
              if (!matches.length || !this.agreesWithSpelling(form, surfaceOf(form))) continue
              const bonus = 8 - 25 * (1 - n / sequence.length) - (form === sub ? 0 : 7)
              const description = n >= 3 && n >= sequence.length * 0.75
              const direct = matches.filter(([, kind]) => ["name", "regionName", "alias"].includes(kind)
                || (kind === "visual" && description))
              if (direct.length) {
                const support = id => (candidates.get(id)?.anchors ?? 0) + (candidates.get(id)?.titles ?? 0)
                const strongest = Math.max(...direct.map(([id]) => support(id)))
                for (const [id, kind, extra = 0] of direct) {
                  if (strongest > n && support(id) < strongest) continue
                  const value = points[kind] + extra + bonus + (kind === "visual" ? 16 : 0)
                  best(scores, id, value, kind, form)
                  identityScore = Math.max(identityScore, value)
                }
              } else if (!scores.size && n >= sequence.length * 0.65) {
                phrase(form, bonus - 16)
              } else if (!scores.size && n >= sequence.length * 0.4 && !span.every(word => this.context.has(surfaceOf(word))) &&
                  matches.some(([, kind]) => ["intent", "sense", "technical", "slang", "usage", "visual"].includes(kind))) {
                phrase(form, bonus - 23, "related")
              } else continue
              found = true
            }
          }
          if (found) break
        }
      }
      if (identityScore) {
        for (const [id, hit] of scores) {
          if (hit.kind === "combined" && hit.score < identityScore - 14) scores.delete(id)
        }
      }
    }
    if (words.length <= 6) this.retainSubject(scores, columns, words)
    if (prefix && !scores.size && words.length <= 4) this.completeParts(scores, words)
    if (!scores.size && words.length <= 10) this.recoverContext(scores, words, columns, surfaceOf)
    return scores
  }

  completeParts(scores, words) {
    if (words.some(word => word.length < 2) || words.every(word => posting(this.pack.exact, word))) return
    const first = words[0]
    if (first.length < 3 || !/^[\p{Script=Latin}\p{Script=Cyrillic}]+$/u.test(first)) return
    const length = words.join(" ").length
    let offset = lowerBound(this.prefixes, first)
    for (let end = offset + 160; offset < end; offset++) {
      const phrase = this.prefixes[offset]
      if (!phrase?.startsWith(first)) break
      const parts = phrase.split(" ")
      if (parts.length !== words.length || parts.some((part, i) => !part.startsWith(words[i]))) continue
      for (const [id, kind, extra] of this.exact(phrase)) {
        if (!["name", "regionName", "alias"].includes(kind)) continue
        const missing = phrase.length - length
        best(scores, id, points[kind] + extra - missing, kind, phrase, "prefix")
      }
    }
  }

  onlyContext(words, surfaceOf) {
    for (let i = 0; i < words.length; i++) {
      if (i + 1 < words.length && unspaced.test(words[i]) && this.context.has(words[i] + words[i + 1])) {
        i++
      } else if (!this.stop.has(words[i]) && !this.context.has(surfaceOf(words[i]))) return false
    }
    return true
  }

  embeddedPhrases(scores, text) {
    if (text.length > 64 || this.pack.negators.some(word => text.includes(word))) return
    const compact = text.replaceAll(" ", "")
    if (compact.length < 3 || compact.length > 40) return
    const candidates = []
    let strongest = 0
    for (let start = 0; start + 1 < compact.length; start++) {
      const max = Math.min(16, compact.length - start, compact.length - 1)
      for (let n = max; n >= 2 && n * 4 >= compact.length; n--) {
        const part = compact.slice(start, start + n)
        if (this.context.has(part) || this.descriptors.has(part) || this.visualWords.has(part) && visualModifiers.has(this.visualWords.get(part))) continue
        if (n === 2 && /^\p{Script=Hiragana}+$/u.test(part)) continue
        if (this.locale === "th" && n < 4) continue
        const hits = this.exact(part).filter(([, kind]) =>
          ["name", "regionName", "alias", "intent", "technical", "slang", "sense", "visual", "usage"].includes(kind))
        if (!hits.length || hits.length > 14) continue
        const size = n / compact.length
        if (size < 0.32 && hits.length > 4) continue
        const specificity = 17 * size + 12 / Math.sqrt(hits.length)
        for (const [id, kind, extra] of hits) {
          const weight = 7 * Math.min(6, n) + specificity + Math.min(9, (points[kind] + extra - 110) / 3)
          strongest = Math.max(strongest, weight)
          candidates.push({ id, kind, part, weight })
        }
        break
      }
    }
    for (const { id, kind, part, weight } of candidates) {
      if (weight < strongest - 9) continue
      best(scores, id, Math.min(124, 69 + weight * 0.8), kind, part, "related")
    }
  }

  recoverContext(scores, words, columns, surfaceOf) {
    const candidates = new Map()
    const content = words.filter(word => !this.context.has(surfaceOf(word)))
    if (!content.length || content.length > 6) return
    const unknown = columns.filter(hits => !hits.size || [...hits.values()].every(item => item.via)).length
    const characters = content.reduce((n, token) => n + token.length, 0)
    for (const word of content) {
      if (/^\d+$/.test(word)) continue
      const hits = columns[words.indexOf(word)]
      for (const [id, hit] of hits) {
        if (hit.via || hit.kind === "shortcode" || hit.kind === "place") continue
        if (!candidates.has(id)) candidates.set(id, { words: [], strong: 0, total: 0, best: hit })
        const item = candidates.get(id)
        if (hit.score > item.best.score) item.best = hit
        item.words.push(word)
        if (hit.kind !== "word" && hit.score >= 104) item.strong++
        item.total += hit.score / 10 + 12 / Math.sqrt(hits.size)
      }
    }
    const ranked = []
    for (const [id, item] of candidates) {
      const hit = item.best
      const n = item.words.length
      if (n === 1) {
        if (!item.strong || content.length > 3 || this.descriptors.has(item.words[0])) continue
        const cue = item.words[0]
        const selective = cue.length >= 4 && new Set(cue).size > 2 && posting(this.pack.exact, cue)?.length <= 24
        if (unknown && !continuous.test(cue) && (unknown > 1 || (words.length < 3 && !selective))) continue
        if (unspaced.test(item.words[0]) && item.words[0].length * 3 < characters) continue
        const literal = ["name", "alias", "regionName"].includes(hit.kind)
        if (!literal && !(selective && ["sense", "intent", "technical", "slang", "usage"].includes(hit.kind))
            && (hit.score < 119 || words.length < 3)) continue
        if (content.length === 3 && !literal) continue
        if (item.words[0].length < 3 && !continuous.test(item.words[0])) continue
      } else if (n * 2 < content.length || (!item.strong && item.total < n * 9.5)) continue
      const coverage = n > 1 && n === content.length && !item.strong && hit.score >= 79 ? 9 : 0
      const weight = item.total / n + n * 12 + Math.min(item.strong, 2) * 5 + hit.score / 6 + coverage
      ranked.push([id, weight, item])
    }
    if (!ranked.length) return
    const top = Math.max(...ranked.map(([, score]) => score))
    for (const [id, score, item] of ranked) {
      if (score < top - 14) continue
      best(scores, id, score + 44, item.best.kind, item.words.join(" + "), "related")
    }
  }

  retainSubject(scores, columns, words) {
    let subjectIndex = -1
    for (let i = 0; i < words.length;) {
      let end = Math.min(words.length, i + 4)
      while (end > i && !this.descriptors.has(words.slice(i, end).join(" "))) end--
      if (end > i) i = end
      else if (subjectIndex >= 0) return
      else subjectIndex = i++
    }
    if (subjectIndex < 0) return
    const noun = words[subjectIndex]
    const subject = columns[subjectIndex]
    const named = [...subject].filter(([, hit]) =>
      !hit.via && ["name", "regionName", "alias"].includes(hit.kind))
    if (!named.length) return
    const literal = named.filter(([, hit]) => hit.match === noun)
    const names = literal.length ? literal : named
    const highest = Math.max(...names.map(([, hit]) => hit.score))
    for (const [id, hit] of scores) {
      if (hit.kind !== "combined") {
        if (!subject.has(id) && hit.match.split(" ").every(token => token !== noun && words.includes(token))) scores.delete(id)
        continue
      }
      const local = subject.get(id)
      if (!local || (literal.length && local.match !== noun) || (local.kind === "word" &&
          !names.some(([base]) => this.pack.nearby[base]?.includes(id)))) scores.delete(id)
    }
    if (!names.some(([id]) => scores.has(id)) && [...scores.values()].some(hit => hit.kind !== "combined")) return
    if (names.some(([id]) => scores.has(id))) return
    const matches = [...scores.keys()].map(id => subject.get(id))
    if (matches.length >= 2 && matches.every(hit => hit && hit.kind !== "word" && hit.score > 120)) return
    for (const [id, hit] of names) {
      if (hit.score < highest - 12) continue
      const score = hit.kind === "name" ? 114 : 106 + (hit.score - highest) / 2
      best(scores, id, score, hit.kind, hit.match, "related")
    }
  }

  matchAppearance(scores, text, surfaceOf) {
    if (text.length > 128 || (!text.includes(" ") && !continuous.test(text))) return
    const exact = [...scores.values()].filter(hit => hit.match === text && !hit.via)
    if (exact.some(hit => !["visual", "namePart", "shortened", "condensed"].includes(hit.kind))) return
    const compact = continuous.test(text)
    if (compact ? this.pack.negators.some(word => text.includes(word)) :
        text.split(" ").some(word => this.pack.negators.includes(word))) return
    const input = surfaceOf(text)
    const clues = new Map()
    let covered = 0
    let content = 0
    for (let start = 0; start < text.length;) {
      if (text[start] === " ") {
        start++
        continue
      }
      let end = Math.min(start + this.longestFeature, text.length)
      for (; end > start; end--) {
        if (!compact && end !== text.length && text[end] !== " ") continue
        const part = text.slice(start, end)
        const feature = this.visualWords.get(input.length === text.length ? input.slice(start, end) : part)
          ?? this.visualWords.get(part)
        if (!feature) continue
        clues.set(feature, part)
        covered += part.length
        break
      }
      if (end === start) {
        const space = text.indexOf(" ", start)
        end = compact ? start + 1 : space < 0 ? text.length : space
        const token = text.slice(start, end)
        if (!this.context.has(token)) content += token.length
      }
      start = end
    }
    if (content && clues.size === 2 && [...scores.values()].some(hit => hit.kind === "name" && hit.via === "correction")) return
    if (clues.size < 2 || clues.size > 9 || covered * (compact ? 3 : 1.4) < content ||
        (exact.length && clues.size < 3)) return
    const featureHits = new Map()
    for (const [feature, phrase] of clues) {
      const [primary, details] = this.pack.appearance.members[feature]
      const modifier = visualModifiers.has(feature)
      for (const [level, ids] of [primary, details].entries()) {
        for (const id of ids) {
          if (!featureHits.has(id)) featureHits.set(id, { weight: 0, terms: [], core: 0 })
          const hit = featureHits.get(id)
          hit.terms.push(phrase)
          hit.weight += (level ? 2 : 5) + 3 / Math.sqrt(Math.max(1, primary.length))
          if (!level && !modifier) hit.core++
        }
      }
    }
    let top = 0
    const candidates = []
    for (const [id, hit] of featureHits) {
      const count = hit.terms.length
      if (!hit.core || count < 2 || count < clues.size * 0.72) continue
      const prior = scores.get(id)
      const support = prior && !prior.via ? Math.min(10, prior.score / 13) : 0
      const value = 14 * count + hit.weight + support
      top = Math.max(value, top)
      candidates.push({ id, hit, value })
    }
    if (!top) return
    const strongest = candidates.filter(item => item.value >= top - 3)
    const supported = strongest.some(({ id }) => scores.has(id))
    const specific = [...scores.values()].some(hit => !hit.via && hit.score >= 92)
    if (clues.size === 2 && content && specific && !compact && !supported &&
        !clues.has("face") && !clues.has("eye")) return
    if (clues.size === 2 && content && [...scores.values()].some(hit =>
        hit.kind === "combined" && hit.score >= 104 && hit.match.split(" + ").length >= 3)) return
    if (strongest.length > 8) return
    const incidental = !compact && scores.size && !supported && clues.size === 2 && covered < content * 2
    for (const { id, hit, value } of strongest) {
      const partial = hit.terms.length < 3 || hit.terms.length < clues.size
      const incomplete = content && !compact && specific && !supported && partial
      const base = incidental && hit.core < 2 ? 84 : incomplete ? 121 : 146
      const score = base + Math.min(28, (hit.terms.length - 2) * 10) + 2.5 * (value - top)
      best(scores, id, score, "appearance", hit.terms.join(" + "))
    }
  }

  discover(scores, text) {
    if (text.split(" ").some(token => this.pack.negators.includes(token))) return
    const compact = continuous.test(text)
    const compounds = this.locale === "de" || this.locale === "nl"
    const topics = new Set()
    let general = false
    let start = 0
    while (start < text.length) {
      if (text[start] === " ") {
        start++
        continue
      }
      let end = Math.min(start + this.longestTopic, text.length)
      for (; end > start; end--) {
        if (!compact && end !== text.length && text[end] !== " ") continue
        const key = text.slice(start, end)
        const tag = this.topicWords.get(key)
        if (!tag) continue
        if (tag === "general") general = true
        else if (tag !== "link") topics.add(tag)
        break
      }
      if (end === start) {
        if (!compounds) return
        const next = text.indexOf(" ", start)
        const word = text.slice(start, next < 0 ? text.length : next)
        const compound = this.compoundTopics(word)
        if (!compound) return
        for (const tag of compound) topics.add(tag)
        end = start + word.length
      }
      start = end
    }
    if (!topics.size || topics.size > 4) return
    const [head] = topics
    const scoped = topics.size > 1 || general
    if (!scoped && (scores.size >= 6 || pigments.includes(head) || head === "fly")) return
    const sets = [...topics].map(tag => this.pack.topics.members[tag]).sort((a, b) => a.length - b.length)
    const matches = sets[0].filter(id => sets.slice(1).every(ids => ids.includes(id)))
    if (!matches.length) return
    const full = [...scores.values()].some(hit => hit.match === text && !hit.via && hit.kind !== "combined")
    if (scoped && !full) {
      for (const [id, hit] of scores) {
        if (!matches.includes(id) && hit.match !== text) scores.delete(id)
      }
    }
    const repeats = new Map()
    const multipleGroups = new Set(matches.map(id => this.entries[id].subgroup)).size > 1
    const relevance = id => (scores.get(id)?.score ?? 0) + this.entries[id].common
    if (multipleGroups) matches.sort((a, b) => relevance(b) - relevance(a))
    for (const id of matches) {
      const key = this.entries[id].subgroup
      const n = repeats.get(key) ?? 0
      repeats.set(key, n + 1)
      const penalty = multipleGroups ? Math.min(n, 4) * 4 : 0
      best(scores, id, (scoped && !full ? 136 : 110) - penalty, "category", text, "related")
    }
  }

  compoundTopics(word) {
    for (let split = 3; split <= word.length - 3; split++) {
      const left = this.topicWords.get(word.slice(0, split))
      if (!left || !Object.hasOwn(this.pack.topics.members, left)) continue
      for (const suffix of ["", "s", "en"]) {
        if (!word.startsWith(suffix, split)) continue
        const right = this.topicWords.get(word.slice(split + suffix.length))
        if (right && Object.hasOwn(this.pack.topics.members, right)) return [left, right]
      }
    }
  }

  flags(phrase, surface, original) {
    const compact = continuous.test(phrase)
    let marked = false
    const named = posting(this.pack.exact, phrase)
    for (const [side, markers] of this.pack.markers.entries()) {
      for (const [marker, connected] of markers) {
        const space = compact || connected ? "" : " "
        if (!marked && phrase.includes(marker)) marked = true
        const match = side ? phrase.endsWith(space + marker) : phrase.startsWith(marker + space)
        if (!match || phrase.length <= marker.length) continue
        const subject = (side ? phrase.slice(0, -marker.length) : phrase.slice(marker.length)).trim()
        const found = new Map()
        if (/^[a-z]{2}$/.test(subject) && surface(subject) === subject) {
          const code = this.pack.codes[":flag_" + subject + ":"]
          if (code !== undefined && (!named || original.split(/[^A-Za-z]+/).includes(subject.toUpperCase()))) {
            best(found, code, 192, "flagDescriptor", subject.toUpperCase())
            return found
          }
        }
        if (Object.hasOwn(this.pack.flagNames, subject)) {
          best(found, this.pack.flagNames[subject], 180, "flagDescriptor", subject)
        }
        for (const [id, kind, extra] of this.exact(subject)) {
          if (this.entries[id].subgroup.endsWith("-flag") && ["alias", "endonym", "related", "place"].includes(kind)) {
            best(found, id, points[kind] + 42 + extra, kind, subject)
          }
        }
        if (found.size) return found
      }
    }
    if (!marked || named) return
    return matchFlagDesign(this.pack, phrase, surface(phrase), this.stop, compact)
  }

  selectProfile(scores, phrase, surface, prefix, fuzzy) {
    if (posting(this.pack.exact, phrase)) return
    const compact = continuous.test(phrase)
    let remainder = phrase
    let role, direction
    for (const [term, index] of this.pack.qualifiers) {
      if (index < 3 ? role !== undefined : direction !== undefined) continue
      const position = compact ? remainder.indexOf(term) : (" " + remainder + " ").indexOf(" " + term + " ")
      if (position === -1) continue
      if (index < 3) role = index
      else direction = index - 3
      remainder = (remainder.slice(0, position) + remainder.slice(position + term.length)).trim().replace(/ +/g, " ")
    }
    if (!remainder || remainder === phrase) return
    const core = this.match(remainder, prefix, fuzzy, surface)
    const resolved = new Map()
    for (const [id, hit] of [...core].sort(([a], [b]) => a - b)) {
      const profile = this.profiles.get(id)
      if (!profile || hit.score < 95 || (direction !== undefined && profile.length < 6)) continue
      const source = profile.indexOf(id)
      const target = profile[(direction ?? Math.floor(source / 3)) * 3 + (role ?? source % 3)]
      if (!Number.isInteger(target)) continue
      const evidence = role !== undefined && role !== source % 3 ? remainder : hit.match
      best(resolved, target, 8 + hit.score, "qualified", evidence)
    }
    if (!resolved.size) return
    for (const [id, hit] of scores) {
      if (this.profiles.has(id) || hit.score < 130) scores.delete(id)
    }
    for (const [id, hit] of resolved) best(scores, id, hit.score, hit.kind, hit.match)
  }

  matchContrast({ include, exclude }, options) {
    const normalized = this.normalize(include)
    const wanted = unwrap(normalized, this.pack.frames)
    if (!wanted || this.onlyContext(this.splitWords(wanted), nativeWords(include, normalized))) return
    const subject = term => this.splitWords(term).filter(word => !this.stop.has(word)).join(" ")
    if (subject(wanted) === subject(unwrap(this.normalize(exclude), this.pack.frames))) return []
    const included = this.rankQuery(include, { ...options, limit: 8 }, false)
    if (!included.length) return
    const rejected = this.rankQuery(exclude, { limit: 8, prefix: false, fuzzy: false }, false)
    const excluded = new Set()
    for (const [i, hit] of rejected.entries()) {
      if (!i || hit.kind === "name" || hit.kind === "regionName" ||
          hit.kind === "alias" && hit.base !== included[0].base) excluded.add(hit.base)
    }
    const matches = included.filter(hit => !excluded.has(hit.base))
    const primary = matches[0]
    const named = hit => ["name", "regionName", "alias"].includes(hit.kind)
    const focused = primary && named(primary)
      ? matches.filter(hit => named(hit) || hit.score >= primary.score * 0.8)
      : matches
    return focused.slice(0, Math.min(3, options.limit))
  }

  search(query, options = {}) {
    if (!validSearch(query, options)) return []
    const emoji = options.scope === "symbols" ? [] : this.rankQuery(query, options, true)
    return options.scope === "emoji" ? emoji : withSymbols([this], query, options, emoji)
  }

  keepCompletions(rows, term) {
    if (!rows.some(row => row.via === "prefix") || !rows.some(row => !row.via && row.match === term)) return rows
    const first = rows[0]
    if (!first.via && first.match === term) {
      const group = this.pack.groups[this.entries[first.id].subgroup]
      rows = rows.filter(row => row.via !== "prefix" || row.score >= 130 ||
        this.pack.groups[this.entries[row.id].subgroup] === group ||
        term.length >= 3 && ["name", "regionName", "alias"].includes(row.kind))
    }
    const primary = rows.filter(row => row.via !== "prefix")
    if (primary[0].score < 150 && primary.length < 4) return rows
    const familiar = Object.hasOwn(this.pack.aliases, term) || primary.filter(row => row.score >= 165).length >= 2
    const minimum = familiar && !continuous.test(term) ? Math.max(145, primary[0].score - 46) : 100
    const heads = new Set()
    for (const [rank, row] of rows.entries()) {
      if (row.via !== "prefix" || row.score < minimum || heads.has(row.match)) continue
      if (row.score < 120 && !["name", "regionName", "alias", "technical"].includes(row.kind)) continue
      const slot = heads.size ? 5 : 3
      primary.splice(Math.min(primary.length, slot, Math.max(1, rank)), 0, row)
      heads.add(row.match)
      if (heads.size === 2) break
    }
    return primary
  }

  shortcode(raw, prefix, tone, maxVersion, limit) {
    const parsed = /^:([a-z0-9_+-]+(?: [a-z0-9_+-]+)*)(:)?(?:(?:[🏻-🏿]{1,2})|:skin[-_]tone[-_]([2-6]):)?$/iu.exec(raw)
    if (!parsed) return []
    const body = parsed[1].toLowerCase().replaceAll(" ", "_")
    const stem = ":" + (body.startsWith("-") ? body : body.replaceAll("-", "_"))
    const key = stem + ":"
    const closed = Boolean(parsed[2])
    const typedTone = parsed[3] ? String.fromCodePoint(0x1f3f9 + Number(parsed[3])) : toneKey(raw)
    const requested = typedTone || toneKey(tone)
    const matches = new Map()
    const add = code => {
      const base = this.pack.codes[code]
      const variant = this.families.get(base)?.get(requested)
      const available = variant !== undefined && Number(this.entries[variant].version) <= maxVersion
      if (typedTone && !available) return
      const id = available ? variant : base
      if (Number(this.entries[id].version) > maxVersion) return
      const score = code === key ? 250 : 175 + this.entries[base].common * 3 - Math.min(60, code.length - key.length)
      best(matches, id, score, "shortcode", code === key ? raw : code, code === key ? undefined : "prefix")
    }
    if (Object.hasOwn(this.pack.codes, key)) {
      add(key)
      if (closed) return [...matches].map(([id, hit]) => ({ ...this.info(id), ...hit }))
    }
    if (!closed && prefix && !typedTone) {
      let i = lowerBound(this.codeKeys, stem)
      while (this.codeKeys[i]?.startsWith(stem)) add(this.codeKeys[i++])
    }
    if (!matches.size && !typedTone && !Object.hasOwn(this.pack.codes, key) &&
        /^:[a-z]+(?:_[a-z]+)*$/.test(stem) && !stem.startsWith(":flag_")) {
      const term = stem.slice(1).replaceAll("_", " ")
      for (const [base, kind, extra] of this.exact(term)) {
        if (!["name", "regionName", "alias", "keyword", "sense", "technical"].includes(kind)) continue
        const variant = this.families.get(base)?.get(requested)
        const id = variant !== undefined && Number(this.entries[variant].version) <= maxVersion ? variant : base
        if (Number(this.entries[id].version) <= maxVersion) {
          best(matches, id, points[kind] + extra + this.entries[base].common, kind, term)
        }
      }
    }
    return [...matches].sort(([a, x], [b, y]) => y.score - x.score || a - b).slice(0, limit)
      .map(([id, hit]) => ({ ...this.info(id), ...hit }))
  }

  rankQuery(query, { limit = 6, prefix = true, fuzzy = true, maxVersion = Infinity, tone = "", includeSensitive = true }, allowContrast) {
    const trimmed = query.trim()
    const raw = /^[:：﹕]|[＋﹢]$/u.test(trimmed) ? trimmed.normalize("NFKC") : trimmed
    if (!raw) return []
    const single = (id, kind) => Number(this.entries[id].version) <= maxVersion
      ? [{ ...this.info(id), kind, match: raw, score: 250 }] : []
    const glyph = this.direct.get(baseForm(raw)) ?? this.direct.get(baseForm(codepoints(raw)))
    if (glyph !== undefined) return single(glyph, "emoji")
    const token = notation(raw) ?? raw
    if (Object.hasOwn(this.pack.notation, token)) {
      const first = [this.pack.emoticons, this.pack.symbols].find(map => Object.hasOwn(map, raw))
      const ids = new Set([...(first ? [first[raw]] : []), ...this.pack.notation[token]])
      return [...ids].flatMap(id => single(id, "notation")).slice(0, limit)
    }
    if (Object.hasOwn(this.pack.emoticons, raw)) {
      const results = single(this.pack.emoticons[raw], "emoticon")
      const alternative = this.pack.codes[raw.toLowerCase() + ":"]
      if (prefix && alternative !== undefined && alternative !== this.pack.emoticons[raw]) {
        results.push(...single(alternative, "shortcode"))
      }
      return results.slice(0, limit)
    }
    if (raw.startsWith(":")) return this.shortcode(raw, prefix, tone, maxVersion, limit)
    if (Object.hasOwn(this.pack.keycaps, raw)) return single(this.pack.keycaps[raw], "keycap")
    if (Object.hasOwn(this.pack.symbols, raw)) return single(this.pack.symbols[raw], "symbol")
    const title = literal(raw)
    const literalId = this.names.get(title)
    const regional = this.regional.get(title)
    if (regional || (literalId !== undefined && this.entries[literalId].base !== literalId)) {
      const ids = new Set([literalId, ...(regional ?? [])])
      ids.delete(undefined)
      return [...ids].flatMap(id => single(id, id === literalId ? "name" : "regionName")).slice(0, limit)
    }
    let input = raw
    if (this.locale === "fr" || this.locale === "it") {
      const stripped = raw.replace(/^(?:[dl]|dell|all|nell|sull|un)['’]/iu, "")
      if (stripped !== raw && !posting(this.pack.exact, normalize(raw))) input = stripped
    }
    input = input.replace(modifiers, modifier => " " + this.entries[this.direct.get(modifier)].name + " ")
    const written = hanForm(spelling(input), this.pack.han)
    const text = fold(written)
    if (!text) return []
    if (Object.hasOwn(this.pack.keycaps, text) && /^[0-9]$/.test(text)) return single(this.pack.keycaps[text], "keycap")
    const parsed = this.splitTone(text)
    const requested = parsed.tones || toneKey(tone)
    const surface = nativeWords(written, text)
    const key = written + (raw.endsWith("+") ? "+" : "")
    const restricted = input === raw && Object.hasOwn(this.pack.explicit, key) && exactInput(raw, written) === key
    const multiword = !restricted && (parsed.text.includes(" ") || continuous.test(parsed.text))
    const subject = multiword && unwrap(parsed.text, this.pack.frames)
    const flags = subject && (subject !== parsed.text && this.flags(parsed.text, surface, raw)
      || this.flags(subject, surface, raw))
    const country = /^[A-Z]{2}$/.test(raw) ? this.pack.codes[":flag_" + text + ":"] : undefined
    const scores = flags || (restricted ? new Map() : this.match(parsed.text || text, country === undefined && prefix, fuzzy, surface))
    if (restricted) {
      for (const [id, kind, extra] of this.exact(text)) {
        if (kind === "condensed" || kind === "shortened") continue
        best(scores, id, points[kind] + 36 + extra, kind, text)
      }
      this.spellings(scores, text, written)
      if (includeSensitive && allowContrast) {
        for (const id of this.pack.explicit[key]) best(scores, id, 149, "sensitive", raw)
      }
    }
    if ((prefix || fuzzy) && !flags && !restricted && parsed.text) this.recoverTitle(scores, parsed.text, prefix, fuzzy)
    if (!flags && !restricted && country === undefined && parsed.text && !(subject && subject !== parsed.text &&
        [...scores.values()].some(hit => hit.match === parsed.text))) {
      this.discover(scores, subject || parsed.text)
      this.matchAppearance(scores, subject || parsed.text, surface)
    }
    if (!flags && !restricted && country === undefined && parsed.text) {
      this.compoundNoun(scores, subject || parsed.text)
      this.supportPhrase(scores, parsed.text, surface)
    }
    if (subject && !flags && continuous.test(subject) && !scores.size) this.embeddedPhrases(scores, subject)
    if (prefix && !flags && !restricted && parsed.text) this.completeTitle(scores, parsed.text)
    if (country !== undefined) {
      for (const [id, hit] of scores) {
        if ((hit.kind === "keyword" || hit.kind === "regionKeyword") && hit.score <= points[hit.kind] + 32) scores.delete(id)
      }
      best(scores, country, 146, "flagDescriptor", raw)
    }
    if (subject && !flags) this.selectProfile(scores, subject, surface, prefix, fuzzy)
    if (parsed.tones && !parsed.text && [...parsed.tones].length === 1) {
      return single(this.direct.get(parsed.tones), "tone")
    }
    if (literalId !== undefined) best(scores, literalId, 210, "name", raw)
    if (!flags && country === undefined && allowContrast && !parsed.tones) {
      const alias = notation(raw) ?? written
      if (Object.hasOwn(this.pack.aliases, alias)) {
        for (const id of this.pack.aliases[alias]) best(scores, id, 161 - this.entries[id].common, "common", raw)
      }
    }
    let bestCorrection = 0
    for (const hit of scores.values()) {
      if (hit.kind === "name" && hit.via === "correction") bestCorrection = Math.max(bestCorrection, hit.score)
    }
    if (bestCorrection) {
      for (const [id, hit] of scores) {
        if (hit.via === "correction" && hit.score < bestCorrection - 18) scores.delete(id)
      }
    }
    const expressive = /^[a-z]{2,}$/u.test(text) && raw !== raw.toUpperCase() && [...scores].some(([id, hit]) =>
      hit.match === text && hit.score + this.entries[id].common >= 164 && /^(face|hand)-/.test(this.entries[id].subgroup))
    const rank = (base, hit) => {
      const entry = this.entries[base]
      const variant = this.families.get(base)?.get(requested)
      const available = variant !== undefined && Number(this.entries[variant].version) <= maxVersion
      if (parsed.tones && parsed.text && !available) return
      const id = available ? variant : base
      if (Number(this.entries[id].version) > maxVersion) return
      const completion = hit.via === "prefix" && !hit.match.includes(" ") ? 2 * entry.common : 0
      const label = expressive && entry.subgroup === "alphanum" && hit.match === text && hit.kind !== "name" ? 16 : 0
      const score = hit.score + entry.common + completion - label
      const family = hit.kind === "flagDesign" && entry.series ? entry.series : entry.family ?? base
      return { id, score, kind: hit.kind, match: hit.match, via: hit.via, family }
    }
    const ranked = []
    for (const [base, hit] of scores) {
      const row = rank(base, hit)
      if (row) ranked.push(row)
    }
    const order = (a, b) => b.score - a.score || a.id - b.id
    ranked.sort(order)
    const families = new Set()
    const distinct = ranked.filter(({ family }) => {
      if (families.has(family)) return false
      families.add(family)
      return true
    })
    if (distinct.length > 1) {
      const repeats = new Map()
      for (const row of distinct) {
        const series = this.entries[row.family]?.series
        if (!series) continue
        const count = repeats.get(series) ?? 0
        const similar = ["clock", "moon", "circle", "square", "heart", "book", "diamond", "banknote"].includes(series)
        row.score -= Math.min(25, similar ? 10 * count : count * (3 + 2 * count))
        repeats.set(series, count + 1)
      }
      if (repeats.size) distinct.sort(order)
    }
    const expandable = subject && !flags && country === undefined && literalId === undefined &&
      !posting(this.pack.exact, parsed.text) && (subject === parsed.text || !posting(this.pack.exact, subject))
    let output = distinct
    if (expandable && distinct[0]?.kind !== "appearance" &&
        !distinct.some(row => row.via && row.via !== "related" || ["category", "qualified", "flagDesign"].includes(row.kind))) {
      const extra = retrieve(this, subject, surface, rank)
      if (extra.length) output = fuse(distinct, extra)
    }
    if (expandable && allowContrast) {
      const pair = contrast(this, input, written)
      if (pair && !pair.include && continuous.test(pair.exclude)) {
        const denied = this.normalize(pair.exclude)
        output = output.filter(hit => !denied.includes(hit.match))
      } else if (pair?.include && (!output.length || pair.explicit || output[0].kind === "bm25")) {
        const scoped = this.matchContrast(pair, { limit, prefix, fuzzy, maxVersion, tone })
        if (scoped) return scoped
      }
    }
    if (prefix && !flags && !restricted && country === undefined && !parsed.text.includes(" ")) {
      output = this.keepCompletions(output, parsed.text)
    }
    return output.slice(0, limit).map(({ id, score, kind, match, via }) =>
      ({ ...this.info(id), kind, match, score: Math.round(score), ...(via && { via }) }))
  }
}
