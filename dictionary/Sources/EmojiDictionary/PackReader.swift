import Compression
import Foundation

private func languageResource(_ locale: String) throws -> String {
  let lowercase = UInt8(ascii: "a")...UInt8(ascii: "z")
  guard (2...3).contains(locale.utf8.count), locale.utf8.allSatisfy(lowercase.contains) else {
    throw CocoaError(.fileReadNoSuchFile)
  }
  return locale
}

private func unpack(_ name: String, in bundle: Bundle) throws -> [UInt8] {
  guard let url = bundle.url(forResource: name, withExtension: "edp") else {
    throw CocoaError(.fileReadNoSuchFile)
  }
  let data = try Data(contentsOf: url)
  guard data.count > 8, data.starts(with: "EDP3".utf8) else {
    throw CocoaError(.fileReadCorruptFile)
  }
  let size = data[4..<8].reversed().reduce(0) { ($0 << 8) | Int($1) }
  guard (1...32 * 1024 * 1024).contains(size) else { throw CocoaError(.fileReadCorruptFile) }
  var output = [UInt8](repeating: 0, count: size + 1)
  let written = compression_decode_buffer(
    &output, size + 1, Array(data.dropFirst(8)), data.count - 8, nil, COMPRESSION_BROTLI)
  guard written == size else { throw CocoaError(.fileReadCorruptFile) }
  output.removeLast()
  return output
}

private final class PackReader {
  private let bytes: [UInt8]
  let catalogID: [UInt8]
  private var offset: Int
  private var entryCount = 0

  init(_ name: String, in bundle: Bundle = .module) throws {
    bytes = try unpack(name, in: bundle)
    let idLength = 32
    guard bytes.count >= idLength else { throw CocoaError(.fileReadCorruptFile) }
    catalogID = Array(bytes.prefix(idLength))
    offset = idLength
  }

  convenience init(locale: String, suffix: String = "", in bundle: Bundle = .module) throws {
    try self.init(languageResource(locale) + suffix, in: bundle)
    guard try catalogID == Catalog.shared.get().id, try text() == locale else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }

  func finish() throws {
    guard offset == bytes.count else { throw CocoaError(.fileReadCorruptFile) }
  }

  func byte() throws -> Int {
    guard offset < bytes.count else { throw CocoaError(.fileReadCorruptFile) }
    defer { offset += 1 }
    return Int(bytes[offset])
  }

  func short() throws -> Int {
    guard offset + 2 <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
    defer { offset += 2 }
    return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
  }

  func integer() throws -> Int {
    let value = try UInt32(short()) | (UInt32(short()) << 16)
    guard let result = Int(exactly: value) else { throw CocoaError(.fileReadCorruptFile) }
    return result
  }

  func id() throws -> Int {
    let number = try short()
    guard number < entryCount else { throw CocoaError(.fileReadCorruptFile) }
    return number
  }

  func optionalID() throws -> Int? {
    let number = try short()
    guard number <= entryCount else { throw CocoaError(.fileReadCorruptFile) }
    return number == 0 ? nil : number - 1
  }

  private func slice(_ length: Int) throws -> ArraySlice<UInt8> {
    guard length <= bytes.count - offset else { throw CocoaError(.fileReadCorruptFile) }
    let start = offset
    offset += length
    return bytes[start..<offset]
  }

  func field() throws -> ArraySlice<UInt8> {
    try slice(short())
  }

  func text() throws -> String {
    try utf8(field())
  }

  private func utf8(_ data: ArraySlice<UInt8>) throws -> String {
    guard let result = String(bytes: data, encoding: .utf8) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return result
  }

  func texts() throws -> [String] {
    try list(text)
  }

  func ids() throws -> [Int] {
    try list(id)
  }

  private func count() throws -> Int {
    let n = try integer()
    guard n <= bytes.count - offset else { throw CocoaError(.fileReadCorruptFile) }
    return n
  }

  func entries<Element>(_ element: () throws -> Element) throws -> [Element] {
    entryCount = try count()
    guard (1...Int(UInt16.max)).contains(entryCount) else { throw CocoaError(.fileReadCorruptFile) }
    return try list(count: entryCount, element)
  }

  func list<Element>(_ element: () throws -> Element) throws -> [Element] {
    try list(count: count(), element)
  }

