const picks = ["❤️", "🔥", "👍", "😀"]
const duration = 1520
const pop = "cubic-bezier(.18,.84,.21,1)"
const settle = "cubic-bezier(.3,0,.2,1)"

function reach(half, side) {
  const move = (offset, x, easing = settle) => ({
    offset, transform: `translateX(${side * x}em)`, easing
  })
  half.animate([
    move(0, 0), move(.085, -.042), move(.115, -.042, pop),
    move(.245, .386), move(.345, .345), move(.68, .345, "ease-in"),
    move(.89, -.042), move(.955, .01), move(1, 0)
  ], duration)
  const tilt = (offset, angle) => ({ offset, transform: `rotate(${side * angle}deg)`, easing: settle })
  half.querySelector("i").animate([
    tilt(0, 0), tilt(.09, 3), tilt(.235, -7), tilt(.36, 0),
    tilt(.67, 0), tilt(.82, 9), tilt(.9, 3), tilt(1, 0)
  ], duration)
}

function reveal(pick) {
  pick.animate([
    { offset: .125, opacity: 0, transform: "translateY(25%) scale(.12) rotate(-12deg)", easing: pop },
    { offset: .27, opacity: 1, transform: "translateY(-9%) scale(1.09) rotate(6deg)", easing: settle },
    { offset: .37, opacity: 1, transform: "none" },
    { offset: .65, opacity: 1, transform: "none", easing: settle },
    { offset: .715, opacity: 1, transform: "translateY(6%) scale(.94)", easing: "ease-in" },
    { offset: .845, opacity: 0, transform: "translateY(-91%) scale(.38) rotate(-13deg)" },
    { offset: 1, opacity: 0 }
  ], duration)
}

export function enableWordmark(heading, reduced) {
  const button = heading.querySelector(".greeting")
  const halves = button.querySelectorAll("span")
  const pick = button.querySelector("b")
  const status = heading.querySelector("[role=status]")
  let next = 0

  function choose() {
    pick.textContent = picks[next++ % picks.length]
    if (reduced.matches) {
      button.classList.add("picked")
      return
    }
    const current = pick.getAnimations()[0]
    if (current && current.currentTime < .8 * duration) {
      for (const effect of button.getAnimations({ subtree: true })) {
        effect.currentTime = Math.min(effect.currentTime, duration * .36)
      }
      return
    }
    halves.forEach((half, index) => reach(half, index ? 1 : -1))
    reveal(pick)
  }

  const welcome = setTimeout(() => {
    if (reduced.matches || document.hidden || scrollY || document.querySelector(".tools details[open]")) return
    choose()
  }, 960)

  button.disabled = false
  button.addEventListener("click", () => {
    clearTimeout(welcome)
    choose()
    status.textContent = pick.textContent
  })
  reduced.addEventListener("change", () => {
    clearTimeout(welcome)
    for (const effect of button.getAnimations({ subtree: true })) effect.cancel()
    button.classList.remove("picked")
  })
}
