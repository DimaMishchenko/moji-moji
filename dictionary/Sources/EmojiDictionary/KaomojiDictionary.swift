import Foundation

public struct KaomojiEntry: Hashable, Sendable {
  public let text: String
  public let name: String
  public let meaning: String
  public let isWide: Bool
}

public struct KaomojiSection: Sendable {
  public let id: String
  public let title: String
  public let entries: [KaomojiEntry]
}

public struct KaomojiSearchResults: Sendable {
  public let entries: [KaomojiEntry]
  public let isCatalog: Bool
  public let isExplicit: Bool

  init(entries: [KaomojiEntry] = [], isCatalog: Bool = false, isExplicit: Bool = false) {
    self.entries = entries
    self.isCatalog = isCatalog
    self.isExplicit = isExplicit
  }
}

struct KaomojiPack: Sendable {
  struct Language: Sendable {
    let locale: String
    let names: [String]
    let stop: Set<String>
    let frames: [[String]]
    let rules: [String: [(String, [String], [String])]]
  }

  struct Face: Sendable {
    let text: String
    let meanings: [Int]
    let section: Int
    let wide: Bool
  }

  static let shared = Result { try load() }
  let keys: [String]
  let restricted: Set<String>
  let languages: [Language]
  let faces: [Face]
  let index: PostingIndex
  let all: Int
  let english: Int
  var ascii: Int { keys.count - 1 }
}

public struct KaomojiDictionary: Sendable {
  public let locale: String
  public let entries: [KaomojiEntry]
  public let sections: [KaomojiSection]
  private let pack: KaomojiPack
  private let primary: Int
  private let corrections: [[UInt16]: Int]
  private let exact: [String: Int]
  private let alternate: [String: Int]
  private let groups: [[Int]]

  public init(locale: String = "en") throws {
    let language = Locale.Language(identifier: locale)
    let code = language.languageCode?.identifier
    let tag = code == "zh" && language.script?.identifier == "Hant" ? "zh-Hant" : code
    let pack = try KaomojiPack.shared.get()
    guard let primary = pack.languages.firstIndex(where: { $0.locale == tag }) else {
      throw EmojiDictionaryError.unsupportedLocale(locale)
    }
    self.pack = pack
    self.primary = primary
    self.locale = pack.languages[primary].locale
    let names = pack.languages[primary].names
    var corrections: [[UInt16]: Int] = [:]
    for id in 0...pack.ascii where id <= pack.all || id == pack.ascii {
      for word in [names[id], pack.languages[pack.english].names[id], pack.keys[id]] {
        let name = normalized(word)
        if (5...32).contains(name.utf16.count) { corrections[Array(name.utf16)] = id }
      }
    }
    self.corrections = corrections
    var exact = [String: Int](minimumCapacity: pack.faces.count)
    var alternate = [String: Int](minimumCapacity: pack.faces.count)
    var groups = [[Int]](repeating: [], count: pack.keys.count)
    var entries: [KaomojiEntry] = []
    entries.reserveCapacity(pack.faces.count)
    for (id, face) in pack.faces.enumerated() {
      guard exact.updateValue(id, forKey: face.text) == nil else {
        throw EmojiDictionaryError.invalidData("kaomoji")
      }
      let key = Self.skeleton(face.text)
      if alternate[key] == nil { alternate[key] = id }
      for meaning in face.meanings { groups[meaning].append(id) }
      groups[face.section].append(id)
      let meaning = face.meanings[0]
      entries.append(
        KaomojiEntry(
          text: face.text, name: names[meaning], meaning: pack.keys[meaning], isWide: face.wide))
    }
    self.entries = entries
    self.exact = exact
    self.alternate = alternate
    self.groups = groups
    sections = (pack.all..<pack.keys.count)
      .map { id in
        KaomojiSection(
          id: String(pack.keys[id].dropFirst()), title: names[id],
          entries: groups[id].map { entries[$0] })
      }
  }

