import AppKit
import EmojiDictionary
import Foundation
import Synchronization
import Testing

@testable import MojiMoji

@Suite struct EmojiSearchProviderContentTests {
  @Test func aPickKeepsItsRowEvenWhenOneEmojiAppearsInThreePlaces() throws {
    try withStore { usage in
      let coffee = EmojiSelection(emoji: "☕")
      try #require(usage.toggleFavorite(coffee))
      usage.record(coffee)
      let content = MojiMojiContent(query: "", searchStore: try searchStore(), usageStore: usage)
      let favorite = try #require(content.sections.first { $0.id == "favorites" })
      let recent = try #require(content.sections.first { $0.id == "recent" })
      let browseItems = content.sections.dropFirst(2).flatMap(\.items)
      let category = try #require(browseItems.first { $0.selection == coffee })
      #expect(content.source(for: coffee, in: favorite) == .favorites)
      #expect(content.source(for: coffee, in: recent) == .recents)
      #expect(content.source(for: favorite.items.first?.id) == .favorites)
      #expect(content.source(for: recent.items.first?.id) == .recents)
      #expect(content.source(for: category.id) == .other)
    }
  }

  @Test func cloudChoicesCompareFamiliesOnlyWithinTheCurrentResults() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, enabledSearchProviders: [.openAI],
          providerResults: [result(.openAI, ["👍", "🪁"])])
      }
      let match = snapshot("thumbs up")
      let cloud = try #require(match.sections.first { $0.cloudProvider != nil })
      let local = try #require(match.navigationLayout.firstLocalItem)
      let shared = try #require(cloud.items.first)
      #expect(local.selection == shared.selection)
      #expect(match.source(for: local.id) == .other)
      #expect(match.source(for: shared.id) == .cloud(exclusive: false))
      #expect(match.source(for: EmojiSelection(emoji: "👍🏾"), in: cloud) == .cloud(exclusive: false))
      #expect(match.source(for: cloud.items.last?.id) == .cloud(exclusive: true))
      let miss = snapshot("zzzzxxyy")
      #expect(miss.source(for: shared.id) == .cloud(exclusive: true))
      #expect(match.source(for: shared.id) == .cloud(exclusive: false))
    }
  }

  @Test func cloudExclusivityRequiresAllLocalLanguagesToLoadSuccessfully() async throws {
    let store = EmojiSearchStore(catalog: catalog())
    store.prepare(preferred: ["fr-CA"], showKaomoji: false)
    await store.waitUntilPrepared()
    func snapshot(_ usage: EmojiUsageStore) -> MojiMojiContent {
      MojiMojiContent(
        query: "coff", searchStore: store, usageStore: usage, enabledSearchProviders: [.openAI],
        providerResults: [result(.openAI, ["☕"])])
    }
    func check(exclusive: Bool?) throws {
      try withStore { usage in
        let content = snapshot(usage)
        #expect(!content.isPreparing)
        let id = try #require(content.sections.first?.items.first?.id)
        #expect(content.source(for: id) == .cloud(exclusive: exclusive))
      }
    }
    try check(exclusive: nil)
    await store.prepareResults(for: "coff")
    try check(exclusive: false)
    store.prepare(preferred: ["invalid"], showKaomoji: false)
    await store.waitUntilPrepared()
    #expect(store.loadError != nil)
    try check(exclusive: nil)
  }

  @Test func missingKaomojiKeepsQueriesLocalUntilRetryOrExplicitDisable() async throws {
    let available = Mutex(false)
    let search = EmojiSearchStore(
      catalog: catalog(),
      loadKaomoji: { locale in
        guard available.withLock({ $0 }) else { throw CocoaError(.fileReadCorruptFile) }
        return try await KaomojiCatalog.load(locale)
      })
    search.prepare(preferred: ["en"])
    await search.waitUntilPrepared()
    let providers = Set(EmojiSearchProvider.allCases)
    func check(_ queries: [String], localOnly: Bool) async throws {
      for query in queries {
        await search.prepareResults(for: query)
        try withStore { usage in
          let content = MojiMojiContent(
            query: query, searchStore: search, usageStore: usage, enabledSearchProviders: providers,
            providerResults: [result(.openAI, ["🪁"])])
          #expect(!content.isPreparing)
          #expect(content.providersToRequest == (localOnly ? [] : providers), "\(query)")
          #expect(content.sections.contains { $0.cloudProvider != nil } == !localOnly, "\(query)")
        }
      }
    }
    let faces = ["ASCII dog", "kaomoji shrug", #"¯\_(ツ)_/¯"#]
    #expect(search.kaomojiLoadFailed)
    #expect(search.results(for: "dog").matches.first?.emoji == "🐕")
    try await check(faces + ["dog"], localOnly: true)
    search.prepare(preferred: ["en"], showKaomoji: false)
    #expect(!search.kaomojiLoadFailed)
    try await check(faces + ["dog"], localOnly: false)
    search.prepare(preferred: ["en"])
    await search.waitUntilPrepared()
    #expect(search.kaomojiLoadFailed)
    available.withLock { $0 = true }
    search.reload()
    await search.waitUntilPrepared()
    #expect(!search.kaomojiLoadFailed)
    #expect(search.kaomoji != nil)
    try await check(faces, localOnly: true)
    try await check(["dog"], localOnly: false)
  }

  @Test func missingEmojiDictionaryKeepsUnclassifiedShortcutsLocal() async throws {
    let search = EmojiSearchStore(
      catalog: catalog(), loadKaomoji: { _ in try await KaomojiCatalog.load("en") })
    search.prepare(preferred: ["invalid"])
    await search.waitUntilPrepared()
    #expect(search.loadError != nil && search.dictionary == nil)
    #expect(search.kaomoji != nil && !search.kaomojiLoadFailed)
    try withStore { usage in
      func snapshot(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: usage, enabledSearchProviders: [.openAI])
      }
      #expect(snapshot(":-))").providersToRequest.isEmpty)
      #expect(snapshot("kaomoji shrug").navigationLayout.firstKaomoji != nil)
    }
    search.prepare(preferred: ["en"])
    await search.waitUntilPrepared()
    #expect(search.loadError == nil && search.dictionary != nil)
    #expect(search.results(for: ":-))").matches.first?.kind == "emoticon")
  }

  @Test func emojiDictionaryEmoticonsStayLocalEvenWithoutAnExactFace() throws {
    let search = try searchStore()
    try withStore { usage in
      for query in [":-))", ":)))", ":’(", "¯_(ツ)_/¯"] {
        #expect(search.results(for: query).matches.first?.kind == "emoticon")
        let content = MojiMojiContent(
          query: query, searchStore: search, usageStore: usage, enabledSearchProviders: [.openAI],
          providerResults: [result(.openAI, ["🪁"])])
        #expect(content.providersToRequest.isEmpty, "\(query)")
        #expect(content.sections.allSatisfy { $0.cloudProvider == nil })
        #expect(content.navigationLayout.firstLocalItem != nil)
      }
    }
  }

  @Test func offlineSearchIncludesOnlyEligibleSavedItemsAndSymbols() throws {
    try withStore { usage in
      let store = try searchStore()
      let sticker = try importImage(into: usage, title: "Coffee sticker")
      func content(_ query: String, rich: Bool = true) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, allowsRichContent: rich,
          providerResults: [result(.openAI, ["🪁"])])
      }
      let matches = content("coffee")
      let local = try #require(matches.sections.first)
      #expect(matches.sections.map(\.id) == ["search", "kaomoji"])
      #expect(matches.sections.last?.items.allSatisfy { $0.selection.isKaomoji } == true)
      #expect(local.title.isEmpty)
      #expect(local.cloudProvider == nil)
      #expect(local.items.first?.selection.value == "☕")
      #expect(local.items.contains { $0.selection == sticker })
      #expect(local.items.contains { $0.selection == EmojiSelection(symbol: "☕︎") })
      #expect(local.items.last?.selection.isSymbol == true)
      #expect(!local.items.contains { $0.selection.value == "🪁" })
      #expect(
        !content("coffee", rich: false).navigationLayout.items.contains { $0.selection == sticker })
      #expect(content("cofee").navigationLayout.firstLocalItem?.selection.value == "☕")
      let coffee = content("☕")
      #expect(coffee.sections.first?.items.map(\.selection.value) == ["☕"])
      #expect(coffee.sections.last?.items == matches.sections.last?.items)
      #expect(content("☕☕").navigationLayout.items.map(\.selection.value) == ["☕"])
    }
  }

  @Test func ordinaryTextQueriesKeepSavedItemsAndProviders() throws {
    try withStore { usage in
      let store = try searchStore()
      let sticker = try importImage(into: usage, title: "Text bubble")
      for term in [
        "text bubble", "text editor", "plain text", "old school bus", "old school hip hop"
      ] {
        let content = MojiMojiContent(
          query: term, searchStore: store, usageStore: usage,
          enabledSearchProviders: [.openAI])
        #expect(content.providersToRequest == [.openAI])
        if term == "text bubble" {
          #expect(content.navigationLayout.items.contains { $0.selection == sticker })
        }
      }
    }
  }

  @Test func onlyEnabledCloudProvidersCanAnswerADictionaryMiss() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ enabled: Set<EmojiSearchProvider>) -> MojiMojiContent {
        MojiMojiContent(
          query: "zzzzxxyy", searchStore: store, usageStore: usage,
          enabledSearchProviders: enabled,
          providerResults: [
            result(.openAI, ["🪁"]), result(.anthropic, ["👍"]),
            .init(provider: .chatGPT, matches: [], isLoading: true)
          ])
      }
      let content = snapshot([.openAI])
      #expect(content.sections.map(\.cloudProvider) == [.openAI])
      #expect(content.navigationLayout.items.map(\.selection.value) == ["🪁"])
      #expect(content.navigationLayout.firstLocalItem == nil)
      #expect(snapshot([.anthropic]).navigationLayout.items.map(\.selection.value) == ["👍"])
      #expect(snapshot([]).sections.isEmpty)
    }
  }

  @Test func cacheTracksDictionaryStateLibraryChangesAndCloudResponses() throws {
    try withStore { usage in
      let cache = MojiMojiContent.Cache()
      let search = try searchStore()
      @MainActor func snapshot(
        _ providers: Set<EmojiSearchProvider> = [], responses: [EmojiSearchProviderResult] = [],
        preparing: Bool = false
      ) -> MojiMojiContent {
        let key = MojiMojiContent.Cache.Key(
          query: "coffee", page: 0, indexRevision: search.revision, preparing: preparing,
          libraryRevision: usage.revision,
          providers: providers, responses: responses)
        return cache.snapshot(for: key) {
          MojiMojiContent(
            query: key.query, searchStore: search, usageStore: usage,
            enabledSearchProviders: providers,
            providerResults: responses)
        }
      }
      let initial = snapshot()
      #expect(snapshot() === initial)
      let waiting = snapshot([.openAI])
      #expect(waiting !== initial)
      #expect(waiting.sections.first?.isPending == true)
      let responses = [result(.openAI, ["🍵"])]
      let answered = snapshot([.openAI], responses: responses)
      #expect(answered !== waiting)
      #expect(answered.sections.first?.items.first?.selection.value == "🍵")
      #expect(snapshot([.openAI], responses: responses) === answered)
      let disabled = snapshot()
      #expect(disabled.navigationLayout == initial.navigationLayout)
      let sticker = try importImage(into: usage, title: "Coffee sticker")
      let updated = snapshot()
      #expect(updated.navigationLayout.items.contains { $0.selection == sticker })
      #expect(updated !== disabled)
      let loading = snapshot(preparing: true)
      #expect(loading !== updated)
      let visible = snapshot([.openAI], responses: responses)
      #expect(visible.navigationLayout.firstKaomoji != nil)
      search.prepare(preferred: try #require(search.dictionary).languages, showKaomoji: false)
      let hidden = snapshot([.openAI], responses: responses)
      #expect(hidden !== visible)
      #expect(hidden.sections.map(\.title) == [EmojiSearchProvider.openAI.sourceName, "Emoji"])
      #expect(hidden.navigationLayout.firstKaomoji == nil)
      cache.clear()
      #expect(snapshot([.openAI], responses: responses) !== hidden)
    }
  }

  @Test func explicitToneWinsOverSavedVariantAndCloudUsesThePreferredFamily() throws {
    try withStore { usage in
      let store = try searchStore()
      let base = EmojiSelection(emoji: "👍")
      let preferred = EmojiSelection(emoji: "👍🏿")
      try #require(usage.setPreferredSelection(preferred, for: base))
      func content(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, enabledSearchProviders: [.openAI],
          providerResults: [result(.openAI, [base.value])])
      }
      for glyph in ["👍", "👍🏻"] {
        let direct = content(glyph)
        #expect(direct.providersToRequest.isEmpty)
        #expect(direct.sections.first?.items.map(\.selection.value) == [glyph])
        if glyph == base.value {
          #expect(direct.sections.map(\.id) == ["search", "kaomoji"])
          #expect(direct.navigationLayout.firstKaomoji != nil)
        } else {
          #expect(direct.sections.count == 1)
        }
        #expect(direct.navigationLayout.firstLocalItem?.familyBase == base)
      }
      let text = content("thumbs up")
      #expect(text.navigationLayout.firstLocalItem?.selection == preferred)
      #expect(text.sections.first?.items.first?.selection == preferred)
      #expect(text.navigationLayout.firstLocalItem?.id != text.sections.first?.items.first?.id)
      var navigation = MojiMojiNavigationState()
      navigation.resetSelection(in: text.navigationLayout)
      #expect(navigation.selectedItemID == text.sections.first?.items.first?.id)
      let moved = navigation.move(.down, in: text.navigationLayout)
      #expect(moved)
      #expect(navigation.selectedItemID == text.navigationLayout.firstLocalItem?.id)
      #expect(navigation.resolvedSelection(in: text.navigationLayout) == preferred)
      #expect(
        content(":thumbsup::skin-tone-4:").navigationLayout.firstLocalItem?.selection.value == "👍🏽")
    }
  }

  @Test func browsingNeverShowsProviderSections() throws {
    try withStore { usage in
      let store = try searchStore()
      let content = MojiMojiContent(
        query: "", searchStore: store, usageStore: usage, enabledSearchProviders: [.anthropic],
        providerResults: [result(.anthropic, ["☕"])])
      #expect(!content.sections.isEmpty)
      #expect(content.sections.allSatisfy { $0.cloudProvider == nil && !$0.isLoading })
    }
  }

  @Test func embeddedTitleFragmentsCannotDisplaceWholeKeywordHits() throws {
    try withStore { usage in
      let imported = try importImage(into: usage, title: "Orchidstar")
      let store = try searchStore()
      func snapshot(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: store, usageStore: usage,
          enabledSearchProviders: [])
      }
      let greeting = snapshot("hi")
      #expect(greeting.navigationLayout.items.first?.selection.value == "👋")
      #expect(!greeting.navigationLayout.items.contains { $0.selection.id == imported.id })
      let exact = snapshot("orchidstar")
      #expect(exact.navigationLayout.items.first?.selection == imported)
      #expect(exact.sections.first?.items.map(\.selection) == [imported])
    }
  }

  @Test func unfinishedKeywordsMatchWordStartsInSavedTitlesAndSymbols() throws {
    try withStore { usage in
      let sticker = try importImage(into: usage, title: "Green tea sticker")
      let store = try searchStore()
      func ids(_ query: String) -> Set<String> {
        let content = MojiMojiContent(
          query: query, searchStore: store, usageStore: usage,
          enabledSearchProviders: [])
        return Set(content.navigationLayout.items.map(\.selection.id))
      }
      for query in ["gree", "green", "green t", "green tea"] {
        let matches = ids(query)
        #expect(matches.contains(sticker.id), "\(query)")
        let expected = query.contains(" ") ? "1F375" : "1F49A"
        #expect(matches.contains(expected), "\(query)")
      }
      let compound = try usage.renameImported(sticker, to: "Greenhouse")
      #expect(ids("gree").contains(compound.id))
      #expect(!ids("green").contains(compound.id))
      let fragment = try usage.renameImported(compound, to: "Evergreen")
      #expect(!ids("gree").contains(fragment.id))
      #expect(!ids("green").contains(fragment.id))
      #expect(ids("coff").contains("symbol:2615-fe0e"))
    }
  }

  @Test func lateCloudAnswersNeverRerankLocalFamiliesOrOtherCloudSections() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage,
          enabledSearchProviders: Set(EmojiSearchProvider.allCases),
          providerResults: results)
      }
      let pending = EmojiSearchProvider.allCases.map {
        EmojiSearchProviderResult(provider: $0, matches: [], isLoading: true)
      }
      let start = snapshot(pending)
      let localIDs = start.navigationLayout.items.map(\.id)
      #expect(start.sections.prefix(3).map(\.cloudProvider) == [.chatGPT, .openAI, .anthropic])
      #expect(start.sections.prefix(3).allSatisfy { $0.isLoading })
      let first = snapshot([result(.anthropic, ["☕", "🍵"]), pending[1], pending[0]])
      var navigation = MojiMojiNavigationState()
      let picked = try #require(first.sections.first { $0.cloudProvider == .anthropic }?.items.last)
      navigation.selectItemID(picked.id)
      let complete = snapshot([
        result(.openAI, ["🍵", "🍵", "☕"]), result(.anthropic, ["☕", "🍵"]),
        result(.chatGPT, ["🪁", "☕"])
      ])
      #expect(start.sections.map(\.id) == complete.sections.map(\.id))
      #expect(
        complete.sections.map(\.title) == EmojiSearchProvider.allCases.map(\.sourceName) + [
          "Emoji", "Kaomoji"
        ]
      )
      #expect(complete.sections.dropFirst(3).flatMap(\.items).map(\.id) == localIDs)
      #expect(
        complete.sections.prefix(3).map { $0.items.map(\.selection.id) }
          == [["1FA81", "2615"], ["1F375", "2615"], ["2615", "1F375"]])
      navigation.update(for: complete, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == picked.id)
      #expect(navigation.resolvedSelection(in: complete.navigationLayout) == picked.selection)
      #expect(
        Set(complete.navigationLayout.items.map(\.id)).count
          == complete.navigationLayout.items.count)
    }
  }

  @Test func allProviderRowsRemainNavigableAndKeepReturnAcrossLateReplies() throws {
    try withStore { usage in
      let store = try searchStore()
      let glyphs = ["🍵", "☕", "🪁", "👍", "🍎", "🍏", "🍒", "🍉"]
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage,
          enabledSearchProviders: [.chatGPT, .openAI], providerResults: results)
      }
      let waiting = snapshot([])
      let first = snapshot([result(.openAI, glyphs)])
      let complete = snapshot([result(.openAI, glyphs), result(.chatGPT, glyphs)])
      let items = first.sections[1].items
      try #require(items.count == 8)
      var navigation = MojiMojiNavigationState()
      navigation.update(for: waiting, newQuery: true, navigating: false)
      let local = try #require(navigation.selectedItemID)
      navigation.update(for: first, newQuery: false, navigating: false)
      #expect(first.navigationLayout.rows(in: first.sections[1].id).count == 2)
      #expect(navigation.selectedItemID == local)
      #expect(navigation.resolvedSelection(in: first.navigationLayout)?.value == "☕")
      navigation.resetSelection(in: first.navigationLayout)
      #expect(navigation.selectedItemID == items[0].id)
      let moved = navigation.move(.down, in: first.navigationLayout)
      #expect(moved)
      #expect(navigation.selectedItemID == items[6].id)
      let onlyOpenAI = snapshot([result(.chatGPT, []), result(.openAI, glyphs)])
      navigation.update(for: onlyOpenAI, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == items[6].id)
      #expect(navigation.resolvedSelection(in: onlyOpenAI.navigationLayout)?.value == "🍒")
      navigation.update(for: complete, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == items[6].id)
      #expect(navigation.resolvedSelection(in: complete.navigationLayout)?.value == "🍒")
      #expect(complete.navigationLayout.rows(in: complete.sections[0].id).count == 2)
      navigation.selectItemID(local)
      let onlyPlan = snapshot([result(.chatGPT, glyphs), result(.openAI, [])])
      navigation.update(for: onlyPlan, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == local)
      navigation.update(for: complete, newQuery: true, navigating: false)
      #expect(navigation.selectedItemID == local)
    }
  }

  @Test func lateEmojiReplacesOnlyAnAutomaticallySelectedFace() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "glomp", searchStore: store, usageStore: usage,
          enabledSearchProviders: [.openAI, .anthropic], providerResults: results)
      }
      let waiting = snapshot([])
      let answer = result(.anthropic, ["🤗"])
      let ready = snapshot([answer])
      let both = snapshot([answer, result(.openAI, ["🫂"])])
      let face = try #require(waiting.navigationLayout.firstKaomoji)
      var automatic = MojiMojiNavigationState()
      automatic.update(for: waiting, newQuery: true, navigating: false)
      #expect(automatic.selectedItemID == face.id)
      var explicit = automatic
      explicit.resetSelection(in: waiting.navigationLayout)
      var moved = explicit
      let didMove = moved.move(.right, in: waiting.navigationLayout)
      #expect(didMove)
      let second = try #require(moved.resolvedSelection(in: waiting.navigationLayout))
      for content in [ready, both] {
        automatic.update(for: content, newQuery: false, navigating: false)
        explicit.update(for: content, newQuery: false, navigating: true)
        moved.update(for: content, newQuery: false, navigating: false)
        #expect(automatic.submit(in: content, navigating: false)?.value == "🤗")
        #expect(explicit.submit(in: content, navigating: true) == face.selection)
        #expect(moved.submit(in: content, navigating: false) == second)
      }
    }
  }

  @Test func firstAvailableAnswerKeepsReturnUntilExplicitNavigation() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "zzzzxxyy", searchStore: store, usageStore: usage,
          enabledSearchProviders: [.chatGPT, .openAI, .anthropic], providerResults: results
        )
      }
      var navigation = MojiMojiNavigationState()
      let start = snapshot([])
      navigation.update(for: start, newQuery: true, navigating: false)
      #expect(navigation.resolvedSelection(in: start.navigationLayout) == nil)
      let answers = [
        result(.anthropic, ["🍵"]), result(.chatGPT, ["🪁"]),
        result(.openAI, ["👍"])
      ]
      for count in 1...answers.count {
        let next = snapshot(Array(answers.prefix(count)))
        navigation.update(for: next, newQuery: false, navigating: false)
        #expect(navigation.resolvedSelection(in: next.navigationLayout)?.value == "🍵")
      }
      let layout = snapshot(answers).navigationLayout
      navigation.resetSelection(in: layout)
      #expect(navigation.resolvedSelection(in: layout)?.value == "🪁")
    }
  }

  @Test func cloudPlaceholdersDisappearWithoutChangingTheLocalReturnTarget() throws {
    try withStore { usage in
      let store = try searchStore()
      func snapshot(_ cloud: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage,
          enabledSearchProviders: [.chatGPT, .anthropic],
          providerResults: cloud)
      }
      let typing = snapshot([])
      let searching = snapshot([
        .init(provider: .chatGPT, matches: [], isLoading: true),
        .init(provider: .anthropic, matches: [], isPending: true)
      ])
      let empty = result(.chatGPT, [])
      let partial = snapshot([empty, .init(provider: .anthropic, matches: [], isLoading: true)])
      let failed = snapshot([
        empty, .init(provider: .anthropic, matches: [], issue: .init(.rejectedCredential))
      ])
      let success = snapshot([empty, result(.anthropic, ["☕", "🍵"])])
      #expect(typing.sections.prefix(2).map(\.cloudProvider) == [.chatGPT, .anthropic])
      #expect(typing.sections.prefix(2).allSatisfy { $0.isLoading && $0.isPending })
      #expect(searching.sections.prefix(2).map(\.isPending) == [false, true])
      #expect(searching.sections.prefix(2).allSatisfy { $0.isLoading })
      #expect(typing.navigationLayout == failed.navigationLayout)
      #expect(partial.sections.first?.cloudProvider == .anthropic)
      #expect(partial.sections.count == 3)
      #expect(partial.sections.map(\.id) == success.sections.map(\.id))
      #expect(failed.sections.map(\.title) == ["", "Kaomoji"])
      let local = try #require(failed.sections.first)
      #expect(local.title.isEmpty)
      #expect(partial.sections.suffix(2).map(\.title) == ["Emoji", "Kaomoji"])
      for navigating in [false, true] {
        var navigation = MojiMojiNavigationState()
        navigation.update(for: typing, newQuery: true, navigating: false)
        if navigating { navigation.selectItemID(local.items.last?.id) }
        let target = try #require(navigation.selectedItemID)
        for update in [searching, partial, failed, success] {
          navigation.update(for: update, newQuery: false, navigating: navigating)
          #expect(navigation.returnTargetID(in: update.navigationLayout) == target)
          #expect(navigation.resolvedSelection(in: update.navigationLayout) != nil)
        }
      }
    }
  }

  @Test func returnDuringLanguageLoadOnlyAcceptsTheCurrentLocalResultOnce() async throws {
    let store = EmojiSearchStore(catalog: catalog())
    store.prepare(preferred: ["en"])
    await store.waitUntilPrepared()
    var navigation = MojiMojiNavigationState()
    let cloud = [result(.openAI, ["🍵"])]
    try withStore { usage in
      let pending = MojiMojiContent(
        query: "кофе", searchStore: store, usageStore: usage,
        enabledSearchProviders: [.openAI], providerResults: cloud)
      #expect(pending.isPreparing)
      #expect(pending.navigationLayout.firstLocalItem == nil)
      #expect(
        pending.source(for: pending.navigationLayout.items.first?.id) == .cloud(exclusive: nil))
      navigation.update(for: pending, newQuery: true, navigating: false)
      let deferred = navigation.submit(in: pending, navigating: false)
      #expect(deferred == nil)
      let early = navigation.takePendingSelection(in: pending)
      #expect(early == nil)
    }
    await store.prepareResults(for: "кофе")
    try withStore { usage in
      let ready = MojiMojiContent(
        query: "кофе", searchStore: store, usageStore: usage,
        enabledSearchProviders: [.openAI], providerResults: cloud)
      var returnedFromSymbols = navigation
      returnedFromSymbols.cancelPendingSubmission()
      returnedFromSymbols.update(for: ready, newQuery: false, navigating: false)
      let cancelled = returnedFromSymbols.takePendingSelection(in: ready)
      #expect(cancelled == nil)
      for (newQuery, navigating) in [(true, false), (false, true)] {
        var changed = navigation
        changed.update(for: ready, newQuery: newQuery, navigating: navigating)
        let stale = changed.takePendingSelection(in: ready)
        #expect(stale == nil)
      }
      navigation.update(for: ready, newQuery: false, navigating: false)
      let selection = navigation.takePendingSelection(in: ready)
      #expect(selection?.value == "☕")
      let second = navigation.takePendingSelection(in: ready)
      #expect(second == nil)
    }
  }

  @Test func aMissHasNoSectionOrReturnTarget() throws {
    try withStore { usage in
      let content = MojiMojiContent(
        query: "zzzzzzzz", searchStore: try searchStore(), usageStore: usage,
        enabledSearchProviders: Set(EmojiSearchProvider.allCases),
        providerResults: [
          result(.chatGPT, []), result(.openAI, ["unknown"]),
          .init(provider: .anthropic, matches: [], issue: .init(.offline))
        ])
      #expect(content.sections.isEmpty)
      #expect(content.navigationLayout.rows.isEmpty)
      #expect(MojiMojiNavigationState().returnTargetID(in: content.navigationLayout) == nil)
    }
  }

  private func result(
    _ provider: EmojiSearchProvider, _ emoji: [String]
  ) -> EmojiSearchProviderResult {
    .init(provider: provider, matches: emoji.map { EmojiSelection(emoji: $0) })
  }

  private func searchStore() throws -> EmojiSearchStore {
    try EmojiSearchStore(dictionary: EmojiCatalogMapping.test.dictionary, catalog: catalog())
  }

  private func catalog() -> EmojiBrowserCatalog {
    EmojiBrowserCatalog(loadNativeCategories: { [] }, loadSymbols: { [] })
  }

  private func importImage(into usage: EmojiUsageStore, title: String) throws -> EmojiSelection {
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    return try usage.importImage(data: data, typeIdentifier: "public.png", description: title)
  }

  private func withStore(_ operation: (EmojiUsageStore) throws -> Void) throws {
    let suite = "EmojiSearchProviderContentTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    try operation(EmojiUsageStore(defaults: defaults, libraryDirectory: directory))
  }
}
