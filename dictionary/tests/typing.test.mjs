import test from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { load } from "../tools/load.mjs"
import { searchLanguages } from "../src/multilingual.mjs"

const en = load("en")
const ru = load("ru")
const de = load("de")
const fr = load("fr")
const glyphs = rows => rows.map(hit => hit.emoji)

test("short words and single-character meanings work from the first keystroke", () => {
  for (const [locale, meanings] of [
    ["zh", { 火: "🔥", 猫: "🐈", 心: "❤️", 水: "💧" }],
    ["ja", { 犬: "🐶", 雨: "🌧️", 魚: "🐟", 雪: "❄️" }],
    ["ko", { 달: "🌙", 책: "📖", 곰: "🐻", 집: "🏠" }],
    ["ru", { я: "🙋", да: "👍", нет: "❌" }]
  ]) {
    const local = load(locale)
    for (const [word, target] of Object.entries(meanings)) {
      assert.equal(local.search(word)[0]?.emoji, target, word)
      assert.equal(searchLanguages([en, local], word)[0]?.emoji, target, word)
    }
  }
  assert.equal(en.search("ok")[0]?.emoji, "👌")
  assert.equal(en.search("up")[0]?.emoji, "⬆️")
})

test("a completed word keeps the leading position while a longer title stays selectable", () => {
  for (const [index, path, target] of [
    [en, ["he", "hea", "hear", "heart"], "❤️"],
    [ru, ["пин", "пинг", "пингв", "пингви", "пингвин"], "🐧"]
  ]) {
    for (const query of path) {
      const hits = index.search(query)
      assert.ok(glyphs(hits).includes(target), query)
      assert.equal(new Set(hits.map(item => item.base)).size, hits.length)
      assert.deepEqual(index.search(query, { limit: 1 }), hits.slice(0, 1))
    }
  }
  assert.equal(en.search("hear")[0].emoji, "👂")
  assert.equal(ru.search("пинг")[0].emoji, "🏓")
  assert.equal(en.search("hear").find(hit => hit.emoji === "❤️").via, "prefix")
  assert.ok(!glyphs(en.search("hear", { prefix: false })).includes("❤️"))
})

test("standalone inflections can supply the object behind a weaker plural keyword", () => {
  for (const [index, term, expected] of [
    [ru, "свечи", "🕯️"], [de, "Scheren", "✂️"], [fr, "sourit", "😊"],
    [load("uk"), "стільці", "🪑"], [load("ar"), "ملاعق", "🥄"], [load("pl"), "klucze", "🔑"]
  ]) {
    assert.ok(glyphs(index.search(term, { prefix: false, fuzzy: false })).includes(expected), term)
  }
  assert.ok(glyphs(ru.search("свечи")).includes("🎂"))
  assert.ok(!glyphs(fr.search("je vais au marché aux poissons")).includes("🍐"))
})

test("short reactions wait for distinguishing letters before unrelated completions", () => {
  for (const [react, stem, target] of [["фу", "фут", "⚽"], ["фу", "фун", "💷"]]) {
    assert.ok(!glyphs(ru.search(react)).includes(target))
    assert.equal(ru.search(stem)[0].emoji, target)
  }
  assert.equal(ru.search("фу")[0].emoji, "😝")
})

test("reactions, literal button titles and the alternatives keep their distinct meanings", () => {
  for (const [query, first, also] of [
    ["cool", "😎", "🆒"], ["COOL", "🆒", "😎"], ["cof", "☕", "⚰️"],
    ["hand covering mouth", "🤭", "🫢"], ["woah", "😳", "😮"], ["wind", "🌬️", "💨"],
    ["blow", "💨", "🌬️"], ["aww", "🥹", "🥺"]
  ]) {
    const hits = glyphs(en.search(query))
    assert.equal(hits[0], first, query)
    assert.ok(hits.includes(also), query)
  }
  for (const [query, first] of [["help", "🆘"], ["parking", "🅿️"], ["ID", "🆔"], ["OK button", "🆗"]]) {
    assert.equal(en.search(query)[0].emoji, first, query)
  }
})

test("all common aliases remain reachable from one installed pack", () => {
  const aliases = readFileSync(new URL("../data/language/common.tsv", import.meta.url), "utf8")
  let total = 0
  for (const line of aliases.trimEnd().split("\n")) {
    const [target, terms] = line.split("\t")
    for (const term of terms.split("|")) {
      assert.ok(glyphs(en.search(term)).includes(target), term + " → " + target)
      total++
    }
  }
  assert.equal(total, 255)
})

