import Foundation

enum EmojiCopyFormat: Sendable {
  case original
  case image
}

typealias EmojiCopyAction = (EmojiSelection, EmojiCopyFormat) -> Void

struct EmojiAssetReference: Codable, Sendable, Hashable {
  enum Kind: String, Codable, Sendable {
    case adaptiveGlyph
    case image
  }

  let kind: Kind
  let identifier: String
  let typeIdentifier: String
}

struct EmojiSelection: Identifiable, Codable, Sendable {
  let id: String
  let value: String
  let asset: EmojiAssetReference?

  var isSymbol: Bool { id.hasPrefix("symbol:") }
  nonisolated var isKaomoji: Bool { id.hasPrefix("kaomoji:") }

  var canCopyAsImage: Bool {
    asset == nil && !isSymbol && !isKaomoji && EmojiBrowserCatalog.supports(value)
  }

  nonisolated init(emoji: String, displayedAs value: String? = nil) {
    self.init(id: Self.scalarID(emoji), value: value ?? emoji)
  }

  nonisolated init(kaomoji: String) {
    self.init(id: "kaomoji:" + Self.scalarID(kaomoji), value: kaomoji)
  }

  private nonisolated static func scalarID(_ value: String) -> String {
    value.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }.joined(separator: "-")
  }

  nonisolated init(symbol: String) {
    let code = symbol.unicodeScalars.map { String($0.value, radix: 16) }
    self.init(id: "symbol:" + code.joined(separator: "-"), value: symbol)
  }

  nonisolated init(id: String, value: String, asset: EmojiAssetReference? = nil) {
    self.id = id
    self.value = value
    self.asset = asset
  }
}

extension EmojiSelection: Equatable {
  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id
  }
}

extension EmojiSelection: Hashable {
  nonisolated func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }
}
