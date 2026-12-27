import test from "node:test"
import assert from "node:assert/strict"
import { phraseForms } from "../src/language.mjs"
import { load } from "../tools/load.mjs"

const en = load("en")
const glyphs = (dictionary, query) => dictionary.search(query).map(hit => hit.emoji)

test("contracted requests work at the edges of an unfamiliar subject", () => {
  for (const [locale, text, glyph] of [
    ["en", "gimme a koala", "🐨"],
    ["en", "I'm looking for an octopus", "🐙"],
    ["de", "ich hätt gern einen Koala", "🐨"],
    ["ru", "покажи коалу пж", "🐨"],
    ["tr", "koala istiyom", "🐨"],
    ["id", "gw lg ngantuk", "😪"]
  ]) assert.equal(glyphs(load(locale), text)[0], glyph, text)
})

test("contractions keep negative expressions intact", () => {
  for (const phrase of ["ain’t feeling good", "I am not feeling good", "I'm not feeling good"]) {
    assert.equal(glyphs(en, phrase)[0], "🤒", phrase)
  }
  for (const phrase of ["I don’t feel happy", "I am not ok today", "I'm not happy"]) {
    const results = glyphs(en, phrase)
    assert.ok(results.length > 0, phrase)
    assert.ok(!results.some(g => ["🙂", "😀", "😊", "👌", "👍"].includes(g)), phrase)
  }
  for (const phrase of ["I will not give up", "I won’t give up"]) {
    assert.ok(glyphs(en, phrase).includes("💪"), phrase)
  }
  assert.ok(!glyphs(en, "I don't want cake").includes("🍰"))
  assert.ok(!glyphs(en, "I wasn’t running").some(g => g.startsWith("🏃")))
})

test("a grammatical shortcut can also be the subject of a request", () => {
  for (const q of ["ill", "I feel ill", "I'm feeling ill"]) assert.equal(glyphs(en, q)[0], "🤒", q)
  assert.ok(glyphs(en, "my ID").includes("🪪"))
  assert.equal(glyphs(en, "I like it")[0], "👍")
  assert.equal(glyphs(en, "I feel down")[0], "😔")
  assert.ok(!glyphs(en, "I need space").includes("🚀"))
  const read = glyphs(en, "I am feeling blue today")
  assert.ok(read.includes("😔"))
  assert.ok(!read.includes("🔵"))
})

test("alternative expressions are bounded and intensifiers only drop inside a phrase", () => {
  const forms = text => phraseForms(text, en.pack.phrasings)
  assert.ok(forms("i am really tired").includes("im tired"))
  assert.match(forms("really happy").join(" "), /^$|really/)
  assert.ok(!forms("i am so").includes("i am"))
  assert.deepEqual(forms("im"), [])
  assert.deepEqual(forms("constructor __proto__"), [])
  const many = forms("i am so very happy because you are really okay right now")
  assert.equal(many.length, new Set(many).size)
  assert.ok(many.length <= 16)
  assert.deepEqual(forms("ok ".repeat(20)), [])
})

test("nearby suggestions share the intended meaning of the direct answer", () => {
  const results = en.search("a toast to you")
  assert.equal(results[0].emoji, "🥂")
  assert.ok(results.some(hit => ["🍻", "🍾"].includes(hit.emoji) && hit.via === "related"))
  assert.ok(!results.some(hit => ["🍞", "🥪", "🥖"].includes(hit.emoji)))
  assert.equal(en.search("a toast to you", {limit: 1})[0].emoji, "🥂")
})

test("negated feelings avoid the corresponding positive reading in local and casual forms", () => {
  const queries = {
    ar: "مش مبسوط", bn: "আমি খুশি নই", cs: "nejsem šťastný", de: "bin net gut gelaunt",
    en: "I don't feel happy", es: "no estoy feliz", fil: "di ako masaya", fr: "je suis plus de bonne humeur",
    hi: "main khush nhi hoon", id: "aku tidak bahagia", it: "non sono felice", ja: "嬉しくない",
    ko: "행복하지 않아", nl: "ik ben niet blij", pl: "nie jestem szczęśliwy", pt: "não estou feliz",
    ru: "я не счастлив", th: "ไม่มีความสุข", tr: "mutlu değilim", uk: "я не щасливий",
    vi: "mình khum vui", zh: "我不开心"
  }
  for (const [locale, phrase] of Object.entries(queries)) {
    const results = glyphs(load(locale), phrase)
    assert.ok(results.length, locale + " " + phrase)
    assert.ok(!results.some(g => ["😀", "🙂", "😊", "😁", "😍", "😄", "😃", "🥳"].includes(g)), phrase)
  }
})

test("a requested exclusion cannot turn into its own positive subject", () => {
  for (const [lang, text, rejected] of [
    ["en", "not a big red heart", "❤️"], ["fr", "pas de cœur rouge", "❤️"],
    ["ko", "빨간 하트 말고", "❤️"], ["ar", "من غير قلب أحمر", "❤️"],
    ["ko", "진정한 사랑이 아니야", "❤️"], ["id", "belum jatuh cinta", "💑"],
    ["id", "bukan cinta sejati", "❤️"], ["tr", "doktor değilim", "🧑‍⚕️"],
    ["fr", "je ne veux pas de café", "☕"], ["es", "no quiero café", "☕"],
    ["it", "nn voglio il caffè", "☕"], ["de", "ich trinke keinen Kaffee", "☕"],
    ["bn", "আমি কফি চাই না", "☕"], ["zh", "我不想喝咖啡", "☕"]
  ]) assert.ok(!glyphs(load(lang), text).includes(rejected), text)
})
