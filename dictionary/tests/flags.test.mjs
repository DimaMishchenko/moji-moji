import test from "node:test"
import assert from "node:assert/strict"
import { load } from "../tools/load.mjs"

const en = load("en")
const emoji = text => en.search(text).map(row => row.emoji)

test("color order, orientation and repetition distinguish otherwise similar bands", () => {
  for (const [phrase, expected] of [
    ["blue white red vertical flag", "🇫🇷"], ["flag white blue red horizontal", "🇷🇺"],
    ["red white red horizontal flag", "🇦🇹"], ["vertical red white red flag", "🇵🇪"],
    ["blue flag with yellow cross", "🇸🇪"], ["white flag with a red dot", "🇯🇵"],
    ["flag with a red dot on white", "🇯🇵"], ["red flag with white cross", "🇨🇭"],
    ["green flag with a pine tree", "🇳🇫"], ["flag with a cedar tree", "🇱🇧"]
  ]) assert.equal(emoji(phrase)[0], expected, phrase)
  assert.deepEqual(emoji("yellow flag with blue cross"), [])
  assert.deepEqual(emoji("flag with purple cedar tree"), [])
  assert.ok(!emoji("palm tree flag").includes("🇱🇧"))
  assert.ok(!emoji("white flag red cross").includes("🇨🇭"))
})

test("motif colors and counts apply to a single depicted design", () => {
  for (const [phrase, expected] of [
    ["flag with 50 stars", "🇺🇸"], ["blue flag with twelve gold stars", "🇪🇺"],
    ["red flag with yellow stars", "🇨🇳"], ["red flag with yellow star", "🇻🇳"],
    ["flag with two green stars", "🇸🇾"],
    ["red flag with green star", "🇲🇦"], ["red flag with a white flower", "🇭🇰"]
  ]) assert.equal(emoji(phrase)[0], expected, phrase)
  assert.deepEqual(new Set(emoji("flag with 3 red stars")), new Set(["🇧🇮", "🇸🇾"]))
  assert.ok(!emoji("flag with two red stars").includes("🇸🇾"))
  assert.ok(!emoji("flag with 5 red stars").includes("🇨🇳"))
  assert.deepEqual(emoji("flag with 50 yellow stars"), [])
  assert.deepEqual(emoji("flag with maple leaf"), ["🇨🇦"])
})

test("shared artwork collapses in design searches while names identify distinct sequences", () => {
  assert.deepEqual(emoji("blue white red vertical flag"), ["🇫🇷"])
  assert.equal(emoji("flag of Clipperton Island")[0], "🇨🇵")
  assert.equal(emoji("flag of the United States")[0], "🇺🇸")
  assert.equal(emoji("flag of Australia")[0], "🇦🇺")
  assert.equal(emoji("red flag")[0], "🚩")
  assert.equal(emoji("white flag")[0], "🏳️")
  assert.equal(emoji("rainbow flag")[0], "🏳️‍🌈")
  assert.equal(emoji("blue and yellow flag")[0], "🇺🇦")
  assert.equal(emoji("red circle")[0], "🔴")
  assert.equal(emoji("yellow star")[0], "⭐")
})

