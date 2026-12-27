async function showMacDownload() {
  const button = document.querySelector(".download")
  const response = await fetch("https://api.github.com/repos/DimaMishchenko/moji-moji/releases/latest", {
    credentials: "omit",
    referrerPolicy: "no-referrer"
  })
  if (!response.ok && response.status !== 404) return
  const release = response.ok ? await response.json() : null
  const available = release?.assets.some(asset => asset.name === "MojiMoji.dmg" && asset.state === "uploaded")
  if (available) {
    button.href += "/latest/download/MojiMoji.dmg"
  } else {
    button.removeAttribute("href")
    button.setAttribute("aria-disabled", "true")
  }
  button.querySelector("strong").textContent = "Download for Mac"
  button.querySelector("span").textContent = available ? "Apple silicon · macOS 26+" : "Coming soon"
}

showMacDownload().catch(() => {})
