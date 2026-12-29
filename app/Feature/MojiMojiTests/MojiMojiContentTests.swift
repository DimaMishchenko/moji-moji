import AppKit
import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

@Suite struct MojiMojiContentTests {
  private static let english = Result { try EmojiDictionary() }

  private func installedSearch(
    catalog: EmojiBrowserCatalog = EmojiBrowserCatalog()
  ) throws -> EmojiSearchStore {
    try EmojiSearchStore(dictionary: Self.english.get(), catalog: catalog)
  }

  @Test func emojiCodePointsStayLocalWhileOrdinaryWordsStillUseCloudSearch() throws {
    let search = try installedSearch()
    let enabled = Set(EmojiSearchProvider.allCases)
    try withStore { store in
      func content(_ query: String) -> MojiMojiContent {
        let route = EmojiSearchRoute(enabled: enabled, query: query)
        return MojiMojiContent(
          query: query, searchStore: search, usageStore: store,
          enabledSearchProviders: route.providers)
      }
      for (query, emoji) in [
        ("U+1F600", "😀"), ("  1f600  ", "😀"), ("1f44d-1f3fc", "👍🏼"),
        ("U+1F469 U+200D U+1F4BB", "👩‍💻"), ("2764 FE0F", "❤️"), ("0031-fe0f-20e3", "1️⃣")
      ] {
        let result = content(query)
        #expect(result.providersToRequest.isEmpty)
        #expect(result.sections.flatMap(\.items).map(\.selection.value) == [emoji])
      }
      for query in ["face", "cafe", "2026", "a happy face"] {
        #expect(content(query).providersToRequest == enabled)
      }
    }
  }

  @Test func practiceReturnPicksTheFirstVisibleEmojiBeforeNavigation() throws {
    let search = try installedSearch()
    try withStore { store in
      for favorite in [false, true] {
        if favorite { store.toggleFavorite(EmojiSelection(emoji: "🐙")) }
        let content = MojiMojiContent(
          query: "", searchStore: search, usageStore: store, allowsRichContent: false)
        let first = try #require(content.sections.first?.items.first)
        var navigation = MojiMojiNavigationState()
        #expect(navigation.returnTargetID(in: content.navigationLayout) == first.id)
        navigation.update(for: content, newQuery: false, navigating: false)
        #expect(navigation.submit(in: content, navigating: false) == first.selection)
      }
    }
  }

  @Test func emptyCategoriesKeepTheFirstVisibleReturnTarget() throws {
    let search = try installedSearch()
    try withStore { store in
      for rich in [false, true] {
        let content = MojiMojiContent(
          query: "", searchStore: search, usageStore: store, allowsRichContent: rich)
        let first = try #require(content.navigationLayout.items.first)
        var navigation = MojiMojiNavigationState()
        navigation.update(for: content, newQuery: false, navigating: false)
        let empty = content.categories.filter { $0.firstItemID == nil }
        #expect(empty.contains { $0.id == "recent" })
        for category in empty {
          navigation.selectItemID(content.navigationLayout.items.last?.id)
          navigation.selectItemID(category.firstItemID)
          #expect(navigation.returnTargetID(in: content.navigationLayout) == first.id)
          #expect(navigation.submit(in: content, navigating: false) == first.selection)
        }
      }
    }
  }

  @Test func textOnlyRecentsSkipRichItemsBeforeApplyingTheDisplayLimit() throws {
    let search = try installedSearch()
    try withStore { store in
      let emoji = EmojiSelection(emoji: "🐙")
      store.record(emoji, at: Date(timeIntervalSince1970: 1))
      for index in 0..<12 {
        let bitmap = try #require(
          NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: index + 1, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let sticker = try store.importImage(
          data: #require(bitmap.representation(using: .png, properties: [:])),
          typeIdentifier: "public.png", description: "Sticker \(index)")
        store.record(sticker, at: Date(timeIntervalSince1970: Double(index + 2)))
      }
      try #require(store.availableImports.count == 12)
      try #require(store.suggestions(limit: 13).count == 13)
      let plain = MojiMojiContent(
        query: "", searchStore: search, usageStore: store, allowsRichContent: false)
      let recent = plain.sections.first { $0.id == "recent" }
      #expect(recent?.items.map(\.selection) == [emoji])
      #expect(plain.categories.first { $0.id == "recent" }?.firstItemID == "recent:\(emoji.id)")
      let rich = MojiMojiContent(query: "", searchStore: search, usageStore: store)
      let items = try #require(rich.sections.first { $0.id == "recent" }?.items)
      #expect(items.count == 12)
      #expect(items.allSatisfy { $0.selection.asset != nil })
      #expect(rich.categories.first { $0.id == "recent" }?.firstItemID == items.first?.id)
    }
  }

