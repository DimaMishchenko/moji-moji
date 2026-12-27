import AppKit
import Emojis
import Foundation
import Testing

@testable import MojiMoji

@Suite struct EmojiSearchProviderContentTests {
  @Test(arguments: EmojiSearchProvider.allCases)
  func eachCloudKeepsItsOwnRankAboveKeywordResults(provider: EmojiSearchProvider) throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ ids: [String]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage, catalog: catalog,
          enabledSearchProviders: [provider], providerResults: [result(provider, ids)])
      }
      let content = snapshot(["1F375", "2615"])
      #expect(content.sections.map(\.id) == ["provider:\(provider.rawValue)", "search"])
      #expect(content.sections.map(\.title) == [provider.sourceName, "Local"])
      #expect(content.sections.map(\.cloudProvider) == [provider, nil])
      #expect(content.sections.first?.items.map(\.selection.id) == ["1F375", "2615"])
      let local = try #require(content.sections.last)
      let keywords = store.results(for: "coffee").map(\.id)
      #expect(keywords.first == "2615")
      #expect(local.items.map(\.selection.id) == keywords + ["symbol:coffee"])
      #expect(content.navigationLayout.items == content.sections.flatMap(\.items))
      #expect(
        Set(content.navigationLayout.items.map(\.id)).count == content.navigationLayout.items.count)

      let miss = snapshot([])
      #expect(miss.sections.map(\.title) == [""])
      #expect(miss.sections.first?.items == local.items)
    }
  }

  @Test func onlyEnabledCloudProvidersCanAnswerAKeywordMiss() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ enabled: Set<EmojiSearchProvider>) -> MojiMojiContent {
        MojiMojiContent(
          query: "zzzzxxyy", searchStore: store, usageStore: usage, catalog: catalog,
          enabledSearchProviders: enabled,
          providerResults: [
            result(.openAI, ["1FA81"]), result(.anthropic, ["1F44D"]),
            .init(provider: .chatGPT, matches: [], isLoading: true)
          ])
      }
      let content = snapshot([.openAI])
      #expect(content.sections.map(\.id) == ["provider:luna"])
      #expect(content.navigationLayout.items.map(\.selection.id) == ["1FA81"])
      #expect(content.navigationLayout.firstLocalItem == nil)
      #expect(snapshot([.anthropic]).navigationLayout.items.map(\.selection.id) == ["1F44D"])
      #expect(snapshot([]).sections.isEmpty)
    }
  }

  @Test(arguments: [
    "green t", "green te", "green tea", "green-tea", "tea green", ":green_tea:", "tea gr"
  ])
  func partialAndReorderedPhrasesFindTheSameKeywordMatch(query: String) throws {
    try withStore { usage in
      let content = MojiMojiContent(
        query: query, searchStore: EmojiSearchStore(), usageStore: usage, catalog: catalog())
      #expect(content.sections.map(\.title) == [""])
      #expect(content.navigationLayout.items.map(\.selection.value) == ["🍵"])
    }
  }

  @Test func duplicateSelectionsRemainSeparatelyNavigableAcrossSections() throws {
    try withStore { usage in
      let search = EmojiSearchStore()
      let catalog = catalog()
      func content(_ ids: [String]) -> MojiMojiContent {
        MojiMojiContent(
          query: "green tea", searchStore: search, usageStore: usage, catalog: catalog,
          enabledSearchProviders: [.openAI], providerResults: [result(.openAI, ids)])
      }
      let initial = content(["1F375", "1F375"])
      let items = initial.navigationLayout.items
      try #require(items.count == 2)
      #expect(items[0].selection == items[1].selection)
      #expect(items[0].id != items[1].id)
      var navigation = MojiMojiNavigationState()
      navigation.resetSelection(in: initial.navigationLayout)
      let moved = navigation.move(.down, in: initial.navigationLayout)
      #expect(moved)
      #expect(navigation.selectedItemID == items[1].id)
      #expect(navigation.resolvedSelection(in: initial.navigationLayout) == items[1].selection)
      let updated = content(["2615", "1F375"])
      navigation.clampSelection(in: updated.navigationLayout)
      #expect(navigation.selectedItemID == items[1].id)
      #expect(navigation.resolvedSelection(in: updated.navigationLayout) == items[1].selection)
    }
  }

  @Test func tonePreferencePreservesFamilyAndCloudIdentity() throws {
    try withStore { usage in
      let search = EmojiSearchStore()
      let catalog = catalog()
      let base = try #require(search.result(id: "1F44D"))
      let variant = try #require(catalog.variants(for: base.selection).first { $0.value == "👍🏿" })
      func content(tone: DefaultSkinTone = .yellow) -> MojiMojiContent {
        MojiMojiContent(
          query: ":thumbsup:", searchStore: search, usageStore: usage, catalog: catalog,
          defaultSkinTone: tone, enabledSearchProviders: [.openAI],
          providerResults: [result(.openAI, [base.id, base.id])])
      }
      let original = content()
      #expect(original.sections.map(\.cloudProvider) == [.openAI, nil])
      let originalIDs = original.navigationLayout.items.map(\.id)
      let defaultTone = content(tone: .dark)
      #expect(defaultTone.navigationLayout.items.map(\.id) == originalIDs)
      #expect(defaultTone.navigationLayout.items.allSatisfy { $0.selection == variant })
      usage.setPreferredSelection(variant, for: base.selection)
      let preferred = content()
      #expect(preferred.navigationLayout.items.map(\.id) == originalIDs)
      #expect(preferred.navigationLayout.items.count == 2)
      #expect(preferred.navigationLayout.items.allSatisfy { $0.selection == variant })
      #expect(preferred.navigationLayout.items.allSatisfy { $0.familyBase == base.selection })
      #expect(
        preferred.navigationLayout.items.allSatisfy { catalog.hasVariants(for: $0.selection) })
      for item in preferred.navigationLayout.items {
        var navigation = MojiMojiNavigationState()
        navigation.selectItemID(item.id)
        #expect(navigation.resolvedSelection(in: preferred.navigationLayout) == variant)
      }
      let withExtraMatches = MojiMojiContent(
        query: "zzzzxxyy", searchStore: search, usageStore: usage, catalog: catalog,
        enabledSearchProviders: [.openAI],
        providerResults: [
          result(.openAI, ["1F375", "2615", "1FA81", "1F34E", "1F34F", "1F352", base.id, base.id])
        ])
      var navigation = MojiMojiNavigationState()
      let layout = withExtraMatches.navigationLayout
      navigation.resetSelection(in: layout)
      navigation.toggleExpansion(for: .openAI, in: layout)
      #expect(layout.rows.count == 2)
      #expect(layout.rows.last?.count == 1)
      #expect(layout.rows.last?.first?.familyBase == base.selection)
      let moved = navigation.move(.down, in: layout)
      #expect(moved)
      #expect(navigation.resolvedSelection(in: layout) == variant)
    }
  }

  @Test func keywordSearchByDefaultIgnoresStaleCloudResults() throws {
    try withStore { usage in
      let search = EmojiSearchStore()
      let catalog = catalog()
      func results(_ query: String) -> [String] {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: usage, catalog: catalog,
          providerResults: [result(.openAI, ["1FA81"])]
        )
        .navigationLayout.items.map(\.selection.id)
      }
      let heart = results("heart")
      #expect(heart.first == "2764-FE0F")
      #expect(heart == search.results(for: "heart").map(\.id))
      #expect(results("cofee").first == "2615")
      #expect(results("☕") == ["2615"])
      #expect(results("zzzzxxyy").isEmpty)
    }
  }

  @Test func importedTitlesFollowExactNamesAndPrecedeOtherKeywordsAndSymbols() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      let imported = try importImage(into: usage, title: "coffee sticker")
      let content = MojiMojiContent(
        query: "coffee", searchStore: store, usageStore: usage, catalog: catalog)
      let section = try #require(content.sections.first)
      #expect(content.sections.count == 1)
      #expect(section.title.isEmpty)
      #expect(section.cloudProvider == nil)
      #expect(section.items.first?.selection == imported)
      #expect(section.items.contains { $0.selection.id == "2615" })
      #expect(section.items.last?.selection.id == "symbol:coffee")

      let renamed = try usage.renameImported(imported, to: "avocado sticker")
      let avocado = MojiMojiContent(
        query: "avocado", searchStore: store, usageStore: usage, catalog: catalog,
        enabledSearchProviders: [.openAI], providerResults: [result(.openAI, ["2615"])])
      let local = try #require(avocado.sections.last)
      #expect(local.items.prefix(2).map(\.selection.value) == ["🥑", renamed.value])
    }
  }

  @Test func embeddedTitleFragmentsCannotDisplaceWholeKeywordHits() throws {
    try withStore { usage in
      let imported = try importImage(into: usage, title: "Orchidstar")
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, catalog: catalog)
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
      let store = EmojiSearchStore()
      let catalog = catalog()
      func ids(_ query: String) -> Set<String> {
        let content = MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, catalog: catalog)
        return Set(content.navigationLayout.items.map(\.selection.id))
      }
      for query in ["gree", "green", "green t", "green tea"] {
        #expect(ids(query).isSuperset(of: [sticker.id, "1F375"]), "\(query)")
      }
      let compound = try usage.renameImported(sticker, to: "Greenhouse")
      #expect(ids("gree").contains(compound.id))
      #expect(!ids("green").contains(compound.id))
      let fragment = try usage.renameImported(compound, to: "Evergreen")
      #expect(!ids("gree").contains(fragment.id))
      #expect(!ids("green").contains(fragment.id))
      #expect(ids("coff").contains("symbol:coffee"))
    }
  }

  @Test func emptyQueryIgnoresProvidersAndTheirResults() throws {
    try withStore { usage in
      let search = EmojiSearchStore()
      let catalog = catalog()
      for page in [0, 1] {
        let baseline = MojiMojiContent(
          query: "", searchStore: search, usageStore: usage, catalog: catalog, page: page)
        let content = MojiMojiContent(
          query: " \n", searchStore: search, usageStore: usage, catalog: catalog, page: page,
          enabledSearchProviders: [.openAI, .chatGPT],
          providerResults: [
            .init(provider: .openAI, matches: [], isLoading: true), result(.chatGPT, ["2615"])
          ])
        #expect(content.sections.map(\.id) == baseline.sections.map(\.id))
        #expect(content.navigationLayout == baseline.navigationLayout)
        #expect(content.categories.map(\.id) == baseline.categories.map(\.id))
        #expect(content.sections.allSatisfy { !$0.isLoading })
      }
    }
  }

  @Test func literalKeepsItsOwnToneAheadOfTitlesPreferencesAndCloudResults() throws {
    try withStore { usage in
      let catalog = catalog()
      let search = EmojiSearchStore()
      let title = try importImage(into: usage, title: "coffee shop ☕ decal")
      let preferred = try #require(EmojiSearchStore.literal(for: "👍🏻")?.selection)
      let base = try #require(catalog.base(for: preferred))
      #expect(usage.setPreferredSelection(preferred, for: base))
      for sequence in ["☕", "👍🏽", "👍", "👩🏿‍💻", "🫱🏼‍🫲🏿"] {
        let content = MojiMojiContent(
          query: sequence, searchStore: search, usageStore: usage, catalog: catalog,
          defaultSkinTone: .dark, enabledSearchProviders: Set(EmojiSearchProvider.allCases),
          providerResults: [result(.openAI, ["1F375", "2615"])])
        let first = try #require(content.navigationLayout.items.first)
        #expect(first.selection.value == sequence)
        #expect(first.familyBase != nil)
        #expect(content.sections.map(\.id) == ["search"])
        if sequence == "☕" {
          #expect(content.navigationLayout.items.last?.selection.id == title.id)
        }
      }
    }
  }

  @Test(arguments: ["cofee", "quiet moment", "heart"])
  func keywordReturnTargetAndNavigationSurviveCloudUpdates(query: String) throws {
    try withStore { usage in
      let search = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ query: String, _ matches: [String] = []) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: usage, catalog: catalog,
          enabledSearchProviders: [.openAI], providerResults: [result(.openAI, matches)])
      }
      var navigation = MojiMojiNavigationState()
      let early = snapshot(query)
      let lead = try #require(early.navigationLayout.firstLocalItem)
      navigation.update(for: early, newQuery: true, navigating: false)
      let late = snapshot(query, ["1F375", "1FA81"])
      navigation.update(for: late, newQuery: false, navigating: false)
      #expect(navigation.resolvedSelection(in: late.navigationLayout) == lead.selection)
      #expect(late.sections.last?.items == early.navigationLayout.items)
      let moved = navigation.move(.up, in: late.navigationLayout)
      #expect(moved)
      let chosen = try #require(navigation.selectedItemID)
      let reordered = snapshot(query, ["1FA81", "1F375"])
      navigation.update(for: reordered, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == chosen)
      #expect(navigation.resolvedSelection(in: reordered.navigationLayout)?.value == "🍵")
      let other = snapshot("kite", ["1F375"])
      navigation.update(for: other, newQuery: true, navigating: false)
      #expect(navigation.selectedItemID == other.navigationLayout.firstLocalItem?.id)
      #expect(navigation.resolvedSelection(in: other.navigationLayout)?.value == "🪁")
    }
  }

  @Test func cacheTracksEnabledProvidersRepliesAndKeywordRevisions() throws {
    try withStore { usage in
      let cache = MojiMojiContent.Cache()
      let search = EmojiSearchStore()
      let catalog = catalog()
      @MainActor func snapshot(
        _ providers: Set<EmojiSearchProvider> = [], responses: [EmojiSearchProviderResult] = [],
        query: String = "coffee", indexRevision: UInt = 1
      ) -> MojiMojiContent {
        let key = MojiMojiContent.Cache.Key(
          query: query, page: 0, indexRevision: indexRevision,
          preparing: false, catalogRevision: catalog.revision, libraryRevision: usage.revision,
          localeIdentifier: "en", providers: providers, responses: responses)
        return cache.snapshot(for: key) {
          MojiMojiContent(
            query: query, searchStore: search, usageStore: usage, catalog: catalog,
            enabledSearchProviders: providers, providerResults: responses)
        }
      }
      let initial = snapshot()
      #expect(snapshot() === initial)
      let waiting = snapshot([.openAI])
      #expect(waiting !== initial)
      #expect(waiting.sections.first?.isPending == true)
      let responses = [result(.openAI, ["1F375"])]
      let answered = snapshot([.openAI], responses: responses)
      #expect(answered !== waiting)
      #expect(answered.sections.first?.items.first?.selection.id == "1F375")
      #expect(snapshot([.openAI], responses: responses) === answered)
      let disabled = snapshot()
      #expect(disabled.navigationLayout == initial.navigationLayout)
      let sticker = try importImage(into: usage, title: "coffee")
      let updated = snapshot()
      #expect(updated.navigationLayout.items.first?.selection == sticker)
      let reindexed = snapshot(indexRevision: 2)
      #expect(reindexed !== updated)
      let miss = snapshot(query: "zzzzxxyy", indexRevision: 2)
      #expect(miss.sections.isEmpty)
      cache.clear()
      #expect(snapshot(query: "zzzzxxyy", indexRevision: 2) !== miss)
    }
  }

  @Test func localAlternativesForTheSameSubjectStayTogetherInMixedResults() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      for (query, expected) in [
        ("emoji for an Architecture section header", Set(["🏛️", "🏗️"])),
        ("사과", Set(["🍏", "🍎"]))
      ] {
        let content = MojiMojiContent(
          query: query, searchStore: store, usageStore: usage, catalog: catalog(),
          enabledSearchProviders: [.openAI],
          providerResults: [result(.openAI, ["1F375", "2615", "1FA81"])])
        let local = try #require(content.sections.last)
        #expect(local.id == "search")
        let values = local.items.map(\.selection.value)
        #expect(Set(values.prefix(2)) == expected)
        #expect(!values.contains("🍵"))
      }
    }
  }

  @Test func onlyIdenticalRepeatedEmojiCountAsALiteral() {
    #expect(EmojiSearchStore.literal(for: "😀😀")?.value == "😀")
    #expect(EmojiSearchStore.literal(for: "😀😍") == nil)
    #expect(EmojiSearchStore.literal(for: "👍👍🏻") == nil)
  }

  @Test func lateCloudAnswersNeverRerankLocalFamiliesOrOtherCloudSections() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage, catalog: catalog,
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
      let first = snapshot([result(.anthropic, ["2615", "1F375"]), pending[1], pending[0]])
      var navigation = MojiMojiNavigationState()
      let picked = try #require(first.sections.first { $0.cloudProvider == .anthropic }?.items.last)
      navigation.selectItemID(picked.id)
      let complete = snapshot([
        result(.openAI, ["1F375", "1F375", "2615"]), result(.anthropic, ["2615", "1F375"]),
        result(.chatGPT, ["1FA81", "2615"])
      ])
      #expect(start.sections.map(\.id) == complete.sections.map(\.id))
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

  @Test func expansionKeepsReturnAndSurvivesLateRepliesUntilTheNextQuery() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      let ids = ["1F375", "2615", "1FA81", "1F44D", "1F34E", "1F34F", "1F352", "1F349"]
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage, catalog: catalog,
          enabledSearchProviders: [.chatGPT, .openAI], providerResults: results)
      }
      let waiting = snapshot([])
      let first = snapshot([result(.openAI, ids)])
      let complete = snapshot([result(.openAI, ids), result(.chatGPT, ids)])
      let items = first.sections[1].items
      try #require(items.count == 8)
      var navigation = MojiMojiNavigationState()
      navigation.update(for: waiting, newQuery: true, navigating: false)
      let local = try #require(navigation.selectedItemID)
      navigation.update(for: first, newQuery: false, navigating: false)
      navigation.toggleExpansion(for: .openAI, in: first.navigationLayout)
      #expect(navigation.selectedItemID == local)
      #expect(navigation.resolvedSelection(in: first.navigationLayout)?.value == "☕")
      navigation.resetSelection(in: first.navigationLayout)
      #expect(navigation.selectedItemID == items[0].id)
      let moved = navigation.move(.down, in: first.navigationLayout)
      #expect(moved)
      #expect(navigation.selectedItemID == items[6].id)
      let onlyOpenAI = snapshot([result(.chatGPT, []), result(.openAI, ids)])
      navigation.update(for: onlyOpenAI, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == items[6].id)
      #expect(navigation.resolvedSelection(in: onlyOpenAI.navigationLayout)?.value == "🍒")
      navigation.update(for: complete, newQuery: false, navigating: true)
      #expect(navigation.selectedItemID == items[6].id)
      #expect(navigation.resolvedSelection(in: complete.navigationLayout)?.value == "🍒")
      #expect(navigation.expandedProviders == [.openAI])
      navigation.toggleExpansion(for: .chatGPT, in: complete.navigationLayout)
      navigation.selectItemID(local)
      let onlyPlan = snapshot([result(.chatGPT, ids), result(.openAI, [])])
      navigation.update(for: onlyPlan, newQuery: false, navigating: true)
      #expect(navigation.expandedProviders == [.chatGPT])
      #expect(navigation.selectedItemID == local)
      navigation.update(for: complete, newQuery: true, navigating: false)
      #expect(navigation.expandedProviders.isEmpty)
      #expect(navigation.selectedItemID == local)
    }
  }

  @Test func firstAvailableAnswerKeepsReturnUntilExplicitNavigation() throws {
    try withStore { usage in
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ results: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "zzzzxxyy", searchStore: store, usageStore: usage, catalog: catalog,
          enabledSearchProviders: Set(EmojiSearchProvider.allCases), providerResults: results
        )
      }
      var navigation = MojiMojiNavigationState()
      let start = snapshot([])
      navigation.update(for: start, newQuery: true, navigating: false)
      #expect(navigation.resolvedSelection(in: start.navigationLayout) == nil)
      let answers = [
        result(.anthropic, ["1F375"]), result(.chatGPT, ["1FA81"]),
        result(.openAI, ["1F44D"])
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
      let store = EmojiSearchStore()
      let catalog = catalog()
      func snapshot(_ cloud: [EmojiSearchProviderResult]) -> MojiMojiContent {
        MojiMojiContent(
          query: "coffee", searchStore: store, usageStore: usage, catalog: catalog,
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
      let success = snapshot([empty, result(.anthropic, ["2615", "1F375"])])
      #expect(typing.sections.prefix(2).map(\.cloudProvider) == [.chatGPT, .anthropic])
      #expect(typing.sections.prefix(2).allSatisfy { $0.isLoading && $0.isPending })
      #expect(searching.sections.prefix(2).map(\.isPending) == [false, true])
      #expect(searching.sections.prefix(2).allSatisfy { $0.isLoading })
      #expect(typing.navigationLayout == failed.navigationLayout)
      #expect(partial.sections.first?.cloudProvider == .anthropic)
      #expect(partial.sections.count == 2)
      #expect(partial.sections.map(\.id) == success.sections.map(\.id))
      #expect(failed.sections.count == 1)
      let local = try #require(failed.sections.first)
      #expect(local.title.isEmpty)
      #expect(partial.sections.last?.title == "Local")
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

  @Test func aMissHasNoSectionOrReturnTarget() throws {
    try withStore { usage in
      let content = MojiMojiContent(
        query: "zzzzzzzz", searchStore: EmojiSearchStore(), usageStore: usage, catalog: catalog(),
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

  private func result(_ provider: EmojiSearchProvider, _ ids: [String]) -> EmojiSearchProviderResult
  {
    .init(
      provider: provider,
      matches: ids.enumerated()
        .map { index, id in
          EmojiSearchMatch(id: id, value: "", score: 1 / Double(index + 1))
        })
  }

  private func catalog() -> EmojiBrowserCatalog {
    EmojiBrowserCatalog(
      loadEmojis: { try Emojis.fetch(filter: .apple) }, loadNativeCategories: { [] },
      loadSymbols: {
        [
          NativeSymbolCategory(
            id: "fixture", title: "Symbols", image: nil,
            entries: [.init(id: "symbol:coffee", value: "♨")],
            descriptionsByID: ["symbol:coffee": "coffee symbol"])
        ]
      })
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
