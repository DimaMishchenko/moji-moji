import { attr, dictionaryCodes, json, languages, read } from "./site.mjs"
import { icon } from "./icons.mjs"
import { downloadActions, keyboard } from "./layout.mjs"
import { collection, panel, picker } from "./panels.mjs"
import { reactions } from "./reactions.mjs"
import { orbitMarkup } from "../orbit.js"

const template = read("scripts/home.html")
const brand = read("assets/chatgpt.svg")
const openai = `<svg aria-hidden="true" viewBox="0 0 21 21"><path d="${brand.match(/ d="([^"]+)"/)[1]}"/></svg>`
const anthropic = `<svg aria-hidden="true" viewBox="0 0 24 24">
  <path fill-rule="evenodd" d="M17.304 3.541h-3.672l6.696 16.918H24zM6.696 3.541 0 20.459h3.744l1.37-3.553h7.005l1.369 3.553h3.744L10.536 3.541zM6.325 13.764l2.291-5.945 2.292 5.945z"/>
</svg>`

function languageGallery({ lang, names }, editions) {
  const preferred = lang.split("-")[0]
  const index = dictionaryCodes.indexOf(preferred)
  const left = dictionaryCodes.at(index - 1)
  const right = dictionaryCodes[(index + 1) % dictionaryCodes.length]
  const buttons = []
  const cards = []
  for (const code of dictionaryCodes) {
    const locale = code === "zh" ? (lang === "zh-Hant" ? lang : "zh-Hans") : code
    const { strings: t, sample, dir } = editions.find(edition => edition.lang === locale)
    const name = code === "zh" ? "中文" : languages[locale]
    const slot = code === preferred ? "center" : code === left ? "left" : code === right ? "right" : ""
    buttons.push(`<button type="button" lang="${locale}" dir="${dir}" title="${attr(names.of(code))}"
      aria-pressed="${code === preferred}" disabled>${name}</button>`)
    cards.push(`<figure class="phrase-card" lang="${locale}" dir="${dir}" data-slot="${slot}"${slot ? "" : " hidden"}>
      <figcaption>${name}</figcaption>
      <b>${attr(t.phrase)}</b>
      <span dir="ltr">${sample.join(" ")}</span>
      <button type="button" aria-label="${attr(name)}" disabled></button>
    </figure>`)
  }
  return { phrases: cards.join(""), languageList: buttons.join("") }
}

export function home(page, editions) {
  const { strings: t, tones, root, lang, searches, inputExamples } = page
  const slots = {
    ...Object.fromEntries(Object.entries(t).map(([name, value]) => [name, attr(value)])),
    ...languageGallery(page, editions),
    openai, anthropic,
    orbit: orbitMarkup(),
    appIcon: root + "assets/studio/icon.webp",
    keyboard: keyboard(t.shortcutKeys),
    playback: `<button type="button" class="playback" aria-label="${attr(t.pause)}" data-pause="${attr(t.pause)}" data-play="${attr(t.play)}" hidden>
      ${icon("pause", 14)}${icon("play", 16)}
    </button>`,
    arrowIcon: icon("arrow", 18),
    actions: downloadActions(t),
    loops: reactions.map(({ gif, gifStill, sticker, stickerStill }) =>
      `<div><img loading="lazy" decoding="async" alt="" src="${root}${gifStill}"
        data-gif="${root}${gif}" data-gif-still="${root}${gifStill}"
        data-sticker="${root}${sticker}" data-sticker-still="${root}${stickerStill}"></div>`).join(""),
    faceExamples: page.faceExamples.map(({ query, text, name }) =>
      `<div><dt>${icon("search")}<bdi>${attr(query)}</bdi></dt>
        <dd><bdi dir="ltr" role="img" aria-label="${attr(name)}">${attr(text)}</bdi></dd></div>`).join(""),
    formats: inputExamples.map(({ query, emoji }) =>
      `<div><dt dir="auto">${attr(query)}</dt><dd>${emoji}</dd></div>`).join(""),
    suggestions: page.sample.map(emoji => `<span>${emoji}</span>`).join(""),
    window: picker("moji", searches[0]),
    collection: collection(t, lang),
    reply: attr(searches[0].reply),
    answer: searches[0].moji[0],
    searchData: json(searches),
    panels: panel("apple", t.apple, page) + panel("moji", "Moji Moji", page),
    queries: searches.map(({ query }, i) =>
      `<button tabindex="0" aria-pressed="${i === 0}">${attr(query)}</button>`).join(""),
    tones: tones.map(({ emoji, name }, index) =>
      `<button aria-pressed="${index === 0}" aria-label="${attr(name)}">${emoji}</button>`).join(""),
    questions: t.questions.map(([question, answer], i) => `<details id="faq-${i + 1}">
      <summary>${attr(question)}${icon("plus", 22)}</summary><p>${attr(answer)}</p></details>`).join("\n")
  }
  return template.replace(/{{(\w+)}}/g, (_, key) => {
    if (!(key in slots)) throw new Error("Missing homepage value " + key)
    return slots[key]
  })
}
