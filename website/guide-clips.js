export function enableGuideClips(container) {
  for (const link of container.querySelectorAll(".guide-clip a")) {
    const player = document.createElement("video")
    if (!player.canPlayType('video/mp4; codecs="avc1.64001f"')) continue
    player.playsInline = true
    player.muted = true
    player.setAttribute("aria-hidden", "true")

    const control = document.createElement("button")
    control.type = "button"
    control.className = "demo-control"
    control.setAttribute("aria-describedby", link.previousElementSibling.id)
    control.append(document.createElement("span"))

    function showState() {
      control.classList.toggle("paused", player.paused)
      control.setAttribute("aria-label", player.paused ? link.dataset.resume : link.dataset.pause)
    }

    function finish() {
      if (!player.isConnected) return
      const focused = document.activeElement === control
      player.pause()
      player.remove()
      control.remove()
      link.hidden = false
      if (focused) link.focus({ preventScroll: true })
    }

    function showFileLink() {
      finish()
      link.removeEventListener("click", start)
    }

    function play() {
      player.play().catch(error => {
        if (error.name !== "AbortError") showFileLink()
      })
      showState()
    }

    function start(event) {
      if (event.button || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
      event.preventDefault()
      link.hidden = true
      player.src = link.href
      control.style.removeProperty("--progress")
      link.after(player, control)
      play()
      control.focus({ preventScroll: true })
    }

    link.addEventListener("click", start)
    control.addEventListener("click", () => {
      if (player.paused) return play()
      player.pause()
      showState()
    })
    control.addEventListener("keydown", event => {
      if (event.key === "Escape") finish()
    })
    player.addEventListener("play", showState)
    player.addEventListener("pause", showState)
    player.addEventListener("timeupdate", () => {
      control.style.setProperty("--progress", (player.currentTime / player.duration || 0) * 100 + "%")
    })
    player.addEventListener("ended", finish)
    player.addEventListener("error", showFileLink)
    link.closest(".guide-examples").addEventListener("change", finish)
    window.addEventListener("hashchange", finish)
  }
}