test("typed shortcodes use one shared vocabulary, including conventional name spellings", () => {
  for (const dictionary of [en, ru, load("zh-Hant")]) {
    for (const [alias, emoji] of [
      ["+1", "👍"], ["-1", "👎"], ["flag_de", "🇩🇪"], ["flag-fr", "🇫🇷"],
      ["cat", "🐱"], ["folded_hands", "🙏"], ["red_heart", "❤️"], ["FAMILY", "👪"],
      ["folded-hands", "🙏"], ["arrowup", "⬆️"], ["thumbs up", "👍"], ["t-rex", "🦖"]
    ]) {
      for (const code of [":" + alias, ":" + alias + ":", "：" + alias + "："]) {
        const [hit] = dictionary.search(code)
        assert.equal(hit?.emoji, emoji, code)
        assert.equal(hit.kind, "shortcode")
        assert.equal(hit.via, undefined)
      }
    }
    assert.equal(dictionary.search("：＋１")[0]?.emoji, "👍")
    assert.equal(dictionary.search(":thumbsup::skin-tone-4:")[0]?.emoji, "👍🏽")
    assert.equal(dictionary.search(":thumbsup:🏾", { tone: "🏻" })[0]?.emoji, "👍🏾")
    assert.equal(dictionary.search(":+1", { tone: "🏼" })[0]?.emoji, "👍🏼")
    assert.equal(dictionary.search(":coff", { fuzzy: false })[0]?.via, "prefix")
    assert.deepEqual(dictionary.search(":coff", { prefix: false }), [])
    assert.deepEqual(glyphs(dictionary.search(":o")), ["😮", "⭕"])
    assert.deepEqual(glyphs(dictionary.search(":o:")), ["⭕"])
    assert.deepEqual(glyphs(dictionary.search(":-)")), ["🙂"])
    assert.deepEqual(glyphs(dictionary.search(":fly:", { maxVersion: 11 })), [])
    assert.ok(glyphs(dictionary.search(":fly", { maxVersion: 11 })).includes("🥏"))
    for (const query of [":+12", ":-12:", ":flag_zz:", ":+1::skin-tone-7:", ":cat::skin-tone-2:",
      ":thumbsup::", "::1", ":unknown_heart:", ":caat:", ":1:", ":thumbsup::skin-tone-1:"]) {
      assert.deepEqual(dictionary.search(query), [], query)
    }
  }
  for (const [code, target] of [[":salute:", "🫡"], [":skeleton:", "💀"], [":mindblown:", "🤯"]]) {
    assert.equal(en.search(code)[0]?.emoji, target, code)
    assert.equal(en.search(code)[0]?.via, undefined)
  }
})

test("the first two primary suggestions stay put while a second language supplies completions", () => {
  for (const [first, second, query, target] of [
    [en, de, "son", "☀️"], [en, de, "gif", "☠️"], [en, fr, "chat", "🐈"]
  ]) {
    const local = first.search(query)
    const mixed = searchLanguages([first, second], query)
    const result = mixed.find(hit => hit.emoji === target)
    assert.deepEqual(glyphs(mixed).slice(0, 2), glyphs(local).slice(0, 2))
    assert.equal(result?.matchedLocale, second.region)
    assert.equal(result.name, first.lookup(target).name)
    assert.deepEqual(searchLanguages([first, second], query, { limit: 2 }), mixed.slice(0, 2))
    assert.deepEqual(searchLanguages([first, second, second], query), mixed)
  }
  assert.equal(searchLanguages([en, ru], "серд")[0].emoji, "❤️")
  assert.equal(searchLanguages([en, ru], "серд")[0].matchedLocale, "ru")
  assert.ok(!searchLanguages([en, ru], "серд", { prefix: false }).some(hit => hit.via === "prefix"))
  assert.equal(searchLanguages([load("es"), load("pt")], "no")[0].emoji, "👎")
  const id = load("id")
  for (const q of ["cu", "cum", "cumi"]) {
    const rows = searchLanguages([id, en], q)
    assert.equal(rows[0].emoji, "🦑")
    assert.ok(rows.every(hit => hit.kind !== "sensitive"))
  }
  assert.deepEqual(searchLanguages([en, ru], "серд", { limit: 0 }), [])
})

test("productive endings and inflected expressions work beyond an exact title", () => {
  for (const [locale, query, target] of [
    ["nl", "boompjes", "🌳"], ["pl", "kotkami", "🐈"], ["tr", "kedilerden", "🐈"],
    ["es", "corazoncito", "❤️"], ["uk", "книгами", "📖"], ["bn", "ফুলগুলো", "🌼"],
    ["ar", "بالورود", "🌹"], ["ru", "котиками", "🐈"]
  ]) assert.ok(glyphs(load(locale).search(query, { fuzzy: false })).includes(target), query)
  for (const query of ["je fais la queue", "on fait la queue", "nous faisons la queue"]) {
    assert.equal(fr.search(query)[0].emoji, "🧍", query)
  }
})
