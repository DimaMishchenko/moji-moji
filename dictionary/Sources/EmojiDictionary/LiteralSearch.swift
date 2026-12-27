import Foundation

private let codepointSyntax = regex(
  #"^(?:U\+)?[0-9A-F]{4,6}(?:[ -](?:U\+)?[0-9A-F]{4,6})*$"#, .caseInsensitive)
private let codeSyntax = regex(
  #"^:([a-z0-9_+-]+(?: [a-z0-9_+-]+)*)(:)?(?:(?:[🏻-🏿]{1,2})|:skin[-_]tone[-_]([2-6]):)?$"#,
  .caseInsensitive)
private let codeWords = regex("^:[a-z]+(?:_[a-z]+)*$")
private let apostrophe = regex(#"^(?:[dl]|dell|all|nell|sull|un)['’]"#, .caseInsensitive)
private let upperCountry = regex("^[A-Z]{2}$")
private let labelSyntax = regex("^[a-z]{2,}$")

private func codepoints(_ text: String) -> String? {
  guard codepointSyntax.matches(text) else { return nil }
  var result = String.UnicodeScalarView()
  for field in text.uppercased().split(whereSeparator: { $0 == " " || $0 == "-" }) {
    let code = field.hasPrefix("U+") ? field.dropFirst(2) : field
    guard let value = UInt32(code, radix: 16), let scalar = Unicode.Scalar(value) else {
      return nil
    }
    result.append(scalar)
  }
  return String(result)
}

extension SearchIndex {
  func literalHits(_ raw: String, _ options: EmojiSearchOptions) -> [EmojiSearchResult]? {
    func single(_ id: Int, _ kind: String) -> [EmojiSearchResult] {
      guard supported(id, options.maxVersion) else { return [] }
      return [
        EmojiSearchResult(info(id), kind: kind, match: raw, score: 250, via: nil, locale: region)
      ]
    }
    if let id = direct[baseForm(raw)] ?? codepoints(raw).flatMap({ direct[baseForm($0)] }) {
      return single(id, "emoji")
    }
    if let matches = pack.notation[notation(raw) ?? raw] {
      let priority = pack.emoticons[raw] ?? pack.symbols[raw]
      let ids = unique([priority].compactMap { $0 } + matches)
      return Array(ids.flatMap { single($0, "notation") }.prefix(options.limit))
    }
    if let id = pack.emoticons[raw] {
      var results = single(id, "emoticon")
      if options.prefix, let other = pack.codes[raw.lowercased() + ":"], other != id {
        results.append(contentsOf: single(other, "shortcode"))
      }
      return Array(results.prefix(options.limit))
    }
    if raw.hasPrefix(":") { return shortcode(raw, options) }
    if let id = pack.keycaps[raw] { return single(id, "keycap") }
    if let id = pack.symbols[raw] { return single(id, "symbol") }
    return nil
  }

  private func shortcode(_ raw: String, _ options: EmojiSearchOptions) -> [EmojiSearchResult] {
    guard let parsed = codeSyntax.firstMatch(in: raw, range: raw.fullRange) else { return [] }
    let input = raw as NSString
    let body = input.substring(with: parsed.range(at: 1)).lowercased()
      .replacingOccurrences(of: " ", with: "_")
    let stem = ":" + (body.hasPrefix("-") ? body : body.replacingOccurrences(of: "-", with: "_"))
    let key = stem + ":"
    let closed = parsed.range(at: 2).location != NSNotFound
    var typedTone = toneKey(raw)
    if parsed.range(at: 3).location != NSNotFound,
      let value = UInt32(input.substring(with: parsed.range(at: 3))),
      let scalar = Unicode.Scalar(0x1f3f9 + value)
    {
      typedTone = String(scalar)
    }
    let requested = typedTone.isEmpty ? toneKey(options.tone) : typedTone
    var matches: Scores = [:]
    func add(_ code: String) {
      guard let base = pack.codes[code],
        let id = variant(base, requested, !typedTone.isEmpty, options.maxVersion)
      else { return }
      let complete = code == key
      let length = min(60, code.utf16.count - key.utf16.count)
      let score = complete ? 250 : 175 + entries[base].common * 3 - Double(length)
      best(&matches, id, score, "shortcode", complete ? raw : code, complete ? nil : "prefix")
    }
    if pack.codes[key] != nil { add(key) }
    if !closed && options.prefix && typedTone.isEmpty {
      var index = lowerBound(codeKeys, stem)
      while index < codeKeys.count && codeKeys[index].hasPrefix(stem) {
        add(codeKeys[index])
        index += 1
      }
    }
    if matches.isEmpty, typedTone.isEmpty, pack.codes[key] == nil,
      codeWords.matches(stem), !stem.hasPrefix(":flag_")
    {
      let term = stem.dropFirst().replacingOccurrences(of: "_", with: " ")
      for (base, kind, extra) in exact(term) {
        guard ["name", "regionName", "alias", "keyword", "sense", "technical"].contains(kind),
          let id = variant(base, requested, false, options.maxVersion)
        else { continue }
        best(&matches, id, points[kind, default: 0] + extra + entries[base].common, kind, term)
      }
    }
    let ordered = matches.sorted {
      $0.value.score == $1.value.score ? $0.key < $1.key : $0.value.score > $1.value.score
    }
    return ordered.prefix(options.limit)
      .map { id, hit in
        EmojiSearchResult(
          info(id), kind: hit.kind, match: hit.match, score: Int(hit.score), via: hit.via,
          locale: region)
      }
  }

  func prepareInput(_ raw: String) -> String {
    var text = raw
    if locale == "fr" || locale == "it" {
      let stripped = apostrophe.replacing(raw, with: "")
      if stripped != raw && !pack.exact.contains(normalized(raw)) { text = stripped }
    }
    guard text.unicodeScalars.contains(where: skinTone) else { return text }
    var expanded = ""
    for scalar in text.unicodeScalars {
      if skinTone(scalar), let id = direct[String(scalar)] {
        expanded += " " + entries[id].name + " "
      } else {
        expanded.unicodeScalars.append(scalar)
      }
    }
    return expanded
  }

  func country(_ raw: String, _ text: String) -> Int? {
    guard upperCountry.matches(raw) else { return nil }
    return pack.codes[":flag_" + text + ":"]
  }

  func readsAsWord(_ raw: String, _ text: String) -> Bool {
    labelSyntax.matches(text) && raw != raw.uppercased()
  }

  func splitTone(_ text: String) -> (text: String, tones: String) {
    let compact = unspaced(text)
    let rest = NSMutableString(string: compact ? text : " " + text + " ")
    var found: [(Int, String)] = []
    for (term, tone) in pack.tones {
      let phrase = compact ? term : " " + term + " "
      while found.count < 2 {
        let match = rest.range(of: phrase, options: .literal)
        if match.location == NSNotFound { break }
        let start = match.location + (compact ? 0 : 1)
        found.append((start, tone))
        rest.replaceCharacters(
          in: NSRange(location: start, length: term.utf16.count),
          with: String(repeating: " ", count: term.utf16.count))
      }
      if found.count == 2 { break }
    }
    if found.isEmpty { return (text, "") }
    let body = (rest as String).split(separator: " ").joined(separator: " ")
    return (body, toneKey(found.sorted { $0.0 < $1.0 }.map(\.1).joined()))
  }
}
