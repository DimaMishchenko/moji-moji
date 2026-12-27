export const pigments = "red orange yellow green blue purple pink white black brown gray".split(" ")
export const refinements = {
  palm: "tree", pine: "tree", cedar: "tree", maple: "leaf",
  doubleEagle: "eagle", nordic: "cross", hexagram: "star"
}
export const shapes = ("horizontal vertical diagonal stripes cross saltire crescent sun star stars disc triangle diamond "
  + "arms crown eagle bird leaf tree dragon lion sword shield ship moon animal flower jack wheel map waves checkers "
  + "rainbow circle text plain skull legs").split(" ").concat(Object.keys(refinements))

function designTerms(phrase, written, design, stop, compact) {
  const tokens = []
  let start = 0
  while (start < phrase.length) {
    if (phrase[start] === " ") {
      start++
      continue
    }
    let end = Math.min(phrase.length, start + design.longest)
    for (; end > start; end--) {
      if (!compact && end !== phrase.length && phrase[end] !== " ") continue
      const part = phrase.slice(start, end)
      if (Object.hasOwn(design.words, part)) {
        const surface = written.slice(start, end)
        const key = Object.hasOwn(design.exceptions, surface) ? design.exceptions[surface] : design.words[part]
        if (Array.isArray(key)) tokens.push(...key)
        else if (key !== "join") tokens.push(key)
        break
      }
      if (stop.has(part)) break
    }
    if (end === start) return
    start = end
  }
  if (tokens.includes("flag")) return tokens
}

function requirements(tokens, after) {
  const colors = tokens.filter(token => pigments.includes(token))
  if (tokens.includes("plural")) {
    const index = tokens.indexOf("star", tokens.indexOf("plural"))
    if (index >= 0) tokens[index] = "stars"
  }
  const motifs = tokens.filter(token => shapes.includes(token))
  if (!motifs.length && colors.length < 2) return
  const tints = new Map()
  let count
  for (const [i, token] of tokens.entries()) {
    if (!shapes.includes(token)) continue
    if (token === "star" || token === "stars") {
      const nearby = [tokens[i - 1], tokens[i + 1]]
      if (pigments.includes(tokens[i - 1])) nearby.push(tokens[i - 2])
      if (pigments.includes(tokens[i + 1])) nearby.push(tokens[i + 2])
      count = nearby.find(Number.isInteger)
    }
    const adjacent = tokens[i + (after ? 1 : -1)]
    const list = pigments.includes(tokens[i + (after ? 2 : -2)])
    if (pigments.includes(adjacent) && colors.length < 3 && !list) tints.set(refinements[token] ?? token, adjacent)
  }
  if (colors.length === 2 && motifs.length && (tokens.indexOf("on") > tokens.indexOf(motifs[0])
      || (tints.size === 1 && tints.values().next().value === colors[0]))) colors.reverse()
  return { colors, motifs, tints, count }
}

function scorePalette(colors, palette) {
  const remainder = palette.slice()
  let ordered = true
  let offset = 0
  for (const color of colors) {
    const next = remainder.indexOf(color)
    if (next < 0) return
    if (next < offset) ordered = false
    remainder.splice(next, 1)
    offset = next
  }
  const exact = colors.length === palette.length
  const extra = new Set(remainder.filter(item => !colors.includes(item)))
  return (exact ? 8 : 0) + (ordered ? 6 : 0) + (colors[0] === palette[0] ? 4 : 0) - 4 * extra.size
}

function scoreShapes({ motifs, tints, count }, actual, details) {
  if (count && !details.counts?.includes(count)) return
  let score = 0
  for (const shape of motifs) {
    if (actual.includes(shape)) continue
    if (shape === "star" && actual.includes("stars")) score -= count ? 0 : 10
    else if (shape === "shield" && actual.includes("arms")) score -= 6
    else if (shape === "arms" && actual.includes("shield")) score -= 6
    else return
  }
  for (const [shape, color] of tints) {
    const paint = details[shape] ?? (shape === "star" ? details.stars : shape === "moon" ? details.crescent : null)
    if (!paint) continue
    if (!paint.includes(color) || (count && shape === "stars" && paint.length > 1)) return
    score += 4
  }
  for (const shape of actual) {
    if (motifs.includes(shape) || refinements[shape] || ["horizontal", "vertical"].includes(shape)) continue
    if (shape === "stripes" && !motifs.length) continue
    if (shape === "circle" && actual.includes("disc")) continue
    if (shape === "moon" && actual.includes("crescent")) continue
    score -= 2
  }
  return score
}

export function matchFlagDesign(pack, phrase, written, stop, compact) {
  const { design, entries } = pack
  const tokens = designTerms(phrase, written, design, stop, compact)
  const constraints = tokens && requirements(tokens, design.after)
  if (!constraints) return
  const matches = new Map()
  let strongest = 0
  for (const [id, palette, symbols, details, weight] of design.patterns) {
    const visual = scoreShapes(constraints, symbols, details)
    if (visual === undefined) continue
    const paletteScore = scorePalette(constraints.colors, palette)
    if (paletteScore === undefined) continue
    const region = entries[id].subgroup.endsWith("-flag")
    const score = 150 + paletteScore + visual + weight + (region ? 3 : 0)
    if (score > (matches.get(id)?.score ?? 0)) matches.set(id, { score, kind: "flagDesign", match: phrase })
    strongest = Math.max(strongest, score)
  }
  for (const [id, row] of matches) {
    if (row.score < strongest - 12) matches.delete(id)
  }
  return matches
}
