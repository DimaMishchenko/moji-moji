import MarkdownIt from "markdown-it"
import { attr, download, folder, hreflang, languages, repo } from "./site.mjs"
import { icon } from "./icons.mjs"
import { picker } from "./panels.mjs"
import { examples } from "./examples.mjs"
import { documents } from "./documents.mjs"

export function downloadActions(t) {
  return `<a class="download" href="${download}" aria-describedby="requirements" title="Apple silicon · macOS 26+">${icon("download", 21)}${attr(t.download)}</a>
    <a class="free" href="${repo}">${attr(t.free)}</a>`
}

function header({ lang, strings: t, names, root, hub, path, translations }) {
  const links = [
    [hub + "#compare", t.compare],
    [hub + "#shortcut", t.shortcut],
    [hub + "#languages", t.languageNav],
    [hub + "#reactions", t.reactionsNav],
    [hub + "#ai", t.ai],
    [hub + "#features", t.features],
    [hub + "#faq", t.faq]
  ].map(([href, title]) => `<a href="${href}">${attr(title)}</a>`).join("")
  const options = translations.map(code =>
    `<a lang="${code}" hreflang="${hreflang(code)}" dir="auto" title="${attr(names.of(code))}" href="${root}${folder(code)}${path}"${lang === code ? ' aria-current="page"' : ""}>
      ${languages[code]}${lang === code ? icon("check", 16) : ""}</a>`
  ).join("")
  const brand = `<a class="brand" dir="ltr" href="${hub}"><img width="36" height="36" src="${root}assets/studio/icon.webp" alt="">Moji Moji <span class="beta" lang="en">Beta</span></a>`
  return `<a class="skip" href="#main">${attr(t.skip)}</a>
  <header class="masthead">
    <div class="bar">
      ${brand}
      <nav class="full-nav" aria-label="${attr(t.menu)}">${links}</nav>
      <div class="tools">
        ${translations.length > 1 ? `<details class="locale">
          <summary aria-label="${attr(t.language)} · ${languages[lang]}">
            ${icon("globe", 19)}<span>${languages[lang]}</span>${icon("down", 13)}
          </summary>
          <div class="menu glass">
            ${options}
          </div>
        </details>` : ""}
        <a class="github" href="${repo}" aria-label="GitHub" dir="ltr">${icon("github", 20)}<span>GitHub</span></a>
        <details class="compact-nav">
          <summary aria-label="${attr(t.menu)}">${icon("menu", 24)}</summary>
          <nav class="menu glass">${links}</nav>
        </details>
      </div>
    </div>
  </header>`
}

export function keyboard(label) {
  return `<div class="keycaps" dir="ltr" role="img" aria-label="${attr(label)}">
    <kbd><span><b>⌃</b><small>control</small></span></kbd>
    <kbd><span><b>⌘</b><small>command</small></span></kbd>
    <kbd class="space"><span><small>space</small></span></kbd>
  </div>`
}

function artwork({ cover, illustration, path }, { strings: t, coverResults, hub, imageURL, post }) {
  if (illustration) {
    const src = imageURL ? imageURL("cover.webp") : hub + path + "cover.webp"
    return `<img class="cover illustration" width="1200" height="630" src="${attr(src)}" alt=""${post ? "" : ' loading="lazy"'}>`
  }
  const keys = cover === "keys"
  return `<div class="cover ${keys ? "keyboard" : "picker-cover"}" dir="ltr" aria-hidden="true">
    <div class="tracks"></div>
    ${keys ? keyboard(t.shortcutKeys) : picker("moji", { query: t.phrase, moji: coverResults })}
    <span class="motif">${keys ? "👇" : coverResults[0]}</span>
    <span class="glint">✨</span>
  </div>`
}

function postCard(post, page) {
  return `<a class="post-card" href="${page.hub}${post.path}">
    ${artwork(post, page)}
    <div class="post-summary">
      <time datetime="${post.date}">${attr(post.formattedDate)}</time>
      <h2>${attr(post.title)} ${icon("arrow", 24)}</h2>
      <p>${attr(post.description)}</p>
    </div>
  </a>`
}

export function blog(page) {
  const { strings: t, articles } = page
  return `<section class="blog section">
    <h1>${attr(t.blogTitle)}</h1>
    <p class="lead">${attr(t.blogDescription)}</p>
    <div class="post-list">${articles.map(post => postCard(post, page)).join("")}</div>
  </section>`
}

