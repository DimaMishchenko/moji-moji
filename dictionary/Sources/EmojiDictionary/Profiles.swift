import Foundation

private let flagCode = regex("^[a-z]{2}$")
private let nonLetters = CharacterSet(
  charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
)
.inverted

extension SearchIndex {
  func flags(_ phrase: String, _ surface: Surface, _ original: String) -> Scores? {
    let compact = continuous(phrase)
    var marked = false
    let named = pack.exact.contains(phrase)
    for (side, markers) in pack.markers.enumerated() {
      for (marker, connected) in markers {
        let space = compact || connected ? "" : " "
        if !marked && phrase.range(of: marker, options: .literal) != nil { marked = true }
        let matches =
          side == 0
          ? phrase.utf16.starts(with: (marker + space).utf16)
          : phrase.utf16.suffix((space + marker).utf16.count).elementsEqual((space + marker).utf16)
        let length = marker.utf16.count
        guard matches, phrase.utf16.count > length else { continue }
        let core = side == 0 ? phrase.utf16.dropFirst(length) : phrase.utf16.dropLast(length)
        let subject = String(decoding: core, as: UTF16.self).trimmingCharacters(in: .whitespaces)
        var found: Scores = [:]
        if flagCode.matches(subject), surface(subject) == subject,
          let code = pack.codes[":flag_" + subject + ":"],
          !named || original.components(separatedBy: nonLetters).contains(subject.uppercased())
        {
          best(&found, code, 192, "flagDescriptor", subject.uppercased())
          return found
        }
        if let id = pack.flagNames[subject] {
          best(&found, id, 180, "flagDescriptor", subject)
        }
        for (id, kind, extra) in exact(subject) {
          if entries[id].subgroup.hasSuffix("-flag"),
            ["alias", "endonym", "related", "place"].contains(kind)
          {
            best(&found, id, points[kind, default: 0] + 42 + extra, kind, subject)
          }
        }
        if !found.isEmpty { return found }
      }
    }
    guard marked, !named else { return nil }
    return matchFlagDesign(pack, phrase, surface(phrase), stop, compact)
  }

  func selectProfile(
    _ scores: inout Scores, _ phrase: String, _ surface: Surface, _ prefix: Bool, _ fuzzy: Bool
  ) {
    guard !pack.exact.contains(phrase) else { return }
    let space = continuous(phrase) ? "" : " "
    var remainder = phrase
    var role: Int?
    var direction: Int?
    for (term, index) in pack.qualifiers {
      if index < 3 ? role != nil : direction != nil { continue }
      let input = (space + remainder + space) as NSString
      let position = input.range(of: space + term + space, options: .literal).location
      guard position != NSNotFound else { continue }
      if index < 3 { role = index } else { direction = index - 3 }
      let range = NSRange(location: position, length: term.utf16.count)
      remainder = (remainder as NSString)
        .replacingCharacters(in: range, with: "")
        .spaceSeparatedWords.filter { !$0.isEmpty }.joined(separator: " ")
      if role != nil && direction != nil { break }
    }
    guard !remainder.isEmpty, remainder != phrase else { return }
    let core = match(remainder, prefix, fuzzy, surface)
    var resolved: Scores = [:]
    for (id, hit) in core.sorted(by: { $0.key < $1.key }) {
      guard let profile = profiles[id], hit.score >= 95, direction == nil || profile.count >= 6,
        let source = profile.firstIndex(of: id)
      else { continue }
      let offset = (direction ?? source / 3) * 3 + (role ?? source % 3)
      guard profile.indices.contains(offset), let target = profile[offset] else { continue }
      let evidence = role != nil && role != source % 3 ? remainder : hit.match
      best(&resolved, target, 8 + hit.score, "qualified", evidence)
    }
    guard !resolved.isEmpty else { return }
    scores = scores.filter { profiles[$0.key] == nil && $0.value.score >= 130 }
    for (id, hit) in resolved {
      best(&scores, id, hit.score, hit.kind, hit.match)
    }
  }

  func matchContrast(_ pair: Contrast, _ options: EmojiSearchOptions) -> [EmojiSearchResult]? {
    let normalized = normalize(pair.include)
    let wanted = unwrap(normalized, pack.frames)
    guard !wanted.isEmpty, !onlyContext(splitWords(wanted), nativeWords(pair.include, normalized))
    else { return nil }
    func subject(_ term: String) -> String {
      splitWords(term).filter { !stop.contains($0) }.joined(separator: " ")
    }
    if subject(wanted) == subject(unwrap(normalize(pair.exclude), pack.frames)) { return [] }
    var includeOptions = options
    includeOptions.limit = 8
    let included = rankQuery(pair.include, includeOptions, false)
    guard let first = included.first else { return nil }
    let rejectOptions = EmojiSearchOptions(limit: 8, prefix: false, fuzzy: false)
    let rejected = rankQuery(pair.exclude, rejectOptions, false)
    var excluded: Set<String> = []
    for (index, hit) in rejected.enumerated()
    where index == 0 || hit.kind == "name" || hit.kind == "regionName"
      || hit.kind == "alias" && hit.base != first.base
    {
      excluded.insert(hit.base)
    }
    var matches = included.filter { !excluded.contains($0.base) }
    if let primary = matches.first, isEntryName(primary.kind) {
      let threshold = Double(primary.score) * 0.8
      matches.removeAll { !isEntryName($0.kind) && Double($0.score) < threshold }
    }
    return Array(matches.prefix(min(3, options.limit)))
  }
}
