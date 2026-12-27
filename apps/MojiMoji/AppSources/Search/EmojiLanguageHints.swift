import Foundation

nonisolated struct EmojiLanguageHints: Sendable {
  private let words: Data
  private let languages: [String]
  private let headerSize: Int
  static let languageBits = 24
  static let mask: UInt64 = (1 << languageBits) - 1

  static func header(_ languages: [String]) -> Data {
    Data((languages.joined(separator: " ") + "\n").utf8)
  }

  init(words: Data, languages: [String]) throws {
    let header = Self.header(languages)
    guard words.starts(with: header), words.count > header.count,
      (words.count - header.count).isMultiple(of: 8),
      languages.count <= Self.languageBits
    else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.words = words
    self.languages = languages
    self.headerSize = header.count
  }

  static func fingerprint(_ word: String) -> UInt64 {
    let hash = word.utf8.reduce(UInt64(14_695_981_039_346_656_037)) {
      ($0 ^ UInt64($1)) &* 1_099_511_628_211
    }
    return hash & ~mask
  }

  private func possibleLanguages(_ word: String) -> UInt64 {
    let key = Self.fingerprint(word)
    return words.withUnsafeBytes { bytes in
      var low = 0
      var high = (bytes.count - headerSize) / 8
      while low < high {
        let middle = (low + high) / 2
        let hit = UInt64(
          littleEndian: bytes.loadUnaligned(
            fromByteOffset: headerSize + middle * 8, as: UInt64.self))
        let found = hit & ~Self.mask
        if key == found { return hit & Self.mask }
        if key < found { high = middle } else { low = middle + 1 }
      }
      return 0
    }
  }

  static func likelyLanguages(_ tokens: [Substring], lookup: (String) -> UInt64) -> UInt64 {
    let matches = tokens.compactMap { token -> UInt64? in
      let word = String(token)
      var found = lookup(word)
      if !word.utf8.allSatisfy({ $0 < 128 }) {
        found |= lookup(word.folding(options: .diacriticInsensitive, locale: nil))
      }
      return found == 0 ? nil : found
    }
    guard !matches.isEmpty else { return 0 }
    let shared = matches.reduce(mask, &)
    if shared != 0 { return shared }
    var possible = matches.reduce(0, |)
    var winners: UInt64 = 0
    var most = 0
    while possible != 0 {
      let bit = UInt64(1) << possible.trailingZeroBitCount
      let count = matches.count { $0 & bit != 0 }
      if count > most {
        winners = bit
        most = count
      } else if count == most {
        winners |= bit
      }
      possible &= ~bit
    }
    return winners
  }

  func candidates(for query: String) -> Set<String> {
    let tokens = query.lowercased().precomposedStringWithCompatibilityMapping
      .filter { !"'’‘ʼ`".contains($0) }
      .split { !$0.isLetter && !$0.isNumber }
    guard !tokens.isEmpty else { return [] }
    let term = tokens.joined(separator: " ")
    var mask = possibleLanguages(term)
    let nonASCII = term.utf8.contains { $0 >= 128 }
    if mask == 0, nonASCII {
      mask = possibleLanguages(term.folding(options: .diacriticInsensitive, locale: nil))
    }
    if mask == 0, tokens.count > 1 {
      mask = Self.likelyLanguages(tokens, lookup: possibleLanguages)
    }
    if mask == 0, nonASCII, tokens.count == 1, term.count > 2 {
      for length in (2..<min(16, term.count)).reversed() {
        let head = possibleLanguages(String(term.prefix(length)))
        let tail = possibleLanguages(String(term.suffix(length)))
        if head | tail != 0 { mask = head | tail; break }
      }
    }
    return Set(
      languages.enumerated().compactMap { mask & (1 << $0.offset) != 0 ? $0.element : nil })
  }
}
