import { readFile } from "node:fs/promises"
import { extname } from "node:path"
import { chromium, webkit, firefox } from "playwright"

export const address = "https://pages.test/moji-moji/"
export const engines = { chromium, webkit, firefox }
export const build = new URL("../build/", import.meta.url)
const types = {
  ".js": "application/javascript", ".mjs": "application/javascript", ".css": "text/css",
  ".gif": "image/gif", ".png": "image/png", ".jpg": "image/jpeg", ".webp": "image/webp", ".avif": "image/avif",
  ".mp4": "video/mp4", ".html": "text/html; charset=utf-8", ".xml": "application/xml"
}

export async function visit(browser, options = {}, prefix = address) {
  const context = await browser.newContext(options)
  const errors = []
  const requests = []
  await context.route("**/*", async route => {
    const url = route.request().url()
    if (url.startsWith("blob:" + new URL(prefix).origin + "/")) return route.continue()
    requests.push(url)
    if (!url.startsWith(prefix)) {
      errors.push("External request to " + url)
      return route.abort()
    }
    const path = url.slice(prefix.length).split("?")[0]
    const file = path.endsWith("/") || !path ? path + "index.html" : path
    try {
      const body = await readFile(new URL(file, build))
      const contentType = types[extname(file)] || "text/plain"
      return route.fulfill({ contentType, body })
    } catch (error) {
      errors.push(error.message)
      return route.fulfill({ status: 404 })
    }
  })
  const page = await context.newPage()
  page.setDefaultTimeout(7500)
  page.on("pageerror", error => errors.push(error.message))
  return { context, page, errors, requests }
}