  public func lookup(_ text: String) -> KaomojiEntry? {
    exact[text].map { entries[$0] }
  }

  private static func skeleton(_ value: String) -> String {
    let scalars = value.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars
    return String(
      scalars.filter { !$0.properties.isWhitespace && $0 != "\u{fe0e}" && $0 != "\u{fe0f}" })
  }

  private static func emojiKey(_ value: String) -> String {
    ":"
      + String(
        value.unicodeScalars.filter { $0 != "\u{fe0e}" && $0 != "\u{fe0f}" })
  }

  public func search(
    _ query: String, prefix: Bool = true, includeSensitive: Bool = true
  ) -> KaomojiSearchResults {
    guard query.utf16.count <= 512 else { return KaomojiSearchResults() }
    let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
      .precomposedStringWithCanonicalMapping
    guard !raw.isEmpty else { return KaomojiSearchResults() }
    let written = spelling(raw)
    let scope = scope(raw, written: written)
    let payload = scope.raw
    func allowed(_ face: KaomojiEntry) -> Bool {
      !scope.ascii || face.text.utf8.allSatisfy { $0 < 128 }
    }
    let word = !scope.explicit && payload == scope.term && pack.index.contains(scope.term)
    if let id = exact[payload] ?? (word ? nil : alternate[Self.skeleton(payload)]) {
      let related = groups[pack.faces[id].meanings[0]]
      let candidates = [id] + related.filter { $0 != id }
      return KaomojiSearchResults(
        entries: candidates.map { entries[$0] }.filter(allowed), isExplicit: true)
    }
    let emoji = Self.emojiKey(payload)
    let text = scope.explicit && scope.term.isEmpty ? scope.term : written
    var direct = pack.index.contains(emoji) ? emoji : text
    if pack.restricted.contains(fold(scope.term)) {
      let compatible = raw.precomposedStringWithCompatibilityMapping
      guard includeSensitive, !scope.explicit, exactInput.matches(compatible) else {
        return KaomojiSearchResults(isExplicit: scope.explicit)
      }
      direct = "!" + written + (compatible.hasSuffix("+") ? "+" : "")
    }
    var matched = targets(direct, prefix: prefix && !scope.explicit)
    if matched.isEmpty && direct.hasPrefix("!") { return KaomojiSearchResults() }
    if scope.explicit && matched.isEmpty { matched = targets(scope.term, prefix: prefix) }
    if matched.isEmpty && prefix { matched = corrected(scope.term) }
    if matched[pack.all] != nil {
      if scope.ascii {
        return KaomojiSearchResults(entries: sections.last?.entries ?? [], isExplicit: true)
      }
      return KaomojiSearchResults(
        entries: sections.flatMap(\.entries), isCatalog: true, isExplicit: true)
    }
    var scores = expand(matched)
    let inherited = !matched.isEmpty && matched.values.allSatisfy { $0 < 75 }
    if !scope.term.isEmpty, scores.isEmpty || inherited {
      let phrase = rephrased(scope.term, prefix: prefix, inherited: inherited)
      if !phrase.isEmpty { scores = phrase }
    }
    if scores.isEmpty, payload.utf16.count >= 2,
      payload.unicodeScalars.contains(where: {
        !CharacterSet.alphanumerics.contains($0) && !$0.properties.isWhitespace
      })
    {
      let fragments = entries.filter {
        allowed($0) && $0.text.range(of: payload, options: .literal) != nil
      }
      if !fragments.isEmpty { return KaomojiSearchResults(entries: fragments, isExplicit: true) }
    }
    if scope.ascii {
      scores = scores.filter { allowed(entries[$0.key]) }
      for id in groups[pack.ascii] { scores[id]? += 1 }
    }
    let ordered = scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    return KaomojiSearchResults(
      entries: ordered.map { entries[$0.key] },
      isExplicit: scope.explicit || matched[pack.ascii] != nil)
  }
}

