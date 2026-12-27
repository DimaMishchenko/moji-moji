import Emojis
import Foundation
import Observation

nonisolated struct EmojiSearchResult: Identifiable, Equatable, Sendable {
  let id: String
  let value: String
  let displayName: String

  nonisolated var selection: EmojiSelection {
    EmojiSelection(id: id, value: value)
  }

  nonisolated var accessibilityLabel: String {
    "\(displayName) \(value)"
  }
}

@Observable
final class EmojiSearchStore {
  nonisolated private struct Resources: Sendable {
    let keywords: EmojiKeywordIndex
    let dictionary: EmojiDictionaryIndex?
  }

  @ObservationIgnored private var index: Resources?
  @ObservationIgnored private var cache: (query: String, matches: EmojiKeywordIndex.Matches)?
  @ObservationIgnored private var secondary: EmojiDictionaryIndex?
  @ObservationIgnored private var pendingLanguage: String?
  @ObservationIgnored private var languageLoad: Task<Void, Never>?
  @ObservationIgnored private let loader: (@MainActor () throws -> EmojiKeywordIndex)?
  @ObservationIgnored private var preparation: Task<Void, Never>?
  private(set) var revision: UInt = 0
  private(set) var isPreparing = false
  private(set) var loadError: String?
  var isResolvingLanguage: Bool { pendingLanguage != nil }

  init(
    searchIndex: SearchIndex,
    displayNamesByID: [String: String] = [:],
    categoryAliasesByID: [String: [String]] = [:],
    curatedAliases: [String: [String]] = [:],
    supportedEmojiIDs: Set<String>? = nil,
    preferredLocaleIdentifier: String = Locale.current.identifier
  ) {
    loader = {
      EmojiKeywordIndex(
        searchIndex: searchIndex, displayNamesByID: displayNamesByID,
        categoryAliasesByID: categoryAliasesByID,
        curatedAliases: curatedAliases, supportedEmojiIDs: supportedEmojiIDs,
        preferredLocaleIdentifier: preferredLocaleIdentifier)
    }
    reload()
  }

  init(loadSearchIndex: @escaping @MainActor () throws -> SearchIndex) {
    loader = { EmojiKeywordIndex(searchIndex: try loadSearchIndex()) }
    reload()
  }

  /// The menu and shortcut can open before the immutable index has been published.
  init(preparingInBackground: Bool = false) {
    loader = nil
    if preparingInBackground { startPreparation(retry: false) } else { publish(Self.bundled) }
  }

  func reload() {
    if let loader {
      publish(Result { try Resources(keywords: loader(), dictionary: nil) })
    } else {
      startPreparation(retry: true)
    }
  }

  private func startPreparation(retry: Bool) {
    guard !isPreparing else { return }
    isPreparing = true
    loadError = nil
    preparation = Task { [weak self] in
      let result = await Self.prepare(retry: retry)
      guard !Task.isCancelled else { return }
      self?.publish(result)
      PickerPerformance.mark("IndexPublished")
    }
  }

  func waitUntilPrepared() async {
    await preparation?.value
  }

  private func publish(_ result: Result<Resources, Error>) {
    clearQuery()
    switch result {
    case .success(let ready):
      index = ready
      loadError = nil
    case .failure(let error):
      index = nil
      loadError = error.localizedDescription
    }
    revision &+= 1
    isPreparing = false
    preparation = nil
  }

  func clearQuery() {
    cache = nil
    cancelLanguageLoad()
  }

  private func cancelLanguageLoad() {
    languageLoad?.cancel()
    languageLoad = nil
    pendingLanguage = nil
  }

  static func literal(for query: String) -> EmojiSearchResult? {
    guard let value = EmojiSearchQuery.normalized(query),
      value.unicodeScalars.first?.properties.isEmoji == true, let first = value.first,
      value.dropFirst().allSatisfy({ $0 == first }),
      let match = try? EmojiCatalogMapping.apple.get().literal(for: String(first)),
      EmojiBrowserCatalog.supports(match.value)
    else { return nil }
    return match
  }

  func lookup(_ query: String) -> EmojiKeywordIndex.Matches {
    _ = revision
    guard let text = EmojiSearchQuery.normalized(query), !text.isEmpty else {
      clearQuery()
      return .init()
    }
    if let cache, cache.query == query { return cache.matches }
    if loader == nil, let literal = Self.literal(for: text) {
      clearQuery()
      return .init(all: [literal], strong: [literal], exact: [literal], literal: literal)
    }
    guard let index else { return .init() }
    let matches = search(text, in: index)
    cache = (query, matches)
    return matches
  }

