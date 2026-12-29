export function enableEmojiCopy(container) {
  const cells = container.querySelectorAll(".copy-table tbody th")
  if (!cells.length || !navigator.clipboard?.writeText) return
  const table = cells[0].closest("table")
  const labels = table.dataset
  const hint = document.createElement("p")
  hint.className = "copy-hint"
  hint.textContent = labels.hint
  table.before(hint)
  const feedback = document.createElement("span")
  feedback.className = "copy-feedback"
  feedback.setAttribute("role", "status")
  cells[0].closest("article").append(feedback)
  let reset

  for (const cell of cells) {
    const glyph = cell.textContent
    const name = cell.nextElementSibling.textContent
    const text = document.createElement("bdi")
    text.textContent = glyph
    const button = document.createElement("button")
    button.type = "button"
    button.setAttribute("aria-label", labels.copy.replace("{emoji}", name))
    button.append(text)
    cell.replaceChildren(button)
    button.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(glyph)
        feedback.textContent = labels.copied.replace("{emoji}", name)
      } catch {
        window.getSelection().selectAllChildren(text)
        feedback.textContent = labels.select.replace("{emoji}", name)
      }
      clearTimeout(reset)
      reset = setTimeout(() => { feedback.textContent = "" }, 2600)
    })
  }
}
