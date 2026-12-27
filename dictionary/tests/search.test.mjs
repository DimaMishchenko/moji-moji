import test from "node:test"
import assert from "node:assert/strict"
import { EmojiDictionary, normalize } from "../src/dictionary.mjs"
import { load, loadPack } from "../tools/load.mjs"

const en = load("en")
const glyphs = (query, options) => en.search(query, options).map(hit => hit.emoji)

test("surface spelling, contractions and alphabet-specific normalization", () => {
  assert.equal(normalize("  L’été! "), "lete")
  assert.equal(normalize("TŘEŠNĚ"), "tresne")
  assert.equal(normalize("große"), "grosse")
  assert.equal(normalize("ПРИВЁТ"), "привет")
  assert.notEqual(normalize("їжа"), normalize("іжа"))
  assert.equal(normalize("Ｇｏ！　ガッツ"), "go がっつ")
  assert.notEqual(normalize("ガ"), normalize("カ"))
  assert.notEqual(normalize("ना"), normalize("न"))
  assert.notEqual(normalize("কী"), normalize("কি"))
  assert.equal(glyphs("I’M DEAD")[0], "💀")
  assert.equal(glyphs("I want to disappear")[0], "🫠")
  assert.equal(glyphs("tears_of_joy")[0], "😂")
  assert.equal(glyphs("smile").includes("😊"), true)
})

test("composition honors role, direction and explicit negation", () => {
  assert.equal(glyphs("astronaut woman")[0], "👩‍🚀")
  assert.equal(glyphs("man running to the right")[0], "🏃‍♂️‍➡️")
  assert.deepEqual(glyphs("head shaking horizontally"), ["🙂‍↔️"])
  assert.deepEqual(glyphs("red triangle pointing down"), ["🔻"])
  assert.equal(glyphs("don’t like")[0], "👎")
  assert.ok(!glyphs("not funny").includes("😂"))
  assert.ok(!glyphs("no thanks").includes("👍"))
  assert.ok(!glyphs("not happy").includes("😊"))
})

test("identity survives variation selectors and multi-person skin tones", () => {
  assert.equal(en.lookup("❤").emoji, "❤️")
  assert.equal(en.lookup("🫱🏼‍🫲🏿").base, "🤝")
  assert.equal(en.variants("👯‍♀️").length, 26)
  assert.equal(en.variants("🧑‍🤝‍🧑").length, 26)
  assert.equal(en.variants("👋🏽").length, 6)
  assert.deepEqual(en.variants("no such emoji"), [])
  assert.equal(glyphs("dark skin thumbs up")[0], "👍🏿")
  assert.equal(glyphs("thumbs up", { tone: "🏼" })[0], "👍🏼")
  assert.equal(glyphs("handshake light skin dark skin")[0], "🫱🏻‍🫲🏿")
  assert.equal(glyphs("handshake dark skin light skin")[0], "🫱🏿‍🫲🏻")
  assert.equal(glyphs("🤝")[0], "🤝")
  assert.equal(glyphs("apple", { tone: "🏿" })[0], "🍎")
  assert.equal(glyphs("medium light skin")[0], "🏼")
})

test("symbols and shorthand are distinct from their prose equivalents", () => {
  for (const [query, emoji] of [
    ["U+1F469 U+200D U+1F4BB", "👩‍💻"], ["1F60D", "😍"], [":joy:", "😂"], [":flag-fr:", "🇫🇷"],
    [":+1:", "👍"], ["+1", "👍"], ["-1", "👎"], ["1", "1️⃣"], ["*", "*️⃣"], ["#", "#️⃣"],
    ["<3", "❤️"], ["T_T", "😭"], ["?!", "⁉️"], ["09:30", "🕤"], ["23:00", "🕚"], ["0:00", "🕛"]
  ]) assert.equal(glyphs(query)[0], emoji, query)
  assert.deepEqual(glyphs("U+ffffff"), [])
})

test("typos and incomplete final words can be disabled", () => {
  assert.equal(glyphs("pizaz")[0], "🍕")
  assert.deepEqual(glyphs("pizaz", { fuzzy: false }), [])
  assert.equal(glyphs("jellyfi")[0], "🪼")
  assert.deepEqual(glyphs("jellyfi", { prefix: false, fuzzy: false }), [])
  assert.equal(glyphs("thumbs u")[0], "👍")
  assert.deepEqual(glyphs("cofee", { fuzzy: false }), [])
  assert.equal(glyphs("cofee")[0], "☕")
})

