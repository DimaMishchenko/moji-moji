import { test } from "node:test"
import assert from "node:assert/strict"
import axe from "axe-core"
import { enableEmojiCopy } from "../emoji-copy.js"
import { enableGuideClips } from "../guide-clips.js"
import { article } from "../scripts/layout.mjs"
import { address, engines, visit } from "./browser.mjs"
import { introduction, download, folder, locales, localize, repo } from "../scripts/site.mjs"

const { strings: english, searches } = localize("en")
const mobile = { width: 375, height: 812 }
const desktop = { width: 1366, height: 850 }
const reactionAnimation = url => url.endsWith(".loop.webp")

async function open(t, browser, options = {}) {
  const instance = await visit(browser, { viewport: desktop, reducedMotion: "reduce", ...options })
  t.after(async () => {
    await instance.context.close()
    assert.deepEqual(instance.errors, [])
  })
  return instance
}

function checkLayout() {
  const bad = []
  if (document.documentElement.scrollWidth > innerWidth) bad.push("document")
  const rows = ".bar,.panel,.panel figcaption,.queries,.tones,.bubble,.questions summary,.closing-actions,.language-list,.providers,.cloud-copy,.exchange p,.face-examples,.media-picker,.media-switch button,.credit,.loops"
  for (const item of document.querySelectorAll(rows)) {
    if (item.scrollWidth > item.clientWidth + 3) bad.push(item.className)
  }
  const header = [...document.querySelectorAll(".bar .brand,.bar .tools,.full-nav")].map(item => item.getBoundingClientRect())
  const visible = header.filter(rect => rect.width).sort((a, b) => a.left - b.left)
  if (visible.some((rect, i) => i && visible[i - 1].right > rect.left)) bad.push("menu")
  return bad
}

async function atAnchor(page, id) {
  await page.waitForFunction(hash => {
    const current = document.querySelector(".chapters a[aria-current]")
    const offset = document.querySelector(hash).getBoundingClientRect().top
    const orbit = document.querySelector(".orbit").dataset.scene
    return current?.hash === hash && orbit === hash.slice(1) && Math.abs(offset) < 1
  }, id)
}

async function scrollUntilRest(page, gesture) {
  await page.evaluate(() => {
    window.lastScroll = { top: scrollY, stable: 0, moved: false }
  })
  await gesture()
  await page.waitForFunction(() => {
    const state = window.lastScroll
    if (scrollY !== state.top) {
      state.top = scrollY
      state.moved = true
      state.stable = 0
    }
    return state.moved && ++state.stable >= 5
  })
  return page.evaluate(() => scrollY)
}

async function checkPair(page) {
  const [apple, moji] = await page.locator(".panel .capture").evaluateAll(windows => windows.map(window => {
    const box = window.getBoundingClientRect()
    const field = window.querySelector(".native-field").getBoundingClientRect()
    const categories = window.querySelector(".native-categories").getBoundingClientRect()
    const results = [...window.querySelectorAll(".native-grid > span")].map(item => item.getBoundingClientRect())
    return {
      left: box.left, right: box.right, width: box.width, top: box.top, bottom: box.bottom,
      search: field.top, fieldHeight: field.height, categories: categories.top,
      fits: results.every(emoji => emoji.bottom <= categories.top && emoji.top >= field.bottom)
    }
  }))
  assert.ok(apple.right < moji.left)
  assert.ok(apple.fits && moji.fits)
  for (const edge of ["width", "top", "bottom", "search", "fieldHeight", "categories"]) {
    assert.ok(Math.abs(apple[edge] - moji[edge]) < .2, edge)
  }
}

