import Foundation

private let markPattern = regex(#"\p{M}"#)
private let whitespacePattern = regex(#"\s+"#)

func baseForm(_ text: String) -> String {
  guard text.utf8.contains(0xef) else { return text }
  return String(text.unicodeScalars.filter { $0.value != 0xfe0f && $0.value != 0xfe0e })
}

func literal(_ text: String) -> String {
  let name = text.precomposedStringWithCanonicalMapping.lowercased()
  return whitespacePattern.replacing(
    name.trimmingCharacters(in: .whitespacesAndNewlines), with: " ")
}

func skinTone(_ scalar: Unicode.Scalar) -> Bool {
  (0x1f3fb...0x1f3ff).contains(scalar.value)
}

func toneKey(_ value: String) -> String {
  String(String.UnicodeScalarView(unique(value.unicodeScalars.filter(skinTone).map { $0 })))
}

private func graphemes(_ text: String) -> [String] {
  if markPattern.matches(text) { return text.map(String.init) }
  return text.unicodeScalars.map(String.init)
}

private func correctionIndex(_ words: [String]) -> [String: [String]] {
  var index: [String: [String]] = [:]
  for word in words {
    let count = word.utf16.count
    guard (3...26).contains(count) else { continue }
    let first = String(decoding: word.utf16.prefix(1), as: UTF16.self)
    let suffix = String(decoding: word.utf16.suffix(2), as: UTF16.self)
    index[first + String(count), default: []].append(word)
    index[suffix + ":" + String(count), default: []].append(word)
  }
  return index
}

final class SearchIndex: Sendable {
  typealias ScriptTitle = (units: [String], id: Int, name: String, decomposed: [UInt16]?)
  typealias Evidence = (id: Int, kind: String, extra: Double)

  let pack: SearchPack
  let locale: String
  let region: String
  let regions: [String]
  let entries: [PackEntry]
  let readings: [[String: [Int]]]
  let direct: [String: Int]
  let names: [String: Int]
  let profiles: [Int: [Int?]]
  let families: [Int: [String: Int]]
  let regional: [String: [Int]]
  let stop: Set<String>
  let context: Set<String>
  let descriptors: Set<String>
  let topicWords: [String: String]
  let visualWords: [String: String]
  let longestFeature: Int
  let longestTopic: Int
  let wholeWords: [String]
  let typos: [String: [String]]
  let textSymbols: [EmojiEntry]
  let symbolIDs: [String: Int]
  let symbolTypos: [String: [String]]
  let scriptTitles: [Int: [ScriptTitle]]
  let codeKeys: [String]
  let joinedTitles: [String]

  var prefixes: [String] { pack.exact.keys }

  init(_ pack: SearchPack, locale requested: String) throws {
    guard let region = localeTag(requested, pack.locale, pack.parents) else {
      throw EmojiDictionaryError.unsupportedLocale(requested)
    }
    self.pack = pack
    self.region = region
    locale = pack.locale
    var regions: [String] = []
    var current: String? = region
    while let tag = current, tag != pack.locale {
      guard !regions.contains(tag) else { throw EmojiDictionaryError.invalidData(requested) }
      regions.append(tag)
      current = pack.parents[tag]
    }
    self.regions = regions
    readings = regions.compactMap { pack.regional[$0] }
    var entries = pack.entries
    for tag in regions.reversed() {
      for (id, name) in pack.titles[tag] ?? [] { entries[id].name = name }
    }
    self.entries = entries
    var profiles: [Int: [Int?]] = [:]
    for profile in pack.profiles {
      for case let id? in profile { profiles[id] = profile }
    }
    self.profiles = profiles
    stop = Set(pack.fillers)
    context = stop.union(pack.context)
    var descriptors = Set(pack.descriptors)
    var topics = pack.topics.labels
    for (word, types) in pack.design.words {
      if types.count == 1, let type = types.first, pigments.contains(type) {
        descriptors.insert(word)
        topics[word] = type
      }
    }
    var visual = pack.appearance.words
    for (word, type) in topics where pigments.contains(type) && visual[word] == nil {
      visual[word] = type
    }
    self.descriptors = descriptors
    topicWords = topics
    visualWords = visual
    longestFeature = visual.keys.lazy.map(\.utf16.count).max() ?? 0
    longestTopic = topics.keys.lazy.map(\.utf16.count).max() ?? 0
    codeKeys = pack.codes.keys.sorted()
    joinedTitles = pack.tightNames.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    wholeWords = pack.exact.keys.filter { !$0.utf8.contains(32) }
    typos = correctionIndex(wholeWords)
    let symbols = pack.textSymbols
    if regions.contains("zh-Hant") {
      guard symbols.traditional.count == symbols.entries.count else {
        throw EmojiDictionaryError.invalidData(requested)
      }
      textSymbols = zip(symbols.entries, symbols.traditional)
        .map { entry, name in
          EmojiEntry(
            emoji: entry.emoji, name: name, base: entry.base, group: entry.group,
            subgroup: entry.subgroup, version: entry.version)
        }
    } else {
      textSymbols = symbols.entries
    }
    var symbolIDs: [String: Int] = [:]
    for (id, symbol) in textSymbols.enumerated() {
      let key = baseForm(symbol.emoji)
      guard key.unicodeScalars.count == 1, symbolIDs.updateValue(id, forKey: key) == nil else {
        throw EmojiDictionaryError.invalidData(requested)
      }
    }
    self.symbolIDs = symbolIDs
    symbolTypos = correctionIndex(symbols.index.keys.filter { !$0.hasSpace })

    var regional: [String: [Int]] = [:]
    func addVariant(_ id: Int, _ name: String) {
      guard id != pack.entries[id].base, name != entries[id].name else { return }
      regional[literal(name), default: []].append(id)
    }
    for tag in pack.titles.keys.sorted() {
      for (id, name) in pack.titles[tag] ?? [] { addVariant(id, name) }
    }
    var names: [String: Int] = [:]
    var direct: [String: Int] = [:]
    var families: [Int: [String: Int]] = [:]
    var scriptTitles: [Int: [ScriptTitle]] = [:]
    for (id, entry) in entries.enumerated() {
      if id == entry.base, titleScripts(entry.name) {
        let term = hanForm(normalized(entry.name), pack.han)
        if !term.hasSpace {
          let units = graphemes(term)
          if ((pack.locale == "ko" ? 2 : 3)...24).contains(units.count) {
            let decomposed =
              pack.locale == "ko" && units.count <= 5
              ? Array(term.decomposedStringWithCanonicalMapping.utf16) : nil
            scriptTitles[units.count, default: []].append((units, id, term, decomposed))
          }
        }
      }
      direct[baseForm(entry.emoji)] = id
      names[literal(entry.name)] = id
      if id == entry.base { continue }
      addVariant(id, pack.entries[id].name)
      families[entry.base, default: [:]][toneKey(entry.emoji)] = id
    }
    self.regional = regional
    self.direct = direct
    self.names = names
    self.families = families
    self.scriptTitles = scriptTitles
  }

  func normalize(_ term: String) -> String {
    hanForm(normalized(term), pack.han)
  }

  func clusters(_ text: String) -> [String] { graphemes(text) }

  func exact(_ term: String) -> [Evidence] {
    let index = pack.exact
    guard let range = index.range(of: term) else { return [] }
    var matches: [Evidence] = []
    matches.reserveCapacity(range.count)
    for i in range {
      let id = Int(index.identifiers[i])
      var bonus = 0
      if range.count > 1, let first = readings.firstIndex(where: { $0[term]?.contains(id) == true })
      {
        bonus = first == 0 ? 22 : 14
      }
      matches.append((id, pack.kinds[Int(index.fields[i])], Double(Int(index.scores[i]) + bonus)))
    }
    return matches
  }

  func info(_ id: Int) -> EmojiEntry {
    let entry = entries[id]
    return EmojiEntry(
      emoji: entry.emoji, name: entry.name, base: entries[entry.base].emoji,
      group: pack.groups[entry.subgroup] ?? "", subgroup: entry.subgroup, version: entry.version
    )
  }

  func lookup(_ glyph: String) -> EmojiEntry? {
    if glyph.unicodeScalars.last == "\u{FE0E}", let symbol = lookupSymbol(glyph) { return symbol }
    return direct[baseForm(glyph)].map(info) ?? lookupSymbol(glyph)
  }

  func lookupSymbol(_ glyph: String) -> EmojiEntry? {
    let scalars = glyph.unicodeScalars
    let key = scalars.last == "\u{FE0E}" ? String(scalars.dropLast()) : glyph
    return symbolIDs[key].map { textSymbols[$0] }
  }

  func variants(_ glyph: String) -> [EmojiEntry] {
    if glyph.unicodeScalars.last == "\u{FE0E}", lookupSymbol(glyph) != nil { return [] }
    guard let id = direct[baseForm(glyph)] else { return [] }
    let base = entries[id].base
    return [info(base)] + (families[base]?.values.sorted().map(info) ?? [])
  }
}
