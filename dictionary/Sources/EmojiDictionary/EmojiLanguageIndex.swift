import Foundation

private let scripts: [(NSRegularExpression, Set<String>)] = [
  (regex(#"\p{sc=Arabic}"#), ["ar"]),
  (regex(#"\p{sc=Bengali}"#), ["bn"]),
  (regex(#"\p{sc=Devanagari}"#), ["hi"]),
  (regex(#"[\p{sc=Hiragana}\p{sc=Katakana}]"#), ["ja"]),
  (regex(#"\p{sc=Hangul}"#), ["ko"]),
  (regex(#"\p{sc=Thai}"#), ["th"]),
  (regex(#"\p{sc=Cyrillic}"#), ["ru", "uk"]),
  (regex(#"\p{sc=Han}"#), ["zh", "ja"])
]

private let nonLatinLanguages = Set(scripts.flatMap { $0.1 })

public struct EmojiLanguageIndex: Sendable {
  private let vocabularies: [LanguageVocabulary]
  private let preferredCount: Int
  public let languages: [String]

  public init(preferred: [String] = []) throws {
    let available = EmojiDictionary.availableLanguages
    var remaining = Set(available)
    var languages: [String] = []
    var vocabularies: [LanguageVocabulary] = []
    var favorites = 0
    for (index, tag) in (preferred + ["en"] + available).enumerated() {
      let language = tag.prefix { $0 != "-" && $0 != "_" }.lowercased()
      guard remaining.remove(language) != nil else { continue }
      do {
        vocabularies.append(try LanguageVocabulary(language))
      } catch {
        throw EmojiDictionaryError.invalidData(language)
      }
      languages.append(tag)
      if index <= preferred.count { favorites += 1 }
    }
    preferredCount = favorites
    self.languages = languages
    self.vocabularies = vocabularies
  }

  public func candidates(for query: String, includeSensitive: Bool = true) -> [String] {
    guard !query.isEmpty, query.utf16.count <= 512, !hasCodePrefix(query) else { return [] }
    let written = spelling(query)
    let term = fold(written)
    guard !term.isEmpty else { return [] }
    let script = term.utf8.contains { $0 >= 128 } ? scripts.first { $0.0.matches(term) }?.1 : nil
    let latin = script == nil && term.utf8.contains { (97...122).contains($0) }
    let eligible = vocabularies.indices.filter {
      script?.contains(vocabularies[$0].language) ?? true
    }
    if eligible.count == 1 { return eligible.map { languages[$0] } }
    let sensitiveKey = includeSensitive ? written + (query.hasSuffix("+") ? "+" : "") : nil
    let matches = emojiLanguages(term, written, eligible, latin: latin, sensitiveKey: sensitiveKey)
    let symbol =
      eligible.first { vocabularies[$0].matchesSymbol(written) }
      ?? (written == term ? nil : eligible.first { vocabularies[$0].matchesSymbol(term) })
    guard let symbol, !matches.contains(languages[symbol]) else { return matches }
    if matches.count == 2 && symbol != 0 && !matches.contains(languages[0]) {
      return [matches[0], languages[symbol]]
    }
    return matches + [languages[symbol]]
  }

  private func emojiLanguages(
    _ term: String, _ written: String, _ eligible: [Int], latin: Bool, sensitiveKey: String?
  ) -> [String] {
    let preferred = eligible.filter {
      $0 < preferredCount && (!latin || !nonLatinLanguages.contains(vocabularies[$0].language))
    }

    if term.hasSpace, let tags = phraseLanguages(term, sensitiveKey, eligible) {
      return tags
    }
    var frequency = [Int](repeating: 0, count: languages.count)
    var scores = [Int](repeating: 0, count: languages.count)
    for index in eligible {
      let vocabulary = vocabularies[index]
      let match = vocabulary.match(term)
      frequency[index] = match.frequency
      var score = match.weight
      if let sensitiveKey, vocabulary.sensitive.contains(sensitiveKey) {
        score = max(score, Weight.word)
      }
      if written != term && vocabulary.score(written) >= Weight.word {
        score += Weight.spellingBonus
      }
      scores[index] = score
    }
    if !term.hasSpace && (4...26).contains(term.utf16.count) {
      scoreAlternatives(for: term, in: eligible, scores: &scores)
    }
    guard let best = scores.max(), best > 0 else {
      if eligible.count < vocabularies.count { return eligible.prefix(2).map { languages[$0] } }
      if latin, let fallback = preferred.first { return [languages[fallback]] }
      return []
    }

    var leaders = eligible.filter { scores[$0] == best }
    if best == Weight.word {
      leaders.sort { frequency[$0] > frequency[$1] }
    }
    let complete = preferred.first { scores[$0] >= Weight.word }
    let distinctSpelling = written != term && best >= Weight.word + Weight.spellingBonus
    if !distinctSpelling, let choice = complete ?? preferred.first(where: { scores[$0] > 0 }) {
      let score = scores[choice]
      let current = languages[choice]
      if score == best {
        let peers = score == Weight.title ? leaders : preferred
        if let other = peers.first(where: { $0 != choice && scores[$0] == score }) {
          return [current, languages[other]]
        }
        return [current]
      }
      let shortPrefix = term.utf16.count <= 3
      if shortPrefix || best <= Weight.part || complete != nil {
        if best >= Weight.title || (best >= Weight.word && term.utf16.count == 3),
          let other = leaders.first
        {
          return [current, languages[other]]
        }
        return [current]
      }
    }
    return leaders.prefix(best >= Weight.word ? 2 : 1).map { languages[$0] }
  }

  private func phraseLanguages(
    _ term: String, _ sensitiveKey: String?, _ eligible: [Int]
  ) -> [String]? {
    let words = term.spaceSeparatedWords.prefix(12)
    var best = 0
    var candidates: [String] = []
    var symbols: [String] = []
    for index in eligible {
      let vocabulary = vocabularies[index]
      let strength = vocabulary.score(term)
      if strength == Weight.title { return [languages[index]] }
      if let sensitiveKey, vocabulary.sensitive.contains(sensitiveKey) { return [languages[index]] }
      if strength == Weight.symbolTitle && symbols.count < 2 { symbols.append(languages[index]) }
      let score = words.reduce(0) { $0 + vocabulary.match($1).context }
      if score > best {
        best = score
        candidates = [languages[index]]
      } else if score == best && score > 0 && candidates.count < 2 {
        candidates.append(languages[index])
      }
    }
    if !symbols.isEmpty { return symbols }
    return candidates.isEmpty ? nil : candidates
  }

  private func scoreAlternatives(for term: String, in eligible: [Int], scores: inout [Int]) {
    guard !scores.contains(where: { $0 > Weight.part }) else { return }
    for index in eligible {
      let vocabulary = vocabularies[index]
      for form in variations(term, vocabulary.language, standalone: true) {
        scores[index] = max(scores[index], vocabulary.score(form) - 1)
      }
    }
    guard !scores.contains(where: { $0 > Weight.part }) else { return }
    let edits = Self.edits(term)
    for index in eligible
    where edits.contains(where: { vocabularies[index].score($0) >= Weight.word }) {
      scores[index] = Weight.word - 1
    }
  }

  private static func edits(_ term: String) -> [String] {
    var forms: [String] = []
    var letters = Array(term)
    for i in letters.indices {
      forms.append(String(letters[..<i] + letters[(i + 1)...]))
      forms.append(String(letters[...i] + letters[i...]))
      if i + 1 < letters.count {
        letters.swapAt(i, i + 1)
        forms.append(String(letters))
        letters.swapAt(i, i + 1)
      }
    }
    return forms
  }
}

private enum Weight {
  static let part = 2
  static let symbolTitle = 4
  static let word = 5
  static let title = 7
  static let spellingBonus = 4
}

private extension LanguageVocabulary {
  func matchesSymbol(_ term: String) -> Bool {
    let index = lowerBound(symbolTerms, term)
    return index < symbolTerms.count && symbolTerms[index] == term
  }

  func score(_ word: String) -> Int { match(word).weight }

  func match(_ word: String) -> WordMatch {
    let index = lowerBound(terms, word)
    guard index < terms.count else { return WordMatch(0) }
    if terms[index] == word { return WordMatch(weights[index]) }
    return WordMatch(terms[index].utf16.starts(with: word.utf16) ? 1 : 0)
  }
}

private struct WordMatch {
  let weight: Int
  let frequency: Int

  init(_ value: UInt8) {
    weight = Int(value & 7)
    frequency = Int(value >> 3)
  }

  var context: Int {
    if frequency == 0 && weight <= 1 { return weight }
    return 6 + frequency + (weight >= Weight.word ? 2 : 0)
  }
}
