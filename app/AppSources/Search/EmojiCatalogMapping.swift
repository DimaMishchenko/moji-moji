import EmojiDictionary
import Foundation

nonisolated struct EmojiCatalogMapping: Sendable {
  static let maximumOnlineMatches = 12

  let dictionary: EmojiDictionary

  @MainActor static func current() async throws -> Self {
    let store = EmojiSearchStore.shared
    await store.waitUntilPrepared()
    try Task.checkCancellation()
    guard let dictionary = store.dictionary else { throw EmojiSearchIssue(.unavailable) }
    return Self(dictionary: dictionary)
  }

  func matches(
    for sequences: [String], limit: Int = EmojiCatalogMapping.maximumOnlineMatches
  ) -> [EmojiSelection] {
    guard limit > 0 else { return [] }
    var seen = Set<String>()
    var matches: [EmojiSelection] = []
    for sequence in sequences {
      guard sequence.count == 1,
        let entry = dictionary.lookup(
          sequence.replacingOccurrences(of: "\u{FE0E}", with: "\u{FE0F}")),
        !entry.isSymbol, entry.group != "Component", Self.accepts(sequence, as: entry.emoji),
        seen.insert(entry.base).inserted
      else { continue }
      matches.append(EmojiSelection(emoji: entry.base))
      if matches.count == limit { break }
    }
    return matches
  }

  private static func accepts(_ value: String, as canonical: String) -> Bool {
    if value == canonical { return true }
    var input = value.unicodeScalars[...]
    for scalar in canonical.unicodeScalars {
      if scalar == "\u{FE0F}" {
        if input.first == scalar || input.first == "\u{FE0E}" { input.removeFirst() }
      } else if input.popFirst() != scalar {
        return false
      }
    }
    return input.isEmpty
  }
}
