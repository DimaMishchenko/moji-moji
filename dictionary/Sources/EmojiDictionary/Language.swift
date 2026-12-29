import Foundation

func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
  do {
    return try NSRegularExpression(pattern: pattern, options: options)
  } catch {
    preconditionFailure("Invalid dictionary pattern \(pattern): \(error)")
  }
}

extension String {
  var fullRange: NSRange { NSRange(location: 0, length: utf16.count) }
  fileprivate var asciiOnly: Bool { utf8.allSatisfy { $0 < 128 } }
}

extension String {
  var hasSpace: Bool { utf8.contains(32) }

  var spaceSeparatedWords: [String] {
    guard hasSpace else { return [self] }
    return utf8.split(separator: 32, omittingEmptySubsequences: false)
      .map { String(decoding: $0, as: UTF8.self) }
  }
}

extension NSRegularExpression {
  func matches(_ text: String) -> Bool {
    firstMatch(in: text, range: text.fullRange) != nil
  }

  func replacing(_ text: String, with replacement: String) -> String {
    stringByReplacingMatches(in: text, range: text.fullRange, withTemplate: replacement)
  }
}

private let unspacedScripts = regex(#"[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Thai}]"#)
private let continuousScripts = regex(
  #"[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Hangul}\p{sc=Thai}]"#
)

func unspaced(_ value: String) -> Bool {
  !value.asciiOnly && unspacedScripts.matches(value)
}

func continuous(_ value: String) -> Bool {
  !value.asciiOnly && continuousScripts.matches(value)
}

private let abbreviation = regex(#"(?:^|\s)(?:[a-z]\.)+[a-z]\.?(?=\s|$)"#)

private func joiningInitials(_ value: String) -> String {
  guard value.utf8.contains(46) else { return value }
  let matches = abbreviation.matches(in: value, range: value.fullRange)
  guard !matches.isEmpty else { return value }
  let joined = NSMutableString(string: value)
  for match in matches.reversed() {
    joined.replaceOccurrences(of: ".", with: "", range: match.range)
  }
  return joined as String
}

private func searchLetter(_ scalar: Unicode.Scalar) -> Unicode.Scalar? {
  switch scalar.value {
  case 0x200B...0x200F, 0xFE0E, 0xFE0F, 0x27, 0x2019, 0x02BC, 0x2018, 0x60,
    0x0640, 0x064B...0x065F, 0x0670:
    return nil
  case 0x30A1...0x30F6:
    return Unicode.Scalar(scalar.value - 96)
  case 0x0622, 0x0623, 0x0625, 0x0671:
    return "ا"
  case 0x0649:
    return "ي"
  case 0x0660...0x0669, 0x06F0...0x06F9, 0x0E50...0x0E59:
    return Unicode.Scalar(48 + (scalar.value & 15))
  case 0x0966...0x096F:
    return Unicode.Scalar(48 + scalar.value - 0x0966)
  case 0x09E6...0x09EF:
    return Unicode.Scalar(48 + scalar.value - 0x09E6)
  default:
    switch scalar.properties.generalCategory {
    case .lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
      .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
      return scalar
    default:
      return " "
    }
  }
}

func spelling(_ value: String) -> String {
  let compatible = value.asciiOnly ? value : value.precomposedStringWithCompatibilityMapping
  let source = joiningInitials(compatible.lowercased())
  var result = String.UnicodeScalarView()
  result.reserveCapacity(source.utf8.count)
  var separator = false
  for scalar in source.unicodeScalars {
    guard let letter = searchLetter(scalar) else { continue }
    if letter == " " {
      separator = !result.isEmpty
      continue
    }
    if separator { result.append(" ") }
    result.append(letter)
    separator = false
  }
  return String(result)
}

private let notationPattern = regex(
  #"^(?:[+#-][0-9]+|[0-9a-z]+[+#-]+|[0-9]+[°%]|[0-9]+[-–—/⁄][0-9]+|[.][a-z]+)$"#
)

func notation(_ value: String) -> String? {
  let token = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
  guard notationPattern.matches(token) else { return nil }
  return token.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
}

func normalized(_ value: String) -> String {
  fold(spelling(value))
}

func hanForm(_ value: String, _ table: [String: String]?) -> String {
  guard let table else { return value }
  var result = ""
  result.reserveCapacity(value.utf8.count)
  for scalar in value.unicodeScalars {
    if (0x4E00...0x9FFF).contains(scalar.value), let canonical = table[String(scalar)] {
      result += canonical
    } else {
      result.unicodeScalars.append(scalar)
    }
  }
  return result
}

private let latinAccents = regex(#"(\p{sc=Latin})\p{M}+"#)

func fold(_ value: String) -> String {
  guard !value.asciiOnly else { return value }
  var folded = ""
  folded.reserveCapacity(value.utf8.count)
  for scalar in value.unicodeScalars {
    switch scalar {
    case "ё": folded += "е"
    case "ß": folded += "ss"
    case "œ": folded += "oe"
    case "æ": folded += "ae"
    case "ł": folded += "l"
    case "đ": folded += "d"
    case "ı": folded += "i"
    default: folded.unicodeScalars.append(scalar)
    }
  }
  let decomposed = folded.decomposedStringWithCanonicalMapping
  return latinAccents.replacing(decomposed, with: "$1").precomposedStringWithCanonicalMapping
}

func unwrap(
  _ text: String, _ frames: [[String]], stopAt: (String) -> Bool = { _ in false }
) -> String {
  guard frames.count == 2 else { return text }
  let compact = continuous(text)
  var result = text
  for _ in 0..<3 {
    let prefix = frames[0]
      .first { term in
        let size = term.utf8.count
        return result.utf8.count > size && result.utf8.starts(with: term.utf8)
          && (compact || result.utf8.dropFirst(size).first == 32)
      }
    if let prefix {
      result = String(decoding: result.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
        .trimmingCharacters(in: .whitespaces)
    }
    let suffix = frames[1]
      .first { term in
        let size = term.utf8.count
        return result.utf8.count > size && result.utf8.suffix(size).elementsEqual(term.utf8)
          && (compact || result.utf8.dropLast(size).last == 32)
      }
    if let suffix {
      result = String(decoding: result.utf8.dropLast(suffix.utf8.count), as: UTF8.self)
        .trimmingCharacters(in: .whitespaces)
    }
    if (prefix == nil && suffix == nil) || stopAt(result) { break }
  }
  return result
}

func phraseForms(_ text: String, _ rules: [String: [(String, [String], [String])]]) -> [String] {
  guard !rules.isEmpty, text.hasSpace, text.utf16.count <= 120 else { return [] }
  let words = text.spaceSeparatedWords
  guard words.count <= 16 else { return [] }
  typealias Edit = (start: Int, end: Int, value: String)
  var edits: [Edit] = []
  for (start, word) in words.enumerated() {
    guard let rules = rules[word] else { continue }
    for (position, tokens, alternatives) in rules {
      let end = start + tokens.count
      if position == "start" && start != 0 { continue }
      if tokens.count == words.count { continue }
      if position == "degree" && (start == 0 || end == words.count) { continue }
      guard words[start...].starts(with: tokens) else { continue }
      for value in alternatives { edits.append((start, end, value)) }
      if edits.count >= 16 { break }
    }
    if edits.count >= 16 { break }
  }
  var forms: [String] = []
  func add(_ first: Edit, _ second: Edit? = nil) {
    var parts = Array(words[..<first.start])
    parts.append(first.value)
    if let second {
      parts.append(contentsOf: words[first.end..<second.start])
      parts.append(second.value)
    }
    parts.append(contentsOf: words[(second ?? first).end...])
    let phrase = parts.filter { !$0.isEmpty }.joined(separator: " ")
    if !forms.contains(phrase) { forms.append(phrase) }
  }
  for edit in edits {
    add(edit)
    if forms.count == 16 { return forms }
  }
  for first in edits {
    for second in edits where first.end <= second.start {
      add(first, second)
      if forms.count == 16 { return forms }
    }
  }
  return forms
}

private let languageTag = regex(
  #"\A([a-z]{2,3})(?:-([a-z]{4}))?(?:-([a-z]{2}|[0-9]{3}))?(?:-[a-z0-9]{1,8})*\z"#,
  .caseInsensitive
)

func localeTag(_ input: String, _ language: String, _ parents: [String: String]) -> String? {
  let tag = input.replacingOccurrences(of: "_", with: "-")
  guard let match = languageTag.firstMatch(in: tag, range: tag.fullRange) else { return nil }
  func component(_ index: Int) -> String? {
    let range = match.range(at: index)
    guard range.location != NSNotFound else { return nil }
    return (tag as NSString).substring(with: range)
  }
  guard component(1)?.lowercased() == language else { return nil }
  let script = component(2)?.lowercased()
  let territory = component(3)?.uppercased() ?? ""
  let traditional =
    language == "zh"
    && (script == "hant" || (script == nil && ["TW", "HK", "MO"].contains(territory)))
  let root = traditional ? language + "-Hant" : language
  let region = root + "-" + territory
  return parents[region] != nil ? region : root
}
