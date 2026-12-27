import Foundation

struct EmojiSearchRoute: Sendable {
  private let query: String
  let providers: Set<EmojiSearchProvider>

  init(enabled: Set<EmojiSearchProvider>, query: String) {
    self.query = EmojiSearchQuery.normalized(query) ?? ""
    let containsText = self.query.contains { character in
      if character.isASCII { return !character.isWhitespace }
      guard character.isLetter || character.isNumber else { return false }
      return !character.unicodeScalars.contains { $0.properties.isEmoji }
    }
    providers = containsText ? enabled : []
  }

  func allows(_ provider: EmojiSearchProvider, for normalizedQuery: String) -> Bool {
    normalizedQuery == query && providers.contains(provider)
  }
}
