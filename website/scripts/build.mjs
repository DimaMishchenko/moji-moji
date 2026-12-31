import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { dirname } from "node:path"
import { buildSync } from "esbuild"
import { absolute, attr, folder, locales, localize, root } from "./site.mjs"
import { documentPage, documents, notices } from "./documents.mjs"
import { exampleFiles } from "./examples.mjs"
import { home } from "./home.mjs"
import { reactions } from "./reactions.mjs"
import { article, blog, layout } from "./layout.mjs"
import { feed, head, sitemap } from "./search.mjs"

const out = root + "build/"
const paths = []
const editions = locales.map(localize)
const covers = editions.flatMap(edition => edition.articles.map(post => post.cover))

function write(path, data) {
  mkdirSync(dirname(out + path), { recursive: true })
  writeFileSync(out + path, data)
}

function render(locale, path, body, { post, document } = {}) {
  const route = folder(locale.lang) + path
  const page = {
    ...locale, path, post, document,
    root: "../".repeat(route.split("/").length - 1) || "./",
    hub: "../".repeat(path.split("/").length - 1) || "./",
    translations: document ? ["en"] : post?.translations || locales
  }
  write(route + "index.html", layout(page, head(page), body(page)))
  if (post?.subject) {
    const source = root + "posts/" + post.slug + "/"
    const files = exampleFiles(post)
    if (post.illustration) files.add("cover.webp")
    for (const file of files) {
      const prefix = existsSync(source + file) ? source : source + "media/" + locale.lang + "/"
      write(route + file, readFileSync(prefix + file))
    }
    write(route + "share.jpg", readFileSync(source + "media/" + locale.lang + "/share.jpg"))
  }
  paths.push(route)
}

rmSync(out, { recursive: true, force: true })
mkdirSync(out)
mkdirSync(out + "assets/studio", { recursive: true })
for (const pair of reactions) {
  for (const path of Object.values(pair)) write(path, readFileSync(root + path))
}
for (const file of ["icon.webp", "categories.webp", "genmoji.png"]) {
  copyFileSync(root + "assets/studio/" + file, out + "assets/studio/" + file)
}
for (const name of new Set(["favicon", "moji-moji", "share", ...covers])) {
  copyFileSync(root + "assets/" + name + ".png", out + "assets/" + name + ".png")
}
copyFileSync(root + "assets/share.mp4", out + "assets/share.mp4")
write("notices.txt", notices)
const googleVerification = "google2e9659051dd31ae9.html"
copyFileSync(root + "assets/" + googleVerification, out + googleVerification)

const english = editions.find(edition => edition.lang === "en")
for (const document of documents) render(english, document.path, documentPage, { document })

for (const locale of editions) {
  const { lang } = locale
  render(locale, "", page => home(page, editions))
  render(locale, "blog/", blog)
  for (const post of locale.articles) render(locale, post.path, article, { post })
  write(folder(lang) + "blog/feed.xml", feed(locale))
}
const bundle = { platform: "browser", target: "es2022", minify: true, charset: "utf8", legalComments: "none" }
buildSync({ ...bundle, entryPoints: [root + "style.css"], outdir: out })
buildSync({ ...bundle, bundle: true, entryPoints: [root + "site.js", root + "motion.js"], outdir: out })
write("sitemap.xml", sitemap(paths))
write("robots.txt", `User-agent: *\nAllow: /\nSitemap: ${absolute("sitemap.xml")}\n`)
write(".nojekyll", "")
write("404.html", `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>404 · Moji Moji</title><meta name="robots" content="noindex">
<link rel="stylesheet" href="${attr(absolute("style.css"))}"></head>
<body class="lost"><main><h1>404</h1>
<a class="download" href="${attr(absolute(""))}">Moji Moji</a></main></body></html>\n`)
console.log(`${paths.length} pages in ${locales.length} locales → website/build/`)
