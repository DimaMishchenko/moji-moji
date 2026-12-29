import { continuous, correctionCost, exactInput, fold, phraseForms, spelling, unwrap, variations } from "./language.mjs"
import { lowerBound, posting } from "./retrieval.mjs"

const skeleton = value => value.normalize("NFKC").toLowerCase().replace(/[\s\uFE0E\uFE0F]/gu, "")
const emojiKey = value => ":" + value.replace(/[\uFE0E\uFE0F]/gu, "")

function prefer(scores, id, score) {
  if (score > (scores.get(id) ?? -Infinity)) scores.set(id, score)
}

function languageTag(locale) {
  const tag = new Intl.Locale(locale.replaceAll("_", "-"))
  return tag.language === "zh" && tag.maximize().script === "Hant" ? "zh-Hant" : tag.language
}

export class KaomojiDictionary {
  constructor(pack, locale = "en") {
    const { keys, labels, faces, index } = pack
    this.locale = languageTag(locale)
    const names = labels[this.locale]
    if (!names) throw new RangeError("Unsupported kaomoji locale " + locale)
    this.languages = Object.keys(labels)
    this.primary = this.languages.indexOf(this.locale)
    this.english = this.languages.indexOf("en")
    const language = this.locale.split("-")[0]
    this.wording = (language === "en" ? ["en"] : [language, "en"]).map(tag => {
      const { stop, frames, rules } = pack.phrasing[tag]
      return { stop: new Set(stop), frames, rules }
    })
    this.keys = keys
    this.index = index
    this.restricted = new Set(pack.restricted)
    this.all = keys.indexOf("@all")
    this.ascii = keys.indexOf("@ascii")
    this.corrections = new Map()
    for (let id = 0; id < keys.length; id++) {
      if (id > this.all && id !== this.ascii) continue
      for (const word of [names[id], labels.en[id], keys[id]]) {
        const name = fold(spelling(word))
        if (name.length >= 5 && name.length <= 32) this.corrections.set(name, id)
      }
    }
    this.exact = new Map()
    this.alternate = new Map()
    this.groups = keys.map(() => [])
    this.entries = faces.map(({ text, meanings, section, wide }, id) => {
      this.exact.set(text, id)
      const key = skeleton(text)
      if (!this.alternate.has(key)) this.alternate.set(key, id)
      for (const meaning of [...meanings, section]) this.groups[meaning].push(id)
      return { text, name: names[meanings[0]], meaning: keys[meanings[0]], wide }
    })
    this.sections = keys.slice(this.all).map((key, offset) => ({
      id: key.slice(1), title: names[this.all + offset],
      entries: this.groups[this.all + offset].map(i => this.entries[i])
    }))
  }

  lookup(text) {
    return this.entries[this.exact.get(text.normalize("NFC"))]
  }

  targets(term, prefix, component = false) {
    const scores = new Map()
    if (!term) return scores
    const collect = (row, { completion = false, inferred = false } = {}) => {
      if (!row) return
      for (let i = 0; i < row.length; i += 3) {
        const [id, locale, weight] = [row[i], row[i + 1], row[i + 2]]
        const preferred = locale === this.primary
        const local = preferred || locale === this.english
        if ((component || inferred) && (weight < 70 || !local && /^[a-z ]+$/.test(term))) continue
        if (!local && (weight < 70 || term.length <= 2) && /^[a-z]+$/.test(term)) continue
        if (completion) {
          const category = (id === this.all || id === this.ascii) && term.length >= 4 && !term.includes(" ")
          if (!category && (weight < 82 || id >= this.all) || !local && /^[a-z ]+$/.test(term)) continue
        }
        const boost = weight < 70 ? 8 : 36
        prefer(scores, id, weight + (preferred ? boost : local ? 4 : 0))
      }
    }
    collect(posting(this.index, term))
    if (term.startsWith(":") || term.startsWith("!")) return scores
    const word = fold(term)
    if (/^[a-z]{3,4}$/.test(term)) collect(posting(this.index, "~" + this.locale + ":" + term))
    if (!scores.size && word !== term) collect(posting(this.index, word))
    if (!scores.size && word.length <= 40) {
      for (const alternate of variations(word, this.locale, { standalone: true })) {
        if (alternate.length >= 3) collect(posting(this.index, alternate), { inferred: true })
      }
    }
    if (!scores.size && prefix && word.length >= (continuous.test(word) ? 2 : 3)) {
      const start = lowerBound(this.index.keys, word)
      for (let i = start; i < start + 40 && this.index.keys[i]?.startsWith(word); i++) {
        const key = this.index.keys[i]
        if (key.length - word.length <= 7 && key.includes(" ") === word.includes(" ")) {
          collect(this.index.values[i], { completion: true })
        }
      }
    }
    return scores
  }

