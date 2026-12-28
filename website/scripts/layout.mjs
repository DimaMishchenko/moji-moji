import { attr, download, folder, hreflang, languages, repo } from "./site.mjs"
import { icon } from "./icons.mjs"
import { picker } from "./panels.mjs"
import { documents } from "./documents.mjs"

export function downloadActions(t) {
  return `<a class="download" href="${download}" aria-describedby="requirements" title="Apple silicon · macOS 26+">${icon("download", 21)}${attr(t.download)}</a>
    <a class="free" href="${repo}">${attr(t.free)}</a>`
}

function header({ lang, strings: t, names, root, hub, path, translations }) {
  const links = [
    [hub + "#compare", t.compare],
    [hub + "#shortcut", t.shortcut],
    [hub + "#ai", t.ai],
    [hub + "#languages", t.languageNav],
    [hub + "#features", t.features],
    [hub + "#faq", t.faq]
  ].map(([href, title]) => `<a href="${href}">${attr(title)}</a>`).join("")
  const options = translations.map(code =>
    `<a lang="${code}" hreflang="${hreflang(code)}" dir="auto" title="${attr(names.of(code))}" href="${root}${folder(code)}${path}"${lang === code ? ' aria-current="page"' : ""}>
      ${languages[code]}${lang === code ? icon("check", 16) : ""}</a>`
  ).join("")
  const brand = `<a class="brand" dir="ltr" href="${hub}"><img width="36" height="36" src="${root}assets/studio/icon.webp" alt="">Moji Moji</a>`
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

function artwork(cover, { strings: t, coverResults }) {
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
    ${artwork(post.cover, page)}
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

export function article(page) {
  const { strings: t, hub, articles, post } = page
  const next = articles.find(item => item.slug !== post.slug)
  return `<article class="story section">
    <header class="story-heading">
      <div>
        <a class="text-link back" href="${hub}blog/">${icon("arrow", 17)} ${attr(t.blog)}</a>
        <h1>${attr(post.title)}</h1>
        <div class="byline">
          <a rel="author" href="${repo}" dir="ltr">Moji Moji</a>
          <time datetime="${post.date}">${attr(post.formattedDate)}</time>
        </div>
      </div>
      ${artwork(post.cover, page)}
    </header>
    <p class="summary">${attr(post.intro)}</p>
    ${post.opening ? `<p>${attr(post.opening)}</p>` : ""}
    ${post.sections.map(({ id, heading, paragraphs, demo }) => `<section id="${attr(id)}">
      <h2 id="${attr(id)}-title">${attr(heading)}</h2>
      ${paragraphs.map(text => `<p>${attr(text)}</p>`).join("")}
      ${demo === "comparison" ? comparisonTable(page) : ""}
    </section>`).join("")}
    ${next ? `<aside><h2>${attr(t.related)}</h2><a href="${hub}${next.path}">${attr(next.title)} ${icon("arrow")}</a></aside>` : ""}
  </article>`
}

function footer({ strings: t, root, hub, lang }) {
  return `<footer id="get">
    <div class="end">
      <a class="wordmark" href="${hub}#main" dir="ltr"><img width="74" height="74" alt="" loading="lazy" src="${root}assets/studio/icon.webp">Moji Moji</a>
      <p>${attr(t.hero.join(["ja", "zh-Hans", "zh-Hant", "th"].includes(lang) ? "" : " "))}</p>
      <div class="closing-actions">${downloadActions(t)}</div>
      <bdi id="requirements" dir="ltr">Apple silicon · macOS 26+</bdi>
    </div>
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