test("corrections favor adjacent swaps and repeated letters, and leave unrelated words alone", () => {
  for (const [input, expected] of [["dgo", "🐕"], ["caat", "🐈"], ["cta", "🐈"], ["cofee", "☕"]]) {
    const first = en.search(input)[0]
    assert.equal(first.emoji, expected)
    assert.equal(first.via, "correction")
    assert.equal(en.search(first.match)[0].emoji, expected)
  }
  assert.equal(en.search("jellyfi")[0].via, "prefix")
  assert.deepEqual(en.search("all of it"), [])
  for (const [input, unrelated] of [["while", "🐋"], ["could", "🥶"], ["might", "💡"], ["them", "🎢"],
    ["said", "😔"], ["fate", "😗"], ["many", "👨"], ["term", "👥"], ["rather", "👨"]]) {
    assert.ok(!glyphs(input).includes(unrelated), input)
  }
})

test("short title completions preserve literal meanings", () => {
  assert.ok(en.search("carr").some(hit => hit.emoji === "🥕" && hit.via === "prefix"))
  assert.ok(!en.search("carr", { prefix: false }).some(hit => hit.via === "prefix"))
  for (const [input, exact, tangent] of [["rabbi", "🕍", "🐇"], ["butt", "🍑", "🧈"], ["crow", "🐦‍⬛", "👑"], ["chai", "☕", "🪑"]]) {
    assert.equal(glyphs(input)[0], exact, input)
    assert.ok(!glyphs(input, { prefix: false }).includes(tangent), input)
    assert.ok(en.search(input).every(hit => hit.emoji !== tangent || hit.via === "prefix"), input)
  }
})

test("whole graphemes can be mistyped without detaching vowel signs", () => {
  for (const [tag, input, expected] of [
    ["ar", "جمججمة", "💀"], ["bn", "টিউপ", "🌷"], ["hi", "इबासेप्स", "💪"], ["ja", "っにこり笑う", "😀"],
    ["ko", "당무벌레", "🐞"], ["th", "น้หายิ้มยิงฟัน", "😀"], ["zh", "笑满得地打滚", "🤣"]
  ]) {
    const dictionary = load(tag)
    const hit = dictionary.search(input)[0]
    assert.equal(hit?.emoji, expected, input)
    assert.equal(hit.via, "correction", input)
    assert.ok(!dictionary.search(input, { fuzzy: false }).some(item => item.via === "correction"), input)
  }
})

test("unsupported, empty and unreasonably long inputs have bounded behavior", () => {
  assert.throws(() => new EmojiDictionary({ format: 2 }))
  assert.throws(() => load("../eval"))
  for (const text of [null, 0, " ", "  ", "\u200b", "the", "of the", "an", "mziqpw89", "y".repeat(513)]) {
    assert.deepEqual(en.search(text), [])
  }
  assert.deepEqual(en.search("cat", { limit: 0 }), [])
  assert.deepEqual(en.search("cat", { limit: 0.1 }), [])
  assert.equal(en.search("happy", { limit: 2 }).length, 2)
  assert.doesNotThrow(() => en.search("__proto__"))
  assert.doesNotThrow(() => en.search("constructor"))
  assert.doesNotThrow(() => en.search("toString"))
  assert.deepEqual(en.search("🫠", { maxVersion: 13 }), [])
  assert.ok(en.search("melting", { maxVersion: 13 }).every(hit => Number(hit.version) <= 13))
})

test("location names and regional spelling are searchable without masking a literal", () => {
  assert.equal(glyphs("Österreich")[0], "🇦🇹")
  assert.equal(glyphs("Deutschland")[0], "🇩🇪")
  assert.equal(glyphs("clearlynotaword").length, 0)
  assert.equal(glyphs("Phoenix")[0], "🐦‍🔥")
  assert.ok(glyphs("Phoenix").includes("🇺🇸"))
  assert.equal(load("cs-CZ").search("Mnichov")[0]?.emoji, "🇩🇪")
  assert.ok(load("ja").search("東京").some(hit => hit.emoji === "🇯🇵"))
  assert.ok(load("zh-Hant").search("紐約").some(hit => hit.emoji === "🇺🇸"))
  assert.ok(load("es-MX").search("superheroína: tono de piel claro").some(hit => hit.emoji === "🦸🏻"))
})