private extension KaomojiDictionary {
  typealias Scores = [Int: Int]

  func targets(_ term: String, prefix: Bool, component: Bool = false) -> Scores {
    guard !term.isEmpty else { return [:] }
    let index = pack.index
    let letters = term.utf8.allSatisfy { (97...122).contains($0) }
    let latin = letters || term.utf8.allSatisfy { (97...122).contains($0) || $0 == 32 }
    var scores: Scores = [:]
    func collect(_ row: Int?, completion: Bool = false, inferred: Bool = false) {
      guard let row else { return }
      for i in Int(index.offsets[row])..<Int(index.offsets[row + 1]) {
        let id = Int(index.identifiers[i])
        let locale = Int(index.fields[i])
        let weight = Int(index.scores[i])
        let preferred = locale == primary
        let local = preferred || locale == pack.english
        if (component || inferred) && (weight < 70 || !local && latin) { continue }
        if !local && letters && (weight < 70 || term.utf8.count <= 2) { continue }
        if completion {
          let category =
            (id == pack.all || id == pack.ascii) && term.utf16.count >= 4 && !term.hasSpace
          if (!category && (weight < 82 || id >= pack.all)) || (!local && latin) { continue }
        }
        let boost = weight < 70 ? 8 : 36
        let score = weight + (preferred ? boost : local ? 4 : 0)
        scores[id] = max(score, scores[id, default: 0])
      }
    }
    collect(index.index(of: term))
    if letters && (3...4).contains(term.utf8.count) {
      collect(index.index(of: "~\(locale):\(term)"))
    }
    guard scores.isEmpty, !term.hasPrefix(":"), !term.hasPrefix("!") else { return scores }
    let word = fold(term)
    if word != term { collect(index.index(of: word)) }
    if scores.isEmpty && word.utf16.count <= 40 {
      for alternate in variations(word, locale, standalone: true) where alternate.utf16.count >= 3 {
        collect(index.index(of: alternate), inferred: true)
      }
    }
    if scores.isEmpty && prefix && word.utf16.count >= (continuous(word) ? 2 : 3) {
      let start = lowerBound(index.keys, word)
      for i in start..<min(start + 40, index.keys.count) {
        let key = index.keys[i]
        guard key.utf8.starts(with: word.utf8) else { break }
        if key.utf16.count - word.utf16.count <= 7 && key.hasSpace == word.hasSpace {
          collect(i, completion: true)
        }
      }
    }
    return scores
  }

  func corrected(_ term: String) -> Scores {
    guard (4...32).contains(term.utf16.count), !continuous(term) else { return [:] }
    let input = Array(fold(term).utf16)
    let phrase = input.contains(32)
    var scores: Scores = [:]
    for (candidate, id) in corrections
    where candidate.first == input.first && candidate.contains(32) == phrase {
      let cost = correctionCost(candidate, input)
      if cost > 0 && cost <= (input.count >= 7 ? 34 : 29) {
        scores[id] = max(100 - cost, scores[id, default: 0])
      }
    }
    return scores
  }

  func expand(_ targets: Scores) -> Scores {
    guard let best = targets.values.max() else { return [:] }
    var scores: Scores = [:]
    for (target, score) in targets where score >= best - 17 {
      if target >= pack.keys.count {
        let id = target - pack.keys.count
        scores[id] = max(score, scores[id, default: 0])
        continue
      }
      for id in groups[target] {
        let main = target >= pack.all || pack.faces[id].meanings.first == target
        scores[id] = max(score - (main ? 0 : 10), scores[id, default: 0])
      }
    }
    return scores
  }

