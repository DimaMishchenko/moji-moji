import { cpSync, readdirSync, rmSync, writeFileSync } from "node:fs"
import { documents } from "./documents.mjs"
import { read, root } from "./site.mjs"

const output = root + "preview/"
const offline = documents.map(doc => `<template id="offline-${doc.id}">${doc.content}</template>`).join("\n")
rmSync(output, { recursive: true, force: true })
cpSync(root + "build", output, { recursive: true })
for (const path of readdirSync(output, { recursive: true })) {
  if (!path.endsWith("index.html")) continue
  const source = read("build/" + path).replace("</body>", () => offline + "\n</body>")
  const html = source.replace(/(<a [^>]*?href=")(?!https?:|mailto:)([^"#]+\/)(#[^"]*)?"/g, '$1$2index.html$3"')
  writeFileSync(output + path, html)
}
console.log("Open website/index.html for the offline preview.")
