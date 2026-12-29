import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { languages, release } from "../tools/entries.mjs"
import { notices, read } from "../tools/bundle.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const scratch = mkdtempSync(join(tmpdir(), "emoji-install-"))
const env = { ...process.env, npm_config_cache: join(scratch, "cache"), npm_config_update_notifier: "false" }
const npm = (cwd, ...args) => execFileSync("npm", [...args, "--ignore-scripts", "--offline"], { cwd, env, encoding: "utf8" })

try {
  assert.equal(read("build/NOTICES.txt"), notices())
  const [archive] = JSON.parse(npm(root, "pack", "--pack-destination", scratch, "--json"))
  const files = archive.files.map(entry => entry.path)
  const packs = languages.flatMap(locale => ["build/" + locale + ".json.gz", "build/" + locale + ".entries.json.gz"])
  packs.push("build/kaomoji.json.gz")
  assert.deepEqual(files.filter(name => name.endsWith(".gz")).sort(), packs.sort())
  assert.ok(files.every(name => /^(src|licenses|build)\/|^(tools\/(load|search)\.mjs|package\.json|LICENSE|NOTICE)$/.test(name)), files)
  assert.deepEqual(files.filter(name => name.startsWith("build/") && !name.endsWith(".gz")), ["build/NOTICES.txt"])
  writeFileSync(join(scratch, "package.json"), JSON.stringify({ private: true, type: "module" }))
  npm(scratch, "install", "--no-audit", "--no-fund", "--no-save", join(scratch, archive.filename))
  const script = join(scratch, "verify.mjs")
  writeFileSync(script, read("tests/installed.mjs"))
  const result = execFileSync(process.execPath, [script, String(release.entries), ...languages], { cwd: scratch, encoding: "utf8" })
  const installed = join(scratch, "node_modules", archive.name)
  const packedNotices = readFileSync(join(installed, "build/NOTICES.txt"), "utf8")
  assert.equal(packedNotices, notices())
  console.log(result.trim(), archive.size, "bytes")
} finally {
  rmSync(scratch, { recursive: true, force: true })
}
