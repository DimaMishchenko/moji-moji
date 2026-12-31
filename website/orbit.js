const glyphs = ["🫠", "🪩", "🦋", "❤️‍🔥", "😭", "✌️", "🥹", "🍒", "🚀", "🫶", "✨", "🤩", "🍋", "🌼"]
const angles = [-16, 12, 24, 14, -12, 16, 16, -14, -8, -14, 11, 24, -18, -20]
const opening = [
  [15, 33, .92, 12, 23, .79], [31, 17, .54, 38, 15, .41],
  [65, 19, .5, 68, 19, .52], [83, 34, .87, 89, 28, .71],
  [108, 24, .93], [92, 56, .42],
  [81, 75, .93, 85, 82, .86], [66, 87, .5, 59, 91, .54],
  [42, 93, .6, 30, 90, .58], [25, 77, .77, 12, 81, .7],
  [10, 58, .35], [0, 84, 1.26],
  [-6, 46, .74], [100, 82, 1.09]
]
const wings = [
  [4.7, 32, .57, 9, 14, .61], [12, 14, .43, 26, 13, .33],
  [52, 12, .31, 59, 14, .39], [88, 16, .69, 89, 14, .64],
  [101, 25, 1.12], [96, 53, .42],
  [97, 77, .77, 104, 71, .67], [85, 90, .61, 78, 88, .61],
  [49, 103, .48, 51, 97, .44], [13, 89, .58, 15, 88, .66],
  [5, 66, .32], [0, 82, 1.01, -3, 73, .81],
  [-1, 43, .85, -5, 35, .57], [101, 40, .78, 105, 38, .67]
]
const arc = [
  [9, 49, .8, 3, 47, .57], [14, 17, .57, 18, 16, .47],
  [70, 13, .47, 64, 13, .34], [89, 19, .66, 90, 17, .54],
  [99, 15, 1.22], [83, 60, .65, 101, 63, .56],
  [95, 71, .83], [79, 84, .64, 77, 89, .56],
  [62, 95, .5, 52, 96, .37], [17, 74, .66, 17, 87, .55],
  [28, 91, .36], [6, 90, 1.15, -6, 77, .72],
  [0, 28, .9, -5, 22, .82], [100, 48, 1.16, 103, 37, .88]
]
const horizon = [
  [7, 20, .76, 11, 17, .63], [26, 14, .37, 26, 13, .28],
  [59, 24, .45], [83, 17, .69, 84, 17, .58],
  [100, 33, 1.05, 105, 28, .91], [98, 56, .42],
  [95, 83, .82, 90, 89, .76], [65, 91, .48, 68, 96, .49],
  [41, 85, .64], [15, 87, .73, 12, 88, .6],
  [3, 62, .29], [0, 70, .83, -5, 63, .8],
  [-3, 41, .96, -6, 37, .78], [87, 100, 1.2]
]

const flanks = [
  [5, 38, .82, -2, 33, .85], [8, 17, .59, 1, 18, .49],
  [36, 4, .45], [92, 20, .65, 101, 24, .56],
  [102, 30, 1.08], [93, 67, .69, 102, 69, .77],
  [98, 79, .76], [88, 91, .55, 96, 92, .39],
  [61, 104, .64], [8, 76, .66, -1, 80, .55],
  [3, 55, .4, 3, 53, .36], [0, 93, .92],
  [-4, 34, .9, -6, 60, .85], [99, 49, .93, 105, 50, 1.12]
]

const scenes = {
  main: { layout: opening },
  compare: { layout: wings, accents: { 0: "👀", 1: "✨", 9: "🤔" } },
  shortcut: { layout: arc, accents: { 0: "🔥", 3: "⚡️", 5: "👌", 7: "💬", 9: "👋" } },
  ai: { layout: horizon, accents: { 0: "💡", 3: "🪄", 5: "✨", 6: "🤯", 8: "🪐" } },
  languages: { layout: flanks, accents: { 0: "🌎", 1: "✈️", 3: "💬", 5: "🌏", 6: "🤗", 8: "🗺️" } },
  reactions: { layout: flanks, accents: { 0: "✨", 1: "💛", 3: "🪩", 5: "🎬", 6: "🍞", 8: "🐱" } },
  features: { layout: flanks, accents: { 0: "🫡", 1: "💫", 3: "🖼️", 5: "👋🏼", 6: "😎" } },
  faq: { layout: flanks, accents: { 0: "🤔", 3: "🔎", 5: "💬", 6: "💡", 8: "👀" } },
  get: { layout: opening, accents: { 0: "🥰", 3: "🎉", 6: "🤩", 7: "✨", 9: "🙌" } }
}

function position([x, y, scale, mobileX = x, mobileY = y, mobileScale = 0], index) {
  return `--x:${x}vw;--y:${y}svh;--scale:${scale};--mx:${mobileX}vw;--my:${mobileY}svh;--small:${mobileScale};--tilt:${angles[index]}deg;--delay:-${index * 2.71}s;--period:${9 + index % 6}s`
}

export function orbitMarkup() {
  const items = glyphs.map((glyph, i) =>
    `<span style="${position(opening[i], i)}"><i>${glyph}</i></span>`
  )
  return `<div class="orbit" dir="ltr" aria-hidden="true" data-scene="main">
    <div class="tracks"></div>
    <div class="satellites">${items.join("")}</div>
  </div>`
}

export function createOrbit(container, reduced) {
  const nodes = [...container.querySelectorAll(".satellites > span")]
  const pointer = matchMedia("(hover: hover) and (pointer: fine)")
  let pending
  let initialized = false
  let layout = opening

  function parallax(x, y) {
    if (reduced.matches || !pointer.matches) return
    cancelAnimationFrame(pending)
    pending = requestAnimationFrame(() => {
      container.style.setProperty("--dx", (x - .5) * 28 + "px")
      container.style.setProperty("--dy", (y - .5) * 28 + "px")
    })
  }
  addEventListener("resize", () => container.classList.remove("moving"))
  document.addEventListener("pointermove", e => parallax(e.clientX / innerWidth, e.clientY / innerHeight), { passive: true })
  document.addEventListener("pointerleave", () => parallax(.5, .5))

  function changeGlyph(node, next) {
    const previous = node.lastElementChild
    if (previous.textContent === next) return
    const icon = document.createElement("i")
    icon.textContent = next
    node.replaceChildren(icon)
    if (!initialized || reduced.matches || document.hidden) return
    node.prepend(previous)
    const outgoing = previous.animate([
      { opacity: 1, scale: 1 },
      { opacity: 0, scale: .29, rotate: "-21deg" }
    ], { duration: 203, easing: "cubic-bezier(.42,0,.49,1)", fill: "forwards" })
    outgoing.onfinish = () => previous.remove()
    icon.animate([
      { opacity: 0, scale: .31, rotate: "21deg" },
      { opacity: 1, scale: 1.04, offset: .78 },
      { opacity: 1, scale: 1, rotate: "0deg" }
    ], { delay: 144, duration: 365, easing: "cubic-bezier(.23,.05,.22,1)", fill: "backwards" })
  }

  return function setScene(name, results) {
    const scene = scenes[name]
    const accents = { ...scene.accents }
    if (name === "compare") {
      accents[3] = results[0]
      accents[7] = results[1]
    }
    container.classList.toggle("moving", initialized && !reduced.matches)
    container.dataset.scene = name
    for (const [i, node] of nodes.entries()) {
      if (layout !== scene.layout) node.style.cssText = position(scene.layout[i], i)
      changeGlyph(node, accents[i] || glyphs[i])
    }
    layout = scene.layout
    initialized = true
  }
}
