import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { copyFileSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { searchLanguages } from "../src/multilingual.mjs"
import { KaomojiDictionary } from "../src/kaomoji.mjs"
import { locales } from "../tools/entries.mjs"
import { load, loadKaomojiPack } from "../tools/load.mjs"
import { queries } from "./queries.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const scratch = mkdtempSync(join(tmpdir(), "emoji-swift-"))
const output = join(scratch, ".build/release")
const binary = join(output, "Verify")
let total = 0
const pack = loadKaomojiPack()

function build() {
  const sources = join(scratch, "Sources/Verify")
  mkdirSync(sources, { recursive: true })
  copyFileSync(join(root, "tests/Parity.swift"), join(sources, "main.swift"))
  const version = readFileSync(join(root, "Package.swift"), "utf8").split("\n")[0]
  writeFileSync(join(scratch, "Package.swift"), [
    version, "import PackageDescription",
    'let package = Package(name: "Verify", platforms: [.macOS(.v13)], dependencies: [',
    '.package(name: "Dictionary", path: ' + JSON.stringify(root) + ')], targets: [',
    '.executableTarget(name: "Verify", dependencies: [.product(name: "EmojiDictionarySearch", package: "Dictionary")])])'
  ].join("\n") + "\n")
  execFileSync("swift", ["build", "-c", "release", "--package-path", scratch], { stdio: "inherit" })
  const files = readdirSync(output, { recursive: true })
  assert(files.some(file => file.endsWith("NOTICES.txt")))
  assert.deepEqual(files.filter(file => file.endsWith(".entries.edp")), [])
}

function edits(index, add) {
  const segmenter = new Intl.Segmenter(index.locale, { granularity: "grapheme" })
  for (const [id, entry] of index.entries.entries()) {
    const name = entry.name.normalize("NFC")
    add(name)
    if (entry.base !== id || entry.subgroup.endsWith("-flag")) continue
    const words = name.split(" ")
    if (words.length === 2) add(words.join(""))
    if (!/^[\p{L}\p{M}]+$/u.test(name)) continue
    const letters = Array.from(segmenter.segment(name), part => part.segment)
    if (letters.length < 4 || letters.length > 24) continue
    const point = id % (letters.length - 1)
    const start = letters.slice(0, point).join("")
    const [a, b, ...rest] = letters.slice(point)
    add(letters.slice(0, Math.ceil(letters.length * 0.6)).join(""))
    for (const change of [b, a + a + b, b + a, letters[(point + 2) % letters.length] + b]) {
      add(start + change + rest.join(""))
    }
  }
}

function verifyFaces(locale, lines) {
  const faces = new KaomojiDictionary(pack, locale)
  const samples = new Set([
    ...pack.labels[locale], "kaomoji", "顔文字 くま", "しょんぼり", "crying cat", "thumbs up", "angry tears",
    "I don’t know", "ascii smile", "smile ascii", "uwu", "ʕ•ᴥ•ʔ", "(╯°□°)╯︵ ┻━┻", "┻━", "🫠", "👍🏾",
    "🙄", "👨‍👩‍👧‍👦", "shrgu", "kaomji", "i'm feeling sleepy", "what is the emoji for a hug", "beer",
    "(つ\u3099", "o\u0300_o\u0301", "kaomoji 😂", "😂颜文字", "kaomoji :D", "ASCII :(",
    "ASCII", "ＡＳＣＩＩ", "ASCII faces", "aşçı", "aşçılar", "ASCII 🐶", "XD kaomoji",
    "ASCII CAN", "ASCII US", "ASCII ESC", "ASCII space", "ASCII art",
    "ASCII smiley face", "text smiley face", "Japanese smiley face", "old school bus", "oldschool phone",
    "ASCII ASCII", "kaomoji ASCII", "ASCII text face", "text faces ASCII", "ASCII emoji de texto",
    "ASCII face palm", "face palm ASCII", "ASCII face without mouth", "kaomoji face in clouds",
    "text face palm", "ASCII face with hearts", "kaomoji face with thermometer", "kaomoji ASCII dog",
    "ASCII dog kaomoji", "dog ASCII kaomoji", "kaomoji ASCII :)", "ASCII :) kaomoji", "ASCII😂",
    "ASCİİ", "ASCİİ dog", "ASCII\u0085dog", "ASCII\u200Bdog", "ASCII\uFEFFdog", "ASCII\u202Fdog",
    "カオモジ猫", "顔もじ猫", "猫文字脸", "猫文字臉", "caritas para copiar y pegar perro", "🐶 emoticono",
    "スマイリー", "すまいりー", "emoticono", "émoticône", "表情符号", "klasyczna buźka", "gumawa ng text face",
    "表情符號", "kaomoji-ASCII", "ASCII-dog", "dog–ASCII", "ASCII-face palm", "kaomoji: dog", "顔文字： 猫",
    "kaomoji: :dog:", "kaomoji :dog:", "kaomoji:D", "ASCII :-)", "kaomoji -ㅅ-", "ASCII emoticones y emociones",
    "gumawa ng text face kaomoji", "sad ASCII cat", "happy ascii dog", "bear emoticon face", "hug with ascii heart",
    "ASCIIfoo🙂", "kaomojiword🙂", "ASCIIfoo猫",
    "kaomoji: face palm", "kaomoji: 😔", "kaomoji: ASCII", "kaomoji:dog", "顔文字：猫", "kaomoji.dog",
    "dog (ASCII)", "世界表情符号日", "kaomoji: 世界表情符號日", "kaomoji: :)", "A.S.C.I.I. dog",
    "(ASCII)", "[ASCII] dog", "(ASCII) dog", "dog ASCII!", "ASCII art cat", "ASCII style faces cat",
    "kaomoji face down", "face down kaomoji", "kaomoji face in hands", "face in hands kaomoji",
    "ASCII Smajlík v tmavých brýlích", "ASCII Gezicht verbergen", "ASCII tot", "kaomoji tot", "kaomoji ToT",
    "Mèo cười Mặt cười ASCII", "Radosna buźka ASCII", "Thè lưỡi Mặt cười ASCII", "cat smiley ASCII",
    "classic smiley ASCII", "süßer Smiley ASCII", "Tot", "TOT", "kaomoji Tot", "ASCII Tot",
    "little halo smiley ASCII", "screaming emoji ASCII", "face slap ASCII", "kaomoji keyboard cat",
    "grumpy smiley ASCII", "ASCII grumpy smiley", "congratulations emoji ASCII", "ASCII phew emoji",
    "ASCII angry eyes emoji", "mind blown emoji ASCII", "ick emoji ASCII", "Meninju Wajah ASCII",
    "ASCII crying", "crying ASCII", "sleep ASCII", "ASCII sleep", "happy emoticon", "shy emoticon",
    "ASCII sleeping dog", "sleeping dog ASCII", "rose ASCII art", "ASCII art rose", "kaomoji umbrella",
    "umbrella kaomoji", "ASCII duck", "duck ASCII", "ASCII hug smiley", "hug smiley ASCII",
    "kaomoji : 3", "3 : kaomoji", "kaomoji : ?", "ASCII : !",
    "kaomoji ?", "! ASCII", "kaomoji /", "kaomoji: 3", "3 :kaomoji", "kaomoji:3", "kaomoji :3",
    "kaomoji:🐶", "ASCII-🐶", "kaomoji:dog:", "kaomoji::dog:", "kaomoji:(⌐■_■)", "kaomoji-_-",
    "ascii bear", "dog ASCII", "ascii table flip", "ascii ┻━", "ASCII ಠ_ಠ", "ASCII ¯\\_(ツ)_/¯", "ASCII 😂",
    "flipping someone off!", "[flipping someone off]", "what the hell!", "please flipping someone off",
    "I am so sorry", "I feel so sad", "my face when I'm so scared", "I honestly don't know",
    "I am all peopled out", "I'm all peopled out", "I cannot argue without crying", "I have got a lump in my throat",
    "tired but happy", "literally so tired rn", "I am not happy", "I am not angry", "trying to be brave",
    "ich bin gerade nervös", "hoy me siento triste", "je suis vraiment déçu", "estou me sentindo muito feliz",
    "أنا حاسس إني حزين", "나 진짜 너무 피곤해", "嬉し泣きって感じ", "我真的好想你", "我現在很緊張",
    "text faces ( ͡° ͜ʖ ͡°)", "plain text", "hat", "bat", "ask", "hát", "bắt", "aşk", "tot", "ToT",
    "I'm too shy to ask", "I am trying not to cry", "I'm trying not to laugh", "pissed off!",
    "kaom", "asci", "kaomiji", "tabke flip", "tabel flip", "table filp", "lil penguin", "let's goooo",
    "have tears in my eyes", "too much going on", "sleepy cat", "眠そうな猫", "졸린 고양이",
    "cactus", "cooking", "trash can", "posta kodu", "crying thumbs up", "angry bear", "hí hí",
    "stfu", "stfu!", "stf", "shru", "heart eyes cat", "テーブル返し", "zzz", "", "a".repeat(513)
  ])
  if (locale === "en") {
    for (const entry of faces.entries) samples.add(entry.text)
    for (const row of queries) samples.add(row.query)
    for (const marker of Object.keys(pack.markers)) {
      samples.add(marker + " 🐶")
      samples.add("face palm " + marker)
    }
  }
  function add(query, options = {}) {
    const { entries, isCatalog, isExplicit } = faces.search(query, options)
    const kaomoji = {
      texts: entries.map(entry => entry.text), isCatalog, isExplicit, unscopedQuery: faces.unscopedQuery(query)
    }
    lines.add(JSON.stringify({ query, ...options, expected: [], kaomoji }))
  }
  for (const query of samples) add(query)
  add("shru", { prefix: false })
  add("stfu", { includeSensitive: false })
  add("pissed off", { includeSensitive: false })
  add("flipping someone off", { prefix: false, includeSensitive: false })
}

function verify(tags) {
  const indexes = tags.map(load)
  const [index] = indexes
  const lines = new Set()
  const add = (query, options = {}) => {
    const expected = searchLanguages(indexes, query, options)
    lines.add(JSON.stringify({ query, ...options, expected }))
  }
  for (const row of queries) {
    if (!tags.includes(row.locale)) continue
    add(row.query)
    add([...row.query].slice(0, 3).join(""))
    add(row.query, { maxVersion: 15, prefix: false, fuzzy: false })
  }
  for (const query of [
    "🦦", "🧑‍🦯‍➡️", "U+1F680", "1f44d-1f3fc", ":+1", ":-1", ":flag_de", ":thumbsup::skin-tone-4:",
    ":o", ":o:", ":-)", ":D", "", ":flag-a", ":face_", "1", "abc", "re", "no", "help", "ty", "typo",
    "sex", "секс", "член команды", "COOL", "cool", "cof", "hear", "Wasserbü", "সেফটিপি", "18＋", "：ｃａｔ：",
    "スキーー", "向右的男性轮椅使用", "a".repeat(513), " ", "🏿", "👍🏽", "❤️", "👨‍👩‍👧‍👦", "4:30", "👁️‍🗨️"
  ]) add(query)
  for (const glyph of ["🦦", "🫶", "🧑‍💻", "⛵", "🥟", "🇬🇭", "🏳️‍🌈", "🤝", "🧑‍🦯‍➡️", "🫌"]) {
    add(index.lookup(glyph).name, { limit: 1, tone: "🏿", maxVersion: 17 })
  }
  add(index.lookup("🤝").name, { tone: "🏽🏻" })
  for (const query of [
    "cmd", "command", "comand", "U+2318", "☕︎", "©︎", "✓", "♡", "★", "☆", "♔", "Ω", "№", "℃", "°C",
    "mW", "MW", "A♠️", "[x]", "->", "bullet point", "check mark", "coche", "галочка", "黑三角", "黒三角"
  ]) add(query)
  add("star", { scope: "symbols" })
  add("star", { scope: "emoji" })
  if (tags.length === 1 && index.region === index.locale) {
    edits(index, add)
    for (const entry of index.textSymbols) {
      add(entry.name, { scope: "symbols" })
      if (index.locale === "en") add(entry.emoji)
    }
    for (const query of Object.keys(index.pack.explicit)) {
      add(query)
      add(query, { includeSensitive: false })
    }
    for (const name of Object.keys(index.pack.aliases)) add(name)
    for (const code of Object.keys(index.pack.codes)) {
      add(code)
      add(code.slice(0, -1))
    }
  }
  if (tags.length === 1 && Object.hasOwn(pack.labels, tags[0])) verifyFaces(tags[0], lines)
  const input = [...lines].join("\n") + "\n"
  const count = execFileSync(binary, tags, { input, encoding: "utf8" })
  assert.equal(Number(count), lines.size, tags.join(","))
  total += lines.size
}

try {
  build()
  for (const tag of locales) {
    verify([tag])
    if (tag !== "en" && !tag.includes("-")) {
      verify(["en", tag])
      verify([tag, "en"])
    }
  }
  verify(["en", "es", "ru"])
  verify(["en", "de", "de"])
  console.log(total, "Swift searches matched JavaScript.")
} finally {
  rmSync(scratch, { recursive: true, force: true })
}