test("original descriptions and the evidence trail stay accessible", () => {
  const { details, sources } = loadPack("en", ".entries")
  assert.ok(details["🫠"].intent.includes("I want to disappear"))
  assert.ok(details["🙂"].usage.every(term => sources["🙂"][term]?.[0].startsWith("https://")))
  assert.ok(en.search("I want to disappear")[0].match.includes("disappear"))
})

test("the optional reference pack describes the base while preserving the requested variant", () => {
  const data = loadPack("en", ".entries")
  const variant = en.describe("👍🏿", data)
  assert.equal(variant.name, en.lookup("👍🏿").name)
  assert.equal(variant.base, "👍")
  assert.equal(variant.note, en.describe("👍", data).note)
  assert.ok(variant.note.text.length > 40)
  assert.ok(variant.note.references.some(url => url.startsWith("https://")))
  assert.ok(variant.terms.intent.length)
  assert.equal(en.describe("unknown", data), undefined)
  assert.throws(() => en.describe("👍", { ...data, revision: "earlier" }))
  assert.throws(() => en.describe("👍", { ...data, locale: "es" }))
  assert.throws(() => en.describe("👍", { ...data, unicode: "16.0" }))
  assert.throws(() => loadPack("en", "/../../other"))
})

test("a plural keyword keeps useful singular matches and respects complete names", () => {
  assert.ok(glyphs("pets").includes("🐕"))
  assert.ok(glyphs("pets").includes("🐱"))
  assert.ok(glyphs("games").includes("🎲"))
  assert.ok(glyphs("games").includes("🎮"))
  assert.ok(glyphs("snacks").includes("🍪"))
  assert.equal(glyphs("hot dogs")[0], "🌭")
  assert.equal(glyphs("books")[0], "📚")
  assert.equal(glyphs("glasses")[0], "👓")
})

test("plural senses can diverge from the singular", () => {
  assert.equal(glyphs("rights")[0], "⚖️")
  assert.ok(["🎷", "🎸"].includes(glyphs("blues")[0]))
  assert.ok(!glyphs("blues").includes("🔵"))
  assert.ok(!glyphs("crisps").includes("🍏"))
  assert.equal(glyphs("greens")[0], "🥬")
  assert.ok(glyphs("woods").includes("🌲"))
  assert.ok(glyphs("woods").includes("🌳"))
  const records = glyphs("records")
  assert.notEqual(records[0], "⏺️")
  assert.ok(records.some(item => ["📁", "📂", "🗂️", "📒", "📑", "📇", "🗃️", "🗄️"].includes(item)))
  assert.ok(records.some(item => ["🎶", "💿"].includes(item)))
})

test("visually adjacent matches leave room for distinct choices", () => {
  const group = (query, members) => glyphs(query).filter(item => members.includes(item)).length
  assert.ok(group("travel", ["🌎", "🌏", "🌍"]) <= 1)
  assert.ok(group("happy", ["😀", "😃", "😄", "😁"]) <= 2)
  assert.ok(group("money", ["💵", "💷", "💴", "💶"]) <= 1)
  assert.ok(!glyphs("dog").includes("🌭"))
  assert.ok(glyphs("cat").includes("🐈‍⬛"))
  assert.equal(glyphs("see you")[0], "👋")
  for (const query of ["pets", "happy", "travel", "arrow", "family", "drivers", "cat"]) {
    assert.equal(glyphs(query, { limit: 1 })[0], glyphs(query)[0])
  }
})

test("a preferred tone can fall back on old platforms while explicit tones are respected", () => {
  assert.equal(glyphs("handshake", { tone: "🏻🏽", maxVersion: 13 })[0], "🤝")
  assert.deepEqual(glyphs("handshake light skin medium skin", { maxVersion: 13 }), [])
})

