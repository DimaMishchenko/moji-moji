import EmojiDictionary
import Foundation
import Observation

@Observable
final class EmojiSearchStore {
  struct Results {
    let matches: [EmojiSearchResult]
    let isPending: Bool
    var isComplete = false
  }

  static let shared = EmojiSearchStore(catalog: .shared)
  static let resultLimit = EmojiPickerMetrics.columnCount * 10

  let catalog: EmojiBrowserCatalog
  var isPreparing: Bool { preparation != nil }
  private(set) var loadError: String?
  private(set) var revision: UInt = 0
  private(set) var kaomoji: KaomojiCatalog?
  var dictionary: EmojiDictionary? { catalog.dictionary }
  private var preparation: Task<Void, Never>?
  @ObservationIgnored private var preferences: [String] = []
  private var index: EmojiLanguageIndex?
  private var otherLanguages: [String: EmojiDictionary] = [:]
  private let loader = LanguageLoader()

  init(catalog: EmojiBrowserCatalog = EmojiBrowserCatalog()) {
    self.catalog = catalog
  }

  convenience init(
    dictionary: EmojiDictionary, catalog: EmojiBrowserCatalog = EmojiBrowserCatalog()
  ) {
    self.init(catalog: catalog)
    catalog.install(dictionary)
    kaomoji = try? KaomojiCatalog(locale: dictionary.locale)
  }

  func prepare(preferred: [String] = SearchLanguages.preferred) {
    guard preferences != preferred || loadError != nil || dictionary == nil && !isPreparing else {
      return
    }
    preparation?.cancel()
    preferences = preferred
    loadError = nil
    preparation = Task { [weak self, loader] in
      do {
        async let directory = Self.languageIndex(preferred)
        async let warmed = try? loader.load(Array(preferred.dropFirst().prefix(1)))
        async let faces = try? Self.loadKaomoji(preferred.first ?? "en")
        let dictionary = try await Self.load(preferred.first ?? "en")
        try Task.checkCancellation()
        self?.catalog.install(dictionary)
        self?.index = nil
        self?.otherLanguages.removeAll()
        let (index, secondary, kaomoji) = try await (directory, warmed, faces)
        try Task.checkCancellation()
        self?.index = index
        self?.otherLanguages = secondary ?? [:]
        self?.kaomoji = kaomoji
        PickerPerformance.mark("IndexPublished")
      } catch {
        guard !Task.isCancelled else { return }
        self?.loadError = error.localizedDescription
      }
      self?.preparation = nil
      self?.revision &+= 1
    }
  }

  func reload() {
    prepare(preferred: preferences)
  }

  func waitUntilPrepared() async {
    while let preparation { await preparation.value }
  }

  func prepareResults(for query: String, includeSensitive: Bool = true) async {
    guard let query = EmojiSearchQuery.normalized(query), !query.isEmpty else { return }
    await waitUntilPrepared()
    guard !Task.isCancelled, let index else { return }
    let candidates = index.candidates(for: query, includeSensitive: includeSensitive)
    let secondary = candidates.filter { $0 != index.languages.first }
    guard secondary.contains(where: { otherLanguages[$0] == nil }) else { return }
    do {
      if candidates.first == index.languages.first {
        try await Task.sleep(for: .milliseconds(90))
      }
      let loaded = try await loader.load(secondary)
      try Task.checkCancellation()
      guard !isPreparing, self.index?.languages == index.languages else { return }
      otherLanguages = loaded
      revision &+= 1
      PickerPerformance.mark("LanguageReady")
    } catch {
      guard !Task.isCancelled else { return }
      loadError = error.localizedDescription
      revision &+= 1
    }
  }

  func results(for query: String, includeSensitive: Bool = true) -> Results {
    guard let query = EmojiSearchQuery.normalized(query), !query.isEmpty else {
      return Results(matches: [], isPending: false)
    }
    guard !isPreparing, let dictionary else {
      return Results(matches: [], isPending: isPreparing)
    }
    let options = EmojiSearchOptions(limit: Self.resultLimit, includeSensitive: includeSensitive)
    let input: String
    if let first = query.first, query.dropFirst().first == first,
      query.allSatisfy({ $0 == first }), dictionary.lookup(String(first))?.isSymbol == false
    {
      input = String(first)
    } else {
      input = query
    }
    let candidates = index?.candidates(for: input, includeSensitive: includeSensitive) ?? []
    let first = candidates.first ?? index?.languages.first
    let language = first.flatMap { otherLanguages[$0] }
    if first != index?.languages.first && language == nil && loadError == nil {
      return Results(matches: [], isPending: true)
    }
    let alternatives = candidates.dropFirst()
      .compactMap { tag in
        tag == index?.languages.first ? dictionary : otherLanguages[tag]
      }
    let matches = (language ?? dictionary)
      .search(input, options: options, additionalLanguages: alternatives)
      .filter { match in
        if match.isSymbol { return catalog.supportsSymbol(match.emoji) }
        return match.group != "Component" && EmojiBrowserCatalog.supports(match.emoji)
      }
    return Results(
      matches: matches, isPending: false,
      isComplete: loadError == nil && alternatives.count == candidates.dropFirst().count)
  }

  @concurrent nonisolated private static func languageIndex(
    _ preferred: [String]
  ) async throws -> EmojiLanguageIndex {
    try Task.checkCancellation()
    return try EmojiLanguageIndex(preferred: preferred)
  }

  @concurrent nonisolated private static func load(_ locale: String) async throws -> EmojiDictionary
  {
    try Task.checkCancellation()
    return try EmojiDictionary(locale: locale)
  }

  @concurrent nonisolated private static func loadKaomoji(
    _ locale: String
  ) async throws
    -> KaomojiCatalog
  {
    try Task.checkCancellation()
    return try KaomojiCatalog(locale: locale)
  }
}

private actor LanguageLoader {
  private var recent: [String] = []
  private var loaded: [String: EmojiDictionary] = [:]

  func load(_ tags: [String]) throws -> [String: EmojiDictionary] {
    for tag in tags {
      try Task.checkCancellation()
      recent.removeAll { $0 == tag }
      if loaded[tag] == nil {
        if recent.count == 2 { loaded.removeValue(forKey: recent.removeFirst()) }
        loaded[tag] = try EmojiDictionary(locale: tag)
      }
      recent.append(tag)
    }
    return loaded
  }
}
