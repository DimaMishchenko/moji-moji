import { enableEmojiCopy } from "./emoji-copy.js"
import { enableGuideClips } from "./guide-clips.js"

enableEmojiCopy(document)
enableGuideClips(document)

const topMenus = [...document.querySelectorAll(".tools details")]
const masthead = document.querySelector(".masthead")

function updateBar() {
  masthead.classList.toggle("scrolled", scrollY > 24)
}

updateBar()
addEventListener("scroll", updateBar, { passive: true })

function closeOtherMenus(target) {
  for (const menu of topMenus) {
    if (!menu.contains(target)) menu.open = false
  }
}

document.addEventListener("click", event => {
  closeOtherMenus(event.target.closest("a") ? null : event.target)
})
document.addEventListener("focusin", event => closeOtherMenus(event.target))
document.addEventListener("keydown", event => {
  if (event.key !== "Escape") return
  const menu = topMenus.find(element => element.open)
  if (menu) {
    menu.open = false
    menu.querySelector("summary").focus()
  }
})

function currentSection() {
  return document.querySelector(".chapters a[aria-current]")?.hash || location.hash
}

function preserveSection() {
  const hash = currentSection()
  for (const link of document.querySelectorAll(".locale a")) link.hash = hash
}
preserveSection()
addEventListener("hashchange", preserveSection)

const localeMenu = document.querySelector(".locale")
localeMenu?.addEventListener("toggle", () => {
  if (!localeMenu.open) return
  preserveSection()
  const menu = localeMenu.querySelector(".menu")
  const current = menu.querySelector("[aria-current]")
  menu.scrollTop = current ? current.offsetTop - menu.clientHeight / 2 + current.offsetHeight / 2 : 0
})

const reader = document.querySelector(".reader")
const content = reader.querySelector(".reader-content")
const title = reader.querySelector("#reader-title")

async function readDocument(link, signal) {
  const local = document.getElementById("offline-" + link.dataset.document)
  if (local) return local.content.cloneNode(true)
  const response = await fetch(link.href, { signal })
  if (!response.ok) throw new Error("Document unavailable")
  const page = new DOMParser().parseFromString(await response.text(), "text/html")
  return page.querySelector("main .document-copy")
}

async function openDocument(link) {
  const request = new AbortController()
  title.textContent = link.textContent
  content.setAttribute("aria-busy", "true")
  reader.addEventListener("close", () => {
    request.abort()
    content.replaceChildren()
    link.focus({ preventScroll: true })
  }, { once: true })
  reader.showModal()
  try {
    const body = await readDocument(link, request.signal)
    if (request.signal.aborted) return
    for (const anchor of body.querySelectorAll("a[href]")) {
      anchor.href = new URL(anchor.getAttribute("href"), link.href)
    }
    content.replaceChildren(...body.childNodes)
    content.scrollTop = 0
    content.removeAttribute("aria-busy")
  } catch {
    if (!request.signal.aborted) location.assign(link.href)
  }
}

if (reader.showModal) {
  for (const link of document.querySelectorAll(".foot [data-document]")) {
    link.setAttribute("aria-haspopup", "dialog")
    link.addEventListener("click", event => {
      if (event.button || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
      event.preventDefault()
      openDocument(link)
    })
  }
  reader.addEventListener("click", event => {
    if (event.target === reader) reader.close()
  })
}

if (location.origin === "https://mojimoji.dimasike.com" && !document.querySelector("script[data-cf-beacon]")) {
  const beacon = document.createElement("script")
  beacon.type = "module"
  beacon.src = "https://static.cloudflareinsights.com/beacon.min.js"
  beacon.dataset.cfBeacon = JSON.stringify({ token: "a9d176e1f08f412f9838b56b58239768" })
  document.head.append(beacon)
}
