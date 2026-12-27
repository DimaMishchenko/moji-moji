import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"

const en = load("en")
const results = (dictionary, query, options) => dictionary.search(query, options).map(hit => hit.emoji)

test("every language offers a range of playable instruments", () => {
  const cases = {
    ar: "آلات موسيقية", bn: "বাদ্যযন্ত্র", cs: "hudební nástroje", de: "Musikinstrumente",
    en: "musical instruments", es: "instrumentos musicales", fil: "instrumentong pangmusika",
    fr: "instruments de musique", hi: "वाद्ययंत्र", id: "alat musik", it: "strumenti musicali",
    ja: "楽器", ko: "악기", nl: "muziekinstrumenten", pl: "instrumenty muzyczne", pt: "instrumentos musicais",
    ru: "музыкальные инструменты", th: "เครื่องดนตรี", tr: "müzik aletleri", uk: "музичні інструменти",
    vi: "nhạc cụ", zh: "乐器"
  }
  for (const [locale, query] of Object.entries(cases)) {
    const hits = load(locale).search(query)
    assert.equal(new Set(hits.map(hit => hit.emoji)).size, 6, locale)
    assert.ok(hits.every(hit => hit.subgroup === "musical-instrument"), locale)
  }
})

test("both the subject and the color constrain a category", () => {
  const red = new Set(["🍓", "🍒", "🍎", "🍅", "🍉"])
  for (const [locale, query] of Object.entries({
    en: "show me red fruit", es: "frutas rojas", ru: "красные фрукты", vi: "trái cây màu đỏ",
    zh: "红色水果", ja: "赤い果物", fr: "fruits rouges", de: "rote Früchte", ar: "فواكه حمراء"
  })) {
    const found = results(load(locale), query)
    assert.ok(found.length >= 3 && found.every(g => red.has(g)), locale + " " + found)
  }
  assert.equal(results(en, "blue cat")[0], "🐈")
  assert.equal(results(en, "red flag")[0], "🚩")
})

test("compound words intersect categories while explicit phrases keep their meaning", () => {
  for (const [locale, query] of Object.entries({ de: "Winterkleidung", nl: "winterkleding", vi: "quần áo mùa đông", ja: "冬の服" })) {
    const found = results(load(locale), query)
    assert.ok(found.includes("🧥") && found.includes("🧣") && found.includes("🧤"), locale)
    assert.ok(!found.includes("❄️"), locale)
  }
  assert.ok(results(load("de"), "Frühlingsblumen").includes("🌷"))
  assert.ok(results(load("nl"), "zeedieren").includes("🐬"))
  assert.ok(!results(en, "I need space").includes("🚀"))
  const flight = results(en, "things that fly")
  assert.ok(flight.includes("✈️") && flight.includes("🐦") && flight.includes("🪁"))
  for (const bird of ["🦤", "🐧"]) assert.ok(!results(en, "flying birds", { limit: 50 }).includes(bird))
})

test("a partly typed phrase can retain two informative prefixes", () => {
  assert.equal(results(en, "wom astr")[0], "👩‍🚀")
  assert.equal(results(en, "rainb fl")[0], "🏳️‍🌈")
  assert.ok(!results(en, "wom astr", { prefix: false }).includes("👩‍🚀"))
  assert.ok(results(en, "dinasour").includes("🦖"))
  assert.equal(results(en, "tounge")[0], "👅")
  assert.ok(!results(en, "tounge", { fuzzy: false }).includes("👅"))
  assert.ok(results(en, "sooooo happy").includes("😁"))
  assert.ok(results(en, "thank uuuuu").includes("🙏"))
})

test("phrases distinguish a social response from a word taken out of context", () => {
  assert.equal(results(en, "mouse battery died")[0], "🪫")
  assert.ok(!results(en, "sorry just saw this").includes("🪚"))
  assert.ok(!results(en, "my friend lost her dad").includes("🐶"))
  assert.ok(results(en, "grinning cat with hearts for eyes").includes("😻"))
  assert.ok(results(en, "rack focus").includes("🎥"))
  assert.ok(results(en, "bat at the plate").includes("⚾"))
  for (const query of ["flibble cat zx", "not a cat", "no red hearts", "who what where", "a xjqyqbx zzzz"]) {
    assert.deepEqual(results(en, query), [], query)
  }
})
