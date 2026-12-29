import { parseArgs } from "node:util"
import { createInterface } from "node:readline"
import { load, loadPack } from "./load.mjs"
import { searchLanguages } from "../src/multilingual.mjs"

const { values, positionals } = parseArgs({
  allowPositionals: true,
  args: process.argv.slice(2).flatMap((arg, i, args) =>
    arg === "-1" && i === args.length - 1 && !args.includes("--") ? ["--", arg] : [arg]),
  options: {
    locale: { type: "string", short: "l", default: "en" },
    scope: { type: "string", default: "all" },
    fallback: { type: "string", multiple: true, default: [] },
    limit: { type: "string", short: "n", default: "6" },
    tone: { type: "string", short: "t", default: "" },
    version: { type: "string" },
    json: { type: "boolean", short: "j" },
    explain: { type: "boolean", short: "e" },
    entry: { type: "boolean" },
    variants: { type: "boolean" },
    "no-prefix": { type: "boolean" },
    "no-fuzzy": { type: "boolean" },
    "no-sensitive": { type: "boolean" },
    help: { type: "boolean", short: "h" }
  }
})

if (values.help) {
  console.log(`node tools/search.mjs [options] [query...]
Read one query per line from stdin when the query is omitted.
  -l, --locale TAG    select a language (default en)
  --fallback TAG      add a secondary language (repeatable)
  --scope MODE        search all, emoji or symbols (default all)
  -n, --limit COUNT   show up to COUNT results (default 6)
  -t, --tone GLYPH    prefer a tone or pair, e.g. 🏽 or 🏿🏻
  --version NUMBER    restrict to this Emoji version or older
  -e, --explain       show the best evidence for each match
  --entry             show the first entry with source links
  --variants          list all tone variants of the first match
  --no-prefix         disable partial final words
  --no-fuzzy          disable spelling correction
  --no-sensitive      omit exact adult and coarse slang readings
  -j, --json          output one JSON value per query`)
  process.exit(0)
}

const limit = Number(values.limit)
if (!["all", "emoji", "symbols"].includes(values.scope)) throw new RangeError("Invalid search scope")
const maxVersion = values.version === undefined ? Infinity : Number(values.version)
if (!Number.isInteger(limit) || limit < 1 || !(maxVersion > 0) || !/^[🏻-🏿]{0,2}$/u.test(values.tone)) {
  throw new RangeError("Invalid limit, version or tone")
}
const dictionary = load(values.locale)
const languages = [dictionary, ...values.fallback.map(load)]
const detail = values.entry ? loadPack(values.locale, ".entries") : null
const options = {
  limit, maxVersion, tone: values.tone, prefix: !values["no-prefix"], fuzzy: !values["no-fuzzy"],
  includeSensitive: !values["no-sensitive"], scope: values.scope
}

function print(query) {
  const hits = languages.length > 1 ? searchLanguages(languages, query, options) : dictionary.search(query, options)
  const first = hits[0]
  if (detail) {
    const entry = first && { ...first, ...dictionary.describe(first.emoji, detail) }
    console.log(JSON.stringify(entry ?? null, null, values.json ? 0 : 2))
    return
  }
  const matches = values.variants && first
    ? dictionary.variants(first.emoji).filter(entry => Number(entry.version) <= maxVersion) : hits
  if (values.json) console.log(JSON.stringify(matches))
  else if (values.explain || values.variants) {
    for (const { emoji, name, kind, match, score, via, matchedLocale } of matches) {
      console.log([emoji, name, kind, match, score, via, matchedLocale].filter(item => item !== undefined).join("\t"))
    }
    if (!matches.length) console.log("—")
  } else console.log(matches.map(hit => hit.emoji).join(" "))
}

if (positionals.length) print(positionals.join(" "))
else {
  for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) print(line)
}
