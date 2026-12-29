import { fileURLToPath } from "node:url"
import { stageApproved } from "./drafts.mjs"
import { locales } from "./languages.mjs"

const root = fileURLToPath(new URL("../", import.meta.url))
const [id, ...extra] = process.argv.slice(2)
if (extra.length || !/^\d+$/.test(id)) throw new Error("Usage: npm run stage -- ID")
const date = stageApproved(root + "drafts", root + "posts", Number(id), locales)
console.log("Prepared article", id, "locally for", date, "in", locales.length, "locales.")
console.log("Wait for the release time before pushing. The repository is public.")