function comparisonTable({ strings: t, searches }) {
  const cell = glyphs => glyphs.length
    ? `<span dir="ltr">${glyphs.slice(0, 3).map(glyph => `<b>${glyph}</b>`).join("")}</span>`
    : attr(t.empty)
  return `<table aria-labelledby="comparison-title">
    <thead><tr><th scope="col">${attr(t.search)}</th><th scope="col">${attr(t.apple)}</th><th scope="col">Moji Moji</th></tr></thead>
    <tbody>${searches.map(({ query, apple, moji }) => `<tr>
      <th scope="row"><bdi>${attr(query)}</bdi></th><td>${cell(apple)}</td><td>${cell(moji)}</td>
    </tr>`).join("")}</tbody>
  </table>`
}

const markdown = new MarkdownIt().disable(["image", "heading", "lheading", "fence", "code", "hr"])

markdown.renderer.rules.link_open = (tokens, index, options, env, renderer) => {
  const link = tokens[index]
  if (link.attrGet("href") !== download) return renderer.renderToken(tokens, index, options)
  link.attrSet("class", "download")
  return renderer.renderToken(tokens, index, options) + icon("download")
}

function guideExamples(images, name, { imageURL = file => file, strings: { guide } }, leading = false) {
  const choices = images.map(({ alt, src, label, clip }, index) => {
    const id = attr(name + "-" + index)
    const priority = leading && index === 0 ? "high" : "low"
    const image = `<img id="${id}-image" width="960" height="624" src="${attr(imageURL(src))}" alt="${attr(alt)}" fetchpriority="${priority}">`
    const video = clip && imageURL(clip)
    const file = video?.startsWith("data:") ? ` download="${attr(clip.split("/").at(-1))}"` : ""
    const frame = video ? `<div class="guide-clip">${image}
      <a href="${attr(video)}"${file} aria-label="${attr(guide.play)} · ${attr(label)}"
        data-pause="${attr(guide.pause)}" data-resume="${attr(guide.resume)}">${icon("play", 15)} ${attr(guide.play)}</a></div>` : image
    if (images.length === 1) return frame
    return `<input class="sr-only" type="radio" name="${attr(name)}" id="${id}" aria-describedby="${id}-image"${index ? "" : " checked"}>
      <label for="${id}" dir="auto">${attr(label)}</label>${frame}`
  })
  return `<figure class="guide-examples" aria-label="Moji Moji">${choices.join("")}</figure>`
}

function guideLinks(text, { articles, hub, root }) {
  return text.replace(/\[([^\[\]]+)\]\(guide:(\d+)\)/g, (_, label, id) => {
    const target = articles.find(item => item.id === Number(id))
    return target ? "[" + label + "](" + hub + target.path + ")" : label
  }).replace(/\]\(\.\.\/\.\.\/(help|privacy|terms|licenses)\/\)/g, "](" + root + "$1/)")
}

function guideText(text, id, page) {
  const tokens = markdown.parse(guideLinks(text, page), {})
  let column = 0
  for (const token of tokens) {
    if (token.type === "table_open") {
      token.attrSet("aria-labelledby", id + "-title")
      if (page.post.copy) {
        token.attrSet("class", "copy-table")
        for (const key of ["hint", "copy", "copied", "select"]) token.attrSet("data-" + key, page.strings.guide[key])
      }
    }
    if (token.type === "th_open") token.attrSet("scope", "col")
    if (token.type === "tr_open") column = 0
    if (token.type === "td_open" && ++column === 1) {
      token.tag = "th"
      token.attrSet("scope", "row")
    }
    if (token.type === "td_close" && column === 1) token.tag = "th"
  }
  return markdown.renderer.render(tokens, markdown.options, {})
}

function guideSection(paragraphs, id, page) {
  return paragraphs.map((text, index) => {
    const images = examples(text)
    return images.length ? guideExamples(images, id + "-example-" + index, page) : guideText(text, id, page)
  }).join("")
}

