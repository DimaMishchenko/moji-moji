import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"
import { wordIndex } from "../tools/relevance.mjs"
import { posting, termScale } from "../src/retrieval.mjs"

const en = load("en")
const glyphs = (dictionary, query, options) => dictionary.search(query, options).map(hit => hit.emoji)

test("field weights favor titles and aliases, and generated fragments don't increase frequency", () => {
  const sources = new Map([
    ["beacon", new Map([[9, "intent"], [0, "name"], [5, "keyword"], [3, "alias"]])],
    ["hidden beacon", new Map([[9, "shortened"], [0, "namePart"], [3, "condensed"]])]
  ])
  const parts = new Map([["beacon", new Map([[3, 97], [0, 105]])]])
  const index = wordIndex("en", new Set(), sources, parts)
  assert.equal(index.documents, 4)
  assert.deepEqual(index.keys, ["beacon"])
  const row = posting(index, "beacon")
  assert.deepEqual(row.filter((_, i) => i % 3 === 0), [0, 3, 2, 4])
  assert.deepEqual(row.filter((_, i) => i % 3 === 1), [105, 97, 0, 0])
  const [name, alias, keyword, intent] = row.filter((_, i) => i % 3 === 2)
  assert.ok(termScale >= name && name > alias && alias > keyword && keyword > intent && intent > 0)
})

test("within a field, repeated evidence saturates and longer entries are normalized", () => {
  const expressions = new Map([
    ["radio", new Map([[1, "sense"], [2, "sense"], [3, "sense"], [4, "sense"]])],
    ["the radio", new Map([[2, "sense"], [3, "sense"]])],
    ["a radio", new Map([[3, "sense"]])],
    ["news music sports weather stories", new Map([[4, "sense"]])]
  ])
  const index = wordIndex("en", new Set(["the", "a"]), expressions, new Map())
  const [one, two, three, crowded] = posting(index, "radio").filter((_, i) => i % 3 === 2)
  assert.ok(three > two && two > one && one > crowded)
  assert.ok(three - two < two - one)
  assert.equal(posting(index, "the"), undefined)
})

test("a specific subject can outweigh an incidental expression in a longer message", () => {
  const [board] = en.search("fell off my skateboard")
  assert.equal(board.emoji, "🛹")
  assert.equal(board.kind, "bm25")
  assert.equal(board.via, "related")
  assert.equal(board.match, "skateboard")
  assert.equal(glyphs(load("de"), "zur Taufe eine Kerze")[0], "🕯️")
  assert.ok(glyphs(en, "filling up the car").includes("⛽"))
  assert.ok(glyphs(load("zh"), "刚剪了短头发").includes("💇"))
})

test("relaxation keeps a negation with its indexed expression", () => {
  const ru = load("ru")
  const [quiet] = ru.search("тише, никому не говори")
  assert.equal(quiet.emoji, "🤫")
  assert.equal(quiet.match, "никому не говори")
  assert.equal(glyphs(en, "you know i am not feeling good today")[0], "🤒")
  for (const [dictionary, query, excluded] of [
    [en, "I don't want cake today", "🍰"], [en, "not a red heart please", "❤️"],
    [ru, "я очень не хочу кофе", "☕"], [load("zh"), "先不喝咖啡了", "☕"]
  ]) assert.ok(!glyphs(dictionary, query).includes(excluded), query)
})

test("noise, repeated words, modifiers and literal titles cannot supply a second independent clue", () => {
  for (const query of ["of the", "flibble cat zx", "U+ffffff", "the and for", "qwxz123 elephant xyzz", "flibble dinosaur zx"]) {
    assert.deepEqual(en.search(query), [], query)
  }
  assert.deepEqual(glyphs(en, "skateboard skateboard skateboard"), ["🛹"])
  assert.ok(!glyphs(en, "bad book").includes("🦹"))
  assert.ok(!glyphs(load("tr"), "büyük köpek").includes("🦈"))
  assert.deepEqual(glyphs(en, "red triangle pointing down"), ["🔻"])
  assert.ok(!glyphs(en, "break a leg").includes("🦵"))
})

test("rank fusion respects limits, version filters and family identity", () => {
  for (const [dictionary, query] of [
    [en, "fell off my skateboard"], [en, "filling up the car"],
    [load("vi"), "mắt nhìn sang một bên"], [load("zh"), "乐队里的小号"]
  ]) {
    const all = dictionary.search(query)
    assert.ok(all.length)
    for (const limit of [1, 2, 3]) assert.deepEqual(dictionary.search(query, { limit }), all.slice(0, limit))
    assert.ok(all.every((hit, i) => !i || hit.score <= all[i - 1].score))
    const families = all.map(hit => {
      const entry = dictionary.entries.find(e => e.emoji === hit.base)
      return entry.family ?? hit.base
    })
    assert.equal(new Set(families).size, all.length)
  }
  assert.ok(!glyphs(en, "fell off my skateboard", { maxVersion: 5 }).includes("🛹"))
})

test("the requested subject survives either order of a contrast across scripts", () => {
  for (const [locale, query, expected, excluded] of [
    ["en", "tea, not coffee", "🍵", "☕"],
    ["en", "not a blue heart but a red heart", "❤️", "💙"],
    ["en", "a pear, not a peach", "🍐", "🍑"],
    ["ru", "не чай, а кофе", "☕", "🍵"],
    ["ru", "собака, а не кошка", "🐕", "🐈"],
    ["de", "keine Katze sondern Hund", "🐕", "🐈"],
    ["fr", "pas un chien, plutôt un chat", "🐈", "🐕"],
    ["zh", "不要苹果，要香蕉", "🍌", "🍎"],
    ["ja", "犬じゃなくて猫", "🐱", "🐕"],
    ["ko", "고양이 말고 강아지", "🐕", "🐈"],
    ["tr", "köpek değil kedi", "🐈", "🐕"]
  ]) {
    const dictionary = load(locale)
    const result = glyphs(dictionary, query)
    assert.equal(result[0], expected, query)
    assert.ok(!result.includes(excluded), query)
    assert.deepEqual(glyphs(dictionary, query, { limit: 1 }), result.slice(0, 1))
  }
})

test("a contrast cannot undo a tone, a version limit, or an explicit refusal", () => {
  assert.deepEqual(glyphs(en, "waving hand, not clapping hands", { tone: "🏿" }), ["👋🏿"])
  assert.deepEqual(glyphs(en, "skateboard, not scooter", { maxVersion: 5 }), [])
  assert.deepEqual(glyphs(en, "red heart, not a red heart"), [])
  assert.deepEqual(glyphs(en, "not a dog, not a cat"), [])
  assert.deepEqual(glyphs(en, "not a cat, please"), [])
  assert.deepEqual(glyphs(load("zh"), "不要咖啡"), [])
  assert.ok(glyphs(en, "I will not give up").includes("💪"))
  assert.ok(glyphs(load("it"), "faccina gialla senza bocca").includes("😶"))
})
