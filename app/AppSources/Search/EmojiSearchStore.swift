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
  var isPreparing: Bool { preparation != nil || kaomojiPreparation != nil }
  var kaomojiEnabled: Bool { kaomojiLocale != nil }
  var kaomojiLoadFailed: Bool {
    kaomojiEnabled && kaomojiPreparation == nil && kaomoji == nil
  }
  private(set) var loadError: String?
  var dictionaryFailed: Bool { loadError != nil && dictionary == nil }
  private(set) var revision: UInt = 0
  private(set) var kaomoji: KaomojiCatalog?
  var dictionary: EmojiDictionary? { catalog.dictionary }
  private var preparation: Task<Void, Never>?
  private var kaomojiPreparation: Task<Void, Never>?
  private var kaomojiLocale: String?
  private let loadDictionary: @Sendable (String) async throws -> EmojiDictionary
  private let loadKaomoji: @Sendable (String) async throws -> KaomojiCatalog
  @ObservationIgnored private var preferences: [String] = []
  private var index: EmojiLanguageIndex?
  private var otherLanguages: [String: EmojiDictionary] = [:]
  private let loader = LanguageLoader()

  init(
    catalog: EmojiBrowserCatalog = EmojiBrowserCatalog(),
    loadDictionary: @escaping @Sendable (String) async throws -> EmojiDictionary = EmojiSearchStore
      .load,
    loadKaomoji: @escaping @Sendable (String) async throws -> KaomojiCatalog = KaomojiCatalog.load
  ) {
    self.catalog = catalog
    self.loadDictionary = loadDictionary
    self.loadKaomoji = loadKaomoji
  }

  convenience init(
    dictionary: EmojiDictionary, catalog: EmojiBrowserCatalog = EmojiBrowserCatalog(),
    showKaomoji: Bool = true
  ) {
    self.init(catalog: catalog)
    catalog.install(dictionary)
    preferences = dictionary.languages
    if showKaomoji {
      kaomojiLocale = dictionary.locale
      kaomoji = try? KaomojiCatalog(locale: dictionary.locale)
    }
  }

  func prepare(preferred: [String] = SearchLanguages.preferred, showKaomoji: Bool = true) {
    prepareKaomoji(locale: showKaomoji ? preferred.first ?? "en" : nil)
    let needsDictionary = dictionary == nil && preparation == nil
    guard preferences != preferred || loadError != nil || needsDictionary else { return }
    preparation?.cancel()
    preferences = preferred
    loadError = nil
    preparation = Task { [weak self, loader, loadDictionary] in
      do {
        async let directory = Self.languageIndex(preferred)
        async let warmed = try? loader.load(Array(preferred.dropFirst().prefix(1)))
        let dictionary = try await loadDictionary(preferred.first ?? "en")
        try Task.checkCancellation()
        self?.catalog.install(dictionary)
        self?.index = nil
        self?.otherLanguages.removeAll()
        let (index, secondary) = try await (directory, warmed)
        try Task.checkCancellation()
        self?.index = index
        self?.otherLanguages = secondary ?? [:]
        PickerPerformance.mark("IndexPublished")
      } catch {
        guard !Task.isCancelled else { return }
        self?.loadError = error.localizedDescription
      }
      self?.preparation = nil
      self?.revision &+= 1
    }
  }

  private func prepareKaomoji(locale: String?) {
    guard locale != kaomojiLocale || kaomojiLoadFailed else { return }
    kaomojiPreparation?.cancel()
    kaomojiPreparation = nil
    kaomojiLocale = locale
    kaomoji = nil
    revision &+= 1
    guard let locale else { return }
    kaomojiPreparation = Task { [weak self, loadKaomoji] in
      guard !Task.isCancelled else { return }
      let catalog = try? await loadKaomoji(locale)
      guard !Task.isCancelled else { return }
      self?.kaomoji = catalog
      self?.kaomojiPreparation = nil
      self?.revision &+= 1
    }
  }

  func reload() {
    prepare(preferred: preferences, showKaomoji: kaomojiEnabled)
  }

  func waitUntilPrepared() async {
    while let task = preparation ?? kaomojiPreparation { await task.value }
  }

  func prepareResults(for query: String, includeSensitive: Bool = true) async {
    guard let query = EmojiSearchQuery.normalized(query), !query.isEmpty else { return }
    await waitUntilPrepared()
    guard !Task.isCancelled, let index else { return }
    let hasKaomoji = kaomoji != nil
    let input = emojiInput(for: query)
    guard !input.isEmpty else { return }
    let candidates = index.candidates(
      for: input, includeSensitive: includeSensitive && input == query)
    let secondary = candidates.filter { $0 != index.languages.first }
    guard secondary.contains(where: { otherLanguages[$0] == nil }) else { return }
    do {
      if candidates.first == index.languages.first {
        try await Task.sleep(for: .milliseconds(90))
      }
      let loaded = try await loader.load(secondary)
      try Task.checkCancellation()
      guard !isPreparing, self.index?.languages == index.languages, (kaomoji != nil) == hasKaomoji
      else { return }
      otherLanguages = loaded
      revision &+= 1
      PickerPerformance.mark("LanguageReady")
    } catch {
      guard !Task.isCancelled else { return }
      loadError = error.localizedDescription
      revision &+= 1
    }
  }

  private func emojiInput(for query: String) -> String {
    let text = kaomoji?.dictionary.unscopedQuery(query) ?? query
    if let first = text.first, text.dropFirst().first == first,
      text.allSatisfy({ $0 == first }), dictionary?.lookup(String(first))?.isSymbol == false
    {
      return String(first)
    }
    return text
  }

  func results(for query: String, includeSensitive: Bool = true) -> Results {
    guard let query = EmojiSearchQuery.normalized(query), !query.isEmpty else {
      return Results(matches: [], isPending: false)
    }
    guard !isPreparing, let dictionary else {
      return Results(matches: [], isPending: isPreparing)
    }
    let input = emojiInput(for: query)
    guard !input.isEmpty else {
      return Results(matches: [], isPending: false, isComplete: true)
    }
    let options = EmojiSearchOptions(
      limit: Self.resultLimit, includeSensitive: includeSensitive && input == query)
    let candidates = index?.candidates(for: input, includeSensitive: options.includeSensitive) ?? []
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