  private func list<Element>(count n: Int, _ element: () throws -> Element) throws -> [Element] {
    var result: [Element] = []
    result.reserveCapacity(min(n, Int(UInt16.max)))
    for _ in 0..<n {
      result.append(try element())
    }
    return result
  }

  func map<K: Hashable, V>(_ key: () throws -> K, _ value: () throws -> V) throws -> [K: V] {
    let n = try count()
    var result = [K: V](minimumCapacity: min(n, Int(UInt16.max)))
    for _ in 0..<n {
      let k = try key()
      result[k] = try value()
    }
    guard result.count == n else { throw CocoaError(.fileReadCorruptFile) }
    return result
  }

  private func checkCancellation(atRow row: Int) throws {
    if row.isMultiple(of: 4096) { try Task.checkCancellation() }
  }

  private func keys() throws -> [String] {
    let number = try count()
    let terms = try slice(integer())
    let minimumRowBytes = 2 + 4
    guard number <= (bytes.count - offset) / minimumRowBytes else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var keys: [String] = []
    keys.reserveCapacity(number)
    var start = terms.startIndex
    while start < terms.endIndex {
      try checkCancellation(atRow: keys.count)
      let end = terms[start...].firstIndex(of: 0) ?? terms.endIndex
      guard start < end, keys.count < number else { throw CocoaError(.fileReadCorruptFile) }
      keys.append(try utf8(terms[start..<end]))
      start = end + 1
    }
    guard keys.count == number else { throw CocoaError(.fileReadCorruptFile) }
    return keys
  }

  func phraseRules() throws -> [String: [(String, [String], [String])]] {
    try map(text) { try list { try (text(), texts(), texts()) } }
  }

  func index(documents: Int, exactKinds: Int? = nil, targets: Int? = nil) throws -> PostingIndex {
    let keys = try keys()
    var offsets: [UInt32] = [0]
    offsets.reserveCapacity(keys.count + 1)
    var size = 0
    for row in keys.indices {
      try checkCancellation(atRow: row)
      let rowSize = try short()
      size += rowSize
      guard rowSize > 0, size <= (bytes.count - offset) / 4 else {
        throw CocoaError(.fileReadCorruptFile)
      }
      offsets.append(UInt32(size))
    }
    var identifiers: [UInt16] = []
    identifiers.reserveCapacity(size)
    for row in keys.indices {
      try checkCancellation(atRow: row)
      var id = 0
      for _ in offsets[row]..<offsets[row + 1] {
        let value = try short()
        id = exactKinds == nil ? id + value : value
        guard id < (targets ?? entryCount) else { throw CocoaError(.fileReadCorruptFile) }
        identifiers.append(UInt16(value))
      }
    }
    try Task.checkCancellation()
    let fields = Array(try slice(size))
    if let exactKinds, fields.contains(where: { Int($0) >= exactKinds }) {
      throw CocoaError(.fileReadCorruptFile)
    }
    let scores = try slice(size).map(Int8.init(bitPattern:))
    return PostingIndex(
      documents: documents, keys: keys, offsets: offsets,
      identifiers: identifiers, fields: fields, scores: scores)
  }
}

private struct Catalog: Sendable {
  static let shared = Result { try Catalog() }
  let id: [UInt8]
  let unicode: String
  let kinds: [String]
  let groups: [String: String]
  let entries: [PackEntry]
  let codes: [String: Int]
  let emoticons: [String: Int]
  let symbols: [String: Int]
  let keycaps: [String: Int]
  let aliases: [String: [Int]]
  let profiles: [[Int?]]
  let topics: [String: [Int]]
  let appearance: [String: [[Int]]]
  let patterns: [FlagPattern]
  let textSymbols: [(glyph: String, subgroup: String)]

