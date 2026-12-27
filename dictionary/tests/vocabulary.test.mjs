import test from "node:test"
import assert from "node:assert/strict"
import { languages, rows } from "../tools/entries.mjs"
import { load, loadPack } from "../tools/load.mjs"
import { searchLanguages } from "../src/multilingual.mjs"

const en = load("en")
const ru = load("ru")

test("explicit entries are accessible only on a complete written query and absent from exported suggestions", () => {
  let total = 0
  for (const locale of languages) {
    const index = load(locale)
    const details = loadPack(locale, ".entries").details
    for (const [emoji, expressions] of rows("colloquial/" + locale + ".tsv")) {
      const ordinary = new Set(Object.values(details[emoji]).flat().map(term => index.normalize(term)))
      for (const term of expressions.split("|")) {
        const key = locale + " " + term + " → " + emoji
        const options = { limit: 64, fuzzy: false, prefix: false }
        const direct = index.search(term, options)
        assert.ok(direct.some(hit => hit.base === emoji && hit.kind === "sensitive" && !hit.via), key)
        assert.ok(!ordinary.has(index.normalize(term)), key)
        assert.ok(!index.search(term, { ...options, includeSensitive: false }).some(hit => hit.base === emoji), key)
        assert.ok(!index.search("[" + term + "]").some(hit => hit.kind === "sensitive"), key)
        total++
      }
    }
  }
  assert.ok(total > 2500)
})

test("direct adult and colloquial readings are available on request in both languages", () => {
  for (const [dictionary, term, expected] of [
    [en, "horny", "🥵"], [en, "SEXTING", "💬"], [en, "thirst trap", "🫦"],
    [en, "hookup", "😏"], [en, "sneaky link", "🌚"], [en, "one night stand", "🛏️"],
    [en, "fuck off", "🖕"], [en, "what the fuck", "🤬"], [en, "friends with benefits", "😏"],
    [ru, "секси", "🔥"], [ru, "СЕКСТИНГ", "💬"], [ru, "секс", "🛏️"],
    [ru, "переспать", "😏"], [ru, "возбуждение", "🥵"]
  ]) assert.ok(dictionary.search(term).some(hit => hit.emoji === expected && hit.kind === "sensitive"), term)
  assert.equal(ru.search("прикусить губу")[0].emoji, "🫦")
  assert.equal(ru.search("18＋")[0].emoji, "🔞")
  assert.equal(en.search("18+")[0].emoji, "🔞")
})

test("common objects and longer sentences retain the nonsexual reading", () => {
  for (const [index, term, target] of [
    [en, "eggplant", "🍆"], [en, "peach", "🍑"], [en, "horn", "🎺"], [en, "cock", "🐓"],
    [en, "thirsty", "💧"], [ru, "член команды", "👥"], [ru, "баклажан", "🍆"],
    [load("fr"), "je fais la queue", "🧍"]
  ]) {
    assert.equal(index.search(term)[0].emoji, target, term)
    assert.equal(index.search(term, { includeSensitive: false })[0].emoji, target, term)
  }
  for (const query of ["hor", "hornny", "sexti", "s e x", "h.o.r.n.y", "hot coffee", "horny!", "чле",
    "член команды", "секстин", "с е к с", "членство", "духовой инструмент"]) {
    assert.ok(!searchLanguages([en, ru], query).some(hit => hit.kind === "sensitive"), query)
  }
  const french = load("fr")
  for (const query of ["sex", "sxey", "sexy"]) {
    assert.ok(french.search(query, { includeSensitive: false }).every(hit => hit.match !== "sexy"))
  }
  assert.ok(french.search("sexy").every(hit => hit.kind === "sensitive"))
  assert.ok(!en.search("horny", { includeSensitive: false }).length)
  assert.ok(!en.search("thirsty", { includeSensitive: false }).some(hit => ["🫦", "👅", "💦"].includes(hit.emoji)))
  assert.ok(!ru.search("член команды").some(hit => hit.emoji === "🍆"))
})

test("fruit, peppers and local double meanings stay neutral during completion", () => {
  for (const [locale, word, literal, reading] of [
    ["ru", "клубничка", "🍓", "🔞"],
    ["uk", "полуничка", "🍓", "🔞"],
    ["ko", "고추", "🌶️", "🍆"],
    ["ja", "お持ち帰り", "🥡", "🏩"],
    ["cs", "péro", "🪶", "🍆"]
  ]) {
    const index = load(locale)
    const full = index.search(word)
    assert.equal(full[0]?.emoji, literal, word)
    assert.ok(full.some(hit => hit.emoji === reading && hit.kind === "sensitive"), word)
    assert.ok(!index.search(word, { includeSensitive: false }).some(hit => hit.emoji === reading), word)
    const prefix = word.slice(0, -1)
    assert.ok(!index.search(prefix).some(hit => hit.emoji === reading && hit.match === word), prefix)
  }
  for (const [index, word, literal] of [
    [ru, "клубнич", "🍓"], [ru, "клубничка в саду", "🍓"],
    [load("uk"), "полуничк", "🍓"], [load("zh"), "開車了", "🚗"], [load("th"), "น้องชาย", "👨"]
  ]) {
    const matches = index.search(word)
    assert.equal(matches[0]?.emoji, literal, word)
    assert.ok(!matches.some(hit => hit.emoji === "🔞" || hit.kind === "sensitive"), word)
  }
  for (const [index, prefix] of [[en, "get fuck"], [ru, "намек ниже поя"], [en, "food por"]]) {
    assert.ok(!index.search(prefix).some(hit => /fuck|пояса|porn/i.test(hit.match)), prefix)
  }
})
