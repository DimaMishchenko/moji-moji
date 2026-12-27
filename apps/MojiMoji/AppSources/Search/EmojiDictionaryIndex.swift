import EmojiDictionary
import Foundation

nonisolated struct EmojiDictionaryIndex: Sendable {
  private static let defaultProfile = EmojiSearchLanguage.preferred.first?.profile ?? "en"
  private static let initial = Result { try Self(profile: defaultProfile) }

  static func load(profile: String = defaultProfile) throws -> Self {
    if profile == defaultProfile, case .success(let cached) = initial { return cached }
    return try Self(profile: profile)
  }

  private static let hints: EmojiLanguageHints? = {
    guard
      let url = Bundle(for: EmojiSearchStore.self)
        .url(forResource: "emoji-languages", withExtension: "bin"),
      let words = try? Data(contentsOf: url, options: .mappedIfSafe)
    else { return nil }
    return try? .init(words: words, languages: EmojiDictionary.availableLanguages)
  }()

  @concurrent static func prepare(profile: String) async -> Self? {
    guard !Task.isCancelled else { return nil }
    return try? load(profile: profile)
  }

  var profile: String { dictionary.locale }
  private let dictionary: EmojiDictionary
  private let catalog: EmojiCatalogMapping

  private init(profile: String) throws {
    dictionary = try EmojiDictionary(locale: profile)
    catalog = try EmojiCatalogMapping.apple.get()
  }

  func alternative(for query: String, answer: Answer) -> String? {
    guard !query.hasPrefix(":"), query.utf8.count > 1, answer.matches.exact.isEmpty,
      answer.evidence != .direct, let candidates = Self.hints?.candidates(for: query)
    else { return nil }
    let base = String(profile.prefix { $0 != "-" })
    if candidates.contains(base) && answer.matches.isWordPrefix { return nil }
    guard
      let other = EmojiSearchLanguage.preferred.first(where: {
        $0.id != base && candidates.contains($0.id)
      })
    else { return nil }
    if answer.evidence == .interpretation {
      guard candidates.count == 1 else { return nil }
      if !query.contains(where: \.isWhitespace),
        Locale.Language(identifier: profile).script
          == Locale.Language(identifier: other.profile).script
      {
        return nil
      }
    }
    return other.profile
  }

  func search(_ text: String) -> Answer {
    var answer = Answer()
    let hits = dictionary.search(text, options: .init(limit: dictionary.count))
    for hit in hits {
      guard let result = catalog.literal(for: hit.emoji) else { continue }
      if answer.matches.all.isEmpty {
        answer.matches.isWordPrefix = hit.via == "prefix"
        answer.correction = hit.via == "correction"
        if hit.via == nil {
          switch hit.kind {
          case "word", "shortened", "condensed": break
          case "common":
            if hits.contains(where: { $0.via == nil && $0.kind != "common" }) {
              answer.evidence = .direct
            }
          case "intent", "combined", "slang": answer.evidence = .interpretation
          default: answer.evidence = .direct
          }
        }
      }
      answer.matches.all.append(result)
      let plausible =
        hit.via != "related" || ["category", "appearance", "flagDesign"].contains(hit.kind)
        || hit.kind == "bm25" && hit.match.contains(" + ")
      if plausible, hit.kind != "combined" || hits.count > 1 {
        answer.matches.strong.append(result)
      }
      if hit.via == nil, ["name", "regionName", "shortcode", "emoji", "tone"].contains(hit.kind) {
        answer.matches.exact.append(result)
      }
    }
    return answer
  }

  struct Answer: Sendable {
    enum Evidence { case partial, interpretation, direct }
    var matches = EmojiKeywordIndex.Matches()
    var evidence: Evidence = .partial
    var correction = false

    func improves(on primary: Self) -> Bool {
      if primary.matches.all.isEmpty || evidence != .partial { return true }
      return primary.evidence == .partial && !matches.strong.isEmpty && !matches.isWordPrefix
        && !correction
    }

    @MainActor func including(
      _ keywords: EmojiKeywordIndex.Matches, phrase: Bool
    ) -> EmojiKeywordIndex.Matches {
      guard !matches.strong.isEmpty else { return keywords }
      if matches.isWordPrefix || correction, !keywords.strong.isEmpty { return keywords }
      if phrase { return matches }
      let existing = Set(matches.all.map(\.id))
      let requireWholeTerm = keywords.isWordPrefix && evidence != .partial
      let limit = requireWholeTerm ? keywords.wholeTermCount : keywords.strong.count
      let extras = keywords.strong.prefix(limit).filter { !existing.contains($0.id) }
      guard !extras.isEmpty else { return matches }
      var combined = matches
      combined.all.insert(
        contentsOf: extras, at: min(EmojiPickerMetrics.columnCount, matches.all.count))
      combined.strong.insert(
        contentsOf: extras, at: min(EmojiPickerMetrics.columnCount, matches.strong.count))
      return combined
    }
  }
}
