import { execFileSync } from "node:child_process"
import { join } from "node:path"
import { fileURLToPath } from "node:url"

const source = process.argv[2]
if (!source) throw new Error("Pass the folder containing the four original clips listed in Artwork.md")
const output = fileURLToPath(new URL("../assets/reactions/", import.meta.url))
const wide = "scale=320:240:flags=lanczos"
const tall = "scale=300:324:flags=lanczos"

function clip(file, name, start, duration, poster, filters) {
  const path = join(output, name)
  execFileSync("ffmpeg", [
    "-v", "error", "-y", "-ss", String(start), "-t", String(duration), "-i", join(source, file), "-an",
    "-filter_complex", filters.join(",") + ",split[loop][still];[still]select=eq(n\\," + poster + ")[poster]",
    "-map", "[loop]", "-c:v", "libwebp_anim", "-quality", "67", "-compression_level", "5", "-loop", "0", path + ".loop.webp",
    "-map", "[poster]", "-frames:v", "1", "-c:v", "libwebp", "-quality", "85", path + ".webp"
  ])
}

clip("Cat_Jumpscare.webm", "pounce", 6.228, 0.616, 0, [
  "setpts=1.38*(PTS-STARTPTS)", "fps=15", "crop=1360:1020:360:0",
  "eq=brightness=0.027:saturation=1.09", "unsharp=5:5:0.6", wide, "setsar=1", "format=yuv420p",
  "split[forward][back];[back]reverse", "tpad=start_mode=clone:start=3[reverse];[reverse][forward]concat=n=2:v=1:a=0"
])
clip("Cute_Colorful_Bird_on_Walking_on_Ledge.webm", "peek", 0.902, 2.4, 3, [
  "setpts=0.8*(PTS-STARTPTS)", "fps=25/2", "crop=408:442:4:240",
  "eq=contrast=1.045:saturation=1.06", tall, "setsar=1", "format=yuv420p"
])
clip("Miss_Oreo_(O-Dog).webm", "lick", 35.99, 1.04, 7, [
  "setpts=1.26*(PTS-STARTPTS)", "fps=15", "crop=442:478:81:0",
  "colorbalance=bm=-0.11:bs=-0.06:rh=0.05:rm=0.056:pl=1", "eq=contrast=1.015:gamma=1.08:saturation=0.9",
  tall, "setsar=1", "format=yuv420p"
])
clip("Owl_circling_its_head_repeatedly.gif", "bob", 0, 0.64, 14, [
  "setpts=2.25*(PTS-STARTPTS)", "fps=25/2", "crop=440:330:56:6",
  "curves=all=0/0 0.06/0.17 0.15/0.398 0.38/0.64 1/1", "colorbalance=gm=-0.055:gs=-0.066:rm=0.028:pl=1",
  wide, "setsar=1", "format=yuv420p"
])
