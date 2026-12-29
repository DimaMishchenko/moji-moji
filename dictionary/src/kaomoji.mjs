import { continuous, correctionCost, exactInput, fold, normalize, phraseForms, shortcodeSyntax, spelling, unwrap, variations } from "./language.mjs"
import { lowerBound, posting } from "./retrieval.mjs"

const tokenPattern = new RegExp(String.raw`(?:[a-zA-Z]\.)+[a-zA-Z]\.?(?![\p{L}\p{M}\p{N}])|(?:(?!${continuous.source})[\p{L}\p{M}\p{N}'’ʼ‘\u0060])+|[^\p{White_Space}\uFEFF\u200B]`, "gu")
const trimmed = value => value.replace(/^[\p{White_Space}\uFEFF\u200B]+|[\p{White_Space}\uFEFF\u200B]+$/gu, "")
const skeleton = value => value.normalize("NFKC").toLowerCase().replace(/[\p{White_Space}\uFE0E\uFE0F]/gu, "")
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
    this.catalogSymbol = pack.catalogSymbol
    this.index = index
    this.markers = new Map(Object.entries(pack.markers))
    const markerNames = Object.keys(pack.markers)
    this.markerLength = Math.max(...markerNames.map(name => name.length))
    this.markerStarts = new Set(markerNames.map(name => name[0]))
    this.sharedTerms = new Set(pack.sharedTerms)
    this.restricted = new Set(pack.restricted)
    this.all = keys.indexOf("@all")
    this.ascii = keys.indexOf("@ascii")
    this.meaningNames = new Set()
    this.corrections = new Map()
    for (let id = 0; id < keys.length; id++) {
      if (id > this.all && id !== this.ascii) continue
      for (const word of [names[id], labels.en[id], keys[id]]) {
        const term = spelling(word)
        if (id < this.all) this.meaningNames.add(term)
        const name = fold(term)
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

  unscopedQuery(query) {
    if (typeof query !== "string" || query.length > 512) return ""
    const raw = trimmed(query)
    const written = spelling(raw)
    const { subject, term } = this.scope(raw, written)
    if ((!subject || term) && this.sharedTerms.has(fold(written))) return raw
    return subject
  }

  catalogMarkers(parts) {
    const n = parts.length
    const coverage = new Uint16Array(n + 1)
    const markers = new Map()
    for (let i = n - 1; i >= 0; i--) {
      coverage[i] = coverage[i + 1]
      if (!this.markerStarts.has(parts[i].word[0])) continue
      let key = ""
      for (let j = i; j < n && parts[j].word; j++) {
        if (j > i && parts[j - 1].end < parts[j].start) key += " "
        key += parts[j].word
        if (key.length > this.markerLength) break
        const id = this.markers.get(key)
        const covered = j + 1 - i + coverage[j + 1]
        if (id !== undefined && covered >= coverage[i]) {
          markers.set(i, { end: j + 1, id })
          coverage[i] = covered
        }
      }
    }
    return markers
  }

  scope(raw, written) {
    const plain = { subject: raw, term: written, ascii: false, explicit: false }
    if (!written || this.exact.has(raw)) return plain
    const parts = Array.from(raw.matchAll(tokenPattern), match => ({
      start: match.index, end: match.index + match[0].length, word: fold(spelling(match[0])), text: match[0]
    })).filter((part, i, all) =>
      !(all[i - 1]?.end === part.start && all[i + 1]?.start === part.end &&
        all[i - 1].word && all[i + 1].word && /^\p{Pd}$/u.test(part.text)))
    const slice = (a, b) => raw.slice(parts[a].start, parts[b - 1].end)
    const n = parts.length
    const markers = this.catalogMarkers(parts)
    if (!markers.size) {
      const id = this.markers.get(fold(written))
      return id === undefined ? plain : { subject: "", term: "", ascii: id === this.ascii, explicit: true }
    }
    const separated = (a, b) => parts[Math.min(a, b)].end < parts[Math.max(a, b)].start
    const subjectRange = (start, end) => {
      const literal = slice(start, end)
      if (this.exact.has(literal)) return [start, end]
      const resemblesFace = this.alternate.has(skeleton(literal))
      const delimiter = (i, j, marker) => {
        if (!parts[marker] || !/^\p{P}$/u.test(parts[i].text) || /\p{Emoji}/u.test(parts[i].text)) return false
        const attached = !separated(i, marker)
        if (end === start + 1) return attached || !this.sharedTerms.has(literal)
        if (!resemblesFace) return attached || separated(i, j)
        if (!separated(i, j)) return false
        const subject = i === start ? slice(j, end) : slice(start, i)
        return attached || this.sharedTerms.has(subject)
      }
      const left = delimiter(start, start + 1, start - 1) ? start + 1 : start
      const right = delimiter(end - 1, end - 2, end) ? end - 1 : end
      if (left >= right) return [end, end]
      if (shortcodeSyntax.exec(literal)?.[2] && !this.exact.has(slice(left, right))) return [start, end]
      return [left, right]
    }
    const ranges = []
    const firstWord = parts.findIndex(part => part.word)
    const lastWord = parts.findLastIndex(part => part.word)
    let ascii = false
    for (let i = 0; i < n;) {
      const marker = markers.get(i)
      if (marker) {
        ascii ||= marker.id === this.ascii &&
          (i === firstWord || marker.end === lastWord + 1 || !posting(this.index, written))
        i = marker.end
      } else {
        const start = i
        while (i < n && !markers.has(i)) i++
        const [left, right] = subjectRange(start, i)
        if (left < right) ranges.push([left, right])
      }
    }
    if (ranges.length === 0) return { subject: "", term: "", ascii, explicit: true }
    let left = ranges[0][0]
    let right = ranges.at(-1)[1]
    const initialTerm = spelling(slice(left, right))
    const hasNamedSubject = this.meaningNames.has(initialTerm)
    const canRestore = (start, end) => {
      if (!parts[start].word || !parts[end - 1].word) return false
      const phrase = spelling(slice(start, end))
      if (this.meaningNames.has(phrase)) return true
      if (this.sharedTerms.has(fold(phrase))) {
        if (!hasNamedSubject) return true
        const completePrefix = start === 0 || this.markers.has(normalize(slice(0, start)))
        return completePrefix && (end === n || markers.has(end))
      }
      if (!posting(this.index, phrase)) return false
      for (let i = start; i < end; i++) {
        const marker = markers.get(i)
        if (!marker) continue
        const leavesFilter = marker.end > end && markers.has(end)
        if (!leavesFilter || this.markers.has(normalize(slice(i, end)))) return false
        if (this.sharedTerms.has(fold(initialTerm))) return false
        const title = this.sections[marker.id - this.all].title
        if (hasNamedSubject && normalize(slice(i, marker.end)) === normalize(title)) return false
      }
      return true
    }
    for (let i = 0; i < left; i++) {
      if (canRestore(i, right)) { left = i; break }
    }
    for (let i = n; i > right; i--) {
      if (canRestore(left, i)) { right = i; break }
    }
    const subject = ranges.length === 1 || canRestore(left, right) ? slice(left, right)
      : ranges.map(([a, b]) => slice(a, b)).join(" ")
    return { subject, term: spelling(subject), ascii, explicit: true }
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

  catalog(ascii) {
    const entries = ascii ? this.sections.at(-1).entries : this.sections.flatMap(section => section.entries)
    return { entries, isCatalog: !ascii, isExplicit: true }
  }

  search(query, { prefix = true, includeSensitive = true } = {}) {
    const empty = { entries: [], isCatalog: false, isExplicit: false }
    if (typeof query !== "string" || query.length > 512) return empty
    const raw = trimmed(query).normalize("NFC")
    if (!raw) return empty
    const written = spelling(raw)
    const { subject, term, ascii, explicit } = this.scope(raw, written)
    if (!subject) return this.catalog(ascii)
    const payload = subject
    const allowed = face => !ascii || /^[\x00-\x7f]+$/.test(face.text)
    const word = payload.toLowerCase() === term && posting(this.index, term)
    const literal = this.exact.get(payload) ?? (word ? undefined : this.alternate.get(skeleton(payload)))
    if (literal !== undefined) {
      const entry = this.entries[literal]
      const group = this.groups[this.keys.indexOf(entry.meaning)]
      const related = group.filter(i => i !== literal).map(i => this.entries[i])
      const entries = [entry, ...related].filter(allowed)
      return { ...empty, entries, isExplicit: true }
    }
    const emoji = emojiKey(payload)
    const text = explicit && (!term || this.meaningNames.has(term)) ? term : written
    let direct = posting(this.index, emoji) ? emoji : text
    if (this.restricted.has(fold(term))) {
      const strict = includeSensitive && !explicit && exactInput(raw, written)
      if (!strict) return { ...empty, isExplicit: explicit }
      direct = "!" + strict
    }
    let targets = this.targets(direct, prefix && !explicit)
    if (!targets.size && direct.startsWith("!")) return empty
    if (explicit && !targets.size) {
      if (this.sharedTerms.has(fold(written))) return { ...empty, isExplicit: true }
      targets = this.targets(term, prefix)
    }
    if (!targets.size && prefix) targets = this.corrected(term)
    if (targets.has(this.all)) return this.catalog(ascii)
    let scores = this.expand(targets)
    const inherited = targets.size > 0 && Math.max(...targets.values()) < 75
    if (term && (!scores.size || inherited)) {
      const phrase = this.rephrased(term, prefix, inherited)
      if (phrase.size) scores = phrase
    }
    if (explicit && term) {
      const alias = this.keys[ascii ? this.ascii : this.all] + " " + term
      if (posting(this.index, alias)) {
        for (const [id, score] of this.expand(this.targets(alias, false))) prefer(scores, id, score)
      }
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