  corrected(term) {
    const scores = new Map()
    if (term.length < 4 || term.length > 32 || continuous.test(term)) return scores
    const input = fold(term)
    for (const [candidate, id] of this.corrections) {
      if (candidate[0] !== input[0] || candidate.includes(" ") !== input.includes(" ")) continue
      const cost = correctionCost(candidate, input)
      if (cost && cost <= (input.length >= 7 ? 34 : 29)) prefer(scores, id, 100 - cost)
    }
    return scores
  }

  expand(targets) {
    const best = Math.max(...targets.values())
    const scores = new Map()
    for (const [target, score] of targets) {
      if (score < best - 17) continue
      if (target >= this.keys.length) {
        prefer(scores, target - this.keys.length, score)
        continue
      }
      for (const id of this.groups[target]) {
        const primary = target >= this.all || this.entries[id].meaning === this.keys[target]
        prefer(scores, id, score - (primary ? 0 : 10))
      }
    }
    return scores
  }

  scope(raw, term) {
    const result = { raw, term, ascii: false, explicit: false }
    const whole = posting(this.index, term)
    const catalog = whole?.some((target, i) => i % 3 === 0 && (target === this.all || target === this.ascii))
    const parts = raw.split(/\s+/u)
    const words = parts.length > 1 ? parts.map(spelling) : []
    for (let n = Math.min(4, parts.length - 1); n > 0; n--) {
      for (const start of [true, false]) {
        const marker = start ? words.slice(0, n) : words.slice(-n)
        if (marker.includes("")) continue
        const row = posting(this.index, marker.join(" "))
        if (!row) continue
        const ascii = row.some((target, i) => i % 3 === 0 && target === this.ascii)
        if (!ascii && !row.some((target, i) => i % 3 === 0 && target === this.all)) continue
        const payload = (start ? parts.slice(n) : parts.slice(0, -n)).join(" ")
        const word = spelling(payload)
        if (catalog && word) continue
        return { raw: payload, term: word, ascii, explicit: true }
      }
    }
    const payload = raw.replace(/^(?:顔文字|颜文字|顏文字)(?=.)|(?<=.)(?:顔文字|颜文字|顏文字)$/u, "")
    return payload !== raw ? { ...result, raw: payload, term: spelling(payload), explicit: true } : result
  }

  rephrased(term, prefix, inherited) {
    for (const { stop, frames, rules } of this.wording) {
      for (const form of phraseForms(term, rules)) {
        if (!posting(this.index, form)) continue
        const match = this.targets(form, false, true)
        if (match.size) return this.expand(match)
      }
      const stripped = unwrap(term, frames, phrase => this.restricted.has(fold(phrase)) ||
        posting(this.index, phrase)?.some((weight, i) => i % 3 === 2 && weight >= 70))
      if (stripped !== term) {
        if (this.restricted.has(fold(stripped))) continue
        const match = this.targets(stripped, prefix && !inherited, inherited)
        if (match.size) return this.expand(match)
      }
      if (inherited) continue
      const scores = this.combination(stripped, prefix, stop)
      if (scores.size) return scores
      if (stripped !== term) {
        const original = this.combination(term, prefix, stop)
        if (original.size) return original
      }
    }
    return new Map()
  }

