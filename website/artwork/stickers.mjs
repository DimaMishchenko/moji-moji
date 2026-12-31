import { execFileSync } from "node:child_process"
import { basename, join } from "node:path"
import { fileURLToPath } from "node:url"
import { reactions } from "../scripts/reactions.mjs"

const source = process.argv[2]
if (!source) throw new Error("Pass the folder containing the WebM and PNG stickers listed in Artwork.md")
const site = fileURLToPath(new URL("../", import.meta.url))
const scale = "scale=296:296:flags=lanczos"

for (const { sticker, stickerStill } of reactions) {
  const input = join(source, basename(stickerStill, ".webp"))
  execFileSync("ffmpeg", [
    "-v", "error", "-y", "-c:v", "libvpx-vp9", "-i", input + ".webm", "-an",
    "-vf", "fps=12," + scale + ",format=yuva420p", "-c:v", "libwebp_anim",
    "-quality", "62", "-compression_level", "5", "-loop", "0", join(site, sticker)
  ])
  execFileSync("ffmpeg", [
    "-v", "error", "-y", "-i", input + ".png", "-vf", scale + ",format=rgba",
    "-frames:v", "1", "-c:v", "libwebp", "-quality", "84", join(site, stickerStill)
  ])
}
