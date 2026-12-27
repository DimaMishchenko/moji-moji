import Foundation

private let repeatedLetter = regex(#"(\p{L})\1{2,}"#)

private struct CompoundEvidence {
  var weight: Double = 0
  var score: Double = 0
  var anchors = 0
  var titles = 0
  var matches: [String] = []

  var support: Int { anchors + titles }

  mutating func add(_ hit: Hit, _ importance: Double) {
    weight += importance
    score += importance * hit.score
    if hit.kind != "word" && hit.score >= 100 { anchors += 1 }
    if hit.kind == "word" && hit.score >= 97 { titles += 1 }
    matches.append(hit.match)
  }
}

private struct ContextEvidence {
  var best: Hit
  var words: [String] = []
  var strong = 0
  var total: Double = 0

  mutating func add(_ hit: Hit, _ word: String, _ count: Int) {
    if hit.score > best.score { best = hit }
    words.append(word)
    if hit.kind != "word" && hit.score >= 104 { strong += 1 }
    total += hit.score / 10 + 12 / sqrt(Double(count))
  }
}

extension SearchIndex {
  func onlyContext(_ words: [String], _ surfaceOf: Surface) -> Bool {
    var index = 0
    while index < words.count {
      let word = words[index]
      if index + 1 < words.count, unspaced(word), context.contains(word + words[index + 1]) {
        index += 2
      } else {
        if !stop.contains(word) && !context.contains(surfaceOf(word)) { return false }
        index += 1
      }
    }
    return true
  }

  private func shortenedWord(_ word: String) -> String {
    let single = repeatedLetter.replacing(word, with: "$1")
    if single == word || pack.exact.contains(word) { return word }
    let pair = repeatedLetter.replacing(word, with: "$1$1")
    return pack.exact.contains(pair) || stop.contains(pair) ? pair : single
  }

  private func incompleteWord(_ word: String) -> Bool {
    let count = word.utf16.count
    if count < 3 || !pack.exact.contains(word) { return true }
    return count == 3 && !exact(word).contains { isEntryName($0.kind) }
  }

  func match(
    _ input: String, _ prefix: Bool, _ fuzzy: Bool, _ surfaceOf: Surface = { $0 }
  ) -> Scores {
    var scores: Scores = [:]
    var text = input
    func negative(_ word: String) -> Bool {
      guard pack.negators.contains(word) else { return false }
      let surface = surfaceOf(word)
      return surface == word || pack.negativeSpellings.contains(surface)
        || pack.spellings[surface] == nil
    }
    if !writtenPhrase(&scores, surfaceOf, text, 32), text.hasSpace,
      repeatedLetter.matches(text)
    {
      let shorter = repeatedLetter.replacing(text, with: "$1")
      let doubled = repeatedLetter.replacing(text, with: "$1$1")
      if writtenPhrase(&scores, surfaceOf, shorter, 27)
        || writtenPhrase(&scores, surfaceOf, doubled, 26)
      {
        return scores
      }
      text = text.spaceSeparatedWords.map(shortenedWord).joined(separator: " ")
    }
    let reduced = unwrap(text, pack.frames)
    let framed = reduced != text
    if !scores.isEmpty, framed || text.hasSpace {
      let explicit = scores.values.contains {
        !["intent", "shortened", "condensed"].contains($0.kind)
      }
      if explicit { return scores }
      let content = reduced.spaceSeparatedWords.filter { !stop.contains($0) }
      if content.isEmpty { return scores }
      if !framed || scores.count > 1 {
        if content.count == 1, !negative(content[0]) { relatedIntents(&scores, content[0]) }
        return scores
      }
    }
    let fullIntent = framed && scores.values.contains { $0.kind == "intent" }
    let subjectBonus: Double = fullIntent ? 6 : (scores.isEmpty ? 22 : 16)
    if framed, writtenPhrase(&scores, surfaceOf, reduced, subjectBonus), reduced.hasSpace {
      return scores
    }
    if fuzzy && scores.isEmpty {
      spacing(&scores, surfaceOf, reduced)
      if !scores.isEmpty { return scores }
    }
    let raw = reduced.spaceSeparatedWords.flatMap(segment)
    guard raw.count <= 32 else { return scores }
    if scores.isEmpty, raw.count > 1, onlyContext(raw, surfaceOf) { return scores }
    if prefix, scores.isEmpty, raw.count > 1, let last = raw.last, stop.contains(last),
      !raw.contains(where: negative)
    {
      completePhrase(&scores, surfaceOf, reduced, true)
      if !scores.isEmpty { return scores }
    }
    var start = 0
    while start + 2 < raw.count && stop.contains(raw[start]) && scores.isEmpty {
      start += 1
      writtenPhrase(&scores, surfaceOf, raw[start...].joined(separator: " "), 20)
      if scores.isEmpty, let lemma = pack.lemmas[raw[start]], !negative(raw[start]) {
        let phrase = ([lemma] + raw[(start + 1)...]).joined(separator: " ")
        writtenPhrase(&scores, surfaceOf, phrase, 14)
      }
      if !scores.isEmpty { return scores }
    }
    let words = unique(raw.filter { !stop.contains($0) })
    guard let last = words.last else { return scores }
    let filtered = words.joined(separator: " ")
    if reduced != filtered { phrase(&scores, surfaceOf, filtered, framed ? subjectBonus : 18) }
    let compound = words.count > 1
    if !compound, let lemma = pack.lemmas[filtered],
      scores.values.allSatisfy({ $0.kind == "keyword" || $0.kind == "regionKeyword" })
    {
      phrase(&scores, surfaceOf, lemma, 23)
    } else if scores.isEmpty || (!compound && !scores.values.contains(where: { $0.kind == "name" }))
    {
      let head = compound ? words.dropLast().joined(separator: " ") + " " : ""
      pluralReadings(&scores, surfaceOf, numberForms(last, locale), head, fullIntent)
    }
    if compound && !scores.isEmpty { return scores }
    if let position = words.firstIndex(where: negative) {
      matchNegation(&scores, surfaceOf, reduced, raw, words, position, negative)
      return scores
    }
    if prefix && compound && incompleteWord(last) {
      for key in unique([reduced, filtered, text]) {
        completePhrase(&scores, surfaceOf, key)
        if !scores.isEmpty { return scores }
      }
    }
    let columns = words.enumerated()
      .map { index, word in
        let partial = prefix && index + 1 == words.count && raw.last == word
        var hits = terms(word, partial, fuzzy, compound)
        spellings(&hits, word, surfaceOf(word))
        return hits
      }
    if !compound {
      if scores.isEmpty { return columns[0] }
      for (id, hit) in columns[0].sorted(by: { $0.value.order < $1.value.order })
      where hit.kind != "word" {
        best(&scores, id, hit.score, hit.kind, hit.match, hit.via)
      }
      return scores
    }
    let (candidates, thorough) = combine(&scores, columns)
    if !thorough {
      if fuzzy && scores.isEmpty {
        repairPhrase(&scores, surfaceOf, raw)
        if scores.isEmpty && raw.count != words.count { repairPhrase(&scores, surfaceOf, words) }
        if !scores.isEmpty { return scores }
      }
      if raw.count <= 8 && matchInflections(&scores, surfaceOf, raw, words) { return scores }
      if raw.count >= 3 { matchFragments(&scores, surfaceOf, raw, words, candidates) }
    }
    if words.count <= 6 { retainSubject(&scores, columns, words) }
    if prefix && scores.isEmpty && words.count <= 4 { completeParts(&scores, words) }
    if scores.isEmpty && words.count <= 10 { recoverContext(&scores, words, columns, surfaceOf) }
    return scores
  }

  private func matchNegation(
    _ scores: inout Scores, _ surface: Surface, _ reduced: String, _ raw: [String],
    _ words: [String],
    _ position: Int, _ negative: (String) -> Bool
  ) {
    let forms = phraseForms(reduced, pack.phrasings).map { $0.spaceSeparatedWords }
    var fragments: [ArraySlice<String>] = []
    for tokens in [raw] + forms {
      if let start = tokens.firstIndex(where: negative), start + 1 < tokens.count {
        fragments.append(tokens[start...])
      }
    }
    for fragment in fragments where phrase(&scores, surface, fragment.joined(separator: " "), 15) {
      return
    }
    for fragment in fragments {
      let content = fragment.filter { !stop.contains($0) }
      if content.count > 1, phrase(&scores, surface, content.joined(separator: " "), 12) { return }
    }
    func specific(_ key: String) -> Bool {
      exact(key).contains { $0.kind != "condensed" && $0.kind != "shortened" }
    }
    if let first = raw.firstIndex(where: negative), first > 0,
      let last = raw.lastIndex(where: negative)
    {
      for size in stride(from: min(8, raw.count - 1), through: 2, by: -1) {
        var index = max(0, last + 1 - size)
        while index + size <= raw.count && index < first {
          let span = raw[index..<(index + size)]
          index += 1
          if span.allSatisfy({ negative($0) || stop.contains($0) }) { continue }
          let key = span.joined(separator: " ")
          if specific(key) && phrase(&scores, surface, key, 9, "related") { return }
        }
      }
    }
    if position > 1, position < words.count - 1, !words[(position + 1)...].contains(where: negative)
    {
      let subject = words[..<position].joined(separator: " ")
      if phrase(&scores, surface, subject, 6, "related", true) { return }
    }
    for start in words.indices.dropLast() where negative(words[start]) {
      for end in stride(from: words.count - 1, to: start + 1, by: -1) {
        let part = words[start..<end].joined(separator: " ")
        if specific(part) && phrase(&scores, surface, part, -6) { return }
      }
    }
  }

  private func combine(
    _ scores: inout Scores, _ columns: [Scores]
  ) -> (candidates: [Int: CompoundEvidence], thorough: Bool) {
    var candidates: [Int: CompoundEvidence] = [:]
    var total: Double = 0
    for hits in columns {
      let weight = 1 + 3 / sqrt(Double(hits.count + 2))
      total += weight
      for (id, hit) in hits {
        candidates[id, default: CompoundEvidence()].add(hit, weight)
      }
    }
    let valid = candidates.filter { _, hit in
      (hit.anchors > 0 || hit.titles >= 2) && hit.matches.count >= 2 && hit.weight / total >= 0.64
    }
    let complete = valid.values.contains { $0.matches.count == columns.count }
    let thorough = valid.values.contains { $0.support == columns.count }
    for (id, candidate) in valid {
      if complete && candidate.matches.count < columns.count { continue }
      if thorough && candidate.support < columns.count { continue }
      let coverage = candidate.weight / total
      let score =
        candidate.score / candidate.weight + 74 * (coverage - 0.8)
        - Double(9 * (candidate.matches.count - candidate.support))
      if score >= 88 {
        best(&scores, id, score, "combined", candidate.matches.joined(separator: " + "))
      }
    }
    return (candidates, thorough)
  }

  private func matchInflections(
    _ scores: inout Scores, _ surface: Surface, _ raw: [String], _ words: [String]
  ) -> Bool {
    for sequence in raw.count == words.count ? [raw] : [raw, words] {
      let hasLemma = sequence.contains { pack.lemmas[$0] != nil }
      for form in inflectedPhrases(sequence) {
        let matches = exact(form)
        if !matches.contains(where: { isEntryName($0.kind) }) {
          guard hasLemma, scores.isEmpty,
            matches.contains(where: { $0.kind != "condensed" && $0.kind != "shortened" })
          else { continue }
        }
        if phrase(&scores, surface, form, 14) {
          scores = scores.filter { $0.value.kind != "combined" || $0.value.score >= 112 }
          return true
        }
      }
    }
    return false
  }

  private func matchFragments(
    _ scores: inout Scores, _ surface: Surface, _ raw: [String], _ words: [String],
    _ candidates: [Int: CompoundEvidence]
  ) {
    func support(_ id: Int) -> Int { candidates[id]?.support ?? 0 }
    var identityScore: Double = 0
    for sequence in [raw, words] {
      for size in stride(from: min(sequence.count - 1, 6), through: 2, by: -1) {
        let coverage = Double(size) / Double(sequence.count)
        var found = false
        for start in 0...(sequence.count - size) {
          let span = sequence[start..<(start + size)]
          let sub = span.joined(separator: " ")
          var forms = [sub]
          if size == 2 {
            let last = sequence[start + 1]
            let endings =
              pack.exact.contains(sub) ? numberForms(last, locale) : variations(last, locale)
            for tail in endings { forms.append(sequence[start] + " " + tail) }
          }
          for form in forms {
            let matches = exact(form)
            guard !matches.isEmpty, agreesWithSpelling(form, surface(form)) else { continue }
            let bonus = 8 - 25 * (1 - coverage) - (form == sub ? 0 : 7)
            let description = size >= 3 && coverage >= 0.75
            let direct = matches.filter {
              isEntryName($0.kind) || ($0.kind == "visual" && description)
            }
            if let strongest = direct.map({ support($0.id) }).max() {
              for (id, kind, extra) in direct where strongest <= size || support(id) >= strongest {
                let value = points[kind, default: 0] + extra + bonus + (kind == "visual" ? 16 : 0)
                best(&scores, id, value, kind, form)
                identityScore = max(identityScore, value)
              }
            } else if scores.isEmpty && coverage >= 0.65 {
              phrase(&scores, surface, form, bonus - 16)
            } else if scores.isEmpty, Double(size) >= Double(sequence.count) * 0.4,
              !span.allSatisfy({ context.contains(surface($0)) }),
              matches.contains(where: {
                ["intent", "sense", "technical", "slang", "usage", "visual"].contains($0.kind)
              })
            {
              phrase(&scores, surface, form, bonus - 23, "related")
            } else {
              continue
            }
            found = true
          }
        }
        if found { break }
      }
    }
    if identityScore > 0 {
      scores = scores.filter { $0.value.kind != "combined" || $0.value.score >= identityScore - 14 }
    }
  }

  private func recoverContext(
    _ scores: inout Scores, _ words: [String], _ columns: [Scores], _ surface: Surface
  ) {
    let content = words.indices.filter { !context.contains(surface(words[$0])) }
    guard (1...6).contains(content.count) else { return }
    let unknown = columns.filter { $0.values.allSatisfy { $0.via != nil } }.count
    let characters = content.reduce(0) { $0 + words[$1].utf16.count }
    var candidates: [Int: ContextEvidence] = [:]
    for index in content {
      let word = words[index]
      if word.utf8.allSatisfy({ (48...57).contains($0) }) { continue }
      let hits = columns[index]
      for (id, hit) in hits where hit.via == nil && hit.kind != "shortcode" && hit.kind != "place" {
        candidates[id, default: ContextEvidence(best: hit)].add(hit, word, hits.count)
      }
    }
    var ranked: [(id: Int, score: Double, item: ContextEvidence)] = []
    for (id, item) in candidates {
      let hit = item.best
      let count = item.words.count
      if count == 1 {
        let cue = item.words[0]
        guard item.strong > 0, content.count <= 3, !descriptors.contains(cue) else { continue }
        let length = cue.utf16.count
        let selective =
          length >= 4 && Set(cue.unicodeScalars).count > 2
          && (pack.exact.range(of: cue)?.count ?? Int.max) <= 8
        let compact = continuous(cue)
        if unknown > 0 && !compact && (unknown > 1 || (words.count < 3 && !selective)) { continue }
        if unspaced(cue) && length * 3 < characters { continue }
        let literal = isEntryName(hit.kind)
        let meaningful =
          selective && ["sense", "intent", "technical", "slang", "usage"].contains(hit.kind)
        if !literal && !meaningful && (hit.score < 119 || words.count < 3) { continue }
        if content.count == 3 && !literal { continue }
        if length < 3 && !compact { continue }
      } else if count * 2 < content.count || (item.strong == 0 && item.total < Double(count) * 9.5)
      {
        continue
      }
      let complete = count > 1 && count == content.count && item.strong == 0 && hit.score >= 79
      let weight =
        item.total / Double(count) + Double(count * 12) + Double(min(item.strong, 2) * 5)
        + hit.score / 6 + (complete ? 9 : 0)
      ranked.append((id, weight, item))
    }
    guard let top = ranked.map(\.score).max() else { return }
    for (id, score, item) in ranked where score >= top - 14 {
      best(&scores, id, score + 44, item.best.kind, item.words.joined(separator: " + "), "related")
    }
  }

  private func retainSubject(_ scores: inout Scores, _ columns: [Scores], _ words: [String]) {
    var subjectIndex: Int?
    var index = 0
    while index < words.count {
      var end = min(words.count, index + 4)
      while end > index && !descriptors.contains(words[index..<end].joined(separator: " ")) {
        end -= 1
      }
      if end > index {
        index = end
      } else {
        if subjectIndex != nil { return }
        subjectIndex = index
        index += 1
      }
    }
    guard let subjectIndex else { return }
    let noun = words[subjectIndex]
    let subject = columns[subjectIndex]
    let named = subject.filter { $0.value.via == nil && isEntryName($0.value.kind) }
    guard !named.isEmpty else { return }
    let literal = named.filter { $0.value.match == noun }
    let names = literal.isEmpty ? named : literal
    guard let highest = names.values.map(\.score).max() else { return }
    for (id, hit) in scores {
      if hit.kind != "combined" {
        if subject[id] == nil,
          hit.match.spaceSeparatedWords.allSatisfy({ $0 != noun && words.contains($0) })
        {
          scores.removeValue(forKey: id)
        }
        continue
      }
      guard let local = subject[id], literal.isEmpty || local.match == noun,
        local.kind != "word"
          || names.keys.contains(where: { pack.nearby[$0]?.contains(id) == true })
      else {
        scores.removeValue(forKey: id)
        continue
      }
    }
    if names.keys.contains(where: { scores[$0] != nil })
      || scores.values.contains(where: { $0.kind != "combined" })
    {
      return
    }
    if scores.count >= 2,
      scores.keys.allSatisfy({
        guard let hit = subject[$0] else { return false }
        return hit.kind != "word" && hit.score > 120
      })
    {
      return
    }
    for (id, hit) in names where hit.score >= highest - 12 {
      let score = hit.kind == "name" ? 114 : 106 + (hit.score - highest) / 2
      best(&scores, id, score, hit.kind, hit.match, "related")
    }
  }
}
