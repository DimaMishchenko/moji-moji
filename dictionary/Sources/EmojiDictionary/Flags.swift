let pigments: Set<String> = [
  "red", "orange", "yellow", "green", "blue", "purple", "pink", "white", "black", "brown", "gray"
]

private let refinements = [
  "palm": "tree", "pine": "tree", "cedar": "tree", "maple": "leaf",
  "doubleEagle": "eagle", "nordic": "cross", "hexagram": "star"
]

private let shapes = Set([
  "horizontal", "vertical", "diagonal", "stripes", "cross", "saltire", "crescent", "sun", "star",
  "stars", "disc", "triangle", "diamond", "arms", "crown", "eagle", "bird", "leaf", "tree",
  "dragon",
  "lion", "sword", "shield", "ship", "moon", "animal", "flower", "jack", "wheel", "map", "waves",
  "checkers", "rainbow", "circle", "text", "plain", "skull", "legs"
])
.union(refinements.keys)

private func designTerms(
  _ phrase: String, _ written: String, _ design: FlagDesign, _ stop: Set<String>, _ compact: Bool
) -> [String]? {
  let units = Array(phrase.utf16)
  let surface = Array(written.utf16)
  var tokens: [String] = []
  var start = 0
  while start < units.count {
    if units[start] == 32 {
      start += 1
      continue
    }
    var end = start + min(units.count - start, design.longest)
    while end > start {
      if compact || end == units.count || units[end] == 32 {
        let part = String(decoding: units[start..<end], as: UTF16.self)
        if var keys = design.words[part] {
          if !design.exceptions.isEmpty {
            let original = String(
              decoding: surface.dropFirst(start).prefix(end - start), as: UTF16.self)
            keys = design.exceptions[original] ?? keys
          }
          if keys != ["join"] { tokens.append(contentsOf: keys) }
          break
        }
        if stop.contains(part) { break }
      }
      end -= 1
    }
    guard end > start else { return nil }
    start = end
  }
  return tokens.contains("flag") ? tokens : nil
}

private struct FlagRequirements {
  let colors: [String]
  let motifs: [String]
  let tints: [String: String]
  let starCount: Int?

  init?(_ terms: [String], after: Bool) {
    var tokens = terms
    if let plural = tokens.firstIndex(of: "plural"),
      let star = tokens[plural...].firstIndex(of: "star")
    {
      tokens[star] = "stars"
    }
    var colors = tokens.filter(pigments.contains)
    let motifs = tokens.filter(shapes.contains)
    guard !motifs.isEmpty || colors.count >= 2 else { return nil }
    func token(_ index: Int) -> String {
      tokens.indices.contains(index) ? tokens[index] : ""
    }
    var tints: [String: String] = [:]
    var starCount: Int?
    let direction = after ? 1 : -1
    for (index, shape) in tokens.enumerated() where shapes.contains(shape) {
      if shape == "star" || shape == "stars" {
        var nearby = [token(index - 1), token(index + 1)]
        if pigments.contains(token(index - 1)) { nearby.append(token(index - 2)) }
        if pigments.contains(token(index + 1)) { nearby.append(token(index + 2)) }
        starCount = nearby.lazy.compactMap { Int($0) }.first
      }
      let adjacent = token(index + direction)
      if pigments.contains(adjacent), colors.count < 3,
        !pigments.contains(token(index + 2 * direction))
      {
        tints[refinements[shape] ?? shape] = adjacent
      }
    }
    if colors.count == 2, let first = tokens.firstIndex(where: shapes.contains),
      (tokens.firstIndex(of: "on") ?? -1) > first
        || (tints.count == 1 && tints.values.first == colors.first)
    {
      colors.reverse()
    }
    self.colors = colors
    self.motifs = motifs
    self.tints = tints
    self.starCount = starCount
  }

  func paletteScore(_ palette: [String]) -> Double? {
    var remainder = palette
    var ordered = true
    var offset = 0
    for color in colors {
      guard let next = remainder.firstIndex(of: color) else { return nil }
      if next < offset { ordered = false }
      remainder.remove(at: next)
      offset = next
    }
    let extra = Set(remainder).subtracting(colors).count
    var score = colors.count == palette.count ? 8.0 : 0
    if ordered { score += 6 }
    if colors.first == palette.first { score += 4 }
    return score - 4 * Double(extra)
  }

  func shapeScore(_ pattern: FlagPattern) -> Double? {
    if let starCount, !pattern.counts.contains(starCount) { return nil }
    let symbols = pattern.symbols
    var score = 0.0
    for shape in motifs where !symbols.contains(shape) {
      switch shape {
      case "star" where symbols.contains("stars"):
        if starCount == nil { score -= 10 }
      case "shield" where symbols.contains("arms"), "arms" where symbols.contains("shield"):
        score -= 6
      default:
        return nil
      }
    }
    for (shape, color) in tints {
      let alternative = shape == "star" ? "stars" : shape == "moon" ? "crescent" : shape
      guard let paint = pattern.details[shape] ?? pattern.details[alternative] else { continue }
      if !paint.contains(color) || (starCount != nil && shape == "stars" && paint.count > 1) {
        return nil
      }
      score += 4
    }
    for symbol in symbols {
      if motifs.contains(symbol) || refinements[symbol] != nil { continue }
      if symbol == "horizontal" || symbol == "vertical" { continue }
      if symbol == "stripes" && motifs.isEmpty { continue }
      if symbol == "circle" && symbols.contains("disc") { continue }
      if symbol == "moon" && symbols.contains("crescent") { continue }
      score -= 2
    }
    return score
  }
}

func matchFlagDesign(
  _ pack: SearchPack, _ phrase: String, _ written: String, _ stop: Set<String>, _ compact: Bool
) -> Scores? {
  guard let tokens = designTerms(phrase, written, pack.design, stop, compact),
    let requirements = FlagRequirements(tokens, after: pack.design.after)
  else { return nil }
  var matches: Scores = [:]
  var strongest = 0.0
  for pattern in pack.design.patterns {
    guard let visual = requirements.shapeScore(pattern),
      let palette = requirements.paletteScore(pattern.palette)
    else { continue }
    let region = pack.entries[pattern.id].subgroup.hasSuffix("-flag")
    let score = 150 + palette + visual + pattern.weight + (region ? 3 : 0)
    best(&matches, pattern.id, score, "flagDesign", phrase)
    strongest = max(strongest, score)
  }
  return matches.filter { $0.value.score >= strongest - 12 }
}
