import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { gunzipSync } from "node:zlib"
import { EmojiDictionary } from "emoji-dictionary"
import { KaomojiDictionary } from "emoji-dictionary/kaomoji"
import { load, loadKaomoji, loadPack } from "emoji-dictionary/node"
import { searchLanguages } from "emoji-dictionary/multilingual"

const [count, ...locales] = process.argv.slice(2)
const en = load("en")
const read = name => readFileSync(new URL(import.meta.resolve("emoji-dictionary/" + name)))
assert.ok(read("notices").toString().includes("World Wide Web Consortium"))
assert.ok(read("notices").toString().includes("Kaomojiya"))
const faces = loadKaomoji("ja")
assert.ok(faces instanceof KaomojiDictionary)
assert.equal(faces.search("ちゃぶ台返し").entries[0].meaning, "flip")
const packed = new KaomojiDictionary(JSON.parse(gunzipSync(read("packs/kaomoji.json.gz"))))
assert.equal(packed.search("idk").entries[0].meaning, "shrug")
for (const tag of locales) {
  const language = load(tag)
  const data = loadPack(tag, ".entries")
  assert.ok(language instanceof EmojiDictionary)
  assert.equal(language.entries.length, Number(count))
  assert.equal(language.textSymbols.length, 1101)
  assert.equal(language.describe("⌘", data).name, language.lookupSymbol("⌘").name)
  assert.equal(language.search("cmd", { scope: "symbols" })[0].emoji, "⌘")
  assert.equal(language.describe("👋🏾", data).base, "👋")
  assert.equal(language.search(language.lookup("🦦").name)[0].emoji, "🦦")
}
const traditional = new EmojiDictionary(JSON.parse(gunzipSync(read("packs/zh.json.gz"))), "zh-HK")
assert.equal(traditional.region, "zh-Hant-HK")
assert.equal(traditional.search("點贊")[0].emoji, "👍")
assert.equal(en.search("I feel ill")[0].emoji, "🤒")
assert.equal(searchLanguages([en, load("es")], "feliz navid")[0].emoji, "🎄")
assert.equal(searchLanguages([en, load("ru")], "серд")[0].matchedLocale, "ru")
assert.equal(en.search(":-1")[0].emoji, "👎")
assert.ok(en.search("hear").some(hit => hit.emoji === "❤️"))
assert.deepEqual(en.search("horny", { includeSensitive: false }), [])
console.log("Installed and searched", locales.length, "languages from the offline package.")
