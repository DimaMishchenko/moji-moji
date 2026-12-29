import test from "node:test"
import assert from "node:assert/strict"
import { cpSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { spawnSync } from "node:child_process"
import { gunzipSync } from "node:zlib"
import { release } from "../tools/entries.mjs"
import { EmojiDictionary } from "../src/dictionary.mjs"

function checkout(t) {
  const root = mkdtempSync(join(tmpdir(), "dictionary-build-"))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  for (const path of ["src", "licenses", "LICENSE", "NOTICE", "data", "tools", "package.json"]) {
    cpSync(new URL("../" + path, import.meta.url), join(root, path), {
      recursive: true, filter: path => !path.endsWith("/ift")
    })
  }
  const build = join(root, "build")
  mkdirSync(build)
  return { root, build }
}

const node = (cwd, ...args) => spawnSync(process.execPath, args, { cwd, encoding: "utf8" })

test("a failed multi-language build leaves the previous packs intact", t => {
  const { root, build } = checkout(t)
  const existing = join(build, "ar.json.gz")
  writeFileSync(existing, "working pack")
  const table = join(root, "data/entries/bn.tsv")
  const original = readFileSync(table, "utf8")
  writeFileSync(table, original.replace("\n😀\t", "\n😀\t|"))
  const run = () => node(root, "tools/build.mjs", "ar", "bn")
  const failure = run()
  assert.notEqual(failure.status, 0)
  assert.match(failure.stderr, /bn\.tsv:2 Invalid term/)
  assert.ok(failure.stdout.startsWith("ar " + release.entries + " names,"))
  assert.deepEqual(readdirSync(build), ["ar.json.gz"])
  assert.equal(readFileSync(existing, "utf8"), "working pack")
  writeFileSync(table, original)
  const success = run()
  assert.equal(success.status, 0, success.stderr)
  assert.deepEqual(readdirSync(build).sort(),
    ["NOTICES.txt", "ar.entries.json.gz", "ar.json.gz", "bn.entries.json.gz", "bn.json.gz", "kaomoji.json.gz"])
})

test("npm pack rejects leftover language files", t => {
  const { root, build } = checkout(t)
  writeFileSync(join(build, "zz.json.gz"), "stale")
  const result = spawnSync("npm", ["pack", "--offline", "--ignore-scripts=false", "--cache", join(root, "cache")],
    { cwd: root, encoding: "utf8" })
  assert.notEqual(result.status, 0)
  assert.match(result.stdout + result.stderr, /Unexpected language packs.*zz\.json\.gz/)
})

test("inherited titles accept regional terms and an earlier description pack cannot be mixed in", t => {
  const { root, build } = checkout(t)
  const entries = join(root, "data/entries")
  const header = readFileSync(join(entries, "en.tsv"), "utf8").split("\n")[0]
  const row = header + "\n😀\texample regional grin\n"
  const unknown = join(entries, "en-ZZ.tsv")
  writeFileSync(unknown, row)
  const invalid = node(root, "tools/build.mjs", "en")
  assert.notEqual(invalid.status, 0)
  assert.match(invalid.stderr, /Unrecognized entry locale en-ZZ/)
  rmSync(unknown)
  writeFileSync(join(entries, "en-150.tsv"), row)
  const success = node(root, "tools/build.mjs", "en")
  assert.equal(success.status, 0, success.stderr)
  const read = name => JSON.parse(gunzipSync(readFileSync(join(build, name))))
  const index = new EmojiDictionary(read("en.json.gz"), "en-150")
  assert.equal(index.region, "en-150")
  assert.equal(index.search("example regional grin")[0].emoji, "😀")
  const details = "en.entries.json.gz"
  assert.deepEqual(index.describe("😀", read(details)).regionalTerms, ["example regional grin"])
  cpSync(new URL("../build/" + details, import.meta.url), join(build, details))
  assert.throws(() => index.describe("😀", read(details)), /matching en entries/)
  const mixed = node(root, "tools/swift-pack.mjs", "--check", "en")
  assert.notEqual(mixed.status, 0)
  assert.match(mixed.stderr, /Entry pack mismatch for en/)
})
