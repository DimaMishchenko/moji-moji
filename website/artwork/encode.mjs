import { execFileSync } from "node:child_process"
import { fileURLToPath } from "node:url"

const root = fileURLToPath(new URL("../", import.meta.url))
const output = root + "assets/studio/"
const source = root + "tmp/scenes/laptop/laptop.png"

function webp(path, name, quality, width) {
  const size = width ? ["-resize", String(width), "0"] : []
  execFileSync("cwebp", [
    "-quiet", "-m", "6", "-q", String(quality), "-alpha_q", "94",
    ...size, path, "-o", output + name + ".webp"
  ])
}

webp(source, "laptop", 93)
webp(source, "small", 88, 1080)
execFileSync("avifenc", [
  "--yuv", "444", "-j", "4", "-q", "76", "--qalpha", "95", "-s", "6",
  source, output + "laptop.avif"
])
webp(root + "assets/moji-moji.png", "icon", 93, 344)
execFileSync("swift", ["artwork/categories.swift"], { cwd: root })
execFileSync("cwebp", [
  "-quiet", "-lossless", "-z", "9", root + "tmp/categories.png", "-o", output + "categories.webp"
])
