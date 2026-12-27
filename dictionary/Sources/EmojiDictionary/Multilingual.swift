import Foundation

private let approximateKinds: Set<String> = ["word", "shortened", "condensed"]
private let exactKinds: Set<String> = [
  "emoji", "notation", "keycap", "symbol", "emoticon", "shortcode", "tone", "sensitive"
]

private func strong(_ hit: EmojiSearchResult?) -> Bool {
  guard let hit else { return false }
  return hit.via == nil && !approximateKinds.contains(hit.kind)
}

func hasCodePrefix(_ text: String) -> Bool {
  text.hasPrefix(":") || text.hasPrefix("：") || text.hasPrefix("﹕")
}

extension SearchIndex {
  private func isInflection(_ term: String, of match: String) -> Bool {
    guard !term.hasSpace else { return false }
    let form = normalize(match)
    guard term != form, form.utf16.count >= 2 else { return false }
    return pack.lemmas[term] == form
      || variations(term, locale, standalone: true, includeRepetitions: false)
        .contains {
          $0 == form || pack.lemmas[$0] == form
        }
  }

  func multilingual(
    _ query: String, _ options: EmojiSearchOptions, _ local: [EmojiSearchResult],
    _ fallbacks: [SearchIndex]
  ) -> [EmojiSearchResult] {
    let first = local.first
    if exactKinds.contains(first?.kind ?? "")
      || hasCodePrefix(query.trimmingCharacters(in: .whitespacesAndNewlines))
    {
      return local
    }
    let stem = normalize(query)
    guard !stem.isEmpty else { return local }
    let weak = !strong(first) || first?.kind == "common" && exact(stem).isEmpty
    let complete =
      options.prefix && stem.utf16.count >= 2
      && stem.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    guard weak || complete else { return local }
    var secondaryOptions = options
    secondaryOptions.prefix = complete
    secondaryOptions.fuzzy = false
    secondaryOptions.includeSensitive =
      options.includeSensitive
      && (local.isEmpty || weak && first?.via == "related" && stem.hasSpace)
    var secondary: [[EmojiSearchResult]] = []
    func localized(_ hit: EmojiSearchResult) -> EmojiSearchResult {
      guard let entry = lookup(hit.emoji) else { return hit }
      return EmojiSearchResult(
        entry, kind: hit.kind, match: hit.match, score: hit.score, via: hit.via,
        locale: hit.matchedLocale)
    }
    for other in fallbacks {
      let term = other.normalize(query)
      let hits = other.rankQuery(query, secondaryOptions, true)
      if weak, let top = hits.first, strong(top) {
        let literal = ["sensitive", "name", "regionName"].contains(top.kind)
        let shortPrefix = first?.via == "prefix" && stem.utf16.count <= 3
        if literal || first == nil && other.isInflection(term, of: top.match)
          || !shortPrefix
            && other.exact(term)
              .contains(where: {
                !approximateKinds.contains($0.kind) && $0.kind != "namePart"
              })
        {
          return hits.map(localized)
        }
      }
      if !complete { continue }
      let candidates = hits.filter { hit in
        hit.via == "prefix"
          || strong(hit) && !exactKinds.contains(hit.kind)
            && hit.kind != "common" && other.normalize(hit.match) == term
      }
      guard !candidates.isEmpty else { continue }
      secondary.append(candidates.map(localized))
    }
    var output = local.isEmpty && !secondary.isEmpty ? secondary.removeFirst() : local
    var inserted = 0
    for rank in 0..<(secondary.map(\.count).max() ?? 0) {
      for rows in secondary where rank < rows.count {
        let row = rows[rank]
        let slot = min(output.count, inserted == 0 ? 2 : 5)
        if let existing = output.firstIndex(where: { $0.base == row.base }) {
          if existing <= slot || strong(output[existing]) || row.score <= output[existing].score {
            continue
          }
          output.remove(at: existing)
        } else if output.count >= options.limit, row.via == "prefix",
          row.score < min(100, output[options.limit - 1].score)
        {
          continue
        }
        output.insert(row, at: slot)
        inserted += 1
        if inserted == 2 { return Array(output.prefix(options.limit)) }
      }
    }
    return Array(output.prefix(options.limit))
  }
}
