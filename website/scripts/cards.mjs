import { chromium } from "playwright"
import { address, visit } from "../tests/browser.mjs"

const layouts = [
  ["share", "main", ".intro"],
  ["launch", "main", ".intro"],
  ["keys", "shortcut", ".shortcut"]
]
const style = `
  body { margin: 0; overflow: hidden; isolation: isolate; height: 630px; text-align: center }
  .scene { padding: 0; height: 630px; min-height: 0 }
  .actions, .launch h1, .shortcut .line { display: none }
  .orbit .satellites { mask-image: none }
  .orbit[data-scene=main] .satellites > span:nth-child(7) { --x: 86vw !important; --y: 76svh !important }
  .orbit[data-scene=main] .satellites > span:nth-child(10) { --x: 18vw !important; --y: 76svh !important }
  .launch #headline { font-size: 134px }
  .launch .app-icon { width: 144px; margin-bottom: 36px }
  .launch:has(.lesson) .app-icon { width: 105px; margin-bottom: 20px }
  .launch:has(.lesson) #headline { font-size: 119px }
  .launch .lesson { margin-top: 40px }
  .launch .keycaps { font-size: 129px; transform: rotate(-4deg) }
  .launch kbd span { align-items: center; justify-content: center }
  .launch kbd b, .launch .space small { font-size: .365em }
  .launch kbd:not(.space) small { display: none }
  .launch .space small { translate: 0 -.27em }
  .launch .lesson .keycaps .space span { justify-content: center }
  .practice { padding: 0 }
  .practice h2 { font-size: 72px }
  .shortcut .lesson { margin: 65px 0 0 }
  .shortcut .keycaps { font-size: 174px; transform: rotate(-5deg) }
  .shortcut .space span { transform: translateY(.065em) }
  .shortcut .brand { justify-content: center; display: flex; margin: 0 auto 30px; gap: 14px; font-size: 37px }
  .shortcut .brand img { width: 54px }
`

const browser = await chromium.launch()
try {
  const { page, errors } = await visit(browser, {
    viewport: { width: 1200, height: 630 }, colorScheme: "light", reducedMotion: "reduce"
  })
  for (const [name, chapter, selector] of layouts) {
    await page.goto(address + "?card=" + name + "#" + chapter)
    await page.locator(`.orbit[data-scene="${chapter}"]`).waitFor()
    await page.addStyleTag({ content: style })
    await page.evaluate(async ([selector, name]) => {
      const scene = document.querySelector(selector)
      if (name === "launch") {
        const keys = document.querySelector(".lesson")
        keys.querySelector(".line").remove()
        keys.querySelector(".space small").textContent = "␣"
        scene.querySelector(".launch").append(keys)
      }
      const title = scene.querySelector("#shortcut-title")
      if (title) title.before(document.querySelector(".brand"))
      document.body.replaceChildren(document.querySelector(".orbit").cloneNode(true), scene)
      await document.fonts.ready
      await new Promise(resolve => requestAnimationFrame(resolve))
      await Promise.all([...document.images].filter(el => el.hasAttribute("src")).map(el => el.decode()))
    }, [selector, name])
    await page.waitForLoadState("networkidle")
    if (errors.length) throw new Error(errors.join("\n"))
    await page.screenshot({ path: "assets/" + name + ".png" })
  }
} finally {
  await browser.close()
}