  private init() throws {
    let reader = try PackReader("catalog")
    id = reader.catalogID
    unicode = try reader.text()
    kinds = try reader.texts()
    groups = try reader.map(reader.text, reader.text)
    entries = try reader.entries {
      let emoji = try reader.text()
      let base = try reader.id()
      let subgroup = try reader.text()
      let version = try reader.text()
      let series = try reader.text()
      let common = try Int8(bitPattern: UInt8(reader.byte()))
      return try PackEntry(
        emoji: emoji, name: "", base: base, subgroup: subgroup, version: version,
        series: series.isEmpty ? nil : series, common: Double(common), family: reader.optionalID())
    }
    codes = try reader.map(reader.text, reader.id)
    emoticons = try reader.map(reader.text, reader.id)
    symbols = try reader.map(reader.text, reader.id)
    keycaps = try reader.map(reader.text, reader.id)
    aliases = try reader.map(reader.text, reader.ids)
    profiles = try reader.list { try reader.list(reader.optionalID) }
    topics = try reader.map(reader.text, reader.ids)
    appearance = try reader.map(reader.text) { try reader.list(reader.ids) }
    patterns = try reader.list {
      try FlagPattern(
        id: reader.id(), palette: reader.texts(), symbols: reader.texts(),
        details: reader.map(reader.text, reader.texts),
        counts: reader.list(reader.short), weight: Double(reader.short()) / 100)
    }
    textSymbols = try reader.entries { try (reader.text(), reader.text()) }
    try reader.finish()
  }
}

extension KaomojiPack {
  static func load() throws -> Self {
    try Task.checkCancellation()
    let reader = try PackReader("kaomoji")
    try Task.checkCancellation()
    let keys = try reader.texts()
    let restricted = Set(try reader.texts())
    let catalogSymbol = try reader.text()
    let markers = try reader.map(reader.text, reader.short)
    let sharedTerms = Set(try reader.texts())
    let languages = try reader.list {
      try Language(
        locale: reader.text(), names: reader.texts(), stop: Set(reader.texts()),
        frames: reader.list(reader.texts), rules: reader.phraseRules())
    }
    guard try reader.catalogID == Catalog.shared.get().id,
      Set(keys).count == keys.count, let all = keys.firstIndex(of: "@all"),
      keys.last == "@ascii", keys[all...].allSatisfy({ $0.hasPrefix("@") }),
      !catalogSymbol.isEmpty, !markers.isEmpty,
      markers.values.allSatisfy({ $0 == all || $0 == keys.count - 1 }),
      languages.allSatisfy({ $0.names.count == keys.count && $0.frames.count == 2 }),
      let english = languages.firstIndex(where: { $0.locale == "en" })
    else { throw CocoaError(.fileReadCorruptFile) }
    let faces = try reader.entries {
      let text = try reader.text()
      let meanings = try reader.list(reader.short)
      let section = try reader.short()
      let span = try reader.byte()
      guard !text.isEmpty, !meanings.isEmpty, meanings.allSatisfy({ $0 < all }),
        (all..<keys.count).contains(section), span <= 1
      else { throw CocoaError(.fileReadCorruptFile) }
      return Face(text: text, meanings: meanings, section: section, wide: span == 1)
    }
    try Task.checkCancellation()
    let index = try reader.index(
      documents: faces.count, exactKinds: languages.count, targets: keys.count + faces.count)
    try reader.finish()
    return Self(
      keys: keys, restricted: restricted, catalogSymbol: catalogSymbol, markers: markers,
      markerLength: markers.keys.map { $0.utf16.count }.max() ?? 0,
      markerStarts: Set(markers.keys.compactMap { $0.unicodeScalars.first }),
      sharedTerms: sharedTerms,
      languages: languages, faces: faces, index: index,
      all: all, english: english)
  }
}

extension SearchPack {
  static func load(locale: String) throws -> Self {
    let reader = try PackReader(locale: locale)
    return try Self(locale: locale, reader: reader, catalog: Catalog.shared.get())
  }

