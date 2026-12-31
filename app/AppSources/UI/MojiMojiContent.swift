import EmojiDictionary
import Foundation

enum PickerSource: Equatable, Sendable {
  case other, favorites, recents
  case cloud(exclusive: Bool?)
}

final class MojiMojiContent {
  nonisolated struct Section: Identifiable, Sendable {
    let id: String
    let title: String
    let items: [MojiMojiItem]
    let cloudProvider: EmojiSearchProvider?
    let isLoading: Bool
    let isPending: Bool
    let kaomojiRows: [[ClosedRange<CGFloat>]]

    init(
      id: String, title: String, items: [MojiMojiItem],
      cloudProvider: EmojiSearchProvider? = nil, isLoading: Bool = false, isPending: Bool = false
    ) {
      self.id = id
      self.title = title
      self.items = items
      self.cloudProvider = cloudProvider
      self.isLoading = isLoading
      self.isPending = isPending
      kaomojiRows =
        items.first?.selection.isKaomoji == true ? KaomojiLayout.rows(for: items) : []
    }
  }

  struct Category: Identifiable {
    let id: String
    let title: String
    let symbolName: String
    let firstItemID: String?

    func opensEmptyLibrary(in store: EmojiUsageStore) -> Bool {
      guard id == "imported" || id == "genmoji", firstItemID == nil,
        !store.importing, !store.isRefreshing, !store.needsLibraryRecovery
      else { return false }
      return !store.importedSelections.contains { store.isGenmoji($0) == (id == "genmoji") }
    }
  }

  let sections: [Section]
  let categories: [Category]
  private(set) var isPreparing = false
  private(set) var providersToRequest: Set<EmojiSearchProvider> = []
  private var completedDictionary: EmojiDictionary?

  private(set) lazy var navigationLayout = MojiMojiNavigationLayout(
    sections: sections, columnCount: EmojiPickerMetrics.columnCount)

  func source(for selection: EmojiSelection, in section: Section) -> PickerSource {
    if section.cloudProvider != nil {
      guard let base = completedDictionary?.lookup(selection.value)?.base else {
        return .cloud(exclusive: nil)
      }
      let local = sections.first { $0.cloudProvider == nil }
      let alsoLocal = local?.items.contains { $0.familyBase?.value == base } ?? false
      return .cloud(exclusive: !alsoLocal)
    }
    switch section.id {
    case "favorites", "kaomoji:favorites": return .favorites
    case "recent", "kaomoji:recent": return .recents
    default: return .other
    }
  }

  func source(for itemID: String?) -> PickerSource {
    guard let itemID else { return .other }
    for section in sections {
      if let item = section.items.first(where: { $0.id == itemID }) {
        return source(for: item.selection, in: section)
      }
    }
    return .other
  }

  final class Cache {
    struct Key: Equatable {
      let query: String
      let page: Int
      let indexRevision: UInt
      let preparing: Bool
      let libraryRevision: UInt
      let providers: Set<EmojiSearchProvider>
      let responses: [EmojiSearchProviderResult]
    }

    private var last: (key: Key, content: MojiMojiContent)?

    func snapshot(for key: Key, make: () -> MojiMojiContent) -> MojiMojiContent {
      if let last, last.key == key { return last.content }
      let content = make()
      last = (key, content)
      return content
    }

    func clear() { last = nil }
  }

