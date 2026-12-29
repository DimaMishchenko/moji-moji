export function examples(block = "") {
  if (!block.includes("![")) return []
  const labels = new Set()
  return block.split("\n").map(line => {
    const linked = /^\[(!\[.+)\]\((examples\/[a-z0-9]+(?:-[a-z0-9]+)*\.mp4)\)$/.exec(line)
    const match = /^!\[([^\[\]]+)\]\((examples\/[a-z0-9]+(?:-[a-z0-9]+)*\.webp) "([^"]+)"\)$/.exec(linked?.[1] ?? line)
    if (!match) throw new Error("Use a local example image with alt text and a label")
    const [, alt, src, label] = match
    if (!alt.trim() || !label.trim() || labels.has(label)) throw new Error("Check example label and description for " + src)
    labels.add(label)
    return { alt, src, label, clip: linked?.[2] }
  })
}

export function articleExamples({ showcase, sections }) {
  const blocks = [showcase, ...sections.flatMap(section => section.paragraphs)]
  return blocks.flatMap(examples)
}

export function exampleFiles(post) {
  const files = new Set()
  for (const { src, clip } of articleExamples(post)) {
    files.add(src)
    if (clip) files.add(clip)
  }
  return files
}
