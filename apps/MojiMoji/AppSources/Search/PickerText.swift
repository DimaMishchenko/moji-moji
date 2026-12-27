import Foundation

nonisolated enum PickerText {
  static func normalized(_ value: String) -> String {
    value.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
      locale: Locale(identifier: "en_US_POSIX")
    )
    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func words(_ value: String) -> String {
    normalized(value).split { $0.isWhitespace || $0.isPunctuation }.joined(separator: " ")
  }
}
