import { catalog, languages, locales, rows, split, terms, validateBase } from "./entries.mjs"
import { continuous, exactInput, fold, hanForm, normalize, spelling } from "../src/language.mjs"

const families = new Set(["MojiMoji", "Kaomojiya", "Kaomojikan", "Mozc", "Kaomojidict", "Emoticon"])
const languagesWithScripts = [...languages, "zh-Hant"]
const reactionGroups = new Set(["Smileys & Emotion", "People & Body"])
const segmenter = new Intl.Segmenter("ja", { granularity: "grapheme" })

function phrasing(rules) {
  const fillers = new Map(rows("language/fillers.tsv"))
  const extra = new Map(rows("kaomoji/frames.tsv").map(([locale, ...frames]) => [locale, frames]))
  if (extra.size !== languages.length) throw new Error("Incomplete kaomoji phrase frames")
  return Object.fromEntries(rows("language/frames.tsv").map(([locale, ...frames]) => {
    const additions = extra.get(locale)
    if (!additions || additions.length < 2 || additions.length > 3) throw new Error("Invalid kaomoji phrase frames for " + locale)
    const stop = spelling(fillers.get(locale)).split(" ")
    for (const word of terms(additions[2], "kaomoji/frames.tsv " + locale).map(spelling)) {
      if (!word || word.includes(" ")) throw new Error("Invalid filler " + word)
      stop.push(word)
    }
    const carriers = frames.map((list, i) => {
      const phrases = [...split(list), ...terms(additions[i], "kaomoji/frames.tsv " + locale)]
      return [...new Set(phrases.map(spelling))].sort((a, b) => b.length - a.length)
    })
    return [locale, { stop, frames: carriers, rules: rules(locale) }]
  }))
}