test("incidental topics and near-identical clock faces cannot crowd out variety", () => {
  assert.ok(!glyphs("happy").includes("🎂"))
  assert.ok(glyphs("happy birthday").slice(0, 3).includes("🎂"))
  assert.equal(glyphs("time").filter(g => /[🕐-🕧]/u.test(g)).length, 1)
  assert.ok(glyphs("time").some(g => ["⌛", "⏳", "⏱️", "⏲️"].includes(g)))
  assert.ok(!glyphs("my bad").includes("🦹"))
})

test("a complete subject takes precedence over unrelated descriptions", () => {
  for (const [term, expected] of [
    ["two thumbs up", "👍"], ["thumbs up sign", "👍"], ["red heart icon", "❤️"],
    ["hot dog picture", "🌭"], ["I like bananas", "🍌"], ["big red heart", "❤️"],
    ["two black hearts", "🖤"], ["Japanese flag", "🇯🇵"], ["red triangle facing down", "🔻"]
  ]) assert.equal(glyphs(term)[0], expected, term)
  assert.ok(!glyphs("white cat").includes("🐁"))
  assert.ok(!glyphs("black cat face").includes("🐯"))
  assert.ok(!glyphs("feeling down").includes("⬇️"))
  assert.ok(!glyphs("feeling blue").includes("🔵"))
})

test("prefixes survive carrier removal and allow closer corrections", () => {
  for (const [term, expected] of [
    ["show me thumbs u", "👍"], ["I want thumbs do", "👎"], ["show me a hot do", "🌭"],
    ["hamstr", "🐹"], ["lemn", "🍋"], ["manget", "🧲"], ["trian", "🚆"]
  ]) assert.equal(glyphs(term)[0], expected, term)
  assert.ok(!glyphs("can't").includes("🍈"))
  assert.ok(!glyphs("won't").includes("🥟"))
})

test("mixed tone descriptions normalize before searching", () => {
  for (const [term, expected] of [
    ["handshake light skin and light skin", "🤝🏻"], ["handshake fair skin light skin", "🤝🏻"],
    ["handshake 🏿 fair skin", "🫱🏿‍🫲🏻"], ["thumbs up 🏿", "👍🏿"],
    ["deep skin tone", "🏿"], ["handshake 🏿🏻", "🫱🏿‍🫲🏻"]
  ]) assert.equal(glyphs(term)[0], expected, term)
  assert.equal(load("fr").search("l’oreille peau claire")[0]?.emoji, "👂🏻")
  for (const options of [{ tone: 2 }, { tone: "👎" }, { maxVersion: "17" }, { maxVersion: NaN }]) {
    assert.deepEqual(en.search("thumbs up", options), [])
  }
})

test("grammatical shortcuts respect complete phrasal verbs and notation", () => {
  assert.ok(glyphs("give up").includes("🏳️"))
  assert.ok(!glyphs("give up").includes("👏"))
  assert.equal(glyphs("give it up")[0], "👏")
  assert.equal(glyphs("#2")[0], "🥈")
  assert.equal(glyphs("2")[0], "2️⃣")
  assert.ok(load("vi").search(":))").some(hit => hit.emoji === "😂"))
})

test("missing and extra spaces preserve ordinary compounds and keep complete words intact", () => {
  for (const [text, expected] of [
    ["birthdaycake", "🎂"], ["redheart", "❤️"], ["facewithtearsofjoy", "😂"], ["smileyface", "😀"],
    ["christmastree", "🎄"], ["fingerheart", "🫰"], ["creditcard", "💳"], ["newyork", "🗽"]
  ]) {
    const row = en.search(text)[0]
    assert.equal(row?.emoji, expected, text)
    assert.equal(row?.via, "spacing", text)
    assert.ok(!en.search(text, { fuzzy: false }).some(item => item.via === "spacing"), text)
  }
  assert.ok(glyphs("foot ball").includes("⚽"))
  assert.equal(glyphs("head phones")[0], "🎧")
  assert.equal(glyphs("Basseterre")[0], "🇰🇳")
  assert.equal(glyphs("Basse-Terre")[0], "🇬🇵")
  assert.equal(load("es").search("medialuna")[0].emoji, "🥐")
  assert.ok(load("es").search("media luna").some(row => row.emoji === "🌙"))
})
