import { readFileSync } from "node:fs"
import { gunzipSync } from "node:zlib"
import { EmojiDictionary } from "../src/dictionary.mjs"

export function loadPack(locale, suffix = "") {
  const language = locale.toLowerCase().split(/[-_]/)[0]
  if (!/^[a-z]{2,3}$/.test(language)) throw new RangeError("Invalid locale")
  if (!["", ".entries"].includes(suffix)) throw new RangeError("Invalid pack type")
  const file = new URL("../build/" + language + suffix + ".json.gz", import.meta.url)
  try {
    return JSON.parse(gunzipSync(readFileSync(file)))
  } catch (error) {
    if (error.code !== "ENOENT") throw error
    throw new Error("Missing " + language + " pack. Run node tools/build.mjs for the available languages.")
  }
}

export function load(locale) {
  return new EmojiDictionary(loadPack(locale), locale)
}