  init(
    query: String, searchStore: EmojiSearchStore, usageStore: EmojiUsageStore,
    page: Int = 0, allowsRichContent: Bool = true, defaultSkinTone: DefaultSkinTone = .yellow,
    practice: Bool = false, enabledSearchProviders: Set<EmojiSearchProvider> = [],
    providerResults: [EmojiSearchProviderResult] = []
  ) {
    let catalog = searchStore.catalog
    let kaomoji = page == 0 && !practice ? searchStore.kaomoji : nil
    let recents =
      page == 0 ? usageStore.suggestions(allowsRichContent: allowsRichContent).map(\.selection) : []
    categories = Self.categories(
      catalog: catalog, usageStore: usageStore, page: page, allowsRichContent: allowsRichContent,
      firstRecent: recents.first, kaomoji: kaomoji)
    guard let query = EmojiSearchQuery.normalized(query) else {
      sections = []
      return
    }
    if !query.isEmpty {
      let response = searchStore.results(for: query)
      isPreparing = response.isPending
      if response.isComplete { completedDictionary = searchStore.dictionary }
      let hits = response.matches.prefix { !$0.isSymbol }
      let literal = hits.first?.kind == "emoji" || response.matches.first?.kind == "textSymbol"
      let hasWholeMatch = hits.contains { $0.via == nil }
      let faces = isPreparing ? nil : kaomoji?.dictionary.search(query, prefix: !hasWholeMatch)
      let canClassifyFaces = kaomoji != nil && searchStore.dictionary != nil
      let localOnly =
        practice || literal || faces?.isExplicit == true
        || (searchStore.kaomojiEnabled && (!canClassifyFaces || hits.first?.kind == "emoticon"))
      if !isPreparing && !localOnly { providersToRequest = enabledSearchProviders }

      func item(
        _ glyph: String, base: String, name: String, source: String, exact: Bool
      ) -> MojiMojiItem {
        let selection = EmojiSelection(emoji: glyph)
        let item = MojiMojiItem(
          id: "\(source):\(selection.id)", selection: selection,
          accessibilityLabel: "\(name) \(glyph)",
          familyBase: EmojiSelection(emoji: base))
        if exact || glyph != base { return item }
        return catalog.preferredItem(item, usageStore: usageStore, defaultSkinTone: defaultSkinTone)
      }

      func cloudSection(_ provider: EmojiSearchProvider) -> Section? {
        let result = providerResults.first { $0.provider == provider }
        guard result?.issue == nil else { return nil }
        let source = "provider:\(provider.rawValue)"
        var seen = Set<String>()
        let items = (result?.matches ?? [])
          .compactMap { match -> MojiMojiItem? in
            guard !match.isSymbol, let entry = searchStore.dictionary?.lookup(match.value),
              !entry.isSymbol,
              entry.group != "Component", seen.insert(entry.base).inserted,
              EmojiBrowserCatalog.supports(entry.emoji)
            else { return nil }
            return item(
              entry.emoji, base: entry.base, name: entry.name, source: source, exact: false)
          }
        let pending = result?.isPending ?? true
        guard !items.isEmpty || pending || result?.isLoading == true else { return nil }
        return Section(
          id: source, title: provider.sourceName, items: items, cloudProvider: provider,
          isLoading: items.isEmpty, isPending: items.isEmpty && pending)
      }

      var searchSections =
        localOnly
        ? []
        : EmojiSearchProvider.allCases
          .filter(enabledSearchProviders.contains).compactMap(cloudSection)
      var local = hits.map { hit in
        let name = searchStore.dictionary?.lookup(hit.emoji)?.name ?? hit.name
        return item(hit.emoji, base: hit.base, name: name, source: "search", exact: literal)
      }
      if !practice && !literal && allowsRichContent {
        let saved = Self.savedItems(
          query, usageStore: usageStore,
          hasHits: !hits.isEmpty, hasWholeMatch: hasWholeMatch)
        local.insert(contentsOf: saved, at: hits.prefix { $0.via == nil }.count)
      }
      if !practice {
        local.append(
          contentsOf: response.matches.dropFirst(hits.count).map { catalog.symbolItem($0.emoji) })
      }
      if !local.isEmpty {
        let title = searchSections.isEmpty ? "" : localized("Emoji")
        searchSections.append(Section(id: "search", title: title, items: local))
      }
      if let faces, let kaomoji, !faces.entries.isEmpty {
        if faces.isCatalog {
          searchSections += Self.kaomojiSections(kaomoji, usageStore: usageStore)
        } else {
          let title = searchSections.isEmpty ? "" : kaomoji.sections.first?.title ?? ""
          searchSections.append(
            Section(
              id: "kaomoji", title: title,
              items: faces.entries.compactMap { kaomoji.item(for: $0.text) }))
        }
      }
      sections = searchSections
      return
    }
    let catalogSections = (page == 1 ? catalog.symbolSections : catalog.sections)
      .map { section in
        Section(
          id: section.id, title: localized(section.title),
          items: section.items.map {
            catalog.preferredItem($0, usageStore: usageStore, defaultSkinTone: defaultSkinTone)
          })
      }
    if page == 1 || practice {
      sections = catalogSections
      return
    }
    var sections: [Section] = []
    func append(_ id: String, _ title: String, _ selections: [EmojiSelection]) {
      guard !selections.isEmpty else { return }
      sections.append(
        Section(
          id: id, title: title,
          items: selections.map { selection in
            MojiMojiItem(
              id: "\(id):\(selection.id)", selection: selection,
              accessibilityLabel: catalog.name(for: selection))
          }))
    }
    append(
      "favorites", localized("Favorites"),
      usageStore.favorites.filter { allowsRichContent || $0.asset == nil })
    append("recent", localized(.pickerRecentSectionTitle), recents)
    let imports = allowsRichContent ? usageStore.availableImports : []
    append(
      "imported", localized("Stickers"),
      imports.filter { !usageStore.isGenmoji($0) }
    )
    append(
      "genmoji", localized("Genmoji"),
      imports.filter(usageStore.isGenmoji))
    sections += catalogSections
    if let kaomoji {
      sections += Self.kaomojiSections(kaomoji, usageStore: usageStore)
    }
    self.sections = sections
  }

