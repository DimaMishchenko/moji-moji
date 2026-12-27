import Foundation

public struct EmojiSearchOptions: Sendable, Equatable {
  public var limit: Int
  public var prefix: Bool
  public var fuzzy: Bool
  public var maxVersion: Double
  public var tone: String
  public var includeSensitive: Bool

  public init(
    limit: Int = 6, prefix: Bool = true, fuzzy: Bool = true,
    maxVersion: Double = .infinity, tone: String = "", includeSensitive: Bool = true
  ) {
    self.limit = limit
    self.prefix = prefix
    self.fuzzy = fuzzy
    self.maxVersion = maxVersion
    self.tone = tone
    self.includeSensitive = includeSensitive
  }
}

public struct EmojiEntry: Sendable, Hashable, Codable {
  public let emoji: String
  public let name: String
  public let base: String
  public let group: String
  public let subgroup: String
  public let version: String
}

public struct EmojiSearchResult: Sendable, Hashable, Codable {
  public let emoji: String
  public let name: String
  public let base: String
  public let group: String
  public let subgroup: String
  public let version: String
  public let kind: String
  public let match: String
  public let score: Int
  public let via: String?
  public let matchedLocale: String

  init(_ entry: EmojiEntry, kind: String, match: String, score: Int, via: String?, locale: String) {
    emoji = entry.emoji
    name = entry.name
    base = entry.base
    group = entry.group
    subgroup = entry.subgroup
    version = entry.version
    self.kind = kind
    self.match = match
    self.score = score
    self.via = via
    matchedLocale = locale
  }
}
