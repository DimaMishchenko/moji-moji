import Foundation

extension SearchIndex {
  private func symbolWords(_ raw: String, prefix: Bool, fuzzy: Bool, symbolsOnly: Bool) -> Scores {
    let index = pack.textSymbols.index
    let notation = pack.textSymbols.notation
    var hits: Scores = [:]
    let exact = baseForm(raw)
    if let ids = notation[exact] ?? notation[exact.lowercased()] {
      for id in ids { best(&hits, id, 105, "technical", raw) }
      return hits
    }

    let text = normalize(raw)
    guard !text.isEmpty else { return hits }
    func match(_ key: String, _ penalty: Int = 0, _ via: String? = nil) {
      guard let range = index.range(of: key) else { return }
      for i in range {
        let kind = pack.kinds[Int(index.fields[i])]
        if kind == "namePart", let via, via != "prefix" || text.utf16.count < 4 { continue }
        best(
          &hits, Int(index.identifiers[i]), Double(Int(index.scores[i]) - penalty), kind, key, via)
      }
    }
    let written = spelling(raw)
    if written != text { match(written) }
    if !symbolsOnly && stop.contains(text) { return hits }
    match(text)
    guard hits.isEmpty, pack.explicit[written] == nil else { return hits }
    let term = unwrap(text, pack.frames)
    if term != text { match(term, 2) }
    guard !term.isEmpty, hits.isEmpty, !term.spaceSeparatedWords.allSatisfy(context.contains)
    else { return hits }
    if term.hasSpace {
      let words = term.spaceSeparatedWords.filter { !stop.contains($0) }
      if (1...12).contains(words.count) {
        var counts: [Int: Int] = [:]
        for word in words {
          guard let range = index.range(of: word) else { break }
          for i in range { counts[Int(index.identifiers[i]), default: 0] += 1 }
        }
        for (id, count) in counts where count == words.count {
          best(&hits, id, 55, "combined", term)
        }
      }
    } else if term.utf16.count >= 3 {
      for form in variations(term, locale, standalone: true) where !stop.contains(form) {
        match(form, 10, "inflection")
      }
    }
    if hits.isEmpty, prefix, term.utf16.count >= 3 || continuous(term) {
      let start = lowerBound(index.keys, term)
      for key in index.keys[start...].prefix(64) {
        guard key.utf16.starts(with: term.utf16) else { break }
        match(key, 24 + min(20, key.utf16.count - term.utf16.count), "prefix")
      }
    }
    if hits.isEmpty, fuzzy, !term.hasSpace, (5...25).contains(term.utf16.count) {
      corrections(term, title: false, in: symbolTypos) { word, cost, _ in
        if word.utf16.count >= 5, cost <= 29 || term.utf16.count >= 7 {
          match(word, cost + 10, "correction")
        }
      }
    }
    return hits
  }

  func withSymbols(
    _ query: String, _ options: EmojiSearchOptions, _ emoji: [EmojiSearchResult],
    _ others: [SearchIndex]
  ) -> [EmojiSearchResult] {
    let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty, !hasCodePrefix(raw) else { return emoji }
    let glyph = codepoints(raw) ?? raw
    let symbol = lookupSymbol(glyph)
    let first = emoji.first?.kind ?? ""
    if let symbol,
      options.scope == .symbols || glyph.unicodeScalars.last == "\u{FE0E}"
        || direct[glyph] == nil
    {
      let mapped = ["symbol", "notation", "emoticon"].contains(first) ? emoji : []
      let hit = EmojiSearchResult(
        symbol, kind: "textSymbol", match: raw, score: 250, via: nil, locale: region)
      return Array((mapped + [hit]).prefix(options.limit))
    }
    guard !["emoji", "tone", "sensitive", "keycap", "emoticon"].contains(first)
    else { return emoji }
    let guesses =
      !emoji.isEmpty && emoji.allSatisfy { $0.via == "prefix" || $0.via == "correction" }
    let punctuation =
      !["symbol", "notation"].contains(first)
      && raw.unicodeScalars.contains {
        CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0)
      }
    guard emoji.count < options.limit || guesses || punctuation else { return emoji }
    let prefix = options.prefix && !emoji.contains { $0.via == nil }
    var matches: [Int: (hit: Hit, locale: String)] = [:]
    for dictionary in [self] + others {
      let hits = dictionary.symbolWords(
        raw, prefix: prefix, fuzzy: options.fuzzy && emoji.isEmpty && dictionary === self,
        symbolsOnly: options.scope == .symbols)
      for (id, hit) in hits where hit.score > (matches[id]?.hit.score ?? 0) {
        matches[id] = (hit, dictionary.region)
      }
    }
    guard !matches.isEmpty else { return emoji }
    let exact =
      (guesses || punctuation)
      && matches.values.contains { hit, _ in
        guard hit.via == nil else { return false }
        return guesses && ["name", "regionName", "alias", "technical"].contains(hit.kind)
          || punctuation && hit.kind == "technical" && hit.match == raw
      }
    let prioritized = exact ? [] : emoji
    let ceiling = prioritized.last?.score ?? .max
    let ordered = matches.sorted {
      let a = $0.value.hit.score
      let b = $1.value.hit.score
      return a == b ? $0.key < $1.key : a > b
    }
    return prioritized
      + ordered.prefix(options.limit - prioritized.count)
      .map { id, match in
        let hit = match.hit
        return EmojiSearchResult(
          textSymbols[id], kind: hit.kind, match: hit.match, score: min(ceiling, Int(hit.score)),
          via: hit.via, locale: match.locale)
      }
  }
}
