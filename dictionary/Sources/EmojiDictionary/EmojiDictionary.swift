import Foundation

public enum EmojiDictionaryError: Error, Equatable, Sendable {
  case unsupportedLocale(String)
  case invalidData(String)
}

public struct EmojiDictionary: Sendable {
  private let primary: SearchIndex
  private let fallbacks: [SearchIndex]

  public static var availableLanguages: [String] {
    let files = Bundle.module.urls(forResourcesWithExtension: "edp", subdirectory: nil) ?? []
    return files.map { $0.deletingPathExtension().lastPathComponent }
      .filter {
        (2...3).contains($0.utf8.count) && $0.utf8.allSatisfy { (97...122).contains($0) }
      }
      .sorted()
  }

  public var locale: String { primary.region }
  public var languages: [String] { [locale] + fallbacks.map(\.region) }
  public var unicodeVersion: String { primary.pack.unicode }
  public var count: Int { primary.entries.count }

  public init(locale: String = "en", fallbacks: [String] = []) throws {
    var packs: [String: SearchPack] = [:]
    var regions: Set<String> = []
    var indexes: [SearchIndex] = []
    for requested in [locale] + fallbacks {
      let language = String(requested.prefix { $0 != "-" && $0 != "_" }).lowercased()
      guard requested.utf8.count <= 256, (2...3).contains(language.utf8.count),
        language.utf8.allSatisfy({ (97...122).contains($0) })
      else { throw EmojiDictionaryError.unsupportedLocale(requested) }
      let pack: SearchPack
      if let loaded = packs[language] {
        pack = loaded
      } else {
        do {
          pack = try SearchPack.load(locale: language)
          packs[language] = pack
        } catch CocoaError.fileReadNoSuchFile {
          throw EmojiDictionaryError.unsupportedLocale(requested)
        } catch {
          throw EmojiDictionaryError.invalidData(requested)
        }
      }
      guard let tag = localeTag(requested, language, pack.parents) else {
        throw EmojiDictionaryError.unsupportedLocale(requested)
      }
      if regions.insert(tag).inserted {
        indexes.append(try SearchIndex(pack, locale: requested))
      }
    }
    guard let first = indexes.first else { throw EmojiDictionaryError.unsupportedLocale(locale) }
    primary = first
    self.fallbacks = Array(indexes.dropFirst())
  }

  public func search(
    _ query: String, options: EmojiSearchOptions = EmojiSearchOptions()
  ) -> [EmojiSearchResult] {
    let local = primary.rankQuery(query, options, true)
    guard !fallbacks.isEmpty, query.utf16.count <= 512, options.limit > 0 else { return local }
    return primary.multilingual(query, options, local, fallbacks)
  }

  public func lookup(_ glyph: String) -> EmojiEntry? {
    primary.lookup(glyph)
  }

  public func variants(_ glyph: String) -> [EmojiEntry] {
    primary.variants(glyph)
  }

  public func loadDescriptions() throws -> EmojiDescriptions {
    try EmojiDescriptions(primary)
  }
}

public struct EmojiDescription: Sendable, Equatable {
  public let entry: EmojiEntry
  public let terms: [String: [String]]
  public let sources: [String: [String]]
  public let regionalTerms: [String]
  public let note: String?
  public let references: [String]
  public let noteLocale: String
}

public struct EmojiDescriptions: Sendable {
  private let index: SearchIndex
  private let pack: EntryPack

  init(_ index: SearchIndex) throws {
    self.index = index
    do {
      pack = try EntryPack.load(locale: index.locale)
    } catch {
      throw EmojiDictionaryError.invalidData(index.region)
    }
    guard pack.locale == index.locale, pack.unicode == index.pack.unicode else {
      throw EmojiDictionaryError.invalidData(index.region)
    }
  }

  public func describe(_ glyph: String) throws -> EmojiDescription? {
    guard let id = index.direct[baseForm(glyph)] else { return nil }
    let entry = index.info(id)
    guard let record = try? pack.entry(for: entry.base) else {
      throw EmojiDictionaryError.invalidData(index.region)
    }
    var terms = record.details
    let baseName = index.entries[index.entries[id].base].name
    if let previous = terms["name"]?.first, previous != baseName {
      terms["regionName"] = [previous] + (terms["regionName"] ?? []).filter { $0 != baseName }
      terms["name"] = [baseName]
    }
    let region = index.regions.first { record.regionalNotes[$0] != nil }
    let note = region.flatMap { record.regionalNotes[$0] } ?? record.note
    let regional = unique(index.regions.flatMap { record.regionalTerms[$0] ?? [] })
    if !regional.isEmpty {
      let preferred = Set(regional)
      terms = terms.mapValues { words in
        words.filter { preferred.contains($0) } + words.filter { !preferred.contains($0) }
      }
    }
    return EmojiDescription(
      entry: entry, terms: terms, sources: record.sources, regionalTerms: regional,
      note: note?.text, references: note?.references ?? [], noteLocale: region ?? index.locale)
  }
}
