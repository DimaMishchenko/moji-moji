import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

extension EmojiCatalogMapping {
  nonisolated private static let english = Result {
    try EmojiCatalogMapping(dictionary: EmojiDictionary())
  }

  nonisolated static var test: EmojiCatalogMapping {
    get throws { try english.get() }
  }
}

struct EmojiCatalogMappingTests {
  @Test func literalVariantsNeverGoToCloud() throws {
    let dictionary = try EmojiCatalogMapping.test.dictionary
    let providers = Set(EmojiSearchProvider.allCases)
    var failures: [String] = []
    for entry in dictionary.entries where entry.group != "Component" {
      let route = EmojiSearchRoute(enabled: providers, query: entry.emoji)
      let hit = dictionary.search(entry.emoji).first
      if !route.providers.isEmpty || hit?.emoji != entry.emoji || hit?.base != entry.base {
        failures.append(
          "\(EmojiSelection(emoji: entry.emoji).id) providers=\(route.providers.count) found=\(hit?.emoji == entry.emoji)"
        )
      }
    }
    #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(12))")
  }

  @Test func mappedSequencesPreserveFamilyAndProviderOrder() throws {
    let mapper = try EmojiCatalogMapping.test
    let results = mapper.matches(for: [
      "invalid", "👩🏿‍🔬", "👩‍🔬", "🇺🇦", "👨‍👩‍👧‍👦", "❤︎", "❤️", "👨‍🔬"
    ])
    #expect(results.map(\.value) == ["👩‍🔬", "🇺🇦", "👨‍👩‍👧‍👦", "❤️", "👨‍🔬"])
    #expect(results.allSatisfy { EmojiSelection(emoji: $0.value).id == $0.id })
    #expect(mapper.matches(for: ["❤"]).first?.id == "2764-FE0F")
  }

  @Test func cloudRepliesMustContainCatalogEmoji() throws {
    let mapper = try EmojiCatalogMapping.test
    let invalid = ["", "🏻", "🏿", "🦰", "🦱", "🇺", "😀😃", " 👩‍🔬", "👩‍🦄", "😀️", "❤︎️", ":heart:", "heart"]
    #expect(mapper.matches(for: invalid).isEmpty)
    #expect(mapper.matches(for: ["⌘", "✓", "☆", "♔", "№"]).isEmpty)
    #expect(mapper.matches(for: ["😀", "😃"], limit: 1).map(\.value) == ["😀"])
    #expect(mapper.matches(for: ["😀"], limit: 0).isEmpty)
    #expect(mapper.matches(for: ["😀"], limit: -1).isEmpty)
  }

  @Test func onlineLimitCountsDistinctCatalogFamiliesInProviderOrder() throws {
    let mapper = try EmojiCatalogMapping.test
    let values = "👍😀😃😄😁😆😅😂🤣😊😇🙂🙃".map(String.init)
    let matches = mapper.matches(for: ["unknown", "👍🏿", "👍🏽"] + values)
    #expect(matches.map(\.value) == Array(values.prefix(12)))
  }
}
