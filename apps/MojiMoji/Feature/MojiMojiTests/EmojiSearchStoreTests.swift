import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

struct EmojiSearchStoreTests {
  @Test func nativeResultsPreserveRankingAndInputSpelling() throws {
    let store = try EmojiSearchStore(dictionary: EmojiCatalogMapping.test.dictionary)
    for (query, expected) in [
      ("coffee", "☕"), ("cofee", "☕"), ("coffee\n", "☕"), ("COOL", "🆒"), ("cool", "😎"),
      (":thumbsup::skin-tone-4:", "👍🏽"), ("👍🏽👍🏽", "👍🏽"), ("U+1F600", "😀"),
      ("👩🏿‍🔬", "👩🏿‍🔬"), ("#️⃣", "#️⃣"), ("🇺🇦", "🇺🇦")
    ] {
      #expect(
        store.results(for: query).matches.first?.emoji == expected,
        "\(query)")
    }
    #expect(store.results(for: "coff").matches.contains { $0.emoji == "☕" })
    for query in ["", "    ", "🏻", String(repeating: "a", count: 257), "qjvzpxpw"] {
      #expect(store.results(for: query).matches.isEmpty)
    }
  }

  @Test func slangMatchesByDefaultOnlyForCompleteTerms() throws {
    let store = try EmojiSearchStore(dictionary: EmojiCatalogMapping.test.dictionary)
    #expect(store.results(for: "horny").matches.contains { $0.kind == "sensitive" })
    #expect(!store.results(for: "horn").matches.contains { $0.kind == "sensitive" })
    #expect(store.results(for: "eggplant").matches.first?.emoji == "🍆")
    #expect(
      !store.results(for: "horny", includeSensitive: false).matches
        .contains { $0.kind == "sensitive" })
  }

  @Test func onlyRenderableFamiliesReachThePicker() throws {
    let dictionary = try EmojiCatalogMapping.test.dictionary
    let store = EmojiSearchStore(dictionary: dictionary)
    for query in ["face", "green", "red heart", "purple", "flag", "laugh", "cat", "hi"] {
      let results = store.results(for: query).matches
      let eligible = dictionary.search(query, options: .init(limit: EmojiSearchStore.resultLimit))
        .filter { $0.group != "Component" && EmojiBrowserCatalog.supports($0.emoji) }
      #expect(!results.isEmpty, "\(query)")
      #expect(results.map(\.emoji) == eligible.map(\.emoji))
      #expect(Set(results.map(\.base)).count == results.count)
    }
  }

  @Test func searchAndBrowseUseTheSameLanguagePriority() throws {
    let dictionary = try EmojiDictionary(locale: "ru", fallbacks: ["en", "ja"])
    let store = EmojiSearchStore(dictionary: dictionary)
    for query in ["кофе", "coffee", "コーヒー"] {
      let hit = try #require(
        store.results(for: query).matches.first, "\(query)")
      #expect(hit.emoji == "☕")
      #expect(hit.name == dictionary.lookup("☕")?.name)
    }
    #expect(store.results(for: "серд").matches.contains { $0.emoji == "❤️" })
  }
}