  func scope(
    _ raw: String, written: String
  ) -> (
    raw: String, term: String, ascii: Bool, explicit: Bool
  ) {
    let index = pack.index
    let catalog =
      index.range(of: written)?
      .contains {
        let id = Int(index.identifiers[$0])
        return id == pack.all || id == pack.ascii
      } == true
    let parts = raw.unicodeScalars.split { $0.properties.isWhitespace }.map(String.init)
    let words = parts.count > 1 ? parts.map(spelling) : []
    for length in stride(from: min(4, parts.count - 1), through: 1, by: -1) {
      for start in [true, false] {
        let marker = start ? words.prefix(length) : words.suffix(length)
        guard !marker.contains(""), let row = index.range(of: marker.joined(separator: " "))
        else { continue }
        let ascii = row.contains { Int(index.identifiers[$0]) == pack.ascii }
        guard ascii || row.contains(where: { Int(index.identifiers[$0]) == pack.all })
        else { continue }
        let rest = start ? parts.dropFirst(length) : parts.dropLast(length)
        let payload = rest.joined(separator: " ")
        let word = spelling(payload)
        if catalog && !word.isEmpty { continue }
        return (payload, word, ascii, true)
      }
    }
    for marker in ["顔文字", "颜文字", "顏文字"] where raw.count > marker.count {
      if raw.hasPrefix(marker) {
        let payload = String(raw.dropFirst(marker.count))
        return (payload, spelling(payload), false, true)
      }
      if raw.hasSuffix(marker) {
        let payload = String(raw.dropLast(marker.count))
        return (payload, spelling(payload), false, true)
      }
    }
    return (raw, written, false, false)
  }

  func rephrased(_ term: String, prefix: Bool, inherited: Bool) -> Scores {
    for id in primary == pack.english ? [primary] : [primary, pack.english] {
      let language = pack.languages[id]
      for form in phraseForms(term, language.rules) where pack.index.contains(form) {
        let match = targets(form, prefix: false, component: true)
        if !match.isEmpty { return expand(match) }
      }
      let stripped = unwrap(term, language.frames) { phrase in
        pack.restricted.contains(fold(phrase))
          || pack.index.range(of: phrase)?.contains { pack.index.scores[$0] >= 70 } == true
      }
      if stripped != term {
        if pack.restricted.contains(fold(stripped)) { continue }
        let match = targets(stripped, prefix: prefix && !inherited, component: inherited)
        if !match.isEmpty { return expand(match) }
      }
      if inherited { continue }
      let scores = combination(stripped, prefix: prefix, stop: language.stop)
      if !scores.isEmpty { return scores }
      if stripped != term {
        let original = combination(term, prefix: prefix, stop: language.stop)
        if !original.isEmpty { return original }
      }
    }
    return [:]
  }

  func combination(_ term: String, prefix: Bool, stop: Set<String>) -> Scores {
    let words = term.spaceSeparatedWords
    guard (2...10).contains(words.count) else { return [:] }
    for i in words.indices.dropLast() {
      guard stop.contains(words[i]) else { break }
      let remainder = words[(i + 1)...].joined(separator: " ")
      if pack.restricted.contains(fold(remainder)) { return [:] }
      let phrase = targets(remainder, prefix: false, component: true)
      if !phrase.isEmpty { return expand(phrase) }
    }
    let active = words.filter { !stop.contains($0) }
    guard active.count <= 4 else { return [:] }
    let shortened = active.joined(separator: " ")
    if !shortened.isEmpty, shortened != term {
      let direct = expand(targets(shortened, prefix: false, component: true))
      if !direct.isEmpty { return direct }
    }
    var scores: Scores = [:]
    for (offset, word) in active.enumerated() {
      let matched = expand(
        targets(word, prefix: prefix && offset == active.count - 1, component: true))
      guard !matched.isEmpty else { return [:] }
      if offset == 0 {
        scores = matched
      } else {
        for (id, value) in scores {
          scores[id] = matched[id].map { $0 + value }
        }
      }
      if scores.isEmpty { break }
    }
    return scores
  }
}
