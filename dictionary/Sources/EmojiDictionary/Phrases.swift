import Foundation

private let spacingCandidate = regex(#"^[\p{L}\p{M} ]+$"#)

extension SearchIndex {
  func segment(_ word: String) -> [String] {
    guard unspaced(word), !pack.exact.contains(word), word.utf16.count <= 80,
      !variations(word, locale).contains(where: { pack.exact.contains($0) })
    else { return [word] }
    let units = Array(word.utf16)
    var parts: [String] = []
    var pending = 0
    var index = 0
    while index < units.count {
      var end = min(index + 20, units.count)
      while end > index {
        let term = String(decoding: units[index..<end], as: UTF16.self)
        if pack.exact.contains(term) || descriptors.contains(term) || stop.contains(term)
          || pack.negators.contains(term)
        {
          if pending < index {
            parts.append(String(decoding: units[pending..<index], as: UTF16.self))
          }
          parts.append(term)
          pending = end
          break
        }
        end -= 1
      }
      index = max(index + 1, end)
    }
    if pending < units.count { parts.append(String(decoding: units[pending...], as: UTF16.self)) }
    return parts
  }

  func agreesWithSpelling(_ term: String, _ surface: String) -> Bool {
    guard let forms = pack.wordSpellings, surface != term, term.hasSpace else { return true }
    let offset = lowerBound(prefixes, term)
    guard let pattern = forms.phrases[offset], offset < prefixes.count, prefixes[offset] == term
    else { return true }
    let tokens = term.spaceSeparatedWords
    let written = surface.spaceSeparatedWords
    for (index, expected) in pattern.enumerated() where expected != 0 {
      guard index < written.count, index < tokens.count, written[index] != tokens[index],
        let choice = forms.choices[written[index]]
      else { continue }
      if choice != expected { return false }
    }
    return true
  }

  private func phraseHead(_ key: String, _ ids: Set<Int>) -> Set<Int> {
    let words = key.spaceSeparatedWords
    let last = ["en", "de", "nl", "ko", "bn", "hi", "tr"].contains(locale)
    guard words.count == 2,
      last || ["es", "it", "fr", "pt", "ar", "id", "vi", "fil"].contains(locale),
      !words.contains(where: { context.contains($0) || descriptors.contains($0) })
    else { return [] }
    func meanings(_ word: String) -> Set<Int> {
      Set(exact(word).compactMap { isEntryName($0.kind) && ids.contains($0.id) ? $0.id : nil })
    }
    let other = meanings(words[last ? 0 : 1])
    guard !other.isEmpty else { return [] }
    return meanings(words[last ? 1 : 0]).subtracting(other)
  }

  @discardableResult
  func phrase(
    _ scores: inout Scores, _ surfaceOf: Surface, _ key: String, _ bonus: Double,
    _ via: String? = nil,
    _ titleOnly: Bool = false
  ) -> Bool {
    let matches = exact(key)
    guard !matches.isEmpty else { return false }
    let surface = surfaceOf(key)
    guard agreesWithSpelling(key, surface) else { return false }
    let ids = pack.spellings[surface]
    let head = matches.count > 1 && key.hasSpace ? phraseHead(key, Set(matches.map(\.id))) : []
    var specific = false
    for (id, kind, extra) in matches where !titleOnly || isEntryName(kind) {
      let precise = ids?.contains(id) == true
      if ids != nil, surface != key, !precise, pack.han == nil { continue }
      let native: Double = precise ? (pack.han == nil ? 12 : 6) : 0
      let identity = head.contains(id) && ["intent", "sense", "visual", "technical"].contains(kind)
      let score = points[kind, default: 0] + bonus + extra + native + (identity ? 7 : 0)
      best(&scores, id, score, kind, key, via)
      if kind != "shortened" && kind != "condensed" { specific = true }
    }
    return specific
  }

  @discardableResult
  func writtenPhrase(
    _ scores: inout Scores, _ surfaceOf: Surface, _ key: String, _ bonus: Double
  ) -> Bool {
    if phrase(&scores, surfaceOf, key, bonus) { return true }
    guard !pack.phrasings.isEmpty else { return false }
    var found = false
    for form in phraseForms(key, pack.phrasings) where phrase(&scores, surfaceOf, form, bonus - 6) {
      found = true
    }
    return found
  }

  func completePhrase(
    _ scores: inout Scores, _ surfaceOf: Surface, _ key: String, _ titleOnly: Bool = false
  ) {
    let length = key.utf16.count
    for term in phrases(startingWith: key, limit: 40) {
      let missing = term.utf16.count - length
      if missing == 0 || term.utf16.dropFirst(length).first == 32 { continue }
      phrase(&scores, surfaceOf, term, -Double(min(16, missing)), "prefix", titleOnly)
    }
  }

  func spacing(_ scores: inout Scores, _ surfaceOf: Surface, _ text: String) {
    guard (5...58).contains(text.utf16.count), spacingCandidate.matches(text) else { return }
    let words = text.spaceSeparatedWords
    func eligible(_ word: String) -> Bool {
      word.utf16.count >= 2 && !stop.contains(word) && !pack.negators.contains(word)
    }
    if words.count == 2, words.allSatisfy(eligible) {
      phrase(&scores, surfaceOf, words.joined(), 17, "spacing", true)
      return
    }
    guard words.count == 1 else { return }
    for term in pack.tightNames[text] ?? [] {
      phrase(&scores, surfaceOf, term, 21, "spacing", true)
    }
    let units = Array(text.utf16)
    for index in 2..<(units.count - 1) {
      let first = String(decoding: units[..<index], as: UTF16.self)
      let second = String(decoding: units[index...], as: UTF16.self)
      guard eligible(first), eligible(second) else { continue }
      phrase(&scores, surfaceOf, first + " " + second, 18, "spacing")
    }
  }

  func supportPhrase(_ scores: inout Scores, _ text: String, _ surface: Surface) {
    guard (1...5).contains(scores.count), text.utf16.count <= 72,
      !scores.values.contains(where: { $0.match == text && isEntryName($0.kind) })
    else { return }
    let direct = scores.filter {
      $0.value.match == text && $0.value.via == nil
        && ["intent", "sense", "slang", "usage"].contains($0.value.kind)
    }
    guard let minimum = direct.values.map(\.score).min() else { return }
    let words = text.spaceSeparatedWords
    guard (2...8).contains(words.count), !words.contains(where: pack.negators.contains) else {
      return
    }
    let clues = unique(
      words.filter {
        $0.utf16.count > 1 && !context.contains(surface($0)) && !stop.contains($0)
          && !descriptors.contains($0)
      })
    guard (1...4).contains(clues.count) else { return }
    let anchors =
      direct.sorted {
        $0.value.score == $1.value.score
          ? $0.value.order < $1.value.order : $0.value.score > $1.value.score
      }
      .prefix(3)
    let neighbors = Set(anchors.flatMap { pack.nearby[$0.key] ?? [] })
    guard !neighbors.isEmpty else { return }
    var candidates: [Int: (score: Double, terms: [String], kind: String)] = [:]
    for word in clues {
      let matches = exact(word)
      if clues.count > 1 && !matches.contains(where: { scores[$0.id] != nil }) { continue }
      let spelling = surface(word)
      let native = spelling != word ? pack.spellings[spelling] : nil
      for (id, kind, extra) in matches {
        guard scores[id] == nil, neighbors.contains(id), native?.contains(id) != false,
          isEntryName(kind) || ["intent", "sense", "slang", "usage", "visual"].contains(kind)
        else { continue }
        let score = points[kind, default: 0] + extra
        guard score >= 116 else { continue }
        var candidate = candidates[id] ?? (score, [], kind)
        candidate.score = max(candidate.score, score)
        candidate.terms.append(word)
        candidates[id] = candidate
      }
    }
    for (id, candidate) in candidates where candidate.terms.count * 3 >= clues.count {
      let strength = 88 + (candidate.score - 116) * 0.6 + Double(candidate.terms.count * 7)
      let match = candidate.terms.joined(separator: " + ")
      best(&scores, id, min(minimum - 14, strength), candidate.kind, match, "related")
    }
  }

  func compoundNoun(_ scores: inout Scores, _ text: String) {
    guard locale == "de" || locale == "nl", (7...34).contains(text.utf16.count),
      !text.hasSpace,
      !scores.values.contains(where: { $0.via == nil && $0.kind != "intent" && $0.kind != "word" })
    else { return }
    func nounMatches(_ term: String) -> [Evidence] {
      exact(term)
        .filter { isEntryName($0.kind) || ["keyword", "technical", "sense"].contains($0.kind) }
    }
    let units = Array(text.utf16)
    for split in 3...(units.count - 3) {
      let a = String(decoding: units[..<split], as: UTF16.self)
      guard !stop.contains(a), !context.contains(a), !descriptors.contains(a) else { continue }
      let left = nounMatches(a)
      for join in ["", "s", "n", "en", "es", "er"] where units[split...].starts(with: join.utf16) {
        let b = String(decoding: units[(split + join.utf16.count)...], as: UTF16.self)
        guard b.utf16.count >= 3, !stop.contains(b), !context.contains(b) else { continue }
        let substantial = split >= 4 && b.utf16.count >= 4
        if !join.isEmpty && substantial {
          for (id, kind, extra) in nounMatches(a + b) where isEntryName(kind) {
            best(&scores, id, points[kind, default: 0] + extra - 10, kind, a + b, "related")
          }
        }
        guard !left.isEmpty else { continue }
        let right = nounMatches(b)
        guard !right.isEmpty else { continue }
        let rightIDs = Set(right.map(\.id))
        let together = left.filter { rightIDs.contains($0.id) }
        if !together.isEmpty {
          for (id, kind, extra) in together {
            best(&scores, id, 126 + extra, kind, a + " + " + b, "related")
          }
        } else if substantial, left.count <= 6, right.count <= 16 {
          for (id, kind, extra) in left
          where left.count == 1 || isEntryName(kind) || kind == "technical" {
            best(&scores, id, 103 + min(extra, 8), kind, a, "related")
          }
        }
      }
    }
  }

  func relatedIntents(_ scores: inout Scores, _ word: String) {
    guard scores.count < 6, let minimum = scores.values.map(\.score).min() else { return }
    let matches = exact(word)
    let related = Set(matches.filter { scores[$0.id] != nil }.flatMap { pack.nearby[$0.id] ?? [] })
    guard !related.isEmpty else { return }
    for (id, kind, extra) in matches {
      guard related.contains(id), scores[id] == nil,
        ["name", "alias", "sense", "visual", "usage", "slang"].contains(kind)
      else { continue }
      best(&scores, id, min(minimum - 10, points[kind, default: 0] + extra), kind, word, "related")
    }
  }

  func pluralReadings(
    _ scores: inout Scores, _ surface: Surface, _ forms: [String], _ head: String,
    _ fullIntent: Bool
  ) {
    guard !forms.isEmpty else { return }
    let italian = locale == "it" && !scores.isEmpty
    let readingCount = scores.values
      .filter {
        ["alias", "usage", "sense", "slang", "technical", "intent"].contains($0.kind)
      }
      .count
    let original = Set(scores.keys)
    let inferred: Double = fullIntent ? 3 : (original.count >= 4 ? 18 : 28)
    for form in forms where form.utf16.count >= 3 && !stop.contains(form) {
      let key = head + form
      if italian {
        phrase(&scores, surface, key, 14, nil, true)
        continue
      }
      let candidates = exact(key)
      guard !candidates.isEmpty else { continue }
      let literalGroup =
        candidates.count <= 12
        && candidates.filter {
          normalize(entries[$0.id].name).spaceSeparatedWords.contains(form)
        }
        .count * 4 >= 3 * candidates.count
      let related = candidates.contains {
        original.contains($0.id)
          && (literalGroup || !["regionKeyword", "keyword"].contains($0.kind))
      }
      if readingCount == 0 || (related && readingCount < 3) {
        phrase(&scores, surface, key, inferred)
        continue
      }
      let topics = Set(original.map { entries[$0].subgroup })
      let neighbors = Set(original.flatMap { pack.nearby[$0] ?? [] })
      for (id, kind, extra) in candidates {
        let title = kind == "name" || kind == "regionName"
        let alternative =
          readingCount < 3 && (kind == "alias" || topics.contains(entries[id].subgroup))
        if title || alternative || neighbors.contains(id) || original.contains(id) {
          let bonus = related ? inferred : (title || readingCount < 2 ? 11 : 0)
          best(&scores, id, points[kind, default: 0] + extra + bonus, kind, key)
        }
      }
    }
  }

  func repairPhrase(_ scores: inout Scores, _ surface: Surface, _ words: [String]) {
    guard (2...5).contains(words.count), words.joined(separator: " ").utf16.count <= 58 else {
      return
    }
    let unknown = words.indices.filter {
      let word = words[$0]
      return !stop.contains(word) && !pack.exact.contains(word) && !hasPart(word)
    }
    guard unknown.count == 1, let offset = unknown.first else { return }
    let word = words[offset]
    guard (3...22).contains(word.utf16.count), !word.utf8.allSatisfy({ (48...57).contains($0) }),
      !unspaced(word)
    else { return }
    var keys: [(String, Int)] = []
    var seen: Set<String> = []
    func consider(_ term: String, _ cost: Int) {
      guard cost > 0, !stop.contains(term), !pack.negators.contains(term),
        seen.insert(term).inserted
      else { return }
      var copy = words
      copy[offset] = term
      let key = copy.joined(separator: " ")
      if pack.exact.contains(key) { keys.append((key, cost)) }
    }
    corrections(word, title: true) { term, cost, _ in consider(term, cost) }
    if offset > 0 {
      let prefix = words[..<offset].joined(separator: " ") + " "
      let units = Array(word.utf16)
      for candidate in phrases(startingWith: prefix, limit: 80) {
        let tokens = candidate.spaceSeparatedWords
        if tokens.count == words.count {
          consider(tokens[offset], correctionCost(Array(tokens[offset].utf16), units, true))
        }
      }
    }
    for (key, cost) in keys {
      let direct = exact(key)
        .contains {
          isEntryName($0.kind) || $0.kind == "technical" || $0.kind == "visual"
        }
      if direct || (scores.isEmpty && keys.count == 1) {
        phrase(&scores, surface, key, Double(17 - cost), "correction")
      }
    }
  }

  func inflectedPhrases(_ words: [String]) -> [String] {
    var changes: [(index: Int, forms: [String])] = []
    var phrases: [String] = []
    for (index, word) in words.enumerated() {
      let root = pack.lemmas[word]
      if root == nil && context.contains(word) { continue }
      let forms = unique([root].compactMap { $0 } + variations(word, locale))
      var valid: [String] = []
      for form in forms {
        guard form != word, !stop.contains(form), !pack.negators.contains(form),
          hasPart(form) || pack.exact.contains(form)
        else { continue }
        var copy = words
        copy[index] = form
        phrases.append(copy.joined(separator: " "))
        valid.append(form)
        if valid.count >= 5 { break }
      }
      if !valid.isEmpty { changes.append((index, valid)) }
    }
    guard changes.count == 2 else { return phrases }
    var pair = words
    for first in changes[0].forms {
      pair[changes[0].index] = first
      for second in changes[1].forms {
        pair[changes[1].index] = second
        phrases.append(pair.joined(separator: " "))
      }
    }
    return phrases
  }
}