  private func search(_ text: String, in index: Resources) -> EmojiKeywordIndex.Matches {
    let normalized = EmojiSearchNormalization.searchQuery(text)
    let subject = EmojiSearchNormalization.originalSubject(text)
    let spelling =
      !text.utf8.allSatisfy({ $0 < 128 }) && normalized.utf8.allSatisfy({ $0 < 128 })
      ? subject.lowercased() : nil
    let keywords = index.keywords.matches(normalized, spelling: spelling)
    guard let dictionary = index.dictionary, !keywords.isCategory else {
      cancelLanguageLoad()
      return keywords
    }
    var answer = dictionary.search(subject)
    let alternative = dictionary.alternative(for: subject, answer: answer)
    if pendingLanguage != alternative { cancelLanguageLoad() }
    if let alternative {
      if secondary?.profile == alternative, let secondary {
        let local = secondary.search(subject)
        if local.improves(on: answer) { answer = local }
      } else {
        prepareLanguage(alternative)
      }
    }
    return answer.including(keywords, phrase: subject.contains(where: \.isWhitespace))
  }

  private func prepareLanguage(_ profile: String) {
    guard pendingLanguage != profile else { return }
    pendingLanguage = profile
    languageLoad = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
      let dictionary = await EmojiDictionaryIndex.prepare(profile: profile)
      guard !Task.isCancelled, let self else { return }
      languageLoad = nil
      pendingLanguage = nil
      if let dictionary {
        secondary = dictionary
        cache = nil
      }
      revision &+= 1
    }
  }

  func waitForLanguage() async {
    await languageLoad?.value
  }

  func results(for query: String, limit: Int = .max) -> [EmojiSearchResult] {
    guard limit > 0 else { return [] }
    let matches = lookup(query).all
    return limit >= matches.count ? matches : Array(matches.prefix(limit))
  }

  func result(id: String) -> EmojiSearchResult? {
    _ = revision
    return index?.keywords.result(id: id)
  }

  func strongResults(for query: String) -> [EmojiSearchResult] { lookup(query).strong }
  func exactResults(for query: String) -> [EmojiSearchResult] { lookup(query).exact }

  nonisolated private static let bundled = Result { try loadIndex() }

  @concurrent nonisolated private static func prepare(
    retry: Bool
  ) async -> Result<Resources, Error> {
    autoreleasepool { retry ? Result { try loadIndex() } : bundled }
  }

  nonisolated private static func loadIndex() throws -> Resources {
    let curatedAliases = (try? EmojiAliasLoader.load()) ?? [:]
    let displayEmojis = try EmojiCatalogMapping.appleEmojis().filter { $0.group != .component }
    let displayNamesByID = Dictionary(
      uniqueKeysWithValues: displayEmojis.map { emoji in
        (emoji.id.rawValue, emoji.localization.name)
      })
    let categoryAliasesByID = Dictionary(
      uniqueKeysWithValues: displayEmojis.map { emoji in
        (
          emoji.id.rawValue,
          [emoji.group.rawValue, emoji.subgroup.rawValue]
        )
      })
    let supportedEmojiIDs = Set(displayEmojis.map(\.id.rawValue))

    _ = EmojiCatalogMapping.apple
    let searchIndex: SearchIndex
    do {
      searchIndex = try Emojis.searchIndex(locales: .all)
    } catch {
      guard let locale = displayEmojis.first?.localization.localeIdentifier else { throw error }
      searchIndex = try Emojis.searchIndex(locales: .explicit([Locale(identifier: locale)]))
    }

    let keywords = EmojiKeywordIndex(
      searchIndex: searchIndex,
      displayNamesByID: displayNamesByID,
      categoryAliasesByID: categoryAliasesByID,
      curatedAliases: curatedAliases,
      supportedEmojiIDs: supportedEmojiIDs)
    return try Resources(keywords: keywords, dictionary: .load())
  }
}

nonisolated private final class EmojiAliasLoader {
  private struct CuratedAliases: Decodable {
    let provenance: String
    let aliases: [String: [String]]
  }

  static func load() throws -> [String: [String]] {
    let bundle = Bundle(for: EmojiAliasLoader.self)
    guard let url = bundle.url(forResource: "emoji-search-aliases", withExtension: "json") else {
      throw CocoaError(.fileNoSuchFile)
    }
    let decoded = try JSONDecoder().decode(CuratedAliases.self, from: Data(contentsOf: url))
    guard !decoded.provenance.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    return decoded.aliases
  }
}
