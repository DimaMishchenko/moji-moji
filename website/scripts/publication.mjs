import { existsSync, readdirSync, readFileSync } from "node:fs"
import { join } from "node:path"
import { articleExamples } from "./examples.mjs"

export const timeZone = "Europe/Prague"
const offset = new Intl.DateTimeFormat("en", { timeZone, timeZoneName: "longOffset" })
const weekdays = [1, 3]

export function checkSlug(slug) {
  if (typeof slug !== "string" || !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug)) throw new Error("Invalid article slug " + slug)
}

export function slots(start, count) {
  const day = new Date(start + "T12:00:00Z")
  if (!Number.isFinite(+day) || day.toISOString().slice(0, 10) !== start || !weekdays.includes(day.getUTCDay())) {
    throw new Error("Choose a Monday or Wednesday in YYYY-MM-DD format")
  }
  return Array.from({ length: count }, () => {
    const zone = offset.formatToParts(day).find(part => part.type === "timeZoneName").value.slice(3)
    const release = new Date(day.toISOString().slice(0, 10) + "T09:17:00" + zone)
    day.setUTCDate(day.getUTCDate() + (day.getUTCDay() === 1 ? 2 : 5))
    return release.toISOString().replace(".000Z", "Z")
  })
}

function filled(value) {
  return typeof value === "string" && value.trim().length > 0
}

function guideLinks(article) {
  const paragraphs = article.sections.flatMap(section => section.paragraphs)
  const text = [article.intro, article.opening, ...paragraphs].join("\n")
  return Array.from(text.matchAll(/\]\(([^\s)]+)\)/g), match => match[1]).sort().join("\n")
}

export function checkEdition(article, english, lang, slug) {
  const fail = field => { throw new Error("Check " + field + " for " + slug + " in " + lang) }
  const translated = english.subject && lang !== "en"
  for (const key of ["title", "description", "intro", "opening", "subject", "showcase"]) {
    if (["title", "description", "intro"].includes(key) || english[key]) {
      if (!filled(article[key])) fail(key)
      if (translated && article[key].trim() === english[key].trim()) fail("untranslated " + key)
    }
  }
  if (!Array.isArray(article.sections) || !article.sections.length || article.sections.length !== english.sections.length) {
    fail("sections")
  }
  for (const [index, section] of article.sections.entries()) {
    const source = english.sections[index]
    if (section.id !== source.id || !filled(section.heading) || !Array.isArray(section.paragraphs) || !section.paragraphs.length ||
        section.paragraphs.length !== source.paragraphs.length || !section.paragraphs.every(filled)) fail(source.id)
    if (translated && section.heading.trim() === source.heading.trim()) fail("untranslated heading in " + source.id)
    if (translated && section.paragraphs.some((text, i) => text.trim() === source.paragraphs[i].trim())) fail("untranslated paragraph in " + source.id)
  }
  if (!english.subject) return
  const examples = articleExamples(article)
  if (!translated) return
  const source = articleExamples(english)
  if (examples.length !== source.length || examples.some(({ src, clip, alt }, i) =>
    src !== source[i].src || clip !== source[i].clip || alt === source[i].alt)) fail("examples")
  if (article.copy !== english.copy) fail("emoji buttons")
  if (guideLinks(article) !== guideLinks(english)) fail("links")
}

export function releasedPosts(directory, locales, now) {
  if (!Number.isFinite(now.getTime())) throw new Error("Missing publication cutoff")
  const posts = []
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue
    const slug = entry.name
    checkSlug(slug)
    const file = name => join(directory, slug, name)
    const read = name => JSON.parse(readFileSync(file(name), "utf8"))
    const { id, approved, publishAt, cover, related = [] } = read("post.json")
    if (approved !== true) continue
    const date = new Date(publishAt)
    if (!Number.isFinite(+date) || date.toISOString().replace(".000Z", "Z") !== publishAt) {
      throw new Error("Invalid publication time for " + slug)
    }
    if (date > now) continue
    const editions = Object.fromEntries(locales.map(lang => [lang, read(lang + ".json")]))
    for (const lang of locales) checkEdition(editions[lang], editions.en, lang, slug)
    if (!["launch", "keys", "share"].includes(cover)) throw new Error("Missing social card for " + slug)
    if (editions.en.subject && (!Number.isSafeInteger(id) || id < 1 || posts.some(post => post.id === id))) {
      throw new Error("Check guide ID for " + slug)
    }
    const card = Boolean(editions.en.subject)
    const illustration = existsSync(file("cover.webp")) || existsSync(file("media/en/cover.webp"))
    posts.push({ slug, id, date: publishAt, cover, card, illustration, path: `blog/${slug}/`, translations: locales, related, editions })
  }
  return posts.sort((a, b) => b.date.localeCompare(a.date) || a.slug.localeCompare(b.slug))
}