  @Test func textOnlyPolicyFiltersAllRichOccurrencesButPreservesStoredItems() throws {
    _ = NSApplication.shared
    let search = try installedSearch()
    try withStore { store in
      let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/InsertionOriginalAdaptiveGlyph.heic")
      let glyph = NSAdaptiveImageGlyph(imageContent: try Data(contentsOf: fixture))
      let rich = try store.importAdaptiveGlyph(glyph)
      let unicode = EmojiSelection(id: "1F44D", value: "👍")
      for item in [rich, unicode] { store.toggleFavorite(item); store.record(item) }
      for query in ["", rich.value] {
        let content = MojiMojiContent(
          query: query, searchStore: search, usageStore: store, allowsRichContent: false
        )
        #expect(content.navigationLayout.items.allSatisfy { $0.selection.asset == nil })
        #expect(!content.categories.contains { ["genmoji", "imported"].contains($0.id) })
        #expect(content.sections.allSatisfy { $0.items.allSatisfy { $0.selection.asset == nil } })
      }
      #expect(store.favorites.contains(rich))
      #expect(store.importedSelections.contains(rich))
      let restored = MojiMojiContent(
        query: "", searchStore: search, usageStore: store)
      #expect(restored.navigationLayout.items.contains { $0.selection == rich })
      #expect(
        restored.sections.first(where: { $0.id == "imported" })?.items.first?.selection == rich)
      #expect(!restored.sections.contains { $0.id == "genmoji" })
      #expect(restored.categories.first(where: { $0.id == "genmoji" })?.firstItemID == nil)
    }
  }

  @Test func nativeCategoriesKeepOrderAndPresentationAcrossDictionaryChanges() throws {
    let native = [
      NativeEmojiCategory(id: "hearts", title: "Hearts", image: nil, values: ["❤", "💙"]),
      NativeEmojiCategory(id: "faces", title: "Faces", image: nil, values: ["😃", "😀"])
    ]
    let catalog = EmojiBrowserCatalog(loadNativeCategories: { native }, loadSymbols: { [] })
    #expect(catalog.items.isEmpty)
    for dictionary in [try Self.english.get(), try EmojiDictionary(locale: "ru")] {
      catalog.install(dictionary)
      #expect(catalog.sections.map(\.id) == native.map(\.id))
      #expect(catalog.sections.map { $0.items.map(\.selection.value) } == native.map(\.values))
      let heart = try #require(catalog.items.first)
      #expect(heart.selection.value.unicodeScalars.map(\.value) == [0x2764])
      #expect(heart.selection.id == "2764-FE0F")
      #expect(heart.familyBase?.value == "❤️")
      #expect(catalog.base(for: heart.selection) == heart.familyBase)
      #expect(heart.accessibilityLabel == dictionary.lookup("❤️")?.name)
    }
  }

  @Test func nativeCategoryTitlesFollowTheAppLanguage() throws {
    let catalog = EmojiBrowserCatalog(
      dictionary: try Self.english.get(),
      loadNativeCategories: {
        [
          NativeEmojiCategory(
            id: "EmojiCategoryPeople", title: "System title", image: nil, values: ["😀"])
        ]
      },
      loadSymbols: { [] })
    let title = try #require(catalog.sections.first?.title)
    for code in AppLanguage.choices {
      let locale = Locale(identifier: code)
      #expect(localized(title, locale: locale) == localized(.emojiCategorySmileys, locale: locale))
    }
  }

  @Test func canonicalCatalogFallbackRetainsAllSupportedBases() throws {
    let dictionary = try Self.english.get()
    let catalog = EmojiBrowserCatalog(
      dictionary: dictionary, loadNativeCategories: { throw CocoaError(.fileReadUnknown) },
      loadSymbols: { [] })
    let expected = dictionary.entries.filter {
      $0.emoji == $0.base && $0.group != "Component" && EmojiBrowserCatalog.supports($0.emoji)
    }
    #expect(catalog.sections.count == 8)
    #expect(catalog.items.count == expected.count)
    #expect(Set(catalog.items.map(\.selection.value)) == Set(expected.map(\.emoji)))
    #expect(catalog.items.allSatisfy { $0.familyBase == $0.selection })
    #expect(catalog.symbolSections.isEmpty)
  }

  @Test func footerPagesRetainEmptyRecentAndDictionarySymbolDescriptions() throws {
    try withStore { store in
      let search = try installedSearch(
        catalog: EmojiBrowserCatalog(loadSymbols: {
          [
            NativeSymbolCategory(
              id: "keys", title: "Keys", image: nil,
              entries: [.init(symbol: "⌘")])
          ]
        }))
      let catalog = search.catalog
      let emoji = MojiMojiContent(query: "", searchStore: search, usageStore: store)
      #expect(emoji.categories.count == 4 + catalog.sections.count)
      #expect(emoji.categories.last?.id == "kaomoji")
      #expect(emoji.categories.last?.firstItemID == emoji.navigationLayout.firstKaomoji?.id)
      #expect(emoji.categories.prefix(3).map(\.id) == ["imported", "genmoji", "recent"])
      #expect(emoji.categories.prefix(3).allSatisfy { $0.firstItemID == nil })
      let symbols = MojiMojiContent(query: "", searchStore: search, usageStore: store, page: 1)
      #expect(symbols.sections.map(\.id) == catalog.symbolSections.map(\.id))
      #expect(symbols.categories.map(\.id) == symbols.sections.map(\.id))
      let command = try #require(symbols.navigationLayout.items.first { $0.selection.value == "⌘" })
      #expect(command.accessibilityLabel == "command key")
      let result = MojiMojiContent(
        query: "place of interest", searchStore: search, usageStore: store)
      #expect(result.navigationLayout.items.contains { $0.selection == command.selection })
      #expect(result.categories.map(\.id) == emoji.categories.map(\.id))
      let symbolSearch = MojiMojiContent(
        query: "hand", searchStore: search, usageStore: store, page: 1)
      #expect(symbolSearch.categories.map(\.id) == symbols.categories.map(\.id))
      #expect(symbolSearch.navigationLayout.items.contains { $0.selection.value == "✋" })
    }
  }

  @Test func kaomojiFollowEveryEmojiCategoryAndKeepTheirOwnHistory() throws {
    let search = try installedSearch()
    let catalog = try #require(search.kaomoji)
    try withStore { store in
      let face = EmojiSelection(kaomoji: #"¯\_(ツ)_/¯"#)
      let emoji = EmojiSelection(emoji: "🐙")
      for selection in [emoji, face] {
        store.toggleFavorite(selection)
        store.record(selection)
      }
      let browse = MojiMojiContent(
        query: "", searchStore: search, usageStore: store, allowsRichContent: false)
      let ids =
        ["favorites", "recent"] + search.catalog.sections.map(\.id)
        + ["kaomoji:favorites", "kaomoji:recent"] + catalog.sections.map(\.id)
      #expect(browse.sections.map(\.id) == ids)
      #expect(browse.sections.prefix(2).flatMap(\.items).map(\.selection) == [emoji, emoji])
      let layout = browse.navigationLayout
      let favorite = try #require(layout.firstKaomoji)
      #expect(favorite.selection == face)
      #expect(browse.source(for: favorite.id) == .favorites)
      #expect(browse.source(for: "recent:\(face.id)") == .recents)
      #expect(layout.items.filter { $0.selection == face }.count == 3)
      #expect(Set(layout.items.map(\.id)).count == layout.items.count)
      #expect(
        layout.items.suffix(catalog.dictionary.entries.count).allSatisfy { $0.selection.isKaomoji })
      var navigation = MojiMojiNavigationState()
      navigation.selectItemID(favorite.id)
      let up = navigation.move(.up, in: layout)
      #expect(up)
      #expect(navigation.resolvedSelection(in: layout)?.isKaomoji == false)
      let down = navigation.move(.down, in: layout)
      #expect(down)
      #expect(navigation.submit(in: browse, navigating: true) == face)
    }
  }

  @Test func hidingKaomojiRemovesTheShortcutAndFacesButPreservesSavedItems() throws {
    let search = try installedSearch()
    try withStore { store in
      let face = EmojiSelection(kaomoji: "ಠ_ಠ")
      let emoji = EmojiSelection(emoji: "🐙")
      for selection in [emoji, face] {
        try #require(store.toggleFavorite(selection))
        store.record(selection)
      }
      func content(_ query: String, showKaomoji: Bool) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: store, showKaomoji: showKaomoji)
      }
      for query in ["", "shrug", "kaomoji", "ASCII smile", face.value] {
        let visible = content(query, showKaomoji: true)
        let hidden = content(query, showKaomoji: false)
        #expect(visible.navigationLayout.firstKaomoji != nil)
        #expect(hidden.navigationLayout.firstKaomoji == nil)
        #expect(!hidden.categories.contains { $0.id == "kaomoji" })
        #expect(!hidden.sections.contains { $0.id.hasPrefix("kaomoji") })
        #expect(
          hidden.navigationLayout.items
            == visible.navigationLayout.items.filter {
              !$0.selection.isKaomoji
            })
      }
      let restored = content("", showKaomoji: true)
      #expect(restored.navigationLayout.firstKaomoji?.id == "favorites:\(face.id)")
      #expect(restored.source(for: "recent:\(face.id)") == .recents)
      #expect(restored.sections.prefix(2).flatMap(\.items).map(\.selection) == [emoji, emoji])
    }
  }

  @Test func hidingKaomojiKeepsExplicitFaceQueriesOffline() throws {
    let search = try installedSearch()
    try withStore { store in
      func hidden(_ query: String) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: store, showKaomoji: false,
          enabledSearchProviders: [.openAI])
      }
      for query in [#"¯\_(ツ)_/¯"#, "kaomoji", "ASCII smile", ":)"] {
        let content = hidden(query)
        #expect(content.providersToRequest.isEmpty)
        #expect(content.navigationLayout.firstKaomoji == nil)
      }
      #expect(hidden("shrug").providersToRequest == [.openAI])
    }
  }

  @Test func removingTheSelectedSavedFaceKeepsNavigationInKaomoji() throws {
    let search = try installedSearch()
    try withStore { store in
      let face = EmojiSelection(kaomoji: "ಠ_ಠ")
      let other = EmojiSelection(kaomoji: "(⌐■_■)")
      func layout() -> MojiMojiNavigationLayout {
        MojiMojiContent(query: "", searchStore: search, usageStore: store).navigationLayout
      }
      store.record(face)
      store.toggleFavorite(face)
      store.toggleFavorite(other)
      var navigation = MojiMojiNavigationState()
      let favorite = try #require(layout().firstKaomoji)
      navigation.selectItemID(favorite.id)
      store.toggleFavorite(favorite.selection)
      let remaining = layout()
      navigation.clampSelection(in: remaining)
      let last = try #require(remaining.firstKaomoji)
      #expect(navigation.selectedItemID == last.id)
      store.toggleFavorite(last.selection)
      let recent = layout()
      navigation.clampSelection(in: recent)
      #expect(navigation.selectedItemID == "recent:\(face.id)")
      store.removeRecent(face)
      let catalog = layout()
      navigation.clampSelection(in: catalog)
      #expect(navigation.selectedItemID == catalog.firstKaomoji?.id)
    }
  }

  @Test func textFacesUseOrdinarySearchAndExplicitSearchStaysLocal() throws {
    let search = try installedSearch()
    try withStore { store in
      func searchFor(_ term: String) -> MojiMojiContent {
        MojiMojiContent(
          query: term, searchStore: search, usageStore: store,
          enabledSearchProviders: [.openAI])
      }
      let shrug = #"¯\_(ツ)_/¯"#
      for term in ["shrug", shrug, ":)"] {
        let result = searchFor(term)
        let layout = result.navigationLayout
        let first = try #require(layout.firstLocalItem)
        let face = try #require(layout.firstKaomoji)
        #expect(first.familyBase != nil)
        #expect(face.selection.value == (term == ":)" ? term : shrug))
        #expect(result.sections.last?.title == "Kaomoji")
        #expect(result.providersToRequest == (term == "shrug" ? [.openAI] : []))
        #expect(
          layout.items.drop(while: { !$0.selection.isKaomoji })
            .allSatisfy { $0.selection.isKaomoji })
        var navigation = MojiMojiNavigationState()
        navigation.update(for: result, newQuery: true, navigating: false)
        #expect(navigation.submit(in: result, navigating: false) == first.selection)
        navigation.selectItemID(face.id)
        #expect(navigation.submit(in: result, navigating: true) == face.selection)
      }
      let table = searchFor("(╯°□°）╯︵ ┻━┻")
      #expect(table.navigationLayout.firstItem?.selection.value == "😤")
      #expect(table.navigationLayout.firstKaomoji?.selection.value == "(╯°□°）╯︵ ┻━┻")
      let literal = "(づ◡﹏◡)づ(˘̩╭╮˘̩)"
      let standalone = searchFor(literal)
      #expect(standalone.providersToRequest.isEmpty)
      #expect(standalone.sections.map(\.title) == [""])
      #expect(standalone.navigationLayout.firstItem?.selection == EmojiSelection(kaomoji: literal))
      let catalog = try #require(search.kaomoji)
      let all = searchFor("kaomoji")
      #expect(all.providersToRequest.isEmpty)
      #expect(all.sections.suffix(catalog.sections.count).map(\.id) == catalog.sections.map(\.id))
      #expect(all.navigationLayout.firstKaomoji?.selection.value == shrug)
    }
  }

  @Test func dictionarySearchFindsSymbolsEvenWithoutNativeCategories() throws {
    let catalog = EmojiBrowserCatalog(loadNativeCategories: { [] }, loadSymbols: { [] })
    let search = try installedSearch(catalog: catalog)
    try withStore { usage in
      func symbols(_ query: String) -> [String] {
        let result = MojiMojiContent(query: query, searchStore: search, usageStore: usage)
        return result.navigationLayout.items.map(\.selection).filter(\.isSymbol).map(\.value)
      }
      #expect(symbols("cat").isEmpty)
      #expect(symbols("hi").isEmpty)
      #expect(symbols("star").contains("☆"))
      #expect(symbols("command").contains("⌘"))
      #expect(symbols("of interest").contains("⌘"))
      #expect(symbols("mult").contains("✕"))
      #expect(symbols("✕").contains("✕"))
    }
  }

  @Test func symbolsKeepTheirTextPresentationAndIdentityAcrossSearchBrowseAndFavorites() throws {
    let values = ["☕︎", "©", "⌘", "❤︎"]
    let search = try installedSearch(
      catalog: EmojiBrowserCatalog(loadSymbols: {
        [
          NativeSymbolCategory(
            id: "symbols", title: "Symbols", image: nil,
            entries: values.map(EmojiSelection.init(symbol:)))
        ]
      }))
    try withStore { store in
      func content(_ query: String, page: Int = 0) -> MojiMojiContent {
        MojiMojiContent(
          query: query, searchStore: search, usageStore: store, page: page, defaultSkinTone: .dark,
          enabledSearchProviders: Set(EmojiSearchProvider.allCases))
      }
      let palette = content("", page: 1).navigationLayout.items
      for (query, value) in [("☕︎", "☕︎"), ("©︎", "©"), ("U+2318", "⌘"), ("❤︎", "❤︎")] {
        let result = content(query)
        #expect(result.providersToRequest.isEmpty)
        let item = try #require(result.navigationLayout.items.first)
        let original = try #require(palette.first { $0.selection.value == value })
        #expect(item.selection == original.selection)
        #expect(item.accessibilityLabel == original.accessibilityLabel)
        #expect(item.selection.value == value)
        #expect(item.familyBase == nil)
        #expect(!item.selection.canCopyAsImage)
        #expect(!search.catalog.hasVariants(for: item.selection))
        store.toggleFavorite(item.selection)
        #expect(store.favorites.contains(original.selection))
      }
      let coffee = content("coffee").navigationLayout.items.map(\.selection)
      #expect(coffee.first == EmojiSelection(emoji: "☕"))
      #expect(coffee.contains(EmojiSelection(symbol: "☕︎")))
    }
  }

  @Test func keyboardSymbolsMatchTheirKeyNamesInEveryLanguage() throws {
    let home = EmojiSelection(symbol: "⇱")
    let end = EmojiSelection(symbol: "⇲")
    let catalog = EmojiBrowserCatalog(
      loadNativeCategories: {
        [NativeEmojiCategory(id: "faces", title: "Faces", image: nil, values: ["😀"])]
      },
      loadSymbols: {
        [NativeSymbolCategory(id: "keys", title: "Keys", image: nil, entries: [home, end])]
      })
    let search = EmojiSearchStore(catalog: catalog)
    for code in AppLanguage.choices {
      let dictionary = try EmojiDictionary(locale: code)
      catalog.install(dictionary)
      for (query, key) in [("Home", home), ("End", end)] {
        let matches = search.results(for: query).matches.filter(\.isSymbol)
        let match = try #require(matches.first { $0.emoji == key.value }, "\(code): \(query)")
        let item = catalog.symbolItem(match.emoji)
        #expect(item.selection == key)
        #expect(item.accessibilityLabel == dictionary.lookupSymbol(key.value)?.name)
        #expect(
          catalog.symbolSections.first?.items
            .contains { $0.accessibilityLabel == item.accessibilityLabel } == true)
      }
    }
  }

  @Test func favoritesAndRecentsNameSymbolsOutsideTheActivePalette() throws {
    try withStore { store in
      let symbol = EmojiSelection(id: "symbol:30fd", value: "ヽ")
      store.record(symbol)
      store.toggleFavorite(symbol)
      let search = try installedSearch(
        catalog: EmojiBrowserCatalog(loadNativeCategories: { [] }, loadSymbols: { [] }))
      let browser = MojiMojiContent(query: "", searchStore: search, usageStore: store)
      for section in ["favorites", "recent"] {
        let item = try #require(browser.sections.first { $0.id == section }?.items.first)
        #expect(item.selection == symbol)
        #expect(item.accessibilityLabel == "katakana iteration mark")
      }
    }
  }

  @Test func variantsPreserveSuppliedIdentityAndUnequalTones() throws {
    let dictionary = try Self.english.get()
    let catalog = EmojiBrowserCatalog(dictionary: dictionary)
    let base = EmojiSelection(emoji: "🤝")
    let variants = catalog.variants(for: base)
    let unequal = try #require(variants.first { $0.id == "1FAF1-1F3FB-200D-1FAF2-1F3FF" })
    #expect(unequal.value == "🫱🏻‍🫲🏿")
    #expect(variants.first == base)
    #expect(Set(variants.map(\.id)).count == variants.count)
    let expected = dictionary.variants(base.value).filter { EmojiBrowserCatalog.supports($0.emoji) }
    #expect(variants.map(\.value) == expected.map(\.emoji))
    #expect(variants.allSatisfy { catalog.base(for: $0) == base })
    #expect(catalog.variants(for: unequal) == variants)
    let name = try #require(dictionary.lookup(unequal.value)).name
    #expect(catalog.label(for: unequal).contains(name))
  }

  @Test func sameTonesInDifferentSuppliedGenderAlternativesRemainDistinct() throws {
    let catalog = try EmojiBrowserCatalog(dictionary: Self.english.get())
    let people = EmojiSelection(id: "1F9D1-200D-1F91D-200D-1F9D1", value: "🧑‍🤝‍🧑")
    let couple = EmojiSelection(id: "1F46B", value: "👫")
    let first = try #require(catalog.variants(for: people).first { $0.value == "🧑🏻‍🤝‍🧑🏿" })
    let second = try #require(catalog.variants(for: couple).first { $0.value == "👩🏻‍🤝‍👨🏿" })
    #expect(first.id != second.id)
    #expect(catalog.base(for: first) == people)
    #expect(catalog.base(for: second) == couple)
  }

  @Test func familyPreferenceChangesCatalogSelectionButKeepsExactFavoriteAndRecent() throws {
    try withStore { store in
      let search = try installedSearch()
      let catalog = search.catalog
      let original = try #require(catalog.items.first { $0.selection.id == "1F44D" })
      let variant = try #require(
        catalog.variants(for: original.selection).first { $0.value == "👍🏿" })
      store.record(original.selection)
      store.toggleFavorite(original.selection)
      store.setPreferredSelection(variant, for: original.selection)
      let content = MojiMojiContent(query: "", searchStore: search, usageStore: store)
      #expect(content.sections.first { $0.id == "favorites" }?.items.first?.selection.value == "👍")
      #expect(content.sections.first { $0.id == "recent" }?.items.first?.selection.value == "👍")
      let preferred = try #require(content.navigationLayout.items.first { $0.id == original.id })
      #expect(preferred.selection.id == variant.id)
      #expect(preferred.selection.value == variant.value)
      #expect(preferred.familyBase == original.selection)
      store.setPreferredSelection(original.selection, for: original.selection)
      #expect(catalog.preferredItem(original, usageStore: store).selection.value == "👍")
    }
  }

  @Test func displaySectionsAndNavigationShareAllSearchResultsAndImportedPayload() throws {
    try withStore { store in
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
      let data = try #require(bitmap.representation(using: .png, properties: [:]))
      let imported = try store.importImage(
        data: data, typeIdentifier: "public.png", description: "Smiling nebula")
      let search = try installedSearch()
      let content = MojiMojiContent(query: "smiling", searchStore: search, usageStore: store)
      let displayed = content.sections.flatMap(\.items)
      #expect(content.navigationLayout.items == displayed)
      #expect(displayed.contains { $0.familyBase != nil })
      #expect(displayed.filter { $0.selection.id == imported.id }.count == 1)
      let item = try #require(displayed.first { $0.selection.id == imported.id })
      #expect(item.selection.asset == imported.asset)
      #expect(item.selection.value == "Smiling nebula")
      var navigation = MojiMojiNavigationState()
      navigation.selectItemID(item.id)
      #expect(navigation.resolvedSelection(in: content.navigationLayout)?.asset == imported.asset)
      store.toggleFavorite(imported)
      store.record(imported)
      let browse = MojiMojiContent(query: "", searchStore: search, usageStore: store)
      #expect(browse.navigationLayout.items == browse.sections.flatMap(\.items))
      #expect(browse.sections.prefix(3).map(\.id) == ["favorites", "recent", "imported"])
      #expect(
        Set(browse.navigationLayout.items.map(\.id)).count == browse.navigationLayout.items.count)
    }
  }

  @Test func unsupportedSequencesSymbolsAndRichContentNeverOfferVariants() throws {
    let catalog = try EmojiBrowserCatalog(dictionary: Self.english.get())
    #expect(!EmojiBrowserCatalog.supports("\u{10FFFF}"))
    #expect(!EmojiBrowserCatalog.supports("👍🏻👍🏿"))
    let asset = EmojiAssetReference(
      kind: .image, identifier: "custom", typeIdentifier: "public.png")
    for item in [
      EmojiSelection(emoji: "\u{10FFFF}"),
      EmojiSelection(emoji: "👍🏻👍🏿"),
      EmojiSelection(id: "symbol:270c", value: "✌︎"),
      EmojiSelection(id: "custom", value: "👍", asset: asset)
    ] {
      #expect(catalog.base(for: item) == nil)
      #expect(!catalog.hasVariants(for: item))
      #expect(catalog.variants(for: item).isEmpty)
    }
  }
}

private func withStore(_ operation: (EmojiUsageStore) throws -> Void) throws {
  let suite = "MojiMojiContentTests.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
  defer {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
  }
  try operation(EmojiUsageStore(defaults: defaults, libraryDirectory: directory))
}