test("flag vocabulary accepts local word order, agreement, writing systems and classifiers", () => {
  for (const [tag, query, expected] of [
    ["ar", "علم أحمر بنجوم صفراء", "🇨🇳"], ["bn", "সাদা পতাকায় লাল বৃত্ত", "🇯🇵"],
    ["cs", "vlajka s cedrem", "🇱🇧"], ["de", "rote Flagge mit gelben Sternen", "🇨🇳"],
    ["es", "bandera con una hoja de arce", "🇨🇦"], ["fil", "pulang bandila na may mga dilaw na bituin", "🇨🇳"],
    ["fr", "drapeau blanc avec un rond rouge", "🇯🇵"], ["hi", "लाल झंडा पीले तारे", "🇨🇳"],
    ["id", "bendera merah dengan bintang kuning", "🇻🇳"], ["it", "bandiera bianca con cerchio rosso", "🇯🇵"],
    ["ja", "星が50個の国旗", "🇺🇸"], ["ko", "노란 별 다섯 개 빨간 국기", "🇨🇳"],
    ["nl", "witte vlag met rode stip", "🇯🇵"], ["pl", "flaga z liściem klonu", "🇨🇦"],
    ["pt", "bandeira vermelha com estrelas amarelas", "🇨🇳"], ["ru", "белый флаг с красным кругом", "🇯🇵"],
    ["th", "ธงสีแดงมีดาวสีเหลืองห้าดวง", "🇨🇳"], ["tr", "mavi sarı bayrak", "🇺🇦"],
    ["uk", "прапор з кленовим листком", "🇨🇦"], ["vi", "cờ trắng có chấm đỏ", "🇯🇵"],
    ["zh", "紅白楓葉國旗", "🇨🇦"]
  ]) {
    const result = load(tag).search(query)[0]
    assert.equal(result?.emoji, expected, query)
  }
  const vi = load("vi")
  assert.equal(vi.search("cờ đỏ với trăng và sao")[0].emoji, "🇹🇷")
  assert.equal(vi.search("cờ đỏ sao vàng")[0].emoji, "🇻🇳")
})

test("standard territory codes work after a local marker and cannot hijack a local word", () => {
  const territories = en.entries.filter(entry => entry.subgroup === "country-flag").map(entry => {
    const code = [...entry.emoji].map(c => String.fromCharCode(c.codePointAt(0) - 0x1f1e6 + 65)).join("")
    return [code, entry.emoji]
  })
  for (const tag of ["ar", "bn", "cs", "de", "en", "es", "fil", "fr", "hi", "id", "it", "ja", "ko", "nl", "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh"]) {
    const d = load(tag)
    const marker = d.pack.markers[0].at(-1)[0]
    for (const [code, glyph] of territories) {
      assert.equal(d.search(marker + " " + code)[0]?.emoji, glyph, tag + " " + code)
    }
  }
  const vi = load("vi")
  assert.equal(vi.search("cờ đỏ")[0].emoji, "🚩")
  assert.equal(vi.search("cờ DO")[0].emoji, "🇩🇴")
  assert.equal(vi.search("cờ Bỉ")[0].emoji, "🇧🇪")
  assert.equal(vi.search("cờ BI")[0].emoji, "🇧🇮")
  const tr = load("tr")
  assert.equal(tr.search("al bayrak")[0].emoji, "🇹🇷")
  assert.equal(tr.search("AL bayrak")[0].emoji, "🇦🇱")
})

test("local names take precedence over a visual guess or a related pair of flags", () => {
  for (const [tag, query, expected] of [
    ["zh", "五星紅旗", "🇨🇳"], ["zh", "星条旗", "🇺🇸"], ["ja", "日の丸", "🇯🇵"],
    ["ko", "태극기", "🇰🇷"], ["hi", "तिरंगा", "🇮🇳"], ["id", "sang merah putih", "🇮🇩"],
    ["it", "il tricolore", "🇮🇹"], ["fr", "le tricolore", "🇫🇷"], ["es", "rojigualda", "🇪🇸"],
    ["de", "schwarz-rot-gold", "🇩🇪"], ["en", "the stars and stripes", "🇺🇸"]
  ]) assert.equal(load(tag).search(query)[0]?.emoji, expected, query)
})

test("an isolated uppercase code can coexist with a local abbreviation", () => {
  for (const [query, expected] of [["JP", "🇯🇵"], ["CA", "🇨🇦"], ["DE", "🇩🇪"], ["IT", "🇮🇹"], ["PR", "🇵🇷"]]) {
    const results = emoji(query)
    assert.ok(results.includes(expected), query)
    assert.ok(!emoji(query.toLowerCase()).includes(expected), query)
  }
  assert.equal(emoji("IT")[0], "💻")
  assert.equal(emoji("AI")[0], "🤖")
  assert.ok(!emoji("DE").includes("🪅"))
  assert.ok(emoji("PR").includes("🔀"))
  assert.ok(emoji("PR").includes("🏅"))
  assert.deepEqual(emoji("JP"), ["🇯🇵"])
})
