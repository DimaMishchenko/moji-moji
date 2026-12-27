import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"

const en = load("en")

test("visual clues combine across shapes, attributes, gestures and scripts", () => {
  for (const [locale, text, glyph] of [
    ["en", "a tiny blue diamond", "🔹"], ["en", "eyes twisted into spirals", "😵‍💫"],
    ["en", "two fingers pointing up in a v", "✌️"], ["en", "heart tied with a bow", "💝"],
    ["en", "white circle with a pink swirl", "🍥"], ["en", "face with a dotted outline", "🫥"],
    ["en", "a yellow face with just one eyebrow raised", "🤨"], ["zh", "三个箭头围成三角形", "♻️"],
    ["fil", "tatlong patak na kulay asul", "💦"], ["nl", "schuin streepje als mond", "🫤"],
    ["ar", "وجه حدوده نقط", "🫥"], ["vi", "mặt có mắt xoắn ốc", "😵‍💫"]
  ]) assert.equal(load(locale).search(text)[0]?.emoji, glyph, text)
})

test("an inferred match keeps its evidence and cannot override a direct idiom", () => {
  assert.equal(en.search("say cheese")[0].emoji, "😁")
  assert.equal(en.search("apple juice")[0].emoji, "🧃")
  assert.equal(en.search("we had taken off")[0].match, "take off")
  assert.equal(en.search("just took off")[0].emoji, "🛫")
  assert.equal(en.search("keep it under wraps")[0].emoji, "🤫")
  assert.ok(en.search("warning signs").some(hit => hit.emoji === "⚠️" && hit.via === "related"))
  assert.ok(!en.search("baseball cap").some(hit => hit.emoji === "🌭"))
  assert.ok(!en.search("break a leg").some(hit => hit.emoji === "🦵"))
  assert.ok(!en.search("not looking for ice crem").some(hit => hit.emoji === "🍨"))
})

test("an embedded expression can survive time, politeness and sentence endings", () => {
  for (const [locale, query, glyph] of [
    ["zh", "今天发工资了", "💰"], ["zh", "抢到演唱会门票啦", "🎫"],
    ["ja", "外どしゃ降りだよ", "☔"], ["th", "ถึงบ้านละ", "🏠"],
    ["ko", "배달 시켰어", "🥡"], ["de", "Geburtstagsparty", "🎉"]
  ]) assert.ok(load(locale).search(query).some(hit => hit.emoji === glyph), query)
  for (const [locale, query] of [
    ["zh-Hant-HK", "如果係因為"], ["pl", "który się"], ["fr-CA", "pourvu que ce"],
    ["pt-PT", "na medida em que"], ["pt", "no que diz respeito ao"]
  ]) assert.deepEqual(load(locale).search(query), [], query)
})

test("correction handles doubled letters, phrase components and Korean jamo", () => {
  for (const [locale, text, glyph] of [
    ["en", "girrafe", "🦒"], ["en", "elefant", "🐘"], ["en", "ice crem", "🍨"],
    ["de", "Girrafe", "🦒"], ["ko", "선믈", "🎁"], ["ko", "고야이", "🐈"],
    ["ko", "무지게", "🌈"], ["ko", "왕광", "👑"], ["ar", "شمسس", "☀️"]
  ]) {
    const d = load(locale)
    const result = d.search(text)
    assert.equal(result[0]?.emoji, glyph, text)
    assert.equal(result[0].via, "correction", text)
    assert.ok(!d.search(text, { fuzzy: false }).some(item => item.via === "correction"), text)
  }
  assert.deepEqual(en.search("elefant").map(hit => hit.emoji), ["🐘"])
})

test("two incidental visual traits do not displace a more complete reading", () => {
  const nl = load("nl").search("ik voel me een beetje licht in mijn hoofd")
  assert.ok(["🥴", "😵‍💫"].includes(nl[0].emoji))
  const it = load("it").search("bilanciere alzato sopra la testa")
  assert.equal(it[0].base, "🏋️")
  assert.equal(en.search("heart tied with a bow")[0].emoji, "💝")
})
