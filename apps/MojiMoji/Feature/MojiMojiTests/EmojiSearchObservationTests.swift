import EmojiDictionary
import Observation
import Synchronization
import Testing

@testable import MojiMoji

struct EmojiSearchObservationTests {
  @Test func preparationMakesPendingQuerySearchable() async {
    let store = EmojiSearchStore()
    let changed = Mutex(false)
    store.prepare(preferred: ["en"])
    #expect(store.isPreparing)
    withObservationTracking {
      #expect(store.results(for: "coffee").matches.isEmpty)
    } onChange: {
      changed.withLock { $0 = true }
    }
    await store.waitUntilPrepared()
    #expect(changed.withLock { $0 })
    #expect(!store.isPreparing)
    #expect(store.loadError == nil)
    let revision = store.revision
    #expect(revision > 0)
    #expect(store.results(for: "coffee").matches.first?.emoji == "☕")
    store.prepare(preferred: ["en"])
    #expect(!store.isPreparing)
    #expect(store.revision == revision)
  }

  @Test func allBundledLanguagesWorkWithOnlyEnglishInMacPreferences() async throws {
    let store = EmojiSearchStore()
    let probes = [
      ("ar", "برتقال", "🍊"), ("bn", "গাজর", "🥕"), ("cs", "ježek", "🦔"),
      ("de", "Akku", "🔋"), ("en", "avocado", "🥑"), ("es", "aguacate", "🥑"),
      ("fil", "niyog", "🥥"), ("fr", "ampoule", "💡"), ("hi", "गुब्बारा", "🎈"),
      ("id", "gurita", "🐙"), ("it", "castagna", "🌰"), ("ja", "おにぎり", "🍙"),
      ("ko", "구급차", "🚑"), ("nl", "druiven", "🍇"), ("pl", "budzik", "⏰"),
      ("pt", "abacaxi", "🍍"), ("ru", "кофе", "☕"), ("th", "จระเข้", "🐊"),
      ("tr", "karınca", "🐜"), ("uk", "бджола", "🐝"), ("vi", "chuối", "🍌"),
      ("zh", "冰块", "🧊")
    ]
    #expect(probes.map(\.0).sorted() == EmojiDictionary.availableLanguages)
    store.prepare(preferred: ["en-US"])
    let sharedWords = [
      ("it", "che caldo", "🥵"), ("fil", "salamat", "🙏"), ("pt", "bom dia", "🌅"),
      ("cs", "držím palce", "🤞")
    ]
    for (language, query, expected) in probes + sharedWords {
      await store.prepareResults(for: query, includeSensitive: false)
      let hit = try #require(
        store.results(for: query, includeSensitive: false).matches.first, "\(query)")
      #expect(hit.emoji == expected, "\(query)")
      #expect(hit.matchedLocale.hasPrefix(language), "\(query)")
      #expect(store.dictionary?.locale == "en")
    }
    await store.prepareResults(for: "серд", includeSensitive: false)
    #expect(store.results(for: "серд", includeSensitive: false).matches.first?.emoji == "❤️")
    await store.prepareResults(for: "клубинка", includeSensitive: false)
    #expect(store.results(for: "клубинка", includeSensitive: false).matches.first?.emoji == "🍓")
    #expect(store.loadError == nil)
  }

  @Test func pickerLoadsExactSlangFromAnUnlistedLanguage() async {
    let store = EmojiSearchStore()
    store.prepare(preferred: ["en"])
    await store.prepareResults(for: "секстинг")
    let result = store.results(for: "секстинг")
    #expect(!result.isPending)
    #expect(result.matches.contains { $0.emoji == "💬" && $0.kind == "sensitive" })
  }

  @Test func uncachedSearchWaitsForItsLanguageAndIgnoresCancelledWork() async {
    let store = EmojiSearchStore()
    store.prepare(preferred: ["en-US", "ru-RU"])
    await store.waitUntilPrepared()
    #expect(store.results(for: "кофе", includeSensitive: false).matches.first?.emoji == "☕")
    let pending = store.results(for: "おにぎり", includeSensitive: false)
    #expect(pending.isPending)
    #expect(pending.matches.isEmpty)
    let obsolete = Task { await store.prepareResults(for: "おにぎり", includeSensitive: false) }
    obsolete.cancel()
    await obsolete.value
    #expect(store.results(for: "おにぎり", includeSensitive: false).isPending)
    await store.prepareResults(for: "おにぎり", includeSensitive: false)
    let ready = store.results(for: "おにぎり", includeSensitive: false)
    #expect(!ready.isPending)
    #expect(ready.matches.first?.emoji == "🍙")
    #expect(store.results(for: "кофе", includeSensitive: false).matches.first?.emoji == "☕")
    #expect(store.loadError == nil)
  }

  @Test func systemPreferencesKeepScriptAndRegionWithoutDuplicates() {
    let languages = SearchLanguages.resolve(["ru_RU", "xxx", "en-GB", "en", "zh-Hant-HK", "ru"])
    #expect(languages == ["ru-RU", "en-GB", "zh-Hant-HK"])
  }

  @Test func failureCanRetryAndOnlyTheLastRequestedLanguagesPublish() async {
    let store = EmojiSearchStore()
    store.prepare(preferred: ["invalid"])
    await store.waitUntilPrepared()
    #expect(store.loadError != nil)
    #expect(store.dictionary == nil)
    store.reload()
    #expect(store.isPreparing)
    store.prepare(preferred: ["en"])
    store.prepare(preferred: ["ru", "en"])
    await store.waitUntilPrepared()
    #expect(store.dictionary?.locale == "ru")
    #expect(store.results(for: "кофе").matches.first?.emoji == "☕")
    #expect(!store.isPreparing)
    #expect(store.loadError == nil)
    for query in ["coff", "cofee", "coffee"] {
      let result = store.results(for: query, includeSensitive: false)
      #expect(!result.isPending)
      #expect(result.matches.first?.emoji == "☕", "\(query)")
    }
    store.prepare(preferred: ["invalid"])
    await store.waitUntilPrepared()
    #expect(store.loadError != nil)
    #expect(store.dictionary?.locale == "ru")
  }
}
