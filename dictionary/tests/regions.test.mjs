import test from "node:test"
import assert from "node:assert/strict"
import { EmojiDictionary } from "../src/dictionary.mjs"
import { load, loadPack } from "../tools/load.mjs"

test("regional titles follow the selected parent and keep the base index immutable", () => {
  for (const [region, glyph, expected] of [
    ["zh-TW", "🐈", "貓"], ["zh_Hant_HK", "😃", "開眼嘅笑臉"], ["zh-MO", "😃", "開眼嘅笑臉"],
    ["en-GB", "🍬", "sweet"], ["en-au", "🤫", "shooshing face"], ["en-IN", "😋", "face savouring food"],
    ["en-Latn-GB-u-ca-gregory", "😋", "face savouring food"], ["es-MX", "😂", "cara llorando de felicidad"],
    ["es-CL", "🤩", "cara sonriendo con ojos de estrella"], ["fr-CA", "😃", "visage souriant les yeux grands ouverts"],
    ["de-CH", "😃", "grinsendes Gesicht mit grossen Augen"], ["pt-AO", "🫠", "cara a derreter"]
  ]) {
    const pack = loadPack(region)
    const details = loadPack(region, ".entries")
    const original = pack.entries.find(entry => entry.emoji === glyph).name
    const dictionary = new EmojiDictionary(pack, region)
    assert.equal(dictionary.lookup(glyph).name, expected)
    assert.equal(dictionary.search(expected)[0].emoji, glyph)
    const description = dictionary.describe(glyph, details)
    assert.deepEqual(description.terms.name, [expected])
    assert.ok(description.terms.regionName.includes(original))
    assert.ok(!description.terms.regionName.includes(expected))
    assert.equal(details.details[glyph].name[0], original)
    assert.equal(new EmojiDictionary(pack).lookup(glyph).name, original)
  }
  assert.equal(load("zh-Hans-HK").lookup("🐈").name, "猫")
  assert.equal(load("fr-u-ca-gregory").region, "fr")
  assert.throws(() => new EmojiDictionary(loadPack("fr"), "en"))
  assert.throws(() => load("en-../../de"))
})

test("all eleven regional profiles round-trip every title including modified sequences", () => {
  for (const tag of ["de-CH", "en-001", "en-GB", "en-AU", "en-IN", "es-MX", "es-419", "fr-CA", "pt-PT", "zh-Hant", "zh-Hant-HK"]) {
    const dictionary = load(tag)
    assert.equal(dictionary.region, tag)
    for (const entry of dictionary.entries) {
      const first = dictionary.search(entry.name)[0]
      assert.equal(first?.emoji, entry.emoji, tag + " " + entry.name)
      assert.equal(first.name, entry.name)
    }
  }
})

test("regional explanations follow parent locales without changing the shared entry", () => {
  for (const [region, expected] of [
    ["zh-TW", "zh-Hant"], ["zh-Hant-HK", "zh-Hant-HK"], ["zh-MO", "zh-Hant-HK"],
    ["es-MX", "es-MX"], ["fr-CA", "fr-CA"], ["pt-PT", "pt-PT"], ["pt-AO", "pt-PT"]
  ]) {
    const dictionary = load(region)
    const details = loadPack(region, ".entries")
    const original = details.notes["😀"]
    const description = dictionary.describe("😀", details)
    assert.equal(description.noteLocale, expected)
    assert.equal(description.note, details.regionalNotes[expected]["😀"])
    assert.notEqual(description.note.text, original.text)
    assert.equal(load(dictionary.locale).describe("😀", details).note, original)
  }
})

test("a region can prefer a local reading of a shared term without losing other meanings", () => {
  const pack = loadPack("en")
  const base = new EmojiDictionary(pack)
  const readings = base.exact("football")
  const ball = pack.entries.findIndex(entry => entry.emoji === "⚽")
  assert.ok(readings.some(([id]) => id === ball))
  assert.ok(readings.length > 1)
  pack.regional["en-GB"] = { football: [ball] }
  const local = new EmojiDictionary(pack, "en-GB")
  const before = new Map(readings.map(([id, , bonus]) => [id, bonus]))
  for (const [id, , bonus] of local.exact("football")) {
    if (id === ball) assert.ok(bonus > before.get(id))
    else assert.equal(bonus, before.get(id))
  }
  assert.deepEqual(base.exact("football"), readings)
  assert.equal(local.search("football")[0].emoji, "⚽")
})

test("traditional and simplified terms reach the same entry while preserving their written form", () => {
  const pack = loadPack("zh")
  const taiwan = new EmojiDictionary(pack, "zh-TW")
  const mainland = new EmojiDictionary(pack)
  const details = loadPack("zh", ".entries")
  const phrase = "露齒燦笑"
  assert.equal(taiwan.search(phrase)[0].emoji, "😁")
  assert.equal(mainland.search("露齿灿笑")[0].emoji, "😁")
  assert.ok(taiwan.describe("😁", details).regionalTerms.includes(phrase))
  assert.ok(mainland.describe("😁", details).terms.visual.includes(phrase))
  assert.deepEqual(mainland.describe("😁", details).regionalTerms, [])
})
