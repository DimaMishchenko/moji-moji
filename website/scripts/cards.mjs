import { execFileSync } from "node:child_process"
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

async function captureGreeting(page) {
  await page.addStyleTag({ content: `
    .satellites i { animation: none }
    .orbit[data-scene=main] .satellites > span:is(:nth-child(7), :nth-child(10)) { --y: 82svh !important }
  ` })
  await page.emulateMedia({ reducedMotion: "no-preference" })
  const greeting = page.locator(".greeting")
  const duration = await greeting.evaluate(async button => {
    await new Promise(resolve => requestAnimationFrame(resolve))
    button.click()
    const animations = button.getAnimations({ subtree: true })
    for (const animation of animations) animation.pause()
    return animations[0].effect.getTiming().duration
  })
  const fps = 60
  const count = Math.ceil(duration * fps / 1000)
  const frames = []
  for (let frame = 0; frame <= count; frame++) {
    await greeting.evaluate((button, time) => {
      for (const animation of button.getAnimations({ subtree: true })) animation.currentTime = time
    }, duration * frame / count)
    const poster = frame === Math.floor(count / 2)
    if (poster) {
      const visible = await greeting.locator("b").evaluate(heart =>
        heart.textContent === "❤️" && getComputedStyle(heart).opacity === "1"
      )
      if (!visible) throw new Error("Missing heart in the sharing card")
    }
    frames.push(await page.screenshot(poster ? { path: "assets/share.png" } : {}))
  }
  execFileSync("ffmpeg", [
    "-loglevel", "error", "-y", "-f", "image2pipe", "-framerate", String(fps), "-i", "-",
    "-vf", "tpad=start_mode=clone:start_duration=0.3:stop_mode=clone:stop_duration=0.6",
    "-c:v", "libx264", "-crf", "15", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "assets/share.mp4"
  ], { input: Buffer.concat(frames) })
  await page.emulateMedia({ reducedMotion: "reduce" })
}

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
    if (name === "share") await captureGreeting(page)
    else await page.screenshot({ path: "assets/" + name + ".png" })
  }
} finally {
  await browser.close()
}
