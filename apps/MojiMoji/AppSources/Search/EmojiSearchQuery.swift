import Foundation

nonisolated enum EmojiSearchQuery {
  static let maximumCharacters = 256
  static let maximumUTF16Length = 512

  static func accepts(_ query: String) -> Bool {
    if query.utf8.count <= maximumCharacters { return true }
    return query.utf16.prefix(maximumUTF16Length + 1).count <= maximumUTF16Length
      && query.prefix(maximumCharacters + 1).count <= maximumCharacters
  }

  static func limited(_ value: String) -> String {
    if accepts(value) { return value }
    var result = ""
    var units = 0
    for character in value.prefix(maximumCharacters) {
      units += character.utf16.count
      guard units <= maximumUTF16Length else { break }
      result.append(character)
    }
    return result
  }

  struct Edit: Equatable {
    let text: String
    let selection: NSRange
  }

  static func edit(previous: String, range: NSRange, replacement: String) -> Edit {
    guard let validRange = editableRange(range, in: previous)
    else {
      let text = limited(previous)
      return Edit(text: text, selection: NSRange(location: text.utf16.count, length: 0))
    }
    let prefix = String(previous[..<validRange.lowerBound])
    let suffix = String(previous[validRange.upperBound...])
    let proposed = prefix + replacement + suffix
    if accepts(proposed) {
      return Edit(
        text: proposed,
        selection: NSRange(location: (prefix + replacement).utf16.count, length: 0))
    }
    guard accepts(prefix + suffix) else {
      let text = limited(proposed)
      return Edit(text: text, selection: NSRange(location: text.utf16.count, length: 0))
    }
    var insertion = ""
    for character in replacement.prefix(maximumCharacters) {
      let next = insertion + String(character)
      guard accepts(prefix + next + suffix) else { break }
      insertion = next
    }
    return Edit(
      text: prefix + insertion + suffix,
      selection: NSRange(location: (prefix + insertion).utf16.count, length: 0))
  }

  static func editableRange(_ range: NSRange, in value: String) -> Range<String.Index>? {
    guard let result = Range(range, in: value),
      result.lowerBound.samePosition(in: value.unicodeScalars) != nil,
      result.upperBound.samePosition(in: value.unicodeScalars) != nil
    else { return nil }
    return result
  }

  static func normalized(_ query: String) -> String? {
    guard accepts(query) else { return nil }
    return query.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
