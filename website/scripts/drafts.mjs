import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { exampleFiles } from "./examples.mjs"
import { checkEdition, checkSlug, slots } from "./publication.mjs"

const read = file => readFileSync(file, "utf8")
const json = file => JSON.parse(read(file))

function readPlan(directory) {
  const plan = json(join(directory, "plan.json"))
  if (!Array.isArray(plan) || !plan.length || plan.some(row => !Number.isSafeInteger(row.id) || row.id < 1) ||
      new Set(plan.map(row => row.id)).size !== plan.length ||
      new Set(plan.map(row => row.slug)).size !== plan.length) throw new Error("Check draft IDs and slugs")
  for (const { slug } of plan) checkSlug(slug)
  return plan
}

function readArticle(directory, plan, entry, lang, english) {
  const { slug, subject, description, copy } = entry
  const source = lang === "en" ? directory : join(directory, "translations", lang)
  const metadata = english ? json(join(source, "index.json"))[slug] : { subject, description }
  const body = read(join(source, slug + ".md")).trim().replace(/\]\(([a-z0-9-]+)\.md\)/g, (_, target) =>
    "](guide:" + guideId(plan, slug, target) + ")")
  const [lead, ...blocks] = body.split(/^## /m)
  const header = lead.trim().split(/\n\n+/)
  const showcase = header.at(-1).includes("![") ? header.pop() : undefined
  const [headline, intro, opening, ...extra] = header
  if (!headline?.startsWith("# ") || !intro || extra.length || !blocks.length || !metadata?.subject || !metadata.description) {
    throw new Error("Check the title, summary and sections of " + slug + " in " + lang)
  }
  const sections = blocks.map((block, index) => {
    const [heading, ...paragraphs] = block.trim().split(/\n\n+/)
    const id = english?.sections[index]?.id ?? heading.toLowerCase().replace(/['’]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/-$/, "")
    if (!/^[a-z]/.test(id) || !paragraphs.length) throw new Error("Check heading " + heading)
    return { id, heading, paragraphs }
  })
  if (new Set(sections.map(s => s.id)).size !== sections.length) throw new Error("Duplicate heading in " + slug)
  const article = { title: headline.slice(2), subject: metadata.subject, description: metadata.description, copy, intro, opening, showcase, sections }
  checkEdition(article, english ?? article, lang, slug)
  return article
}

function guideId(plan, current, slug) {
  const target = plan.find(row => row.slug === slug)
  if (!target || current === slug) throw new Error("Check guide link " + slug + " in " + current)
  return target.id
}

function localAsset(directory, slug, lang, file) {
  return file === "cover.webp" ? join(directory, "covers", lang, slug + ".webp") : join(directory, "translations", lang, file)
}

function readDraft(directory, plan, entry, lang = "en") {
  const { id, slug, cover = "share", related = [] } = entry
  if (!["keys", "share"].includes(cover)) throw new Error("Check the social card for " + slug)
  const english = readArticle(directory, plan, entry, "en")
  const article = lang === "en" ? english : readArticle(directory, plan, entry, lang, english)
  const images = new Map()
  for (const file of exampleFiles(article)) {
    const localized = localAsset(directory, slug, lang, file)
    images.set(file, readFileSync(existsSync(localized) ? localized : join(directory, file)))
  }
  const localized = localAsset(directory, slug, lang, "cover.webp")
  const illustration = existsSync(localized) ? localized : join(directory, "covers", slug + ".webp")
  if (existsSync(illustration)) images.set("cover.webp", readFileSync(illustration))
  return { id, slug, cover, related: related.map(link => guideId(plan, slug, link)), article, images }
}

export function readDrafts(directory, lang = "en") {
  const plan = readPlan(directory)
  return plan.map(entry => readDraft(directory, plan, entry, lang))
}

export function stageApproved(directory, destination, id, locales) {
  const plan = readPlan(directory)
  const entry = plan.find(row => row.id === id)
  if (!entry) throw new Error("Choose one approved draft ID")
  const [publishAt] = slots(entry.publishOn, 1)
  const { slug, cover, related, article, images } = readDraft(directory, plan, entry)
  const path = join(destination, slug)
  if (existsSync(path)) throw new Error("Article already exists " + slug)
  for (const other of readdirSync(destination, { withFileTypes: true })) {
    if (!other.isDirectory()) continue
    const post = json(join(destination, other.name, "post.json"))
    if (post.id === id) throw new Error("Guide ID in use " + id)
    if (post.publishAt === publishAt) throw new Error("Publication slot in use " + publishAt)
  }
  const temporary = mkdtempSync(join(directory, ".release-"))
  function write(name, data) {
    const file = join(temporary, name)
    mkdirSync(dirname(file), { recursive: true })
    writeFileSync(file, data, { flag: "wx" })
  }
  try {
    for (const [file, bytes] of images) {
      if (locales.some(lang => lang !== "en" && existsSync(localAsset(directory, slug, lang, file)))) {
        for (const lang of locales) {
          const content = lang === "en" ? bytes : readFileSync(localAsset(directory, slug, lang, file))
          write(join("media", lang, file), content)
        }
      } else {
        write(file, bytes)
      }
    }
    for (const lang of locales) {
      const edition = lang === "en" ? article : readArticle(directory, plan, entry, lang, article)
      write(lang + ".json", JSON.stringify(edition, null, 2) + "\n")
      write(join("media", lang, "share.jpg"), readFileSync(join(directory, "cards", lang, slug + ".jpg")))
    }
    const metadata = { id, approved: true, publishAt, cover, related }
    write("post.json", JSON.stringify(metadata, null, 2) + "\n")
    renameSync(temporary, path)
  } finally {
    if (existsSync(temporary)) rmSync(temporary, { recursive: true, force: true })
  }
  return publishAt
}
