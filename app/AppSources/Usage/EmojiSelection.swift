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

  var canCopyAsImage: Bool {
    asset == nil && !isSymbol && EmojiBrowserCatalog.supports(value)
  }

  nonisolated init(emoji: String, displayedAs value: String? = nil) {
    let code = emoji.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }
    self.init(id: code.joined(separator: "-"), value: value ?? emoji)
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
