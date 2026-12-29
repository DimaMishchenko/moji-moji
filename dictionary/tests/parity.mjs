import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { copyFileSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { searchLanguages } from "../src/multilingual.mjs"
import { locales } from "../tools/entries.mjs"
import { load } from "../tools/load.mjs"
import { queries } from "./queries.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const scratch = mkdtempSync(join(tmpdir(), "emoji-swift-"))
const output = join(scratch, ".build/release")
const binary = join(output, "Verify")
let total = 0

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
