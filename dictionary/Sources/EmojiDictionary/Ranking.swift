import Foundation

private let similarSeries: Set<String> = [
  "clock", "moon", "circle", "square", "heart", "book", "diamond", "banknote"
]

private let exactInput = regex(#"^[\p{L}\p{M}\p{N}]+(?:[- '’ʼ][\p{L}\p{M}\p{N}]+)*\+?$"#)

extension SearchIndex {
  func supported(_ id: Int, _ maxVersion: Double) -> Bool {
    maxVersion.isInfinite || (Double(entries[id].version) ?? .infinity) <= maxVersion
  }

  func variant(_ base: Int, _ requested: String, _ requireTone: Bool, _ maxVersion: Double) -> Int?
  {
    if !requested.isEmpty, let variant = families[base]?[requested], supported(variant, maxVersion)
    {
      return variant
    }
    return !requireTone && supported(base, maxVersion) ? base : nil
  }

  private func diversify(_ candidates: [Ranked]) -> [Ranked] {
    var families: Set<Int> = []
    var designs: Set<String> = []
    var repeats: [String: Int] = [:]
    var distinct: [Ranked] = []
    var adjusted = false
    for var row in candidates.sorted(by: Ranked.precedes) {
      if row.kind == "flagDesign", let series = entries[row.id].series {
        guard designs.insert(series).inserted else { continue }
      } else {
        guard families.insert(row.family).inserted else { continue }
        if let series = entries[row.family].series {
          let count = repeats[series, default: 0]
          if count > 0 {
            let penalty = similarSeries.contains(series) ? 10 * count : count * (3 + 2 * count)
            row.score -= Double(min(25, penalty))
            adjusted = true
          }
          repeats[series] = count + 1
        }
      }
      distinct.append(row)
    }
    if adjusted { distinct.sort(by: Ranked.precedes) }
    return distinct
  }

  private func keepCompletions(_ candidates: [Ranked], _ term: String) -> [Ranked] {
    guard let lead = candidates.first, candidates.contains(where: { $0.via == "prefix" }),
      candidates.contains(where: { $0.via == nil && $0.match == term })
    else { return candidates }
    let rows: [Ranked]
    if lead.via == nil && lead.match == term {
      let group = pack.groups[entries[lead.id].subgroup]
      rows = candidates.filter { row in
        row.via != "prefix" || row.score >= 130
          || pack.groups[entries[row.id].subgroup] == group
          || term.utf16.count >= 3 && isEntryName(row.kind)
      }
    } else {
      rows = candidates
    }
    var primary = rows.filter { $0.via != "prefix" }
    guard let first = primary.first, first.score >= 150 || primary.count >= 4 else { return rows }
    let familiar = pack.aliases[term] != nil || primary.filter { $0.score >= 165 }.count >= 2
    let minimum = familiar && !continuous(term) ? max(145, first.score - 46) : 100
    var heads = Set<String>()
    for (rank, row) in rows.enumerated()
    where row.via == "prefix" && row.score >= minimum && !heads.contains(row.match) {
      if row.score < 120 && !isEntryName(row.kind) && row.kind != "technical" { continue }
      let slot = heads.isEmpty ? 3 : 5
      primary.insert(row, at: min(primary.count, slot, max(1, rank)))
      heads.insert(row.match)
      if heads.count == 2 { break }
    }
    return primary
  }

  private func sourceMatches(
    _ text: String, _ raw: String, _ subject: String?, _ surface: Surface, _ country: Int?,
    _ options: EmojiSearchOptions
  ) -> (scores: Scores, flag: Bool) {
    var flags: Scores?
    if let subject, !subject.isEmpty {
      if subject != text { flags = self.flags(text, surface, raw) }
      if flags == nil { flags = self.flags(subject, surface, raw) }
    }
    if let flags { return (flags, true) }
    let body = subject ?? text
    var scores = match(text, country == nil && options.prefix, options.fuzzy, surface)
    if options.prefix || options.fuzzy {
      recoverTitle(&scores, text, options.prefix, options.fuzzy)
    }
    if country == nil {
      if body == text || !scores.values.contains(where: { $0.match == text }) {
        discover(&scores, body)
        matchAppearance(&scores, body, surface)
      }
      compoundNoun(&scores, body)
      supportPhrase(&scores, text, surface)
    }
    if let subject, continuous(subject), scores.isEmpty { embeddedPhrases(&scores, subject) }
    if options.prefix { completeTitle(&scores, text) }
    if let country {
      scores = scores.filter { _, hit in
        !(hit.kind == "keyword" || hit.kind == "regionKeyword")
          || hit.score > points[hit.kind, default: 0] + 32
      }
      best(&scores, country, 146, "flagDescriptor", raw)
    }
    if let subject { selectProfile(&scores, subject, surface, options.prefix, options.fuzzy) }
    return (scores, false)
  }

  func rankQuery(
    _ query: String, _ options: EmojiSearchOptions, _ allowContrast: Bool
  ) -> [EmojiSearchResult] {
    guard query.utf16.count <= 512, options.limit > 0, options.maxVersion > 0,
      options.tone.unicodeScalars.count <= 2, options.tone.unicodeScalars.allSatisfy(skinTone)
    else { return [] }
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let compatible = hasCodePrefix(trimmed) || trimmed.hasSuffix("＋") || trimmed.hasSuffix("﹢")
    let raw = compatible ? trimmed.precomposedStringWithCompatibilityMapping : trimmed
    guard !raw.isEmpty else { return [] }
    if let hits = literalHits(raw, options) { return hits }
    let title = literal(raw)
    let literalID = names[title]
    let otherNames = regional[title] ?? []
    if !otherNames.isEmpty || literalID.map({ entries[$0].base != $0 }) == true {
      let ids = unique([literalID].compactMap { $0 } + otherNames)
      return ids.filter { supported($0, options.maxVersion) }.prefix(options.limit)
        .map {
          EmojiSearchResult(
            info($0), kind: $0 == literalID ? "name" : "regionName", match: raw, score: 250,
            via: nil, locale: region)
        }
    }

    let input = prepareInput(raw)
    let written = hanForm(spelling(input), pack.han)
    let text = fold(written)
    guard !text.isEmpty else { return [] }
    func single(_ id: Int, _ kind: String) -> [EmojiSearchResult] {
      guard supported(id, options.maxVersion) else { return [] }
      return [
        EmojiSearchResult(info(id), kind: kind, match: raw, score: 250, via: nil, locale: region)
      ]
    }
    if let keycap = pack.keycaps[text], text.utf8.count == 1, text.first?.isNumber == true {
      return single(keycap, "keycap")
    }
    let parsed = splitTone(text)
    let requested = parsed.tones.isEmpty ? toneKey(options.tone) : parsed.tones
    if parsed.text.isEmpty, parsed.tones.unicodeScalars.count == 1, let id = direct[parsed.tones] {
      return single(id, "tone")
    }
    let surface = nativeWords(written, text)
    let key = written + (raw.hasSuffix("+") ? "+" : "")
    let restricted =
      input == raw && pack.explicit[key] != nil
      && exactInput.matches(raw.precomposedStringWithCompatibilityMapping)
    let multi = !restricted && (parsed.text.hasSpace || continuous(parsed.text))
    let subject = multi ? unwrap(parsed.text, pack.frames) : nil
    let country = country(raw, text)
    var scores: Scores = [:]
    var flag = false
    if restricted {
      for (id, kind, extra) in exact(text) where kind != "condensed" && kind != "shortened" {
        best(&scores, id, points[kind, default: 0] + 36 + extra, kind, text)
      }
      spellings(&scores, text, written)
      if options.includeSensitive && allowContrast {
        for id in pack.explicit[key] ?? [] { best(&scores, id, 149, "sensitive", raw) }
      }
    } else {
      (scores, flag) = sourceMatches(
        parsed.text.isEmpty ? text : parsed.text, raw, subject, surface, country, options)
    }
    if let literalID { best(&scores, literalID, 210, "name", raw) }
    if !flag && country == nil && allowContrast && parsed.tones.isEmpty {
      let alias = notation(raw) ?? written
      for id in pack.aliases[alias] ?? [] {
        best(&scores, id, 161 - entries[id].common, "common", raw)
      }
    }
    if let correction = scores.values.filter({ $0.kind == "name" && $0.via == "correction" })
      .max(by: { $0.score < $1.score })
    {
      scores = scores.filter {
        $0.value.via != "correction" || $0.value.score >= correction.score - 18
      }
    }

    let label =
      readsAsWord(raw, text)
      && scores.contains { id, hit in
        guard hit.match == text, hit.score + entries[id].common >= 164 else { return false }
        let group = entries[id].subgroup
        return group.hasPrefix("face-") || group.hasPrefix("hand-")
      }
    let requireTone = !parsed.tones.isEmpty && !parsed.text.isEmpty
    func rank(_ base: Int, _ hit: Hit) -> Ranked? {
      guard let id = variant(base, requested, requireTone, options.maxVersion) else { return nil }
      let entry = entries[base]
      let completion = hit.via == "prefix" && !hit.match.hasSpace ? 2 * entry.common : 0
      let button = label && entry.subgroup == "alphanum" && hit.match == text && hit.kind != "name"
      let score = hit.score + entry.common + completion - (button ? 16 : 0)
      return Ranked(
        id: id, score: score, kind: hit.kind, match: hit.match, via: hit.via,
        family: entry.family ?? base)
    }
    var output = diversify(scores.compactMap { rank($0.key, $0.value) })
    if let subject, !subject.isEmpty, !flag, country == nil, literalID == nil,
      !pack.exact.contains(parsed.text), subject == parsed.text || !pack.exact.contains(subject)
    {
      let scoped = output.contains { row in
        row.via != nil && row.via != "related"
          || ["category", "qualified", "flagDesign"].contains(row.kind)
      }
      if output.first?.kind != "appearance" && !scoped {
        let extra = retrieve(self, subject, surface, rank)
        if !extra.isEmpty { output = fuse(output, extra) }
      }
      if allowContrast, let pair = contrast(self, input, written) {
        if pair.include.isEmpty, continuous(pair.exclude) {
          let denied = normalize(pair.exclude)
          output.removeAll { denied.contains($0.match) }
        } else if !pair.include.isEmpty
          && (output.isEmpty || pair.explicit || output.first?.kind == "bm25"),
          let matches = matchContrast(pair, options)
        {
          return matches
        }
      }
    }
    if options.prefix && !flag && !restricted && country == nil && !parsed.text.hasSpace {
      output = keepCompletions(output, parsed.text)
    }
    return output.prefix(options.limit)
      .map { row in
        EmojiSearchResult(
          info(row.id), kind: row.kind, match: row.match, score: Int(floor(row.score + 0.5)),
          via: row.via, locale: region)
      }
  }
}