  combination(term, prefix, stop) {
    const words = term.split(" ")
    if (words.length < 2 || words.length > 10) return new Map()
    for (let i = 0; i + 1 < words.length && stop.has(words[i]); i++) {
      const remainder = words.slice(i + 1).join(" ")
      if (this.restricted.has(fold(remainder))) return new Map()
      const phrase = this.targets(remainder, false, true)
      if (phrase.size) return this.expand(phrase)
    }
    const active = words.filter(word => !stop.has(word))
    if (active.length > 4) return new Map()
    const shortened = active.join(" ")
    if (shortened && shortened !== term) {
      const direct = this.expand(this.targets(shortened, false, true))
      if (direct.size) return direct
    }
    let scores
    for (const [offset, word] of active.entries()) {
      const current = this.expand(this.targets(word, prefix && offset === active.length - 1, true))
      if (!current.size) return new Map()
      if (!scores) scores = current
      else {
        for (const [id, score] of scores) {
          if (current.has(id)) scores.set(id, score + current.get(id))
          else scores.delete(id)
        }
      }
      if (!scores.size) break
    }
    return scores ?? new Map()
  }

  search(query, { prefix = true, includeSensitive = true } = {}) {
    const empty = { entries: [], isCatalog: false, isExplicit: false }
    if (typeof query !== "string" || query.length > 512 || !query.trim()) return empty
    const raw = query.trim().normalize("NFC")
    const written = spelling(raw)
    const { raw: payload, term, ascii, explicit } = this.scope(raw, written)
    const allowed = face => !ascii || /^[\x00-\x7f]+$/.test(face.text)
    const word = !explicit && payload === term && posting(this.index, term)
    const literal = this.exact.get(payload) ?? (word ? undefined : this.alternate.get(skeleton(payload)))
    if (literal !== undefined) {
      const entry = this.entries[literal]
      const group = this.groups[this.keys.indexOf(entry.meaning)]
      const related = group.filter(i => i !== literal).map(i => this.entries[i])
      const entries = [entry, ...related].filter(allowed)
      return { ...empty, entries, isExplicit: true }
    }
    const emoji = emojiKey(payload)
    let direct = posting(this.index, emoji) ? emoji : explicit && !term ? term : written
    if (this.restricted.has(fold(term))) {
      const strict = includeSensitive && !explicit && exactInput(raw, written)
      if (!strict) return { ...empty, isExplicit: explicit }
      direct = "!" + strict
    }
    let targets = this.targets(direct, prefix && !explicit)
    if (!targets.size && direct.startsWith("!")) return empty
    if (explicit && !targets.size) targets = this.targets(term, prefix)
    if (!targets.size && prefix) targets = this.corrected(term)
    if (targets.has(this.all)) {
      if (ascii) return { ...empty, entries: this.sections.at(-1).entries, isExplicit: true }
      return { entries: this.sections.flatMap(section => section.entries), isCatalog: true, isExplicit: true }
    }
    let scores = this.expand(targets)
    const inherited = targets.size > 0 && Math.max(...targets.values()) < 75
    if (term && (!scores.size || inherited)) {
      const phrase = this.rephrased(term, prefix, inherited)
      if (phrase.size) scores = phrase
    }
    if (!scores.size && payload.length >= 2 && /[^\p{L}\p{M}\p{N}\s]/u.test(payload)) {
      const entries = this.entries.filter(face => allowed(face) && face.text.includes(payload))
      if (entries.length) return { ...empty, entries, isExplicit: true }
    }
    if (ascii) {
      for (const id of this.groups[this.ascii]) {
        if (scores.has(id)) scores.set(id, scores.get(id) + 1)
      }
    }
    const entries = [...scores.keys()]
      .filter(id => allowed(this.entries[id]))
      .sort((a, b) => scores.get(b) - scores.get(a) || a - b)
      .map(id => this.entries[id])
    return { ...empty, entries, isExplicit: explicit || targets.has(this.ascii) }
  }
}
