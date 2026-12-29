import { enableEmojiCopy } from "../emoji-copy.js"
import { enableGuideClips } from "../guide-clips.js"

const menu = document.querySelector(".review-bar select")
const [previous, next] = document.querySelectorAll(".review-bar button")
const pages = [...document.querySelector("main").children]

function showPage() {
  const active = pages.find(page => page.id === location.hash.slice(1)) ?? pages[0]
  for (const page of pages) page.hidden = page !== active
  menu.value = active.id
  previous.disabled = menu.selectedIndex === 0
  next.disabled = menu.selectedIndex === pages.length - 1
  const heading = active.querySelector("h1")
  document.title = heading.textContent + " · Moji Moji drafts"
  heading.tabIndex = -1
  if (document.activeElement.closest("main")) heading.focus({ preventScroll: true })
  scrollTo(0, 0)
}

for (const page of pages) enableEmojiCopy(page)
enableGuideClips(document)
menu.addEventListener("change", () => { location.hash = menu.value })
previous.addEventListener("click", () => { location.hash = pages[menu.selectedIndex - 1].id })
next.addEventListener("click", () => { location.hash = pages[menu.selectedIndex + 1].id })
addEventListener("hashchange", showPage)
showPage()
