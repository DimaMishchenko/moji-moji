import { attr, read } from "./site.mjs"
import { icon } from "./icons.mjs"

const favorites = ["❤️", "😂", "🔥", "🥹", "🤝", "✨"]
const recent = ["🫠", "🤞", "🥳", "🫡", "🚀", "🫶", "🙈", "😭", "👀", "😎", "🍿", "💡"]
const smileys = ["😀", "😃", "😄", "😁", "😆", "🥹", "😅", "😂", "🤣", "🥲", "☺️", "😊"]
const onlineStickers = read("../app/Resources/Assets.xcassets/OnlineStickers.imageset/OnlineStickers.svg")
  .trim().replaceAll("#000000", "currentColor")

function tiles(glyphs) {
  return `<span class="native-grid">${glyphs.map(glyph => `<span>${glyph}</span>`).join("")}</span>`
}

function field(term, showActions = true) {
  return `<span class="native-head">
    <span class="native-field">${icon("search")}<span class="term" dir="auto">${attr(term)}</span>${icon("close")}</span>
    ${showActions ? `<span class="online-stickers">${onlineStickers}</span><span class="genmoji"></span>` : ""}
  </span>`
}

export function collection(t, lang) {
  return `<span class="capture browsing" dir="ltr" lang="${lang}" aria-hidden="true">
    ${field(t.search)}
    <span class="category-name" dir="auto">${attr(t.favorites)}</span>
    ${tiles(favorites)}
    <span class="category-name" dir="auto">${attr(t.recent)}</span>
    ${tiles(recent)}
    <span class="category-name" dir="auto">${attr(t.smileys)}</span>
    ${tiles(smileys)}
    <span class="native-categories"></span>
  </span>`
}

export function picker(side, search, empty) {
  return `<span class="capture ${side}-window" dir="ltr" aria-hidden="true">
    ${field(search.query, side === "moji")}
    ${tiles(search[side])}
    ${empty ? `<span class="native-empty" dir="auto">${attr(empty)}</span>` : ""}
    <span class="native-categories"></span>
  </span>`
}

export function panel(id, title, { searches, strings, dir }) {
  const first = searches[0]
  return `<figure class="panel ${id}">
    <figcaption dir="${dir}"><span>${attr(title)}</span></figcaption>
    ${picker(id, first, strings.empty)}
    <span class="sr-only accessible-results" dir="${dir}"><bdi>${attr(first.query)}</bdi> · <bdi>${first[id].join(" ") || attr(strings.empty)}</bdi></span>
  </figure>`
}
