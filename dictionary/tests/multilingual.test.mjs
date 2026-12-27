import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"
import { searchLanguages } from "../src/multilingual.mjs"

const en = load("en")
const de = load("de")
const es = load("es")
const fr = load("fr")

test("an explicit language can recover a whole expression and keep interface labels local", () => {
  const results = searchLanguages([en, es], "feliz navidad")
  assert.equal(results[0].emoji, "🎄")
  assert.equal(results[0].matchedLocale, "es")
  assert.equal(results[0].name, en.lookup("🎄").name)
  assert.equal(searchLanguages([en, es], "gracias")[0].emoji, "🙏")
  assert.equal(searchLanguages([en, fr], "merci")[0].emoji, "🙏")
  assert.equal(searchLanguages([en, de], "Elefant")[0].emoji, "🐘")
  assert.equal(searchLanguages([en, load("ja")], "ありがとう")[0].matchedLocale, "ja")
  assert.equal(searchLanguages([en, es], "feliz navid")[0].emoji, "🎄")
  assert.deepEqual(searchLanguages([en, es], "feliz navid"), searchLanguages([en, es, es], "feliz navid"))
  assert.equal(searchLanguages([en, es], "pulgar hacia arriba: tono de piel oscuro")[0].emoji, "👍🏿")
  assert.equal(searchLanguages([en, es], "sexo casual")[0].kind, "sensitive")
  assert.ok(!searchLanguages([en, es], "sexo casual", { includeSensitive: false }).some(h => h.kind === "sensitive"))
})

test("a complete local reading wins over an equally spelled foreign word", () => {
  for (const [dict, other, query, expected] of [
    [en, fr, "chat", "💬"], [fr, en, "chat", "🐈"], [en, de, "gift", "🎁"], [de, en, "Gift", "☠️"],
    [en, fr, "pain", "😭"], [fr, en, "pain", "🍞"]
  ]) {
    const [hit] = searchLanguages([dict, other], query, { limit: 1 })
    assert.equal(hit.emoji, expected)
    assert.equal(hit.matchedLocale, dict.region)
  }
})

test("a missing primary result can use a grammatical form in the second language", () => {
  for (const [locale, word, glyph] of [
    ["ru", "котом", "🐱"], ["ru", "котиками", "🐱"], ["ru", "яблоками", "🍎"],
    ["uk", "автівкою", "🚗"], ["es", "pajaritos", "🐦"], ["nl", "boompjes", "🌳"],
    ["tr", "kedilerden", "🐈"], ["pl", "kotkami", "🐈"], ["ar", "بالورود", "🌹"],
    ["bn", "ফুলগুলো", "🌼"], ["ja", "走った", "🏃"], ["de", "Häusern", "🏠"]
  ]) {
    const [hit] = searchLanguages([en, load(locale)], word, { fuzzy: false, prefix: false })
    assert.equal(hit?.emoji, glyph, word)
    assert.equal(hit.matchedLocale, locale)
    assert.equal(hit.name, en.lookup(glyph).name)
  }
  assert.equal(searchLanguages([load("ru"), en], "swam")[0]?.emoji, "🏊")
  assert.deepEqual(searchLanguages([en, load("pl")], "eeeejjjj"), [])
})

test("extra languages cannot introduce guesses, unsupported emoji or extra results", () => {
  assert.throws(() => searchLanguages([], "fruit"), RangeError)
  for (const query of ["", null, "qxxwvvq", "gracais", "a".repeat(513)]) {
    assert.deepEqual(searchLanguages([en, es, de], query).map(h => h.emoji), en.search(query).map(h => h.emoji))
  }
  assert.ok(searchLanguages([en, es], "gracias", { limit: 1 }).length <= 1)
  assert.equal(searchLanguages([en, es], "gracias", { tone: "🏽" })[0].emoji, "🙏🏽")
  assert.deepEqual(searchLanguages([en, es], "🫌", { maxVersion: 17 }), [])
})
