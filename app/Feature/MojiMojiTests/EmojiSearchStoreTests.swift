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
        .filter { match in
          if match.isSymbol { return store.catalog.supportsSymbol(match.emoji) }
          return match.group != "Component" && EmojiBrowserCatalog.supports(match.emoji)
        }
      #expect(!results.isEmpty, "\(query)")
      #expect(results.map(\.emoji) == eligible.map(\.emoji))
      #expect(Set(results.map(\.base)).count == results.count)
      let symbolResults = results.drop(while: { !$0.isSymbol })
      #expect(symbolResults.allSatisfy { $0.isSymbol })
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

  @Test func automaticSymbolSearchUsesTheDisplayLanguageForLabels() async throws {
    let store = EmojiSearchStore(
      catalog: EmojiBrowserCatalog(loadNativeCategories: { [] }, loadSymbols: { [] }))
    store.prepare(preferred: ["en-GB"])
    await store.waitUntilPrepared()
    let dictionary = try #require(store.dictionary)
    for (query, value) in [
      ("cmd", "⌘"), ("case à cocher", "☐"), ("галочка", "✓"), ("onay kutusu", "☐"),
      ("摂氏", "℃"), ("核取方塊", "☐"), ("nút phát", "▶︎"), ("℃", "℃"), ("°C", "℃"),
      ("порожній чекбокс", "☐"), ("علامة صح", "✓"), ("Befehl", "⌘")
    ] {
      await store.prepareResults(for: query)
      let response = store.results(for: query)
      #expect(!response.isPending && response.isComplete, "\(query)")
      let hit = try #require(
        response.matches.first { $0.isSymbol && $0.emoji == value }, "\(query)")
      let item = store.catalog.symbolItem(hit.emoji)
      #expect(item.accessibilityLabel == dictionary.lookupSymbol(value)?.name)
      #expect(item.selection.isSymbol)
    }
  }
}