for (const name of (process.env.BROWSERS || "chromium").split(",")) {
  test(name, async t => {
    const browser = await engines[name].launch()
    t.after(() => browser.close())

    await t.test("all localized homepages show AI, offline phrases and a read-only comparison", async t => {
      const { page, requests } = await open(t, browser, { viewport: mobile })
      for (const lang of locales) {
        const { strings, sample, searches } = localize(lang)
        await page.goto(address + folder(lang))
        const data = await page.evaluate(() => {
          const center = document.querySelector(".phrase-card[data-slot=center]")
          return {
            ai: document.querySelector("#ai h2").textContent,
            logos: document.querySelectorAll("#ai .providers svg path").length,
            examples: document.querySelectorAll(".language-list button:enabled").length,
            current: document.querySelector(".language-list [aria-pressed=true]").lang,
            phrase: center.querySelector("b").textContent,
            matches: center.querySelector("span").textContent,
            tagline: document.querySelector(".launch .tagline").textContent,
            selection: document.querySelector(".select-text h3").textContent,
            suggestions: [...document.querySelectorAll(".suggestions span")].map(item => item.textContent),
            blog: document.querySelector(".foot a[href*='blog/']").textContent,
            chapters: document.querySelectorAll(".chapters a").length,
            how: document.querySelector(".compact-nav a[href$='#shortcut']").textContent,
            keys: document.querySelector("#shortcut-title").textContent,
            obsolete: document.querySelectorAll('#try,#details,.trial,.inspect,.replay,.caption,.apple .genmoji,.apple button,main input,main video,main > section:not(.questions) a[href*="blog/"],.explore,.hook,.i-launch,.i-bell,.requirement,.locale input,.compare .proof,.practice .lead,.screen,.proof-chip,.computer,.ribbon').length
          }
        })
        assert.deepEqual(data, {
          ai: strings.cloudTitle, logos: 3, examples: 22, current: lang, phrase: strings.phrase,
          matches: sample.join(" "), tagline: strings.tagline, selection: strings.selectionTitle,
          suggestions: sample, blog: strings.blog, chapters: 9, how: strings.shortcut, keys: strings.shortcutTitle, obsolete: 0
        }, lang)
        assert.equal(await page.getByRole("img", { name: strings.shortcutKeys, exact: true }).count(), 1, lang)
        assert.equal(await page.locator(".moji .online-stickers + .genmoji").count(), 1, lang)
        assert.equal(await page.locator(".apple .online-stickers").count(), 0, lang)
        assert.deepEqual(await page.evaluate(checkLayout), [], lang)
        const rows = await page.locator(".queries button").evaluateAll(buttons => buttons.map(button => {
          button.click()
          const empty = document.querySelector(".apple .native-empty")
          const fields = document.querySelectorAll(".panel .native-field,.popup .native-field")
          return {
            fits: [...fields].every(field => field.scrollWidth <= field.clientWidth + 1),
            label: button.textContent,
            query: document.querySelector(".apple .term").textContent,
            other: document.querySelector(".moji .term").textContent,
            shortcut: document.querySelector(".popup .term").textContent,
            reply: document.querySelector(".reply").textContent,
            inserted: document.querySelector(".inserted").textContent,
            empty: empty.getClientRects().length ? empty.textContent : null,
            status: document.querySelector(".apple .accessible-results").textContent,
            moji: [...document.querySelectorAll(".moji .native-grid > span")].map(item => item.textContent)
          }
        }))
        assert.deepEqual(rows, searches.map(({ query, reply, moji }) => ({
          fits: true, label: query, query, other: query, shortcut: query, reply, inserted: moji[0],
          empty: strings.empty, status: query + " · " + strings.empty, moji
        })), lang)
      }
      assert.ok(!requests.some(url => /\/dictionary\/|\.bin|search-worker|picker\.js|laptop\.|ribbon\.|klipy\.com/.test(url)))
    })

    await t.test("the fingertips reveal a heart once and the name picks the next emoji without shifting Download", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const wordmark = page.getByRole("button", { name: "Moji Moji · " + english.pick })
      assert.deepEqual(await wordmark.locator("i").allTextContents(), ["👉", "👈"])
      const download = page.locator(".actions .download")
      const before = await download.boundingBox()
      await page.waitForFunction(() => {
        const pick = document.querySelector(".greeting b")
        return pick.textContent === "❤️" && getComputedStyle(pick).opacity === "1"
      })
      assert.equal(await page.locator("#headline [role=status]").textContent(), "")
      assert.deepEqual(await download.boundingBox(), before)
      await page.waitForFunction(() => !document.querySelector(".greeting").getAnimations({ subtree: true }).length)
      assert.equal(await wordmark.locator("b").evaluate(pick => getComputedStyle(pick).opacity), "0")
      await wordmark.click()
      assert.equal(await wordmark.locator("b").textContent(), "🔥")
      await wordmark.press("Enter")
      assert.equal(await page.locator("#headline [role=status]").textContent(), "👍")
      assert.deepEqual(await download.boundingBox(), before)
    })

    await t.test("reduced motion keeps the finger reveal still and readable on a narrow RTL page", async t => {
      const { page } = await open(t, browser, { viewport: { width: 320, height: 568 } })
      await page.goto(address + "ar/")
      const wordmark = page.locator(".greeting")
      assert.equal(await wordmark.locator("b").textContent(), "")
      for (const emoji of ["❤️", "🔥", "👍", "😀", "❤️"]) {
        await wordmark.press("Space")
        const state = await wordmark.evaluate(button => {
          const [left, right] = [...button.querySelectorAll("span")].map(part => part.getBoundingClientRect())
          const pick = button.querySelector("b")
          const box = pick.getBoundingClientRect()
          return {
            emoji: pick.textContent, opacity: getComputedStyle(pick).opacity,
            motion: button.getAnimations({ subtree: true }).length,
            fits: left.left > 0 && left.right < box.left && box.right < right.left && right.right < innerWidth
          }
        })
        assert.deepEqual(state, { emoji, opacity: "1", motion: 0, fits: true })
      }
      assert.deepEqual(await page.evaluate(checkLayout), [])
    })

    await t.test("switching language cards only uses the shipped examples", async t => {
      const { page, requests } = await open(t, browser)
      await page.goto(address + "#languages")
      await page.waitForLoadState("networkidle")
      const before = requests.length
      const center = page.locator(".phrase-card[data-slot=center]")
      for (const button of await page.locator(".language-list button").all()) {
        const lang = await button.getAttribute("lang")
        const { strings, sample } = localize(lang)
        await button.click()
        assert.equal(await button.getAttribute("aria-pressed"), "true")
        assert.equal(await center.getAttribute("lang"), lang)
        assert.equal(await center.locator("b").innerText(), strings.phrase)
        assert.equal(await center.locator("span").innerText(), sample.join(" "))
        assert.equal(await page.locator(".phrase-card:visible").count(), 3)
      }
      assert.equal(requests.length, before)
    })

    await t.test("language samples stay in their slots and follow the list in both directions", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address + "#languages")
      await atAnchor(page, "#languages")
      const slot = name => page.locator(`.phrase-card[data-slot="${name}"]`)
      const choices = page.locator(".language-list button")
      const order = await choices.evaluateAll(buttons => buttons.map(button => button.lang))
      await page.locator(".phrases").evaluate(deck => Promise.all(deck.getAnimations({ subtree: true }).map(animation => animation.finished)))
      const center = await slot("center").boundingBox()
      const check = async index => {
        for (const [name, offset] of [["left", -1], ["center", 0], ["right", 1]]) {
          const card = slot(name)
          assert.equal(await card.getAttribute("lang"), order[(index + offset + order.length) % order.length])
          assert.equal(await card.evaluate(node => node.getAnimations().length), 0)
        }
        assert.equal(await page.locator(".language-list [aria-pressed=true]").getAttribute("lang"), order[index])
        assert.deepEqual(await slot("center").boundingBox(), center)
      }
      await slot("left").locator("button").click()
      await check(order.length - 1)
      await slot("right").locator("button").click()
      await check(0)
      await choices.nth(8).click()
      await check(8)
      await choices.nth(8).press("ArrowLeft")
      await check(7)
      await page.keyboard.press("ArrowRight")
      await check(8)
      await page.setViewportSize({ width: 320, height: 568 })
      await page.locator("#languages").evaluate(section => section.scrollIntoView())
      const tops = await page.locator(".language-list").evaluate(list => [...list.querySelectorAll("button")].map(choice => {
        choice.click()
        return list.getBoundingClientRect().top
      }))
      assert.ok(Math.max(...tops) - Math.min(...tops) < 1)
    })

    await t.test("the comparison erases and types in sync, holds a manual choice and resumes", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address + "#compare")
      const playback = page.locator("#compare .playback")
      await page.locator(".compare.rotating").waitFor()
      await page.evaluate(() => {
        const apple = document.querySelector(".apple .term")
        const moji = document.querySelector(".moji .term")
        const frames = []
        const observer = new MutationObserver(() => {
          if (!document.querySelector(".editing")) {
            observer.disconnect()
            window.edits = frames
            return
          }
          frames.push({
            term: apple.textContent, other: moji.textContent,
            empty: getComputedStyle(document.querySelector(".apple .native-empty")).visibility,
            grid: getComputedStyle(document.querySelector(".moji .native-grid")).visibility
          })
        })
        observer.observe(apple, { childList: true })
      })
      await page.waitForFunction(() => window.edits)
      const edits = await page.evaluate(() => window.edits)
      const clear = edits.findIndex(frame => !frame.term)
      assert.ok(clear > 1 && clear < edits.length - 2)
      for (const [i, frame] of edits.entries()) {
        assert.equal(frame.term, frame.other)
        assert.equal(frame.empty, "hidden")
        assert.equal(frame.grid, "hidden")
        assert.ok(searches[i < clear ? 0 : 1].query.startsWith(frame.term))
      }
      assert.equal(await page.locator(".moji .term").textContent(), searches[1].query)
      await checkPair(page)
      await page.getByRole("button", { name: "need coffee", exact: true }).click()
      assert.equal(await page.locator(".compare.rotating").count(), 0)
      assert.ok(await playback.locator(".i-play").isVisible())
      await page.keyboard.press("ArrowRight")
      assert.equal(await page.locator(".apple .term").textContent(), searches.at(-1).query)
      await playback.click()
      await page.locator(".compare.rotating").waitFor()
      await page.waitForFunction(query => document.querySelector(".moji .term").textContent === query, searches[0].query)
      await playback.click()
      assert.equal(await page.locator(".compare.rotating").count(), 0)
    })

    await t.test("the comparison types complete Bengali graphemes and follows Arabic reading order", async t => {
      const { page } = await open(t, browser, { viewport: mobile, reducedMotion: "no-preference" })
      await page.goto(address + "bn/#compare")
      await page.locator(".compare.rotating").waitFor()
      const typed = await page.locator(".apple .term").evaluate(field => new Promise(resolve => {
        const edits = []
        const observer = new MutationObserver(() => {
          edits.push(field.textContent)
          if (document.querySelector(".editing")) return
          observer.disconnect()
          resolve(edits)
        })
        observer.observe(field, { childList: true })
      }))
      const allowed = new Set([""])
      for (const { query } of localize("bn").searches.slice(0, 2)) {
        for (const { index, segment } of new Intl.Segmenter("bn").segment(query)) {
          allowed.add(query.slice(0, index + segment.length))
        }
      }
      assert.ok(typed.includes("") && typed.every(text => allowed.has(text)), JSON.stringify(typed))
      await page.goto(address + "ar/#compare")
      const buttons = page.locator(".queries button")
      await buttons.first().press("ArrowLeft")
      assert.equal(await buttons.nth(1).getAttribute("aria-pressed"), "true")
      assert.equal(await page.locator(".moji .term").evaluate(field => getComputedStyle(field).direction), "rtl")
      await page.keyboard.press("ArrowRight")
      assert.equal(await buttons.first().getAttribute("aria-pressed"), "true")
    })

    await t.test("interrupting typing never carries a partial phrase into another scene", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address + "#compare")
      await page.locator("#compare.editing .playback").click()
      const paused = await page.locator(".queries [aria-pressed=true]").innerText()
      assert.ok(searches.some(({ query }) => query === paused))
      assert.deepEqual(await page.locator(".panel .term").allTextContents(), [paused, paused])
      assert.ok(await page.locator(".moji .native-grid").isVisible())
      await page.locator("#compare .playback").click()
      await page.locator("#compare.editing").getByRole("button", { name: "need coffee", exact: true }).click()
      await page.locator('.full-nav a[href$="#shortcut"]').click()
      await atAnchor(page, "#shortcut")
      await page.locator('.full-nav a[href$="#compare"]').click()
      await atAnchor(page, "#compare")
      assert.deepEqual(await page.locator(".panel .term").allTextContents(), ["need coffee", "need coffee"])
      assert.equal(await page.locator(".popup .term").textContent(), "need coffee")
      assert.equal(await page.locator(".editing,.rotating").count(), 0)
    })

    await t.test("the five comparisons, tone controls, FAQ and nested language navigation work", async t => {
      const { page, requests } = await open(t, browser, { viewport: mobile })
      await page.goto(address)
      await page.locator(".compact-nav summary").click()
      await page.locator(".compact-nav a").first().click()
      await page.waitForURL(address + "#compare")
      assert.ok(await page.locator(".compact-nav nav").isHidden())
      assert.ok(await page.locator(".queries").evaluate(item => item.getBoundingClientRect().bottom <= innerHeight))
      assert.ok(await page.locator(".panel .term").first().evaluate(term => parseFloat(getComputedStyle(term).fontSize) >= 13))
      assert.equal(await page.locator("main video, .panel img").count(), 0)
      for (const { query, reply, apple, moji } of searches) {
        const button = page.getByRole("button", { name: query, exact: true })
        await button.click()
        assert.equal(await button.getAttribute("aria-pressed"), "true")
        assert.equal(await page.locator(".popup .term").textContent(), query)
        assert.equal(await page.locator(".popup .native-grid > span").first().textContent(), moji[0])
        assert.equal(await page.locator(".reply").textContent(), reply)
        assert.equal(await page.locator(".inserted").textContent(), moji[0])
        for (const [name, glyphs] of Object.entries({ apple, moji })) {
          const panel = page.locator(".panel." + name)
          assert.equal(await panel.locator("figcaption").innerText(), name === "apple" ? english.apple : "Moji Moji")
          assert.equal(await panel.locator(".term").textContent(), query)
          assert.deepEqual(await panel.locator(".native-grid > span").allTextContents(), glyphs)
          assert.equal(await panel.locator(".native-empty").isVisible(), !glyphs.length)
        }
        await checkPair(page)
      }
      assert.ok(!requests.some(url => /\.mp4|\.bin|\/pickers\/|\/selection\//.test(url)))
      await page.locator(".apple .capture").click()
      assert.equal(await page.locator("dialog[open]").count(), 0)
      assert.equal(await page.locator(".gallery article").first().locator("h3").textContent(), english.selectionTitle)
      for (const card of [".formats", ".skin"]) {
        await page.locator(".next").click()
        await page.waitForFunction(selector => document.querySelector(selector).getBoundingClientRect().left < innerWidth / 3, card)
      }
      await page.locator(".tones button").last().click()
      assert.equal(await page.locator(".wave").innerText(), "👋🏿")
      assert.equal(await page.locator(".tones [aria-pressed=true]").innerText(), "👋🏿")
      await page.locator("#faq-1 summary").click()
      assert.ok(await page.locator("#faq-1 p").isVisible())
      await page.locator(".locale summary").click()
      const languages = page.locator(".locale a")
      assert.equal(await languages.count(), locales.length)
      assert.equal(await page.locator(".locale input").count(), 0)
      assert.equal(await languages.first().getAttribute("lang"), "en")
      assert.ok(await languages.evaluateAll(items => items.findIndex(item => item.lang === "ar") > 5))
      await page.keyboard.press("Escape")
      assert.ok(await page.locator(".locale .menu").isHidden())
      await page.locator('.foot a[href*="blog/"]').click()
      await page.waitForURL(address + "blog/")
      await page.locator('.blog a[href*="' + introduction + '"]').first().click()
      await page.waitForURL(address + introduction)
      await page.evaluate(() => { location.hash = "#comparison" })
      await page.locator(".locale summary").click()
      await page.locator('.locale a[lang="ar"]').click()
      await page.waitForURL(address + "ar/" + introduction + "#comparison")
      assert.equal(await page.locator("html").getAttribute("dir"), "rtl")
      assert.equal(await page.locator("tbody tr").count(), searches.length)
      assert.deepEqual(await page.evaluate(checkLayout), [])
      await page.locator(".wordmark").click()
      await page.waitForURL(address + "ar/#main")
      assert.equal(await page.getByRole("heading", { name: "Moji Moji", level: 1 }).count(), 1)
      await page.locator(".next").click()
      await page.waitForFunction(() => document.querySelector(".gallery").scrollLeft < -20)
    })

    await t.test("kaomoji show the full results without copy controls or clipboard access", async t => {
      const { page } = await open(t, browser)
      await page.addInitScript(() => Object.defineProperty(navigator, "clipboard", {
        value: { async writeText() { window.clipboardUsed = true } }
      }))
      await page.goto(address + "#reactions")
      const { faceExamples } = localize("en")
      const faces = page.locator(".face-examples")
      assert.deepEqual(await faces.locator("dd").allTextContents(), faceExamples.map(face => face.text))
      assert.equal(await faces.locator('button, [role="button"], [tabindex], [data-copy], .i-copy').count(), 0)
      await faces.locator("dd").first().click()
      assert.equal(await page.evaluate(() => window.clipboardUsed), undefined)
      assert.equal(await page.locator(".copy-feedback").count(), 0)
    })

    await t.test("reactions animate only in view and pause independently of the GIF and sticker switch", async t => {
      const { page, requests } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const animations = () => requests.filter(reactionAnimation)
      const media = page.locator(".media-picker")
      const playback = media.locator(".playback")
      const [gifs, stickers] = await media.locator(".media-switch button").all()
      const gallery = media.locator(".loops")
      assert.equal(await gallery.getAttribute("role"), "img")
      assert.equal(await gallery.getAttribute("aria-label"), english.gifExamples)
      assert.deepEqual(await media.locator(".media-switch kbd").allTextContents(), ["⌘3", "⌘4"])
      const waitForImages = kind => page.waitForFunction(key => {
        const images = [...document.querySelectorAll(".loops img")]
        return images.length === 4 && images.every(img =>
          img.currentSrc === new URL(img.dataset[key], document.baseURI).href && img.complete && img.naturalWidth > 0)
      }, kind)
      assert.equal(animations().length, 0)
      await page.goto(address + "#reactions")
      await waitForImages("gif")
      assert.equal(new Set(animations()).size, 4)
      assert.ok(animations().every(url => url.startsWith(address + "assets/reactions/")))
      assert.equal(await gifs.getAttribute("aria-pressed"), "true")
      await gifs.press("ArrowRight")
      await waitForImages("sticker")
      assert.equal(await gallery.getAttribute("aria-label"), english.stickerExamples)
      assert.equal(new Set(animations()).size, 8)
      assert.ok(animations().every(url => url.startsWith(address + "assets/reactions/")))
      assert.ok(await media.locator(".loops img").evaluateAll(images => images.every(img => {
        const canvas = document.createElement("canvas")
        const context = canvas.getContext("2d")
        context.drawImage(img, 0, 0, canvas.width, canvas.height)
        const alpha = (x, y) => context.getImageData(x, y, 1, 1).data[3]
        return alpha(0, 0) === 0 && alpha(canvas.width / 2, canvas.height / 2) > 0
      })))
      assert.equal(await stickers.getAttribute("aria-pressed"), "true")
      assert.ok(await media.locator(".cutouts").isVisible())
      await playback.click()
      await waitForImages("stickerStill")
      assert.equal(await playback.getAttribute("aria-label"), english.play)
      await stickers.press("ArrowLeft")
      await waitForImages("gifStill")
      assert.equal(await gifs.getAttribute("aria-pressed"), "true")
      assert.ok(await media.locator(".cutouts").isHidden())
      assert.equal(await gallery.getAttribute("aria-label"), english.gifExamples)
      await playback.press("Space")
      await waitForImages("gif")
      await page.locator(".locale summary").click()
      await waitForImages("gifStill")
      await page.keyboard.press("Escape")
      await waitForImages("gif")
      await page.locator("#main").evaluate(item => item.scrollIntoView())
      await waitForImages("gifStill")
      await page.emulateMedia({ reducedMotion: "reduce" })
      await media.scrollIntoViewIfNeeded()
      await waitForImages("gifStill")
      assert.ok(await playback.isHidden())
    })

    await t.test("mobile RTL keeps sticker switching and local stills with reduced motion", async t => {
      const { page, requests } = await open(t, browser, { viewport: mobile })
      await page.goto(address + "ar/#reactions")
      const media = page.locator(".media-picker")
      await media.scrollIntoViewIfNeeded()
      await media.locator(".media-switch button").last().click()
      assert.ok(await media.locator(".cutouts").isVisible())
      await media.locator(".loops img").evaluateAll(images => Promise.all(images.map(image => image.decode())))
      assert.ok(!requests.some(reactionAnimation))
      assert.ok(await media.locator(".loops img").evaluateAll(images =>
        images.every(img => img.getAttribute("src") === img.dataset.stickerStill)))
      assert.deepEqual(await page.evaluate(checkLayout), [])
    })

    await t.test("the header uses the app icon and separates How it works from the feature gallery", async t => {
      for (const viewport of [desktop, mobile]) {
        const { page } = await open(t, browser, { viewport, reducedMotion: "no-preference" })
        await page.goto(address)
        const icon = page.locator(".brand img")
        assert.ok(await icon.isVisible())
        assert.ok(await page.getByRole("link", { name: "Moji Moji Beta", exact: true }).isVisible())
        assert.equal(await icon.evaluate(img => img.currentSrc), await page.locator(".app-icon").evaluate(img => img.currentSrc))
        assert.equal(await page.locator(".brand svg").count(), 0)
        assert.equal(await page.locator("#shortcut-title").textContent(), "Same keys. Better results.")
        assert.equal(english.shortcut, "How it works")
        const nav = page.locator(viewport === desktop ? ".full-nav" : ".compact-nav")
        const links = await nav.locator("a").evaluateAll(items => items.map(item => item.hash))
        assert.deepEqual(links, ["#compare", "#shortcut", "#languages", "#reactions", "#ai", "#features", "#faq"])
        for (const [text, id] of [[english.shortcut, "#shortcut"], [english.languageNav, "#languages"],
          [english.reactionsNav, "#reactions"], [english.features, "#features"]]) {
          if (viewport === mobile) await nav.locator("summary").click()
          await nav.getByRole("link", { name: text, exact: true }).click()
          await atAnchor(page, id)
          assert.equal(await nav.locator("a[aria-current]").textContent(), text)
          if (id === "#features") {
            assert.equal(await page.locator("#features .gallery article").count(), 6)
            assert.ok(await page.locator("#features .gallery").evaluate(el => el.getBoundingClientRect().top < innerHeight / 2))
          }
          await page.locator(".locale summary").click()
          await page.waitForFunction(target => document.querySelector(".locale a").hash === target, id)
          await page.keyboard.press("Escape")
        }
      }
    })

    await t.test("on tall screens a short section keeps its own navigation and language links", async t => {
      const { page } = await open(t, browser, { viewport: { width: 1440, height: 1920 } })
      await page.goto(address)
      for (const hash of ["#languages", "#features", "#faq"]) {
        await page.locator(`.full-nav a[href$="${hash}"]`).click()
        await atAnchor(page, hash)
        assert.equal(await page.locator(".full-nav [aria-current]").evaluate(link => link.hash), hash)
        await page.locator(".locale summary").click()
        await page.waitForFunction(target => document.querySelector(".locale a").hash === target, hash)
        await page.keyboard.press("Escape")
      }
    })

    await t.test("the comparison is in the document between the hero and the keyboard, even partway through a scroll", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const rows = await page.locator(".scene, #languages, #reactions, #ai").evaluateAll(items => items.map(element => ({
        id: element.id, position: getComputedStyle(element).position, inert: element.inert,
        top: element.getBoundingClientRect().top, bottom: element.getBoundingClientRect().bottom
      })))
      assert.deepEqual(rows.map(row => row.id), ["", "compare", "shortcut", "languages", "reactions", "ai"])
      assert.ok(rows.every((row, i) => row.position !== "sticky" && !row.inert && row.top < row.bottom &&
        (i === 0 || Math.abs(row.top - rows[i - 1].bottom) < 1)))
      assert.equal(await page.evaluate(() => getComputedStyle(document.documentElement).scrollSnapType), "none")
      const top = await scrollUntilRest(page, () => page.mouse.wheel(0, 620))
      assert.ok(Math.abs(top - 620) < 3)
      await page.locator(".compare.rotating").waitFor()
      const pair = await page.locator(".pair").boundingBox()
      assert.ok(pair.y > 0 && pair.y < desktop.height / 2 && pair.y + pair.height > desktop.height)
      await page.waitForTimeout(420)
      assert.equal(await page.evaluate(() => scrollY), top)
      await checkPair(page)
    })

    await t.test("short wheel movements and reversals work at each boundary, including keyboard to offline languages", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      let expected = 0
      for (const delta of [90, 600, 140, 50, -79, 418, 563, 571, 97, 106, 100, -125, -230, -550, -550]) {
        expected += delta
        const top = await scrollUntilRest(page, () => page.mouse.wheel(0, delta))
        assert.ok(Math.abs(top - expected) < 3, `expected ${expected}, got ${top}`)
      }
      await page.locator(".compare.rotating").waitFor()
      assert.equal(await page.locator(".chapters a[aria-current]").getAttribute("href"), "#compare")
      await page.locator(".locale summary").click()
      await page.waitForFunction(() => document.querySelector('.locale a[lang="es"]').hash === "#compare")
    })

    await t.test("a continuous trackpad gesture keeps its distance without triggering another page", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const deltas = [56, 121, 145, 98, 58, 31, 16, 8, 4, 2, 1, 22, 53, 117, 88, 52, 23, 12, 4]
      const top = await scrollUntilRest(page, async () => {
        for (const delta of deltas) {
          await page.mouse.wheel(0, delta)
          await page.waitForTimeout(18)
        }
      })
      assert.ok(Math.abs(top - deltas.reduce((sum, dy) => sum + dy, 0)) < 3, String(top))
      await page.locator(".compare.rotating").waitFor()
      await page.waitForTimeout(350)
      assert.equal(await page.evaluate(() => scrollY), top)
      assert.ok(await page.locator(".panel .capture").first().evaluate(element => {
        const rect = element.getBoundingClientRect()
        return rect.top > 0 && rect.bottom < innerHeight
      }))
    })

    if (name === "chromium") {
      await t.test("phone touch scrolling can stop between sections and reverse", async t => {
        const { page } = await open(t, browser, {
          viewport: mobile, hasTouch: true, isMobile: true, reducedMotion: "no-preference"
        })
        await page.goto(address)
        const session = await page.context().newCDPSession(page)
        async function swipe(distance) {
          const dispatch = (type, y) => session.send("Input.dispatchTouchEvent", {
            type, touchPoints: y ? [{ x: 186, y }] : []
          })
          const start = distance > 0 ? 659 : 150
          await dispatch("touchStart", start)
          for (let i = 1; i <= 8; i++) {
            await page.waitForTimeout(16)
            await dispatch("touchMove", start - distance * i / 8)
          }
          await page.waitForTimeout(140)
          await dispatch("touchEnd")
        }
        let last = 0
        for (const distance of [215, 475, 280, -176, 465, 433, 495, 155, -285]) {
          const top = await scrollUntilRest(page, () => swipe(distance))
          assert.ok(Math.abs(top - last - distance) < 50, `${last} + ${distance} → ${top}`)
          last = top
        }
        await page.locator('.orbit[data-scene="languages"]').waitFor()
        await swipe(-451)
        await page.locator('.orbit[data-scene="shortcut"]').waitFor()
      })
    }

    await t.test("a manual comparison carries through the hero and shortcut loop", async t => {
      const { page, requests } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      await atAnchor(page, "#main")
      assert.ok(await page.locator(".app-icon").isVisible())
      assert.ok(await page.locator(".intro .download").isVisible())
      assert.equal(await page.locator(".orbit").getAttribute("data-scene"), "main")
      await page.locator(".greeting").click()
      await page.waitForFunction(() => document.querySelector("#headline [role=status]").textContent)
      await page.locator('.chapters a[href="#compare"]').click()
      await atAnchor(page, "#compare")
      await page.locator(".locale summary").click()
      await page.waitForFunction(() => document.querySelector('.locale a[lang="es"]').hash === "#compare")
      await page.keyboard.press("Escape")
      await checkPair(page)
      await page.getByRole("button", { name: "need coffee", exact: true }).click()
      await page.waitForFunction(expected => document.querySelector(".moji .native-grid").textContent === expected,
        searches[3].moji.join(""))
      await page.locator('.chapters a[href="#main"]').click()
      await atAnchor(page, "#main")
      assert.equal(await page.locator(".orbit").getAttribute("data-scene"), "main")
      await page.locator('.full-nav a[href$="#compare"]').click()
      await atAnchor(page, "#compare")
      assert.equal(await page.locator(".moji .term").textContent(), "need coffee")
      assert.ok((await page.locator(".satellites i").allTextContents()).includes("☕"))
      await page.locator('.chapters a[href="#shortcut"]').click()
      await atAnchor(page, "#shortcut")
      await page.waitForFunction(() => getComputedStyle(document.querySelector(".popup")).opacity === "1")
      assert.equal(await page.locator(".popup .term").textContent(), "need coffee")
      assert.equal(await page.locator(".popup .native-grid span").first().textContent(), "☕")
      const popup = page.locator(".popup")
      await page.waitForFunction(() => getComputedStyle(document.querySelector(".popup")).opacity === "0")
      assert.equal(await page.locator(".reply").textContent(), searches[3].reply)
      assert.equal(await page.locator(".inserted").innerText(), "☕")
      assert.ok(!requests.some(url => /\.mp4|\.bin/.test(url)))
      await page.waitForFunction(() => getComputedStyle(document.querySelector(".popup")).opacity === "1")
      assert.equal(await popup.locator(".term").textContent(), "need coffee")
      await page.locator("#shortcut .playback").click()
      const paused = await page.locator(".lesson").evaluate(el => el.getAnimations({ subtree: true })
        .map(animation => animation.playState))
      assert.ok(paused.length > 3 && paused.every(state => state === "paused"))
      await page.locator("#shortcut .playback").click()
      await page.locator('.chapters a[href="#ai"]').click()
      await atAnchor(page, "#ai")
      await page.locator(".lesson.paused").waitFor({ state: "attached" })
      assert.ok(await page.locator("#shortcut .playback").evaluate(item => item.getBoundingClientRect().bottom <= 0))
    })

    await t.test("Orbit follows the reading sections without replacing the background", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const orbit = await page.locator(".orbit[aria-hidden=true]").elementHandle()
      const palettes = new Set()
      for (const id of ["main", "compare", "shortcut", "languages", "reactions", "ai", "features", "faq", "get"]) {
        await page.locator(`.chapters a[href="#${id}"]`).click()
        await atAnchor(page, "#" + id)
        const state = await orbit.evaluate(element => ({
          connected: element.isConnected,
          scene: element.dataset.scene,
          color: getComputedStyle(element).getPropertyValue("--primary"),
          glyphs: element.querySelectorAll(".satellites i").length
        }))
        assert.ok(state.connected && state.glyphs > 0)
        assert.equal(state.scene, id)
        palettes.add(state.color)
      }
      assert.equal(palettes.size, 9)
    })

    await t.test("expanded answers remain reachable before the footer", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address + "#faq")
      await atAnchor(page, "#faq")
      await page.locator("#faq details").evaluateAll(items => items.forEach(item => { item.open = true }))
      await page.locator("#faq-1 p").hover()
      const start = await page.evaluate(() => scrollY)
      const moved = await scrollUntilRest(page, () => page.mouse.wheel(0, 120))
      assert.ok(Math.abs(moved - start - 120) < 3)
      const down = await scrollUntilRest(page, () => page.keyboard.press("PageDown"))
      assert.ok(down > start + 450)
      assert.ok(await page.locator("#get").evaluate(el => el.getBoundingClientRect().top > 0))
      const up = await scrollUntilRest(page, () => page.keyboard.press("PageUp"))
      assert.ok(up < start + 200)
    })

    await t.test("switching to reduced motion leaves the document in place and shows the inserted emoji", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference", viewport: mobile })
      await page.goto(address + "#shortcut")
      await page.waitForFunction(() => getComputedStyle(document.querySelector(".popup")).opacity === "1")
      const before = await page.evaluate(() => scrollY)
      await page.emulateMedia({ reducedMotion: "reduce" })
      await page.locator(".lesson.demonstrating").waitFor({ state: "detached" })
      assert.equal(await page.locator(".playback:visible").count(), 0)
      assert.equal(await page.evaluate(() => scrollY), before)
      assert.equal(await page.locator(".inserted").innerText(), "🎯")
      assert.equal(await page.locator(".popup").isVisible(), false)
      assert.equal(await page.locator(".scene:visible").count(), 3)
      await page.emulateMedia({ reducedMotion: "no-preference" })
      await page.locator(".lesson.demonstrating:not(.paused)").waitFor()
      assert.equal(await page.evaluate(() => scrollY), before)
    })

    await t.test("changing destination during navigation keeps the controls and current link in sync", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference" })
      await page.goto(address)
      const go = id => page.locator(`.full-nav a[href$="#${id}"]`).click()
      await go("compare")
      await page.waitForFunction(() => scrollY > 0)
      await page.locator(".chapters a").first().click()
      await atAnchor(page, "#main")
      await go("shortcut")
      await go("ai")
      await go("faq")
      await atAnchor(page, "#faq")
      const summary = await page.locator("#faq-1 summary").boundingBox()
      await page.mouse.click(summary.x + summary.width / 2, summary.y + summary.height / 2)
      assert.ok(await page.locator("#faq-1 p").isVisible())
      assert.equal(await page.locator(".full-nav [aria-current]").evaluate(link => link.hash), "#faq")
    })

    await t.test("arrow keys move a line and page keys scroll naturally in RTL", async t => {
      const { page } = await open(t, browser, { reducedMotion: "no-preference", viewport: mobile })
      await page.goto(address + "ar/")
      const line = await scrollUntilRest(page, () => page.keyboard.press("ArrowDown", { delay: 75 }))
      assert.ok(line > 0 && line < mobile.height / 3)
      await page.setViewportSize({ width: 430, height: 932 })
      const first = await scrollUntilRest(page, () => page.keyboard.press("PageDown"))
      assert.ok(first > 500 && first < 1100)
      await page.locator(".compare.rotating").waitFor()
      await scrollUntilRest(page, () => page.keyboard.press("PageDown"))
      await page.locator('.orbit[data-scene="shortcut"]').waitFor()
      await scrollUntilRest(page, () => page.keyboard.press("PageUp"))
      await page.locator(".compare.rotating").waitFor()
      assert.equal(await page.locator("html").getAttribute("dir"), "rtl")
      await page.keyboard.press("End")
      await atAnchor(page, "#get")
      await page.keyboard.press("Home")
      await atAnchor(page, "#main")
    })

    await t.test("guide examples can be switched with the keyboard and pointer without scripts", async t => {
      const { page } = await open(t, browser, { viewport: mobile, javaScriptEnabled: false })
      const post = {
        slug: "demo", subject: "Example", title: "Two searches", intro: "Try both.",
        related: [], sections: [], id: 1,
        showcase: '![First result](examples/icon.webp "First")\n![Other result](examples/categories.webp "Second")'
      }
      const imageURL = file => address + file.replace("examples/", "assets/studio/")
      const story = article({ post, strings: english, hub: address, imageURL, articles: [post] })
      await page.setContent(`<link rel="stylesheet" href="${address}style.css">${story}`)
      const selected = page.locator(".guide-examples img:visible")
      assert.equal(await selected.getAttribute("alt"), "First result")
      await page.getByRole("radio", { name: "First" }).press("ArrowRight")
      assert.equal(await selected.getAttribute("alt"), "Other result")
      await page.locator(".guide-examples label").first().click()
      assert.equal(await selected.getAttribute("alt"), "First result")
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)
    })

    await t.test("phone comparisons give the description a full row without splitting prices", async t => {
      const { page } = await open(t, browser, { viewport: { ...mobile, width: 320 } })
      await page.setContent(`<link rel="stylesheet" href="${address}style.css">
        <article class="story section guide">
          <table><thead><tr><th>Picker</th><th>Cost</th><th>When to use it</th></tr></thead>
          <tbody><tr><th>Moji Moji</th><td>Free, open source</td><td>Search for a phrase</td></tr></tbody></table>
        </article>`)
      assert.equal(await page.getByRole("columnheader").count(), 3)
      const [name, price, feature] = await page.locator("tbody tr > *").evaluateAll(cells => cells.map(cell => {
        const range = document.createRange()
        range.selectNodeContents(cell)
        const { y, width } = cell.getBoundingClientRect()
        return { y, width, lines: range.getClientRects().length }
      }))
      assert.equal(price.lines, 1)
      assert.ok(feature.y > price.y && feature.width > name.width + price.width)
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)
    })

    await t.test("a failed inline demo restores keyboard focus and the direct video link", async t => {
      const { page } = await open(t, browser)
      await page.setContent(`<figure class="guide-examples"><div class="guide-clip">
        <img id="still" alt="Result"><a data-pause="${english.guide.pause}" data-resume="${english.guide.resume}" href="data:video/mp4;base64,AAAA">Play demo</a>
      </div></figure>`)
      await page.locator("figure").evaluate(enableGuideClips)
      assert.equal(await page.locator("video").count(), 0)
      const link = page.getByRole("link")
      await link.focus()
      const followsLink = () => link.evaluate(a => {
        let followsLink
        a.addEventListener("click", event => {
          followsLink = !event.defaultPrevented
          event.preventDefault()
        }, { once: true })
        a.click()
        return followsLink
      })
      if (!await followsLink()) {
        await page.waitForSelector("a:focus")
        assert.equal(await page.locator("video, button").count(), 0)
        assert.ok(await followsLink())
      }
    })

    await t.test("guide tables copy the full emoji or select its text if the clipboard is unavailable", async t => {
      const { page } = await open(t, browser)
      const labels = ["hint", "copy", "copied", "select"].map(key => `data-${key}="${english.guide[key]}"`).join(" ")
      await page.setContent(`<article><table class="copy-table" ${labels}><tbody>
        <tr><th>❤️‍🩹</th><td>Mending heart</td></tr>
        <tr><th>♥︎</th><td>Text heart</td></tr>
      </tbody></table></article>`)
      const article = page.locator("article")
      await page.evaluate(() => Object.defineProperty(navigator, "clipboard", { value: undefined, configurable: true }))
      await article.evaluate(enableEmojiCopy)
      assert.equal(await page.getByRole("button").count(), 0)
      assert.equal(await page.locator(".copy-hint").count(), 0)
      assert.equal(await page.getByRole("rowheader").first().textContent(), "❤️‍🩹")
      await page.evaluate(() => Object.defineProperty(navigator, "clipboard", {
        value: { async writeText(value) {
          if (window.copied) throw new Error("Clipboard permission denied")
          window.copied = value
        } }
      }))
      await article.evaluate(enableEmojiCopy)
      assert.equal(await page.locator(".copy-hint").count(), 1)
      assert.deepEqual(await page.getByRole("button").allTextContents(), ["❤️‍🩹", "♥︎"])
      await page.getByRole("button", { name: "Copy Mending heart" }).press("Enter")
      assert.equal(await page.evaluate(() => window.copied), "❤️‍🩹")
      assert.equal(await page.getByRole("status").textContent(), "Copied Mending heart")
      await page.getByRole("button", { name: "Copy Text heart" }).click()
      assert.equal(await page.evaluate(() => getSelection().toString()), "♥︎")
      assert.match(await page.getByRole("status").textContent(), /Edit menu/)
    })

    await t.test("the launch story keeps its localized example from the blog through the article", async t => {
      for (const viewport of [desktop, mobile]) {
        const { page } = await open(t, browser, { viewport, colorScheme: "light" })
        for (const lang of ["en", "ar", "ja"]) {
          const { strings, sample, coverResults, searches } = localize(lang)
          const dir = address + folder(lang)
          await page.goto(dir + "blog/")
          const requirements = page.locator("#requirements")
          assert.equal(await requirements.evaluate(el => el.offsetHeight), 1)
          assert.equal(await page.locator("a.download").getAttribute("aria-describedby"), "requirements")
          const card = page.locator('.post-card[href$="' + introduction + '"]')
          assert.equal(await card.locator(".term").textContent(), strings.phrase)
          assert.equal(await card.locator(".motif").textContent(), sample[0])
          assert.deepEqual(await card.locator(".native-grid > span").allTextContents(), coverResults)
          const title = (await card.locator("h2").textContent()).trim()
          assert.deepEqual(await page.evaluate(checkLayout), [])
          await card.click()
          await page.waitForURL(dir + introduction)
          assert.equal(await requirements.evaluate(el => el.offsetHeight), 1)
          assert.equal(await page.locator("h1").textContent(), title)
          assert.equal(await page.locator(".cover").count(), 1)
          assert.equal(await page.locator(".story-heading .term").textContent(), strings.phrase)
          const word = page.locator("#comparison tbody").getByText(searches[2].query, { exact: true })
          assert.equal(await word.evaluate(item => item.getClientRects().length), 1, lang)
          assert.equal(await page.locator(".brand img").evaluate(img => img.naturalWidth), 344)
          assert.equal(await page.evaluate(() => getComputedStyle(document.documentElement).colorScheme), "dark")
          assert.deepEqual(await page.evaluate(checkLayout), [])
          await page.locator(".back").click()
          await page.waitForURL(dir + "blog/")
        }
      }
    })

    await t.test("the FAQ answers in place and the blog comparison keeps its own deep link", async t => {
      const { page } = await open(t, browser, { viewport: mobile })
      await page.goto(address + "de/#faq")
      await page.locator("#faq-2 summary").click()
      assert.ok(await page.locator("#faq-2 p").isVisible())
      assert.equal(await page.locator("#faq a").count(), 0)
      assert.equal(page.url(), address + "de/#faq")
      await page.goto(address + "de/" + introduction + "#comparison")
      const offset = await page.locator("#comparison h2").evaluate(title =>
        title.getBoundingClientRect().top - document.querySelector(".masthead").getBoundingClientRect().bottom
      )
      assert.ok(offset >= 0 && offset <= 60, offset)
      await page.waitForFunction(() =>
        getComputedStyle(document.querySelector(".masthead")).backgroundColor === getComputedStyle(document.documentElement).backgroundColor
      )
      await page.locator(".compact-nav summary").click()
      await page.locator(".compact-nav a[href$='#compare']").click()
      await page.waitForURL(address + "de/#compare")
      await atAnchor(page, "#compare")
    })

    await t.test("footer documents open on demand and close without losing the reading position", async t => {
      const { page, requests } = await open(t, browser, { viewport: mobile })
      const route = address + "ar/" + introduction
      const { strings } = localize("ar")
      await page.goto(route)
      assert.ok(!requests.some(url => /\/(privacy|terms|licenses|help)\/$/.test(url)))
      const dialog = page.getByRole("dialog")
      const body = dialog.locator(".reader-content")
      for (const [id, label] of [["privacy", "privacy"], ["terms", "terms"], ["licenses", "notices"], ["help", "help"]]) {
        const link = page.locator(`.foot [data-document="${id}"]`)
        await link.scrollIntoViewIfNeeded()
        const previous = await page.evaluate(() => scrollY)
        await link.click()
        await dialog.locator(".reader-content:not([aria-busy])").waitFor()
        assert.ok(requests.includes(address + id + "/"))
        assert.equal(await dialog.locator("#reader-title").textContent(), strings[label])
        assert.equal(await body.getAttribute("lang"), "en")
        assert.equal(await body.getAttribute("dir"), "ltr")
        assert.equal(await body.evaluate(el => el.scrollTop), 0)
        const close = dialog.getByRole("button", { name: strings.close })
        assert.ok(await close.evaluate(el => el === document.activeElement))
        if (id === "terms") {
          const license = dialog.getByRole("link", { name: "Moji Moji license" })
          assert.equal(await license.evaluate(link => link.href), address + "licenses/")
        }
        if (id === "licenses") {
          await dialog.locator("summary").first().click()
          assert.match(await dialog.locator("pre").first().innerText(), /Apache License\s+Version 2\.0/)
          assert.equal(await dialog.locator("a[download]").evaluate(link => link.href), address + "notices.txt")
        }
        assert.ok(await body.evaluate(el => el.clientWidth === el.scrollWidth))
        await body.evaluate(el => { el.scrollTop = el.scrollHeight })
        assert.ok(await body.evaluate(el => el.scrollTop > 0))
        if (id === "privacy") await page.keyboard.press("Escape")
        else if (id === "help") await page.mouse.click(5, 5)
        else await close.click()
        await dialog.waitFor({ state: "hidden" })
        await page.waitForFunction(id => document.activeElement?.dataset.document === id, id)
        assert.equal(page.url(), route)
        assert.ok(Math.abs(previous - await page.evaluate(() => scrollY)) < 2)
      }
    })

    await t.test("the document link still opens if the reader cannot load the content", async t => {
      const { page } = await open(t, browser)
      await page.goto(address + "blog/")
      const terms = address + "terms/"
      await page.route(terms, route => route.request().resourceType() === "fetch" ? route.abort() : route.fallback())
      await page.locator('.foot [data-document="terms"]').click()
      await page.waitForURL(terms)
      assert.ok(await page.locator(".document-copy").first().isVisible())
    })

    await t.test("document links also work as standalone pages without scripts", async t => {
      const { page } = await open(t, browser, { javaScriptEnabled: false, viewport: mobile })
      await page.goto(address + "fr/blog/")
      for (const id of ["help", "privacy", "terms", "licenses"]) {
        await page.locator(`.foot [data-document="${id}"]`).click()
        await page.waitForURL(address + id + "/")
        assert.ok(await page.locator("main .document-copy").isVisible())
        assert.equal(await page.locator(".locale").count(), 0)
        assert.deepEqual(await page.evaluate(checkLayout), [])
      }
      await page.locator(".licenses summary").first().click()
      assert.ok(await page.locator(".licenses pre").first().isVisible())
    })

    await t.test("direct comparison links work without running through the animation", async t => {
      const { page, requests } = await open(t, browser, { reducedMotion: "no-preference", viewport: mobile })
      await page.goto(address + "de/#compare")
      await atAnchor(page, "#compare")
      const { searches, strings } = localize("de")
      const { query, moji } = searches[2]
      await page.getByRole("button", { name: query, exact: true }).click()
      assert.equal(await page.locator(".apple .term").textContent(), query)
      assert.equal(await page.locator(".apple .native-empty").innerText(), strings.empty)
      assert.deepEqual(await page.locator(".moji .native-grid > span").allTextContents(), moji)
      assert.ok(!requests.some(url => url.endsWith(".bin")))
    })

    await t.test("Mac downloads go straight to the DMG without a release lookup", async t => {
      for (const javaScriptEnabled of [true, false]) {
        const { page, requests } = await open(t, browser, { javaScriptEnabled })
        await page.goto(address)
        const buttons = page.locator("a.download")
        assert.deepEqual(await buttons.evaluateAll(items => items.map(b => b.href)), [download, download])
        assert.deepEqual(await page.locator(".free").allTextContents(), [english.free, english.free])
        for (const link of await page.locator(".free").all()) assert.equal(await link.getAttribute("href"), repo)
        assert.equal(await page.locator(".github").getAttribute("href"), repo)
        assert.ok(requests.every(url => url.startsWith(address)))
        for (const button of await buttons.all()) {
          assert.equal(await button.getAttribute("aria-haspopup"), null)
          assert.equal(await button.getAttribute("aria-describedby"), "requirements")
          assert.equal((await button.innerText()).trim(), english.download)
        }
        await page.route(download, route => route.fulfill({
          contentType: "application/octet-stream",
          headers: { "Content-Disposition": 'attachment; filename="MojiMoji.dmg"' },
          body: "test download"
        }))
        const file = name === "webkit" ? page.waitForResponse(download) : page.waitForEvent("download")
        await buttons.first().click()
        if (name === "webkit") {
          const response = await file
          assert.equal(response.status(), 200)
          assert.match(response.headers()["content-disposition"], /MojiMoji\.dmg/)
        } else {
          const asset = await file
          assert.equal(asset.suggestedFilename(), "MojiMoji.dmg")
          assert.equal(await asset.failure(), null)
        }
      }
    })

    await t.test("the comparison, shortcut and article are readable without scripts", async t => {
      const { page, requests } = await open(t, browser, { javaScriptEnabled: false })
      await page.goto(address)
      assert.equal(await page.locator(".queries button:visible").count(), 1)
      assert.equal(await page.locator(".moji .native-grid > span").count(), searches[0].moji.length)
      assert.equal(await page.locator(".apple .native-grid > span").count(), searches[0].apple.length)
      assert.equal(await page.locator(".foot a[href*='blog/']").count(), 1)
      assert.ok(await page.locator(".moji .capture").isVisible())
      assert.ok(!requests.some(url => /turn\.webp|typing\.webp|\.bin/.test(url)))
      await page.locator("#faq-2 summary").click()
      assert.ok(await page.locator("#faq-2 p").isVisible())
      assert.equal(await page.locator(".language-list button").count(), 22)
      assert.ok(await page.locator(".phrase-card[data-slot=center]").isVisible())
      assert.ok(await page.locator(".shortcut-hint").isVisible())
      assert.equal(await page.locator(".shortcut-hint").innerText(), english.shortcutHint)
      assert.deepEqual(await page.locator(".face-examples dt").allTextContents(), english.kaomojiQueries)
      assert.equal(await page.locator(".face-examples button").count(), 0)
      assert.equal(await page.locator(".media-switch button:disabled").count(), 2)
      assert.equal(await page.locator('.loops img[src$=".webp"]').count(), 4)
      assert.ok(!requests.some(reactionAnimation))
      await page.getByText(english.kaomojiQuestion, { exact: true }).click()
      assert.ok(await page.getByText(english.questions.at(-1)[1], { exact: true }).isVisible())
      await page.goto(address + introduction + "#comparison")
      assert.equal(await page.locator("tbody tr").count(), searches.length)
      assert.ok(await page.locator(".masthead").evaluate(header =>
        getComputedStyle(header).backgroundColor === getComputedStyle(document.documentElement).backgroundColor
      ))
      assert.ok(requests.every(url => url.startsWith(address)))
    })
  })
}

test("automated accessibility checks in both palettes", async t => {
  const browser = await engines.chromium.launch()
  t.after(() => browser.close())
  const { page } = await open(t, browser)
  for (const colorScheme of ["light", "dark"]) {
    await page.emulateMedia({ colorScheme })
    for (const route of ["", "blog/", introduction, "ar/", "ja/", "ar/" + introduction, "ja/blog/", "ja/blog/#get", "help/", "terms/", "privacy/", "licenses/"]) {
      await page.setViewportSize(route.startsWith("ar/") || route.startsWith("ja/") ? mobile : desktop)
      await page.goto(address + route)
      await page.evaluate(() => document.fonts.ready)
      if (route === "ja/blog/#get") {
        await page.locator('.foot [data-document="privacy"]').click()
        await page.locator("dialog .reader-content p").first().waitFor()
      }
      await page.addScriptTag({ content: axe.source })
      const failures = await page.evaluate(async () => {
        const { violations } = await window.axe.run()
        return violations.map(item => [item.id, item.nodes.map(node => [node.target, node.failureSummary])])
      })
      assert.deepEqual(failures, [], route + " " + colorScheme)
    }
  }
})
