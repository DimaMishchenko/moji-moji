import { createOrbit } from "./orbit.js"
import { enableWordmark } from "./wordmark.js"

(() => {
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)")
  const find = selector => document.querySelector(selector)
  const all = selector => [...document.querySelectorAll(selector)]
  const root = document.documentElement
  const inlineDirection = root.dir === "rtl" ? -1 : 1

  const setScene = createOrbit(find(".orbit"), reduceMotion)
  const searches = JSON.parse(find("#searches").textContent)
  const segmenter = new Intl.Segmenter(root.lang)
  const letters = query => Array.from(segmenter.segment(query), item => item.segment)
  const choices = all(".queries button")
  const panels = all(".panel")
  const fields = all(".panel .term")
  const popup = find(".popup")
  const answer = find(".inserted")
  const reply = find(".reply")
  const status = find("#selection-status")
  const easing = "cubic-bezier(.2,.8,.2,1)"
  let current = searches[0]

  function renderResults(target, query, glyphs) {
    target.querySelector(".term").textContent = query
    const grid = target.querySelector(".native-grid")
    grid.replaceChildren(...glyphs.map(glyph => {
      const item = document.createElement("span")
      item.textContent = glyph
      return item
    }))
  }

  function reveal(element, offset, duration) {
    if (reduceMotion.matches) return
    element.getAnimations().forEach(effect => effect.cancel())
    element.animate([
      { opacity: .14, transform: "translateY(" + offset + "px)" },
      { opacity: 1, transform: "none" }
    ], { duration, easing })
  }

  function changeSearch(index) {
    if (current === searches[index]) return
    current = searches[index]
    const { query, moji } = current
    choices.forEach((choice, i) => choice.setAttribute("aria-pressed", index === i))
    for (const [i, panel] of panels.entries()) {
      const glyphs = i === 0 ? current.apple : moji
      renderResults(panel, query, glyphs)
      const [term, results] = panel.querySelectorAll(".accessible-results bdi")
      term.textContent = query
      results.textContent = glyphs.join(" ") || panel.querySelector(".native-empty").textContent
      reveal(panel.querySelector(glyphs.length ? ".native-grid" : ".native-empty"), 7, 290)
    }
    if (chapter === "compare") setScene("compare", moji)
    renderResults(popup, query, moji)
    reply.textContent = current.reply
    answer.textContent = moji[0]
  }

  choices.forEach((button, index) => {
    button.addEventListener("click", () => selectExample(index))
    button.addEventListener("keydown", event => {
      if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return
      event.preventDefault()
      const next = (index + (event.key === "ArrowLeft" ? -1 : 1) * inlineDirection + choices.length) % choices.length
      choices[next].focus({ preventScroll: true })
      selectExample(next)
    })
  })

  const languages = all(".language-list button")
  const phrases = all(".phrase-card")
  const phraseStatus = find("#phrase-status")
  const wrap = index => (index + languages.length) % languages.length
  function chooseLanguage(index) {
    if (phrases[index].dataset.slot === "center") return
    const slots = new Map([[wrap(index - 1), "left"], [index, "center"], [wrap(index + 1), "right"]])
    for (const [i, card] of phrases.entries()) {
      const slot = slots.get(i)
      card.hidden = !slot
      card.dataset.slot = slot || ""
      card.querySelector("button").disabled = i === index
      languages[i].setAttribute("aria-pressed", i === index)
      if (!slot || reduceMotion.matches) continue
      card.getAnimations().forEach(animation => animation.cancel())
      for (const part of card.querySelectorAll("figcaption,b,span")) reveal(part, 6, 250)
    }
    const selected = phrases[index]
    phraseStatus.lang = selected.lang
    phraseStatus.textContent = selected.innerText
  }
  languages.forEach((button, index) => {
    const card = phrases[index].querySelector("button")
    card.disabled = phrases[index].dataset.slot === "center"
    card.addEventListener("click", event => {
      chooseLanguage(index)
      if (event.detail === 0) languages[index].focus({ preventScroll: true })
    })
    button.disabled = false
    button.addEventListener("click", () => chooseLanguage(index))
    button.addEventListener("keydown", event => {
      if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return
      event.preventDefault()
      const next = wrap(index + (event.key === "ArrowLeft" ? -inlineDirection : inlineDirection))
      languages[next].focus()
      chooseLanguage(next)
    })
  })

  const conversation = find(".conversation")
  const phraseDeck = find(".phrases")
  const selection = find(".highlight")
  const entrance = new IntersectionObserver(entries => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue
      entrance.unobserve(entry.target)
      if (reduceMotion.matches) continue
      if (entry.target === conversation) {
        for (const [i, row] of all(".exchange").entries()) {
          row.querySelector("p").animate([
            { opacity: 0, translate: "0 22px", scale: .96 },
            { opacity: 1, translate: "0 0", scale: 1 }
          ], { duration: 440, delay: i * 410, easing, fill: "backwards" })
          row.querySelector("span").animate([
            { opacity: 0, scale: .4, translate: "0 21px" },
            { opacity: 1, scale: 1.12, translate: "0 -4px", offset: .56 },
            { opacity: 1, scale: 1, translate: "0 0" }
          ], { duration: 390, delay: 224 + i * 410, easing: "ease-out", fill: "backwards" })
        }
      } else if (entry.target === selection) {
        selection.querySelector(".snippet span").animate([
          { backgroundSize: "0% 100%" },
          { backgroundSize: "100% 100%" }
        ], { duration: 315, delay: 125, easing, fill: "backwards" })
        selection.querySelector(".suggestions").animate([
          { opacity: 0, scale: .8, translate: "0 -9px", rotate: "2deg" },
          { opacity: 1, scale: 1.04, translate: "0 1px", rotate: "-6deg", offset: .7 },
          { opacity: 1, scale: 1, translate: "0 0", rotate: "-5deg" }
        ], { duration: 410, delay: 385, easing, fill: "backwards" })
      } else {
        for (const card of phrases.filter(card => !card.hidden)) {
          const slot = card.dataset.slot
          const x = slot === "left" ? 65 : slot === "right" ? -65 : 0
          card.animate([
            { opacity: 0, translate: x + "% 15px", rotate: x / 10 + "deg", scale: .92 },
            { opacity: 1, translate: "0 0", rotate: "0deg", scale: 1 }
          ], { duration: 650, easing, delay: x ? 95 : 0, fill: "backwards" })
        }
      }
    }
  }, { threshold: .22 })
  entrance.observe(conversation)
  entrance.observe(phraseDeck)
  entrance.observe(selection)

  const wave = find(".wave")
  const tones = all(".tones button")
  for (const button of tones) {
    button.addEventListener("click", () => {
      for (const option of tones) option.setAttribute("aria-pressed", option === button)
      wave.textContent = button.textContent
      if (reduceMotion.matches) return
      wave.getAnimations().forEach(animation => animation.cancel())
      wave.animate([0, -15, 14, -8, 7, 0].map(angle => ({ transform: "rotate(" + angle + "deg)" })), { duration: 675, easing: "ease-in-out" })
    })
  }

  const gallery = find(".gallery")
  const cards = all(".gallery article")
  const previous = find(".previous")
  const next = find(".next")
  function cardPosition(index) {
    return Math.min(gallery.scrollWidth - gallery.clientWidth, Math.abs(cards[index].offsetLeft - cards[0].offsetLeft))
  }
  function updateGallery() {
    const left = Math.abs(gallery.scrollLeft)
    const previousIndex = cards.findLastIndex((_, i) => cardPosition(i) < left - 1)
    const nextIndex = cards.findIndex((_, i) => cardPosition(i) > left + 1)
    for (const [button, index] of [[previous, previousIndex], [next, nextIndex]]) {
      button.disabled = index < 0
      if (index >= 0) {
        button.dataset.index = index
        button.setAttribute("aria-label", cards[index].querySelector("h3").textContent)
      }
    }
  }
  for (const button of [previous, next]) {
    button.addEventListener("click", () => {
      gallery.scrollTo({ left: inlineDirection * cardPosition(Number(button.dataset.index)), behavior: reduceMotion.matches ? "instant" : "smooth" })
    })
  }
  gallery.addEventListener("scroll", updateGallery, { passive: true })
  new ResizeObserver(updateGallery).observe(gallery)

  const sections = all("main > section, #get")
  const links = all(".chapters a, .full-nav a, .compact-nav a")
  const compare = find("#compare")
  const lesson = find(".lesson")
  const comparisonButton = find("#compare .playback")
  const shortcutButton = find("#shortcut .playback")
  const mediaButton = find(".media-picker .playback")
  const loops = find(".loops")
  const previews = all(".loops img")
  const formats = all(".media-switch button")
  let chapter
  let cycle

  enableWordmark(find("#headline"), reduceMotion)

  const hold = 2520
  const erase = 270
  const gap = 90
  const type = 570
  const period = hold + erase + gap + type
  compare.style.setProperty("--period", period + "ms")
  let comparisonPaused = false
  let shortcutPaused = false
  let mediaPaused = false
  let mediaVisible = false

  function startRotation() {
    const next = (searches.indexOf(current) + 1) % searches.length
    const from = letters(current.query)
    const to = letters(searches[next].query)
    const start = performance.now()
    function edit() {
      const elapsed = performance.now() - start
      if (elapsed >= period) {
        compare.classList.remove("editing")
        changeSearch(next)
        startRotation()
        return
      }
      const deleting = elapsed < hold + erase
      const sequence = deleting ? from : to
      const since = deleting ? hold : hold + erase + gap
      const interval = (deleting ? erase : type) / sequence.length
      const count = Math.max(0, Math.floor((elapsed - since) / interval))
      const length = deleting ? sequence.length - count - 1 : count
      const text = sequence.slice(0, length).join("")
      compare.classList.add("editing")
      for (const field of fields) field.textContent = text
      cycle = setTimeout(edit, Math.ceil(since + (count + 1) * interval - elapsed))
    }
    cycle = setTimeout(edit, hold)
  }

  function updateButton(button, paused) {
    button.hidden = reduceMotion.matches
    button.classList.toggle("paused", paused)
    button.setAttribute("aria-label", paused ? button.dataset.play : button.dataset.pause)
  }

  function syncPlayback() {
    const ready = !reduceMotion.matches && !document.hidden && !find(".tools details[open]")
    updateButton(comparisonButton, comparisonPaused)
    updateButton(shortcutButton, shortcutPaused)
    updateButton(mediaButton, mediaPaused)
    const playing = ready && mediaVisible && !mediaPaused
    const format = loops.classList.contains("cutouts") ? "sticker" : "gif"
    const key = playing ? format : format + "Still"
    for (const image of previews) {
      const source = image.dataset[key]
      if (image.getAttribute("src") !== source) image.src = source
    }
    lesson.classList.toggle("demonstrating", !reduceMotion.matches)
    lesson.classList.toggle("paused", !ready || chapter !== "shortcut" || shortcutPaused)
    if (ready && chapter === "compare" && !comparisonPaused) {
      if (cycle) return
      compare.classList.add("rotating")
      startRotation()
    } else if (cycle) {
      clearTimeout(cycle)
      cycle = undefined
      compare.classList.remove("rotating", "editing")
      for (const field of fields) field.textContent = current.query
    }
  }

  function selectExample(index) {
    comparisonPaused = true
    changeSearch(index)
    status.textContent = current.query + " · " + current.moji[0]
    syncPlayback()
  }

  comparisonButton.addEventListener("click", () => {
    comparisonPaused = !comparisonPaused
    status.textContent = ""
    syncPlayback()
  })
  shortcutButton.addEventListener("click", () => {
    shortcutPaused = !shortcutPaused
    syncPlayback()
  })
  mediaButton.addEventListener("click", () => {
    mediaPaused = !mediaPaused
    syncPlayback()
  })
  new IntersectionObserver(([entry]) => {
    mediaVisible = entry.isIntersecting
    syncPlayback()
  }).observe(loops)
  formats.forEach((button, index) => {
    button.disabled = false
    button.addEventListener("click", () => {
      if (button.getAttribute("aria-pressed") === "true") return
      for (const format of formats) format.setAttribute("aria-pressed", format === button)
      loops.classList.toggle("cutouts", index === 1)
      loops.setAttribute("aria-label", index === 1 ? loops.dataset.stickers : loops.dataset.gifs)
      syncPlayback()
      reveal(loops, 6, 250)
    })
    button.addEventListener("keydown", event => {
      if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return
      event.preventDefault()
      const next = formats[1 - index]
      next.focus({ preventScroll: true })
      next.click()
    })
  })
  document.addEventListener("visibilitychange", syncPlayback)
  document.addEventListener("toggle", syncPlayback, true)
  reduceMotion.addEventListener("change", syncPlayback)

  function updateSection() {
    const visible = sections.find(section => {
      const { bottom, height } = section.getBoundingClientRect()
      return bottom > Math.min(height, innerHeight) / 2
    })
    if (!visible) return
    const id = visible.id || "main"
    if (chapter === id) return
    chapter = id
    setScene(chapter, current.moji)
    syncPlayback()
    for (const link of links) {
      if (link.hash === "#" + chapter) link.setAttribute("aria-current", "location")
      else link.removeAttribute("aria-current")
    }
  }

  updateSection()
  addEventListener("scroll", updateSection, { passive: true })
  addEventListener("resize", updateSection)
  addEventListener("pageshow", updateSection)
  new ResizeObserver(updateSection).observe(document.body)
})()
