import { catalog, languages, locales, rows, split, terms, validateBase } from "./entries.mjs"
import { exactInput, fold, normalize, spelling } from "../src/language.mjs"

const families = new Set(["MojiMoji", "Kaomojiya", "Kaomojikan", "Mozc", "Kaomojidict", "Emoticon"])
const languagesWithScripts = [...languages, "zh-Hant"]
const reactionGroups = new Set(["Smileys & Emotion", "People & Body"])
const segmenter = new Intl.Segmenter("ja", { granularity: "grapheme" })

function phrasing(rules) {
  const fillers = new Map(rows("language/fillers.tsv"))
  const extra = new Map(rows("kaomoji/frames.tsv").map(([locale, ...frames]) => [locale, frames]))
  if (extra.size !== languages.length) throw new Error("Incomplete kaomoji phrase frames")
  return Object.fromEntries(rows("language/frames.tsv").map(([locale, ...frames]) => {
    const stop = spelling(fillers.get(locale)).split(" ")
    if (locale === "en") stop.push("little", "lil", "small", "tiny", "big", "face", "faces")
    const additions = extra.get(locale)
    if (additions?.length !== 2) throw new Error("Invalid kaomoji phrase frames for " + locale)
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
  const byEmoji = new Map()
  function post(key, id, locale, score) {
    if (!key) return
    let matches = lexicon.get(key)
    if (!matches) lexicon.set(key, matches = new Map())
    const target = id * 256 + locale
    if (!matches.has(target) || matches.get(target) < score) matches.set(target, score)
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
      post(key, id, locale, score)
      const basic = fold(key)
      if (basic !== key && basic.length >= 3) {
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
      for (const term of terms(aliases, where)) add(id, term, localeID, section ? 77 : 96)
      return name
    })
  }
  for (const [id, row] of concepts.entries()) {
    const [key, section, , emoji, keywords, phrases, slang, ...rest] = row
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
  }

  const reactions = new Set(["🤫", "🤬", "😡", "😤", "🤢", "😱", "😰", "🙄", "🤦", "😂", "🤣", "😭", "😬"])
  for (const [localeID, table] of colloquial.entries()) {
    for (const [emoji, words] of table) {
      if (!reactions.has(emoji)) continue
      for (const term of split(words)) {
        for (const id of byEmoji.get(emoji) ?? []) add(id, term, localeID, 88)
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
  for (const [id, key] of keys.entries()) {
    if (!used.has(id)) throw new Error("Unused kaomoji meaning or section " + key)
  }
  if (keys.length + faces.length > 65535) throw new Error("Too many kaomoji entries")
  const words = [...lexicon.keys()].sort()
  const values = words.map(word => Array.from(lexicon.get(word),
    ([target, score]) => [target >> 8, target & 255, score]).flat())
  return {
    keys, labels, phrasing: phrasing(rules), restricted: [...restricted].sort(),
    faces, index: { keys: words, values }
  }
}
