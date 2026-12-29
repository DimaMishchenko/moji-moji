import Foundation

private let titleScript = regex(
  #"[\p{sc=Han}\p{sc=Hangul}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Thai}\p{sc=Arabic}\p{sc=Bengali}\p{sc=Devanagari}]"#
)
private let completableTitle = regex(#"^[\p{sc=Latin}\p{sc=Cyrillic}]+$"#)
private let correctableWord = regex(
  #"^[\p{sc=Latin}\p{sc=Cyrillic}\p{sc=Bengali}\p{sc=Devanagari}\p{M}]+$"#
)

func titleScripts(_ text: String) -> Bool {
  titleScript.matches(text)
}

func isEntryName(_ kind: String) -> Bool {
  kind == "name" || kind == "regionName" || kind == "alias"
}

private func equalIgnoringPairs<Unit: Equatable>(_ a: [Unit], _ b: [Unit]) -> Bool {
  var left = 0
  var right = 0
  while left < a.count && right < b.count {
    let value = a[left]
    guard value == b[right] else { return false }
    left += 1
    right += 1
    if left < a.count && a[left] == value { left += 1 }
    if right < b.count && b[right] == value { right += 1 }
  }
  return left == a.count && right == b.count
}

func correctionCost<Unit: Comparable>(
  _ first: [Unit], _ second: [Unit], _ title: Bool = false
) -> Int {
  let (a, b) = first.count <= second.count ? (first, second) : (second, first)
  guard a.count >= 3, b.count - a.count <= 1 else { return 0 }
  var index = 0
  while index < a.count && a[index] == b[index] { index += 1 }
  if a.count != b.count {
    guard a[index...].elementsEqual(b[(index + 1)...]) else { return 0 }
    if index > 0 && b[index] == b[index - 1] { return 19 }
    return a.count >= (title ? 3 : 4) ? 29 : 0
  }
  guard index < a.count else { return 0 }
  if index + 1 < a.count, a[index] == b[index + 1], a[index + 1] == b[index],
    a[(index + 2)...].elementsEqual(b[(index + 2)...])
  {
    return 22
  }
  if !title, a.count >= 6, index >= 1, a.last == b.last {
    if equalIgnoringPairs(a, b) { return 36 }
    var end = a.count - 1
    while end > index && a[end] == b[end] { end -= 1 }
    if end - index == 2, a[index...end].sorted() == b[index...end].sorted() { return 35 }
  }
  guard a.count >= (title ? 4 : 5), a[(index + 1)...].elementsEqual(b[(index + 1)...]) else {
    return 0
  }
  return 34
}

extension SearchIndex {
  func recoverTitle(_ scores: inout Scores, _ text: String, _ prefix: Bool, _ fuzzy: Bool) {
    let minimum = locale == "ko" ? 2 : 3
    guard !scriptTitles.isEmpty, (minimum...80).contains(text.utf16.count),
      !text.hasSpace, titleScripts(text), !pack.exact.contains(text),
      !hasPart(text), !stop.contains(text)
    else { return }
    let input = clusters(text)
    guard (minimum...25).contains(input.count) else { return }
    let protected =
      continuous(text) ? pack.negators.filter { text.range(of: $0, options: .literal) != nil } : []
    let maximum = prefix ? min(24, input.count * 2) : input.count + 1
    let namePoints = points["name", default: 0]
    let decomposed =
      fuzzy && locale == "ko" && input.count <= 4
      ? Array(text.decomposedStringWithCanonicalMapping.utf16) : nil
    for size in (input.count - 1)...maximum {
      for (units, id, name, titleUnits) in scriptTitles[size] ?? [] {
        if prefix && size > input.count && name.utf16.starts(with: text.utf16) {
          let score = namePoints - 12 - Double(size - input.count)
          best(&scores, id, score, "name", name, "prefix")
          continue
        }
        guard fuzzy, size <= input.count + 1,
          protected.allSatisfy({ name.range(of: $0, options: .literal) != nil })
        else { continue }
        var cost = correctionCost(units, input, true)
        if cost == 0, let decomposed, let titleUnits {
          cost = correctionCost(titleUnits, decomposed, true)
        }
        if cost == 0, size == 3, input.count == 3, name.utf16.count >= 4,
          !scores.values.contains(where: { $0.via == "correction" })
        {
          cost = correctionCost(Array(name.utf16), Array(text.utf16), true)
        }
        guard cost > 0 else { continue }
        let score = namePoints + (cost <= 22 ? 16 : 6) - Double(cost)
        best(&scores, id, score, "name", name, "correction")
      }
    }
  }

  func completionTerms(_ stem: String) -> [String] {
    if let indices = pack.completions[stem] { return indices.map { prefixes[$0] } }
    var first = lowerBound(wholeWords, stem)
    if first < wholeWords.count, wholeWords[first] == stem { first += 1 }
    return Array(wholeWords[first...].prefix { $0.utf16.starts(with: stem.utf16) })
  }

  func phrases(startingWith prefix: String, limit: Int) -> ArraySlice<String> {
    let start = lowerBound(prefixes, prefix)
    return prefixes[start...].prefix(limit).prefix { $0.utf16.starts(with: prefix.utf16) }
  }

  func completeTitle(_ scores: inout Scores, _ text: String) {
    let length = text.utf16.count
    if (3...32).contains(length), !text.hasSpace, scores.count < 8 {
      let start = lowerBound(joinedTitles, text)
      for key in joinedTitles[start...].prefix(32) {
        guard key.utf16.starts(with: text.utf16) else { break }
        guard key != text, key.utf16.count <= length * 2 else { continue }
        for term in pack.tightNames[key] ?? [] where term.utf16.prefix(length).contains(32) {
          for (id, kind, extra) in exact(term) where kind == "name" || kind == "regionName" {
            let score = points[kind, default: 0] + extra - 25 - Double(key.utf16.count - length)
            best(&scores, id, score, kind, term, "prefix")
          }
        }
      }
    }
    guard (3...24).contains(length), completableTitle.matches(text), !stop.contains(text),
      !pack.negators.contains(text), !pack.exact.contains(text), pack.lemmas[text] == nil
    else { return }
    for term in completionTerms(text) {
      let missing = term.utf16.count - length
      guard (1...length).contains(missing) else { continue }
      for (id, kind, extra) in exact(term) where kind == "name" {
        let score = points[kind, default: 0] + extra - 10 - Double(missing * 2)
        best(&scores, id, score, kind, term, "prefix")
      }
    }
  }

  func completeParts(_ scores: inout Scores, _ words: [String]) {
    guard let first = words.first, first.utf16.count >= 3, completableTitle.matches(first),
      words.allSatisfy({ $0.utf16.count >= 2 }), words.contains(where: { !pack.exact.contains($0) })
    else { return }
    let length = words.joined(separator: " ").utf16.count
    for phrase in phrases(startingWith: first, limit: 160) {
      let parts = phrase.spaceSeparatedWords
      guard parts.count == words.count,
        zip(parts, words).allSatisfy({ $0.utf16.starts(with: $1.utf16) })
      else { continue }
      let missing = Double(phrase.utf16.count - length)
      for (id, kind, extra) in exact(phrase) where isEntryName(kind) {
        best(&scores, id, points[kind, default: 0] + extra - missing, kind, phrase, "prefix")
      }
    }
  }

  func hasPart(_ word: String) -> Bool {
    guard let rows = pack.parts.range(of: word) else { return false }
    return pack.parts.fields[rows].contains { $0 != 0 }
  }

  func corrections(
    _ word: String, title: Bool, in vocabulary: [String: [String]]? = nil,
    consider: (String, Int, Bool) -> Void
  ) {
    let units = Array(word.utf16)
    let first = String(decoding: units.prefix(1), as: UTF16.self)
    let suffix = String(decoding: units.suffix(2), as: UTF16.self) + ":"
    let groups = title || units.count >= 4 ? [first, suffix] : [first]
    for size in (units.count - 1)...(units.count + 1) {
      for (index, group) in groups.enumerated() {
        for candidate in (vocabulary ?? typos)[group + String(size)] ?? [] {
          if index > 0, candidate.utf16.first == units.first { continue }
          let cost = correctionCost(Array(candidate.utf16), units, title)
          if cost > 0 { consider(candidate, cost, index > 0) }
        }
      }
    }
  }

  func terms(_ word: String, _ prefix: Bool, _ fuzzy: Bool, _ compound: Bool) -> Scores {
    var hits: Scores = [:]
    @discardableResult
    func consider(
      _ term: String, _ penalty: Int, _ partial: Bool, _ via: String? = nil,
      _ restricted: Bool = false
    ) -> Bool {
      let matches = exact(term)
      for (id, kind, extra) in matches where !restricted || isEntryName(kind) {
        best(&hits, id, points[kind, default: 0] + extra - Double(penalty), kind, term, via)
      }
      guard partial, let rows = pack.parts.range(of: term) else { return !matches.isEmpty }
      var id = 0
      for i in rows {
        id += Int(pack.parts.identifiers[i])
        let strength = Int(pack.parts.fields[i])
        if strength != 0 && (compound || strength >= 90) {
          best(&hits, id, Double(strength - penalty), "word", term)
        }
      }
      return !matches.isEmpty
    }
    let hasFull = consider(word, 0, true)
    if !hasFull || compound {
      if let lemma = pack.lemmas[word] { consider(lemma, 3, true) }
      for form in variations(word, locale, standalone: !compound) {
        if !stop.contains(form) { consider(form, 11, compound) }
        if let lemma = pack.lemmas[form] { consider(lemma, 13, compound) }
      }
    } else if word.utf16.count >= 4,
      hits.values.allSatisfy({ ["keyword", "regionKeyword", "word", "slang"].contains($0.kind) })
    {
      for form in variations(word, locale, standalone: true, includeRepetitions: false)
      where !stop.contains(form) {
        consider(form, 15, false, nil, true)
      }
    }
    let approximate = !hasFull && hits.isEmpty
    let length = word.utf16.count
    if prefix && (approximate || !compound) && length >= 2 {
      for term in completionTerms(word) {
        consider(term, 22 + min(16, (term.utf16.count - length) * 2), false, "prefix")
      }
    }
    if prefix, length >= 3, !compound, hits.isEmpty {
      let index = pack.parts
      let start = lowerBound(index.keys, word)
      for i in start..<min(start + 48, index.keys.count) {
        let term = index.keys[i]
        guard term.utf16.starts(with: word.utf16) else { break }
        let missing = term.utf16.count - length
        if missing == 0 || missing > 5 { continue }
        var id = 0
        for j in Int(index.offsets[i])..<Int(index.offsets[i + 1]) {
          id += Int(index.identifiers[j])
          let weight = Int(index.fields[j])
          if weight >= 97 { best(&hits, id, Double(weight - 14 - missing), "word", term, "prefix") }
        }
      }
    }
    guard fuzzy && approximate else { return hits }
    if prefix, !compound, hits.isEmpty, (4...16).contains(length), completableTitle.matches(word) {
      var units = Array(word.utf16)
      for i in 1..<length where units[i - 1] != units[i] {
        units.swapAt(i - 1, i)
        let swapped = String(decoding: units, as: UTF16.self)
        units.swapAt(i - 1, i)
        for term in completionTerms(swapped) where term.utf16.count <= length * 2 {
          consider(term, 36 + term.utf16.count - length, false, "correction", true)
        }
      }
    }
    if locale == "en", length >= 5, let index = word.firstIndex(of: "f") {
      var corrected = word
      corrected.replaceSubrange(index...index, with: "ph")
      consider(corrected, 25, false, "correction", true)
    }
    if (3...25).contains(length), !hasPart(word), correctableWord.matches(word) {
      corrections(word, title: false) { candidate, cost, suffix in
        let strict = cost >= 35 || cost >= 29 && (length <= 4 || suffix)
        consider(candidate, cost, false, "correction", strict)
      }
    }
    return hits
  }

  func spellings(_ hits: inout Scores, _ word: String, _ surface: String) {
    guard let ids = pack.spellings[surface] else { return }
    let matches = Set(ids)
    for id in hits.keys {
      if matches.contains(id) {
        hits[id]?.score += pack.han == nil ? 12 : 6
      } else if word != surface && pack.han == nil {
        hits.removeValue(forKey: id)
      }
    }
  }
}
