import { readFileSync } from "node:fs"

const text = readFileSync(new URL("queries.tsv", import.meta.url), "utf8")
const [, ...lines] = text.trimEnd().split(/\r?\n/)
export const queries = lines.map(line => {
  const [locale, query, kind, preferred = "", also = ""] = line.split("\t")
  return { locale, query, kind, preferred: preferred.split(" ").filter(Boolean), also: also.split(" ").filter(Boolean) }
})
