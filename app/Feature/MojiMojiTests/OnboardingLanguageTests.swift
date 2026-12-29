import EmojiDictionary
import Testing

@testable import MojiMoji

struct OnboardingLanguageTests {
  private func languages(_ preferences: [String]) -> [OnboardingLanguage] {
    OnboardingLanguage.makeCatalog(preferences)
  }

  @Test func preferredLanguagesComeFirstAndFallbacksAreComplete() {
    let fallback = languages(["sv-SE", "en-US", "en-GB"])
    #expect(fallback.prefix(3).map(\.id) == ["en", "es", "ja"])
    #expect(fallback.count == 22)
    #expect(Set(fallback.map(\.id)) == Set(SearchLanguages.available))
    #expect(Set(fallback.map(\.flag)).count == fallback.count)
    let mixed = languages(["en-UA", "ru-UA", "ru-RU", "pt-BR"])
    #expect(mixed.prefix(3).map(\.id) == ["en", "ru", "pt"])
    #expect(mixed[0].welcome.first?.term == "hello")
    #expect(mixed[1].cards.first == "ни пуха ни пера")
    let mac = OnboardingLanguageGallery(mixed)
    #expect(mac.languages[1].id == "ru")
    let spanish = OnboardingLanguageGallery(languages(["es-MX", "en-US"]))
    #expect(spanish.languages[1].id == "es")
    #expect(spanish.example(at: 1) == "qué chido")
  }

  @Test func regionalProfilesKeepDistinctFlagsAndNativeSpellings() {
    let regional = languages(["tl_PH", "en-GB", "fr-CA", "zh-HK", "de-CH", "es-CO"])
    #expect(
      regional.prefix(6).map(\.profile) == [
        "fil", "en-GB", "fr-CA", "zh-Hant-HK", "de-CH", "es-419"
      ])
    #expect(regional.prefix(6).map(\.flag) == ["🇵🇭", "🇬🇧", "🇨🇦", "🇭🇰", "🇨🇭", "🇨🇴"])
    #expect(regional[3].name == "繁體中文")
    #expect(regional[3].cards.first == "飲茶")
    #expect(regional[3].welcome[1].term == "貓")
    #expect(languages(["zh-TW"]).first?.profile == "zh-Hant")
    #expect(languages(["zh-Hans-HK"]).first?.profile == "zh")
    #expect(languages(["zh-MO"]).first?.flag == "🇲🇴")
    #expect(
      SearchLanguages.resolve(["tl_PH", "fil", "zh-Hans-HK", "zh-TW"]) == ["fil-PH", "zh-Hans-HK"])
    #expect(SearchLanguages.resolve(["zh-HK", "zh-Hans-HK"]) == ["zh-Hant-HK"])
    let collisions = languages(["en-CA", "fr-CA", "en-IN", "hi-IN"])
    #expect(Set(collisions.map(\.flag)).count == collisions.count)
  }

  @Test func gallerySwapsCycleWithoutReorderingPreferences() {
    let primary = languages(["en"])
    var gallery = OnboardingLanguageGallery(primary)
    #expect(Array(gallery.featured) + gallery.rows.flatMap(Array.init) == Array(primary.indices))
    #expect(gallery.rows.map(\.count) == [10, 9])
    for position in primary.indices where position != 1 {
      let next = primary[position]
      gallery.select(position)
      #expect(gallery.languages[1] == next)
      for term in next.cards {
        #expect(gallery.example(at: 1) == term)
        gallery.select(1)
      }
      #expect(gallery.example(at: 1) == next.cards.first)
      gallery.select(position)
      #expect(gallery.languages == primary)
    }
  }

  @Test func stagedExamplesAlwaysBuildTheExactPhrase() throws {
    for profile in Self.profiles {
      let language = try #require(languages([profile]).first)
      #expect(language.profile == profile)
      #expect(language.welcome.count == 5)
      #expect(language.cards.count == 3)
      #expect(!language.welcome.compactMap(\.opening).isEmpty)
      for example in language.welcome {
        guard let opening = example.opening else { continue }
        #expect(!example.remainder.isEmpty)
        #expect(
          opening + example.remainder == example.term || example.remainder + opening == example.term
        )
      }
    }
  }

  @Test func everyExampleHasSupportedOfflineResults() async throws {
    let store = EmojiSearchStore()
    for profile in Self.profiles {
      let language = try #require(languages([profile]).first)
      let terms =
        language.welcome.map(\.term) + language.welcome.compactMap(\.opening) + language.cards
      store.prepare(preferred: SearchLanguages.resolve([profile, "en"]))
      let answers = await OnboardingLanguage.results(for: terms, using: store)
      let dictionary = try #require(store.dictionary)
      #expect(dictionary.locale == profile)
      for term in terms {
        let glyphs = try #require(answers[term])
        #expect((1...3).contains(glyphs.count), "\(profile) \(term)")
        #expect(Set(glyphs).count == glyphs.count)
        let native =
          dictionary.search(
            term,
            options: .init(
              limit: EmojiSearchStore.resultLimit, includeSensitive: false, scope: .emoji)
          )
          .first { $0.group != "Component" && EmojiBrowserCatalog.supports($0.emoji) }
        #expect(glyphs.first == native?.emoji, "\(profile) \(term)")
      }
      #expect(answers[language.welcome[0].term]?.first == "👋", "\(profile)")
      for example in language.welcome {
        guard let opening = example.opening else { continue }
        #expect(answers[opening] != answers[example.term], "\(profile) \(opening)")
      }
    }
  }

  @Test func pickerCanRepeatTheGalleryWithoutChangingLanguages() async throws {
    let store = EmojiSearchStore()
    let preferred = ["en-GB", "ru-UA"]
    store.prepare(preferred: preferred)
    for language in languages(preferred) {
      let answers = await OnboardingLanguage.results(for: language.cards, using: store)
      for term in language.cards {
        let expected = try #require(answers[term])
        #expect(!expected.isEmpty, "\(language.id) \(term)")
        await store.prepareResults(for: term, includeSensitive: false)
        let hits = store.results(for: term, includeSensitive: false)
        #expect(!hits.isPending)
        let preview = hits.matches.prefix(3)
        #expect(preview.prefix(expected.count).map(\.emoji) == expected, "\(language.id) \(term)")
        #expect(preview.dropFirst(expected.count).allSatisfy { $0.isSymbol })
        #expect(store.dictionary?.locale == "en-GB")
      }
    }
  }

  private static let profiles =
    SearchLanguages.available + [
      "de-CH", "en-GB", "en-AU", "en-IN", "es-419", "es-MX", "pt-PT", "fr-CA", "zh-Hant",
      "zh-Hant-HK"
    ]
}
