import Testing

@testable import MojiMoji

struct OnboardingLanguageTests {
  private func languages(_ preferences: [String]) -> [OnboardingLanguage] {
    OnboardingLanguage.makeCatalog(EmojiSearchLanguage.resolve(preferences))
  }

  @Test func preferredLanguagesComeFirstAndFallbacksAreComplete() {
    let fallback = languages(["sv-SE", "en-US", "en-GB"])
    #expect(fallback.prefix(3).map(\.id) == ["en", "es", "ja"])
    #expect(fallback.count == 22)
    #expect(Set(fallback.map(\.id)) == EmojiSearchLanguage.supported)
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
      regional.prefix(6).map(\.language.profile) == [
        "fil", "en-GB", "fr-CA", "zh-Hant-HK", "de-CH", "es-419"
      ])
    #expect(regional.prefix(6).map(\.flag) == ["🇵🇭", "🇬🇧", "🇨🇦", "🇭🇰", "🇨🇭", "🇨🇴"])
    #expect(regional[3].name == "繁體中文")
    #expect(regional[3].cards.first == "飲茶")
    #expect(regional[3].welcome[1].term == "貓")
    #expect(EmojiSearchLanguage("zh-TW")?.profile == "zh-Hant")
    #expect(EmojiSearchLanguage("zh-Hans-HK")?.profile == "zh")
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
      #expect(language.language.profile == profile)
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
    for profile in Self.profiles {
      let language = try #require(languages([profile]).first)
      let terms =
        language.welcome.map(\.term) + language.welcome.compactMap(\.opening) + language.cards
      let answers = await language.results(for: terms)
      for term in terms {
        let glyphs = try #require(answers[term])
        #expect((1...3).contains(glyphs.count), "\(profile) \(term)")
        #expect(Set(glyphs).count == glyphs.count)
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
    for language in OnboardingLanguage.all {
      var terms = language.cards
      if language == OnboardingLanguage.all.first {
        terms += language.welcome.map(\.term) + language.welcome.compactMap(\.opening)
      }
      let answers = await language.results(for: terms)
      for term in terms {
        let expected = try #require(answers[term])
        #expect(!expected.isEmpty)
        _ = store.lookup(term)
        await store.waitForLanguage()
        let hits = store.results(for: term, limit: 3).map(\.value)
        #expect(hits.starts(with: expected), "\(language.id) \(term)")
      }
    }
  }

  @Test func staleLanguageLoadsCannotReplaceLaterSearches() async {
    let store = EmojiSearchStore()
    _ = store.results(for: "che caldo")
    _ = store.results(for: "czerwone owoce")
    let current = store.results(for: "chef’s kiss", limit: 3)
    await store.waitForLanguage()
    #expect(current.map(\.value) == ["🤌", "👌", "🧑‍🍳"])
    #expect(store.results(for: "chef’s kiss", limit: 3) == current)
    for replacement in ["", "🫠", "   "] {
      _ = store.results(for: "che caldo")
      _ = store.results(for: replacement)
      #expect(!store.isResolvingLanguage)
      let revision = store.revision
      await store.waitForLanguage()
      #expect(store.revision == revision)
    }
  }

  @Test func fullMatchesKeepThePreferredLanguageAndSharedAliasesCanExpand() throws {
    let dutch = try EmojiDictionaryIndex.load(profile: "nl")
    for term in ["hoi", "winter"] {
      #expect(dutch.alternative(for: term, answer: dutch.search(term)) == nil)
    }
    let prefix = EmojiSearchResult(id: "1F6D7", value: "🛗", displayName: "elevator")
    let partial = EmojiKeywordIndex.Matches(all: [prefix], strong: [prefix], isWordPrefix: true)
    let greeting = dutch.search("hoi").including(partial, phrase: false)
    #expect(greeting.all.map(\.value) == ["👋"])
    let english = try EmojiDictionaryIndex.load(profile: "en")
    #expect(english.alternative(for: "chat", answer: english.search("chat")) == nil)
    let spanish = try EmojiDictionaryIndex.load(profile: "es-MX")
    for (term, language) in [
      ("à table", "fr"), ("j’ai froid", "fr"), ("j'ai froid", "fr"), ("Guten Morgen", "de")
    ] {
      let candidate = try #require(spanish.alternative(for: term, answer: spanish.search(term)))
      #expect(EmojiSearchLanguage(candidate)?.id == language)
    }
  }

  private static let profiles =
    EmojiSearchLanguage.fallback + [
      "de-CH", "en-GB", "en-AU", "en-IN", "es-419", "es-MX", "pt-PT", "fr-CA", "zh-Hant",
      "zh-Hant-HK"
    ]
}
