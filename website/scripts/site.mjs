import { existsSync, readdirSync, readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { KaomojiDictionary } from "../../dictionary/src/kaomoji.mjs"
import { load, loadKaomojiPack } from "../../dictionary/tools/load.mjs"

export const root = fileURLToPath(new URL("../", import.meta.url))
export const repo = "https://github.com/DimaMishchenko/moji-moji"
export const download = repo + "/releases/latest/download/MojiMoji.dmg"
export const introduction = "blog/introducing-moji-moji/"
export const base = new URL(process.env.SITE_URL || "https://mojimoji.dimasike.com/")
if (base.protocol !== "https:" || base.search || base.hash || base.username || base.password) {
  throw new Error("SITE_URL must be an HTTPS origin with an optional path")
}
if (!base.pathname.endsWith("/")) base.pathname += "/"

export const languages = {
  en: "English", id: "Bahasa Indonesia", cs: "Čeština", de: "Deutsch", es: "Español",
  fil: "Filipino", fr: "Français", it: "Italiano", nl: "Nederlands", pl: "Polski",
  pt: "Português", tr: "Türkçe", vi: "Tiếng Việt", ru: "Русский", uk: "Українська",
  ar: "العربية", hi: "हिन्दी", bn: "বাংলা", th: "ไทย", ko: "한국어", ja: "日本語",
  "zh-Hans": "简体中文", "zh-Hant": "繁體中文"
}

export const locales = Object.keys(languages)
export const dictionaryCodes = [...new Set(locales.map(lang => lang.split("-")[0]))]
export const hreflang = lang => lang === "fil" ? "tl" : lang
export const folder = lang => lang === "en" ? "" : lang.toLowerCase() + "/"
export const absolute = path => new URL(path, base).href
export const attr = value => String(value).replaceAll("&", "&amp;").replaceAll('"', "&quot;")
  .replaceAll("<", "&lt;").replaceAll(">", "&gt;")
export const json = value => JSON.stringify(value).replaceAll("<", "\\u003c")
export const read = path => readFileSync(root + path, "utf8")
const content = path => JSON.parse(read(path))

const posts = readdirSync(root + "posts", { withFileTypes: true })
  .filter(entry => entry.isDirectory())
  .map(({ name: slug }) => {
    const { date, cover } = content(`posts/${slug}/post.json`)
    if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug) || new Date(date).toISOString().slice(0, 10) !== date) {
      throw new Error("Invalid post slug or date in " + slug)
    }
    const translations = locales.filter(lang => existsSync(root + `posts/${slug}/${lang}.json`))
    if (!translations.includes("en")) throw new Error("Missing English article for " + slug)
    if (!["launch", "keys"].includes(cover)) throw new Error("Missing social card for " + slug)
    return { slug, date, cover, path: `blog/${slug}/`, translations }
  })
  .sort((a, b) => b.date.localeCompare(a.date) || a.slug.localeCompare(b.slug))

function results(dictionary, query, limit = 6) {
  return dictionary.search(query, { limit, scope: "emoji", includeSensitive: false })
    .filter(hit => hit.group !== "Component")
    .map(({ emoji, name }) => ({ emoji, name }))
}

let kaomojiPack

export function localize(lang) {
  const strings = content(`locales/${lang}.json`)
  const faces = new KaomojiDictionary(kaomojiPack ??= loadKaomojiPack(), lang)
  const faceCount = Math.floor(faces.entries.length / 1_000) * 1_000
  strings.kaomojiTitle = strings.kaomojiTitle.replace("{count}", faceCount.toLocaleString(lang))
  const names = new Intl.DisplayNames(lang, { type: "language" })
  const supported = dictionaryCodes.map(code => names.of(code)).sort(new Intl.Collator(lang).compare)
  strings.questions.push([strings.languageQuestion, new Intl.ListFormat(lang).format(supported)])
  strings.questions.push([strings.kaomojiQuestion, strings.kaomojiAnswer.replace("{symbol}", faces.catalogSymbol)])
  const articles = posts.filter(post => post.translations.includes(lang)).map(post => ({
    ...post,
    ...content(`posts/${post.slug}/${lang}.json`),
    formattedDate: new Intl.DateTimeFormat(lang, { dateStyle: "long", timeZone: "UTC" }).format(new Date(post.date))
  }))
  if (!articles.some(post => post.path === introduction)) throw new Error("Missing introduction in " + lang)
  const dictionary = load(lang)
  const faceExamples = strings.kaomojiQueries.map(query => {
    const [match] = results(dictionary, faces.unscopedQuery(query), 1)
    const [face] = faces.search(query, { prefix: false, includeSensitive: false }).entries
    if (!match || !face) throw new Error(`Missing ${lang} emoji or kaomoji for “${query}”`)
    return { query, emoji: match.emoji, text: face.text, name: face.name }
  })
  const searches = strings.examples.map(({ query, reply, apple }) => {
    const moji = results(dictionary, query, 60).map(hit => hit.emoji)
    if (!reply || moji.length < 3 || Math.max(apple.length, moji.length) > 20) {
      throw new Error(`Check ${lang} comparison for “${query}”`)
    }
    return { query, reply, apple, moji }
  })
  const inputExamples = [strings.typo, ":fire:", "U+1F60E"].map(query => {
    const [match] = results(dictionary, query, 1)
    if (!match) throw new Error(`Missing ${lang} result for “${query}”`)
    return { query, emoji: match.emoji }
  })
  const coverResults = results(dictionary, strings.phrase, 6).map(hit => hit.emoji)
  const sample = coverResults.slice(0, 3)
  if (sample.length !== 3) throw new Error("Missing offline example for " + lang)
  const tones = ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"].map(emoji => ({ emoji, name: dictionary.lookup(emoji).name }))
  return { lang, strings, names, articles, sample, coverResults, tones, searches, inputExamples, faceExamples,
    dir: lang === "ar" ? "rtl" : "ltr" }
}