  private static func kaomojiSections(
    _ catalog: KaomojiCatalog, usageStore: EmojiUsageStore
  )
    -> [Section]
  {
    var sections: [Section] = []
    func saved(_ id: String, _ title: LocalizedStringResource, _ selections: [EmojiSelection]) {
      guard !selections.isEmpty else { return }
      let items = selections.map { selection in
        let face = catalog.item(for: selection.value)
        return MojiMojiItem(
          id: "\(id):\(selection.id)", selection: selection,
          accessibilityLabel: face?.accessibilityLabel ?? selection.value)
      }
      sections.append(Section(id: "kaomoji:\(id)", title: localized(title), items: items))
    }
    saved("favorites", "Favorite Kaomoji", usageStore.kaomojiFavorites)
    saved("recent", "Recent Kaomoji", usageStore.kaomojiSuggestions().map(\.selection))
    sections += catalog.sections
    return sections
  }

  private static func savedItems(
    _ query: String, usageStore: EmojiUsageStore, hasHits: Bool, hasWholeMatch: Bool
  ) -> [MojiMojiItem] {
    let term = PickerText.normalized(query)
    let words = PickerText.words(term)
    let matchBoundaries =
      hasHits && !words.isEmpty
      && words.utf8.allSatisfy {
        (97...122).contains($0) || $0 == 32
      }
    let phrase = hasWholeMatch ? " \(words) " : " \(words)"
    return usageStore.matchingImports(term)
      .compactMap { selection in
        if matchBoundaries && !" \(PickerText.words(selection.value)) ".contains(phrase) {
          return nil
        }
        return MojiMojiItem(
          id: "search:\(selection.id)", selection: selection, accessibilityLabel: selection.value)
      }
  }

  private static func categories(
    catalog: EmojiBrowserCatalog, usageStore: EmojiUsageStore, page: Int, allowsRichContent: Bool,
    firstRecent: EmojiSelection?, kaomoji: KaomojiCatalog?
  ) -> [Category] {
    let catalogCategories = (page == 1 ? catalog.symbolSections : catalog.sections)
      .map {
        Category(
          id: $0.id, title: localized($0.title), symbolName: $0.symbolName,
          firstItemID: $0.items.first?.id)
      }
    guard page == 0 else { return catalogCategories }
    let imported = allowsRichContent ? usageStore.availableImports : []
    let stickers = imported.first { !usageStore.isGenmoji($0) }
    let genmoji = imported.first(where: usageStore.isGenmoji)
    var categories: [Category] = []
    if allowsRichContent {
      categories.append(
        Category(
          id: "imported", title: localized("Stickers"),
          symbolName: "face.smiling.inverse", firstItemID: stickers.map { "imported:\($0.id)" }))
      categories.append(
        Category(
          id: "genmoji", title: localized("Genmoji"),
          symbolName: "apple.intelligence", firstItemID: genmoji.map { "genmoji:\($0.id)" }))
    }
    categories.append(
      Category(
        id: "recent", title: localized(.pickerRecentSectionTitle),
        symbolName: "clock", firstItemID: firstRecent.map { "recent:\($0.id)" }))
    categories += catalogCategories
    if let kaomoji, let first = kaomoji.sections.first {
      categories.append(
        Category(
          id: "kaomoji", title: first.title, symbolName: kaomoji.dictionary.catalogSymbol,
          firstItemID: first.items.first?.id))
    }
    return categories
  }
}
