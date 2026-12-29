import { mkdirSync, writeFileSync } from "node:fs"
import { buildSync } from "esbuild"
import { readDrafts } from "./drafts.mjs"
import { article } from "./layout.mjs"
import { icon } from "./icons.mjs"
import { absolute, attr, folder, languages, localize, read, root } from "./site.mjs"

const lang = process.argv[2] ?? "en"
if (!Object.hasOwn(languages, lang)) throw new Error("Unknown website language")
const articles = readDrafts(root + "drafts", lang).map(({ article, ...post }) =>
  ({ ...post, ...article, path: post.slug, illustration: post.images.has("cover.webp"),
    sections: article.sections.map(s => ({ ...s, id: post.slug + "-" + s.id })) }))
const { strings, coverResults, dir } = localize(lang)
if (lang === "en") strings.blog = "All drafts"
const number = n => String(n).padStart(2, "0")
const script = buildSync({
  entryPoints: [root + "scripts/review-reader.js"], bundle: true, minify: true,
  write: false, target: "es2022", legalComments: "none"
}).outputFiles[0].text
const embedded = (bytes, type = "image/webp") => "data:" + type + ";base64," + bytes.toString("base64")
const cards = articles.map(post => {
  const first = post.images.get("cover.webp") ?? post.images.values().next().value
  const size = post.illustration ? 'width="1200" height="630"' : 'width="960" height="624"'
  return `<a href="#${post.slug}">
    ${first ? `<img ${size} alt="" src="${embedded(first)}">` : ""}
    <span>${number(post.id)}</span><strong>${attr(post.title)}</strong></a>`
}).join("")
const options = articles.map(post => `<option value="${post.slug}">${number(post.id)} · ${attr(post.title)}</option>`).join("")
const pages = articles.map(post => {
  const imageURL = file => embedded(post.images.get(file), file.endsWith(".mp4") ? "video/mp4" : "image/webp")
  const story = article({ strings, coverResults, post, articles, hub: "#", root: absolute(""), imageURL })
    .replace('href="#blog/"', 'href="#contents"')
    .replaceAll('href="../../', 'href="' + attr(absolute(folder(lang))))
  return `<div id="${post.slug}" class="draft">${story}</div>`
}).join("\n")

const output = root + "review/" + folder(lang)
mkdirSync(output, { recursive: true })
if (lang === "en") {
  const manuscript = articles.map(({ id, slug }) => read("drafts/" + slug + ".md").trim()
    .replace(/^# /, "# " + number(id) + " · ").replaceAll("](../../", "](" + absolute(""))
    .replace(/\]\(([a-z0-9-]+\.md)\)/g, "](../drafts/$1)")
    .replaceAll("](examples/", "](../drafts/examples/"))
  writeFileSync(output + "All-articles.md", manuscript.join("\n\n---\n\n") + "\n")
}
writeFileSync(output + "index.html", `<!doctype html>
<html lang="${lang}" dir="${dir}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<title>Moji Moji · Article review</title>
<style>${read("style.css")}\n${read("scripts/review.css")}</style></head>
<body class="reading">
<nav lang="en" dir="ltr" class="review-bar" aria-label="Review articles">
  <a href="#contents">Moji Moji <span>Drafts</span></a>
  <select aria-label="Choose an article"><option value="contents">All ${articles.length} drafts</option>${options}</select>
  <button type="button" aria-label="Previous article">${icon("arrow", 21)}</button>
  <button type="button" aria-label="Next article">${icon("arrow", 21)}</button>
</nav>
<main>
<section id="contents" class="section">
  <h1>${attr(strings.blogTitle)}</h1>
  <p>${attr(languages[lang])} · ${articles.length}</p>
  <div class="drafts-grid">${cards}</div>
</section>
${pages}
</main>
<script>${script}</script>
</body></html>\n`)
console.log(articles.length + " private drafts → " + output + "index.html")