export function article(page) {
  const { strings: t, hub, articles, post } = page
  const inline = text => post.subject ? markdown.renderInline(guideLinks(text, page)) : attr(text)
  const summary = '<p class="summary">' + inline(post.intro) + '</p>'
  const related = post.related.map(id => articles.find(item => item.id === id && item !== post)).filter(Boolean)
  if (!related.length) {
    const next = articles.find(item => item.slug !== post.slug)
    if (next) related.push(next)
  }
  return `<article class="story section${post.subject ? " guide" : ""}">
    <header class="story-heading">
      <div>
        <a class="text-link back" href="${hub}blog/">${icon("arrow", 17)} ${attr(t.blog)}</a>
        <h1>${attr(post.title)}</h1>
        ${post.subject ? summary : ""}
        <div class="byline">
          <a rel="author" href="${repo}" dir="ltr">Moji Moji</a>
          ${post.date ? `<time datetime="${post.date}">${attr(post.formattedDate)}</time>` : `<span>Draft ${post.id}</span>`}
        </div>
      </div>
      ${post.showcase ? guideExamples(examples(post.showcase), post.slug + "-showcase", page, true) : artwork(post, page)}
    </header>
    ${post.subject ? "" : summary}
    ${post.opening ? `<p>${inline(post.opening)}</p>` : ""}
    ${post.sections.map(({ id, heading, paragraphs, demo }) => `<section id="${attr(id)}">
      <h2 id="${attr(id)}-title">${attr(heading)}</h2>
      ${post.subject ? guideSection(paragraphs, id, page) : paragraphs.map(text => `<p>${attr(text)}</p>`).join("")}
      ${demo === "comparison" ? comparisonTable(page) : ""}
    </section>`).join("")}
    ${related.length ? `<aside><h2>${attr(t.related)}</h2>${related.map(item =>
      `<a href="${hub}${item.path}">${attr(item.title)} ${icon("arrow")}</a>`).join("")}</aside>` : ""}
  </article>`
}

function footer({ strings: t, root, hub, lang, post, path }) {
  const pitch = post?.subject ? "" : `<div class="end">
      <a class="wordmark" href="${hub}#main" dir="ltr"><img width="74" height="74" alt="" loading="lazy" src="${root}assets/studio/icon.webp">Moji Moji</a>
      <p>${attr(t.hero.join(["ja", "zh-Hans", "zh-Hant", "th"].includes(lang) ? "" : " "))}</p>
      <div class="closing-actions">${downloadActions(t)}</div>
      <bdi id="requirements" dir="ltr"${path?.startsWith("blog/") ? ' class="sr-only"' : ""}>Apple silicon · macOS 26+</bdi>
    </div>`
  return `<footer id="get">
    ${pitch}
    <div class="foot">
      <a dir="ltr" href="${hub}">© 2026 Moji Moji</a>
      <a href="${hub}blog/">${attr(t.blog)}</a>
      <a href="${hub}#faq">${attr(t.faq)}</a>
      ${documents.map(doc => `<a href="${root}${doc.path}" data-document="${doc.id}" hreflang="en">${attr(t[doc.label])}</a>`).join("\n      ")}
      <a href="${repo}">${attr(t.source)}</a>
    </div>
  </footer>
  <dialog class="reader" aria-labelledby="reader-title">
    <div class="reader-panel">
      <div class="reader-bar">
        <img src="${root}assets/studio/icon.webp" alt="" width="34" height="34">
        <h2 id="reader-title"></h2>
        <form method="dialog"><button autofocus aria-label="${attr(t.close)}">${icon("close", 19)}</button></form>
      </div>
      <div class="reader-content document-copy" role="region" aria-labelledby="reader-title" tabindex="0" lang="en" dir="ltr"></div>
    </div>
  </dialog>`
}

export function layout(page, head, body) {
  const { lang, dir, root, path } = page
  return `<!doctype html>
<html${path ? "" : ' class="home"'} lang="${lang}" dir="${dir}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="dark">
  <meta name="theme-color" content="#08080b">
  ${head}
  <link rel="icon" href="${root}assets/favicon.png" type="image/png">
  <link rel="apple-touch-icon" href="${root}assets/moji-moji.png">
  <link rel="stylesheet" href="${root}style.css">
  <script defer src="${root}site.js"></script>${path ? "" : `
  <script defer src="${root}motion.js"></script>`}
</head>
<body${path ? ' class="reading"' : ""}>
  ${header(page)}
  <main id="main">${path ? `<div class="reading-orbit" aria-hidden="true">
    <div class="tracks"></div><span>🪩</span><span>🦋</span><span>🫠</span><span>✌️</span>
  </div>` : ""}${body}</main>
  ${footer(page)}
</body>
</html>
`
}
