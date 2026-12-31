export const reactions = [
  ["pounce", "mishu-cool"],
  ["peek", "rumi-love-you"],
  ["lick", "pakhi-rock-on"],
  ["bob", "mishu-busy-typing"]
].map(([gif, sticker]) => ({
  gif: `assets/reactions/${gif}.loop.webp`,
  gifStill: `assets/reactions/${gif}.webp`,
  sticker: `assets/reactions/${sticker}.loop.webp`,
  stickerStill: `assets/reactions/${sticker}.webp`
}))