function validateFace(text, seen, where) {
  if (!text || text !== text.trim() || text !== text.normalize("NFC") ||
      text.length > 72 || Array.from(segmenter.segment(text)).length < 2 ||
      /[\p{C}\p{Zl}\p{Zp}\ufffd\u2800]|^\p{M}|\p{M}{4}|&(?:#\w+|lt|gt|amp|quot);/u.test(text)) {
    throw new Error(where + " Invalid text face " + text)
  }
  const key = text.replace(/\s/gu, "")
  if (seen.has(key)) throw new Error(where + " Duplicate face " + text)
  seen.add(key)
}

export function kaomojiPack(rules) {
  const concepts = rows("kaomoji/concepts.tsv")
  const sections = rows("kaomoji/sections.tsv")
  const catalogSymbol = sections[0].length === 4 ? sections[0].pop() : undefined
  const keys = [...concepts, ...sections].map(row => row[0])
  const ids = new Map(keys.map((key, index) => [key, index]))
  if (ids.size !== keys.length || sections[0][0] !== "@all" || sections.at(-1)[0] !== "@ascii") {
    throw new Error("Invalid kaomoji meanings or section order")
  }
  const labels = {}
  const english = languagesWithScripts.indexOf("en")
  const japanese = languagesWithScripts.indexOf("ja")
  const colloquial = languagesWithScripts.map(tag => rows("colloquial/" + tag.split("-")[0] + ".tsv"))
  const restricted = new Set(colloquial.flatMap(table => table.flatMap(([, words]) => split(words).map(normalize))))
  const lexicon = new Map()
  const markers = new Map()
  const byEmoji = new Map()
  const colloquialByEmoji = new Map()
  function post(key, id, locale, score) {
    if (!key) return
    let matches = lexicon.get(key)
    if (!matches) lexicon.set(key, matches = new Map())
    const target = id * 256 + locale
    if (!matches.has(target) || matches.get(target) < score) matches.set(target, score)
  }

  function faceAliasKey(key) {
    const words = key.split(" ")
    for (let i = 1; i < words.length; i++) {
      const prefix = markers.get(fold(words.slice(0, -i).join(" ")))
      if (prefix !== undefined) return keys[prefix] + " " + words.slice(-i).join(" ")
      const suffix = markers.get(fold(words.slice(i).join(" ")))
      if (suffix !== undefined) return keys[suffix] + " " + words.slice(0, i).join(" ")
    }
    return key
  }

  function add(id, term, locale, score) {
    if (locale === english && /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(term)) {
      locale = japanese
    }
    const key = spelling(term)
    if (restricted.has(fold(key))) {
      const strict = exactInput(term, key)
      if (strict) post("!" + strict, id, locale, score)
    } else if (!key || /\p{Emoji_Presentation}/u.test(term)) {
      post(":" + term.replaceAll("\ufe0f", ""), id, locale, score)
    } else {
      const alias = id < keys.length ? key : faceAliasKey(key)
      post(alias, id, locale, score)
      const basic = fold(alias)
      if (basic !== alias && basic.length >= 3) {
        const scoped = /^[a-z]{3,4}$/.test(basic)
        post(scoped ? "~" + languagesWithScripts[locale] + ":" + basic : basic, id, locale, score - 6)
      }
    }
  }

  for (const [localeID, locale] of languagesWithScripts.entries()) {
    const english = locale === "en"
    const table = english ? [
      ...concepts.map(([id, , name]) => [id, name]),
      ...sections
    ] : rows("kaomoji/locales/" + locale + ".tsv")
    if (table.length !== keys.length) throw new Error("Incomplete kaomoji labels for " + locale)
    labels[locale] = table.map(([key, name, aliases, ...rest], id) => {
      const where = "Kaomoji " + locale + " " + key
      if (keys[id] !== key || !name || terms(name, where).length !== 1 || rest.length) {
        throw new Error(where + " Invalid label or order")
      }
      const section = key.startsWith("@")
      add(id, name, localeID, section ? 78 : 110)
      const alternatives = terms(aliases, where)
      for (const term of alternatives) add(id, term, localeID, section ? 77 : 96)
      if (key === "@all" || key === "@ascii") {
        for (const term of [name, ...alternatives]) {
          const marker = normalize(term)
          if (!marker || markers.has(marker) && markers.get(marker) !== id) {
            throw new Error(where + " Invalid catalog alias " + term)
          }
          markers.set(marker, id)
        }
      }
      return name
    })
  }
  for (const [id, row] of concepts.entries()) {
    const [key, section, , emoji, keywords, phrases, slang, exactSources, ...rest] = row
    if (!ids.has("@" + section) || !keywords || rest.length) throw new Error("Invalid concept " + key)
    add(id, key, english, 108)
    for (const term of terms(keywords, key)) add(id, term, english, 98)
    for (const term of terms(phrases, key)) add(id, term, english, 96)
    for (const term of terms(slang, key)) add(id, term, english, 97)
    for (const glyph of terms(emoji, key)) {
      const index = validateBase(glyph, key)
      post(":" + glyph.replaceAll("\ufe0f", ""), id, english, 100)
      if (!reactionGroups.has(catalog[index][2])) continue
      if (!byEmoji.has(glyph)) byEmoji.set(glyph, [])
      byEmoji.get(glyph).push(id)
    }
    for (const glyph of terms(exactSources, key)) {
      if (!byEmoji.get(glyph)?.includes(id)) throw new Error("Unrelated colloquial source for " + key)
      if (!colloquialByEmoji.has(glyph)) colloquialByEmoji.set(glyph, [])
      colloquialByEmoji.get(glyph).push(id)
    }
  }

  for (const [localeID, table] of colloquial.entries()) {
    for (const [emoji, words] of table) {
      for (const id of colloquialByEmoji.get(emoji) ?? []) {
        for (const term of split(words)) add(id, term, localeID, 88)
      }
    }
  }
  const otherEmojiNames = new Set(catalog
    .filter(([glyph, base, group]) => glyph === base && !reactionGroups.has(group))
    .map(row => spelling(row[5])))
  function inherit(emoji, words, locale, score) {
    const meanings = byEmoji.get(emoji)
    if (!meanings) return
    for (const term of words.flatMap(split)) {
      const word = spelling(term)
      if (word.length < 3 || /^[a-z]{1,4}$/.test(word) || restricted.has(fold(word)) ||
          locale === english && otherEmojiNames.has(word)) continue
      for (const id of meanings) post(word, id, locale, score)
    }
  }
  for (const [localeID, language] of languages.entries()) {
    for (const [emoji, name, , regionalNames] of rows("unicode/" + language + ".tsv.gz")) {
      inherit(emoji, [name, regionalNames], localeID, 65)
    }
  }
  for (const locale of locales) {
    const code = locale.startsWith("zh-Hant") ? "zh-Hant" : locale.split("-")[0]
    const localeID = languagesWithScripts.indexOf(code)
    for (const [emoji, alias, , sense, intent, slang] of rows("entries/" + locale + ".tsv")) {
      inherit(emoji, [alias], localeID, 60)
      inherit(emoji, [sense, intent, slang], localeID, 53)
    }
  }
  const seen = new Set()
  const faces = rows("kaomoji/faces.tsv").map(([text, senses, style, span, source, aliases, ...rest], index) => {
    const where = "kaomoji/faces.tsv:" + (index + 1)
    validateFace(text, seen, where)
    const meanings = terms(senses, where).map(id => ids.get(id))
    if (!meanings.length || !meanings.every(id => id < concepts.length) ||
        !["face", "ascii", "all"].includes(style) || !["wide", "pair"].includes(span) ||
        !families.has(source) || !aliases || rest.length) throw new Error(where + " Invalid text face record")
    const section = style === "face" ? concepts[meanings[0]][1] : style
    for (const term of terms(aliases, where)) add(keys.length + index, term, english, 103)
    return { text, meanings, section: ids.get("@" + section), wide: span === "wide" }
  })
  const used = new Set(faces.flatMap(face => [face.meanings[0], face.section]))
  if (!catalogSymbol || !faces.some(face => face.section === ids.get("@all") && face.text.includes(catalogSymbol))) {
    throw new Error("Missing catalog symbol in the opening kaomoji")
  }
  for (const [id, key] of keys.entries()) {
    if (!used.has(id)) throw new Error("Unused kaomoji meaning or section " + key)
  }
  if (keys.length + faces.length > 65535) throw new Error("Too many kaomoji entries")
  const words = [...lexicon.keys()].sort()
  const values = words.map(word => Array.from(lexicon.get(word),
    ([target, score]) => [target >> 8, target & 255, score]).flat())
  return {
    keys, labels, phrasing: phrasing(rules), restricted: [...restricted].sort(),
    catalogSymbol, markers: Object.fromEntries(markers),
    faces, index: { keys: words, values }
  }
}

export function overlappingSearchTerms(markers, dictionaries) {
  const names = Object.keys(markers)
  const starts = new Set()
  const ends = new Set()
  for (const name of names) {
    for (let i = name.indexOf(" "); i >= 0; i = name.indexOf(" ", i + 1)) {
      starts.add(name.slice(i + 1))
      ends.add(name.slice(0, i))
    }
  }
  const terms = new Set()
  const boundary = `(?<=${continuous.source})|(?=${continuous.source})`
  for (const { exact, han, symbols, keycaps, textSymbols } of dictionaries) {
    for (const key of Object.keys(keycaps)) terms.add(key)
    for (const symbol of Object.keys(symbols)) {
      if (/^\p{P}+$/u.test(symbol)) terms.add(symbol)
    }
    const forms = names.map(name => hanForm(name, han))
    const variants = forms.map((form, i) => [form, names[i]]).filter(([form, name]) => form !== name)
    const marker = new RegExp(`(?:^| |${boundary})(?:${forms.join("|")})(?:$| |${boundary})`, "u")
    for (const key of textSymbols.index.keys) {
      if (!marker.test(key)) continue
      const term = fold(key)
      if (!Object.hasOwn(markers, term)) terms.add(term)
    }
    for (const key of exact.keys) {
      if (marker.test(key)) {
        terms.add(key)
        for (const [form, name] of variants) {
          if (key.includes(form)) terms.add(key.replaceAll(form, name))
        }
        continue
      }
      for (let i = key.indexOf(" "); i >= 0; i = key.indexOf(" ", i + 1)) {
        if (starts.has(key.slice(0, i)) || ends.has(key.slice(i + 1))) {
          terms.add(key)
          break
        }
      }
    }
  }
  return [...terms].sort()
}
