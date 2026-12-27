import Foundation

nonisolated enum SearchResponseSpeed: String, Codable, Sendable {
  case standard, fast, ultrafast
}

nonisolated enum EmojiSearchProvider: String, CaseIterable, Identifiable, Sendable, Codable {
  case chatGPT
  case openAI = "luna"
  case anthropic

  var usesAPIKey: Bool { self == .openAI || self == .anthropic }

  var shortName: String {
    switch self {
    case .chatGPT: "ChatGPT"
    case .openAI: "OpenAI"
    case .anthropic: "Anthropic"
    }
  }

  var sourceName: String {
    switch self {
    case .chatGPT: localized("ChatGPT plan")
    case .openAI: localized("OpenAI API")
    case .anthropic: localized("Anthropic API")
    }
  }

  var apiBillingURL: URL? {
    switch self {
    case .openAI: URL(string: "https://platform.openai.com/account/billing/overview")
    case .anthropic: URL(string: "https://platform.claude.com/spending/billing")
    case .chatGPT: nil
    }
  }

  static var cloudDisclosure: String {
    localized(
      "Each enabled provider gets your search and language after a short pause. Selected text and edits can be sent before you press Return."
    )
  }

  var disclosure: String {
    localized("\(shortName) receives your searches, selected text and edits.")
  }

  var id: Self { self }
}

nonisolated struct EmojiSearchProviderResult: Equatable, Sendable {
  let provider: EmojiSearchProvider
  let matches: [EmojiSelection]
  var isLoading = false
  var isPending = false
  var issue: EmojiSearchIssue?
}
