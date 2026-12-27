import Foundation

struct EmojiSearchRoute: Sendable {
  private let query: String
  let providers: Set<EmojiSearchProvider>

  init(enabled: Set<EmojiSearchProvider>, query: String) {
    self.query = EmojiSearchQuery.normalized(query) ?? ""
    providers =
      enabled.isEmpty || self.query.isEmpty || EmojiSearchStore.literal(for: self.query) != nil
      ? [] : enabled
  }

  func allows(_ provider: EmojiSearchProvider, for normalizedQuery: String) -> Bool {
    normalizedQuery == query && providers.contains(provider)
  }
}