  private init(locale: String, reader: PackReader, catalog: Catalog) throws {
    self.locale = locale
    revision = try reader.text()
    unicode = catalog.unicode
    kinds = catalog.kinds
    groups = catalog.groups
    var localized = catalog.entries
    let names = try reader.entries(reader.text)
    guard localized.count == names.count else { throw CocoaError(.fileReadCorruptFile) }
    for i in localized.indices {
      localized[i].name = names[i]
    }
    entries = localized
    codes = catalog.codes
    emoticons = catalog.emoticons
    symbols = catalog.symbols
    keycaps = catalog.keycaps
    profiles = catalog.profiles
    aliases = catalog.aliases
    explicit = try reader.map(reader.text, reader.ids)
    completions = try reader.map(reader.text) { try reader.list(reader.integer) }
    regional = try reader.map(reader.text) { try reader.map(reader.text, reader.ids) }
    context = try reader.texts()
    tones = try reader.list { try (reader.text(), reader.text()) }
    fillers = try reader.texts()
    negators = try reader.texts()
    negativeSpellings = try reader.texts()
    descriptors = try reader.texts()
    frames = try reader.list(reader.texts)
    topics = try PackTopics(labels: reader.map(reader.text, reader.text), members: catalog.topics)
    appearance = try PackAppearance(
      words: reader.map(reader.text, reader.text), members: catalog.appearance)
    notation = try reader.map(reader.text, reader.ids)
    let variants = try reader.map(reader.text, reader.text)
    han = variants.isEmpty ? nil : variants
    markers = try reader.list { try reader.list { try (reader.text(), reader.byte() != 0) } }
    flagNames = try reader.map(reader.text, reader.id)
    design = try FlagDesign(
      words: reader.map(reader.text, reader.texts),
      exceptions: reader.map(reader.text, reader.texts),
      longest: reader.short(), after: reader.byte() != 0, patterns: catalog.patterns)
    qualifiers = try reader.list { try (reader.text(), reader.byte()) }
    parents = try reader.map(reader.text, reader.text)
    titles = try reader.map(reader.text) { try reader.list { try (reader.id(), reader.text()) } }
    spellings = try reader.map(reader.text, reader.ids)
    lemmas = try reader.map(reader.text, reader.text)
    phrasings = try reader.phraseRules()
    tightNames = try reader.map(reader.text, reader.texts)
    nearby = try reader.map(reader.id, reader.ids)
    let choices = try reader.map(reader.text, reader.byte)
    let phrases = try reader.map(reader.integer) { try reader.list(reader.byte) }
    wordSpellings = choices.isEmpty ? nil : WordSpellings(choices: choices, phrases: phrases)
    let documents = try reader.short()
    exact = try reader.index(documents: documents, exactKinds: kinds.count)
    parts = try reader.index(documents: documents)
    let labels = try reader.entries(reader.text)
    let traditional = try reader.texts()
    guard labels.count == catalog.textSymbols.count,
      traditional.isEmpty || traditional.count == labels.count
    else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let symbols = zip(catalog.textSymbols, labels)
      .map { symbol, name in
        EmojiEntry(
          emoji: symbol.glyph, name: name, base: symbol.glyph, group: EmojiEntry.symbolGroup,
          subgroup: symbol.subgroup, version: "")
      }
    textSymbols = try TextSymbolPack(
      entries: symbols, traditional: traditional, notation: reader.map(reader.text, reader.ids),
      index: reader.index(documents: symbols.count, exactKinds: kinds.count))
    try reader.finish()
    guard completions.values.allSatisfy({ $0.allSatisfy(exact.keys.indices.contains) }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }
}

struct LanguageVocabulary: Sendable {
  let language: String
  let terms: [String]
  let weights: [UInt8]
  let sensitive: Set<String>
  let symbolTerms: [String]

  init(_ language: String) throws {
    self.language = language
    let reader = try PackReader(locale: language, suffix: ".words")
    sensitive = try Set(reader.texts())
    var weights: [UInt8] = []
    terms = try reader.list {
      let word = try reader.text()
      weights.append(UInt8(try reader.byte()))
      return word
    }
    self.weights = weights
    symbolTerms = try reader.texts()
    try reader.finish()
  }
}

struct EntryPack: Sendable {
  private let rows: [String: ArraySlice<UInt8>]

  static func load(for search: SearchPack, in bundle: Bundle) throws -> Self {
    let reader = try PackReader(locale: search.locale, suffix: ".entries", in: bundle)
    guard try reader.text() == search.revision else { throw CocoaError(.fileReadCorruptFile) }
    let pack = try Self(rows: reader.map(reader.text, reader.field))
    try reader.finish()
    return pack
  }

  func entry(for emoji: String) throws -> PackDetails? {
    guard let row = rows[emoji] else { return nil }
    return try JSONDecoder().decode(PackDetails.self, from: Data(row))
  }
}
