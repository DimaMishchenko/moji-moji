import Foundation

final class MojiMojiContent {
  struct Section: Identifiable {
    let id: String
    let title: String
    let items: [MojiMojiItem]
    var cloudProvider: EmojiSearchProvider?
    var isLoading = false
    var isPending = false
  }

  struct Category: Identifiable {
    let id: String
    let title: String
    let symbolName: String
    let firstItemID: String?
  }

  let sections: [Section]
  let categories: [Category]
  private(set) var hasLeadingMatch = false

  private(set) lazy var navigationLayout = MojiMojiNavigationLayout(
    sections: sections, columnCount: EmojiPickerMetrics.columnCount)

  /// Each picker owns one snapshot. Arrow keys, submission and drawing consume the
  /// same items until the query, source results, page or underlying data changes.
  final class Cache {
    struct Key: Equatable {
      let query: String
      let page: Int
      let indexRevision: UInt
      let preparing: Bool
      let catalogRevision: UInt
      let libraryRevision: UInt
      let localeIdentifier: String
      let providers: Set<EmojiSearchProvider>
      let responses: [EmojiSearchProviderResult]
    }

    private var last: (key: Key, content: MojiMojiContent)?

    func snapshot(for key: Key, make: () -> MojiMojiContent) -> MojiMojiContent {
      if let last, last.key == key {
        return last.content
      }
      let content = make()
      last = (key, content)
      return content
    }

    func clear() { last = nil }
  }

  init(
    query: String, searchStore: EmojiSearchStore, usageStore: EmojiUsageStore,
    catalog: EmojiBrowserCatalog = .shared, page: Int = 0, allowsRichContent: Bool = true,
    defaultSkinTone: DefaultSkinTone = .yellow,
    enabledSearchProviders: Set<EmojiSearchProvider> = [],
    providerResults: [EmojiSearchProviderResult] = []
  ) {
    categories = Self.categories(
      catalog: catalog, usageStore: usageStore, page: page, allowsRichContent: allowsRichContent)
    guard let query = EmojiSearchQuery.normalized(query) else {
      sections = []
      return
    }
    if !query.isEmpty {
      let keywords = searchStore.lookup(query)
      let imported: [MojiMojiItem]
      if allowsRichContent {
        let term = EmojiSearchNormalization.normalize(query)
        let matchWordBoundaries =
          !keywords.strong.isEmpty && term.utf8.allSatisfy { (97...122).contains($0) || $0 == 32 }
        let wordQuery = keywords.isWordPrefix ? " \(term)" : " \(term) "
        imported = usageStore.matchingImports(term)
          .compactMap { selection in
            let title = EmojiSearchNormalization.normalize(selection.value)
            if matchWordBoundaries && title != term {
              let words = EmojiSearchNormalization.tokens(inNormalized: title)
                .joined(separator: " ")
              guard " \(words) ".contains(wordQuery) else { return nil }
            }
            return MojiMojiItem(
              id: "search:\(selection.id)", selection: selection,
              accessibilityLabel: selection.value)
          }
      } else {
        imported = []
      }
      let cloud =
        keywords.literal == nil
        ? EmojiSearchProvider.allCases.filter(enabledSearchProviders.contains) : []
      let hasStrongKeywords = !keywords.strong.isEmpty
      hasLeadingMatch = hasStrongKeywords || !imported.isEmpty

      func item(for result: EmojiSearchResult) -> MojiMojiItem {
        var item = MojiMojiItem.searchResult(result)
        item.familyBase = catalog.base(for: item.selection)
        if result.id == keywords.literal?.id {
          guard item.familyBase != nil else { return item }
          return MojiMojiItem(
            id: item.id, selection: item.selection,
            accessibilityLabel: catalog.label(for: item.selection), familyBase: item.familyBase)
        }
        return catalog.preferredItem(
          item, usageStore: usageStore, defaultSkinTone: defaultSkinTone)
      }

      func cloudSection(_ provider: EmojiSearchProvider) -> Section? {
        let result = providerResults.first { $0.provider == provider }
        guard result?.issue == nil else { return nil }
        var seenFamilies = Set<String>()
        var seenSelections = Set<String>()
        let items = (result?.matches ?? [])
          .compactMap { match -> MojiMojiItem? in
            guard let found = searchStore.result(id: match.id) else { return nil }
            let hit = item(for: found)
            guard seenFamilies.insert(hit.familyBase?.id ?? found.id).inserted,
              seenSelections.insert(hit.selection.id).inserted
            else { return nil }
            return MojiMojiItem(
              id: "provider:\(provider.rawValue):\(hit.id)", selection: hit.selection,
              accessibilityLabel: hit.accessibilityLabel, familyBase: hit.familyBase)
          }
        let pending = result?.isPending ?? true
        let waitingForIndex = searchStore.isPreparing && result?.matches.isEmpty == false
        guard !items.isEmpty || pending || result?.isLoading == true || waitingForIndex else {
          return nil
        }
        return Section(
          id: "provider:\(provider.rawValue)", title: provider.sourceName,
          items: items, cloudProvider: provider, isLoading: items.isEmpty,
          isPending: items.isEmpty && pending)
      }

      var searchSections = cloud.compactMap(cloudSection)
      var local = keywords.all.map(item(for:))
      if !imported.isEmpty {
        local.insert(contentsOf: imported, at: min(keywords.exact.count, local.count))
      }
      if keywords.literal == nil {
        local.append(
          contentsOf: catalog.symbols(
            matching: query, hasStrongKeywords: hasStrongKeywords && !keywords.isWordPrefix))
      }
      if !local.isEmpty || searchStore.isResolvingLanguage {
        let title = searchSections.isEmpty ? "" : String(localized: "Local")
        searchSections.append(
          Section(id: "search", title: title, items: local, isLoading: local.isEmpty))
      }
      sections = searchSections
      return
    }
    let catalogSections = (page == 1 ? catalog.symbolSections : catalog.sections)
      .map { section in
        Section(
          id: section.id, title: String(localized: section.title),
          items: section.items.map {
            catalog.preferredItem($0, usageStore: usageStore, defaultSkinTone: defaultSkinTone)
          })
      }
    if page == 1 {
      sections = catalogSections
      return
    }
    var sections: [Section] = []
    func append(_ id: String, _ title: String, _ selections: [EmojiSelection]) {
      let selections = selections.filter { allowsRichContent || $0.asset == nil }
      guard !selections.isEmpty else { return }
      sections.append(
        Section(
          id: id, title: title,
          items: selections.map {
            MojiMojiItem(id: "\(id):\($0.id)", selection: $0, accessibilityLabel: $0.value)
          }))
    }
    append("favorites", String(localized: "Favorites"), usageStore.favorites)
    append(
      "recent", String(localized: .pickerRecentSectionTitle),
      usageStore.suggestions().map(\.selection))
    let imports = allowsRichContent ? usageStore.availableImports : []
    append(
      "imported", String(localized: "Stickers"),
      imports.filter { !usageStore.isGenmoji($0) }
    )
    append(
      "genmoji", String(localized: "Genmoji"),
      imports.filter(usageStore.isGenmoji))
    sections += catalogSections
    self.sections = sections
  }

  private static func categories(
    catalog: EmojiBrowserCatalog, usageStore: EmojiUsageStore, page: Int, allowsRichContent: Bool
  ) -> [Category] {
    let catalogCategories = (page == 1 ? catalog.symbolSections : catalog.sections)
      .map {
        Category(
          id: $0.id, title: String(localized: $0.title), symbolName: $0.symbolName,
          firstItemID: $0.items.first?.id)
      }
    guard page == 0 else { return catalogCategories }
    let imported = allowsRichContent ? usageStore.availableImports : []
    let stickers = imported.first { !usageStore.isGenmoji($0) }
    let genmoji = imported.first(where: usageStore.isGenmoji)
    let recent = usageStore.suggestions().first { allowsRichContent || $0.selection.asset == nil }?
      .selection
    var categories: [Category] = []
    if allowsRichContent {
      categories.append(
        Category(
          id: "imported", title: String(localized: "Stickers"),
          symbolName: "face.smiling.inverse", firstItemID: stickers.map { "imported:\($0.id)" }))
      categories.append(
        Category(
          id: "genmoji", title: String(localized: "Genmoji"),
          symbolName: "apple.intelligence", firstItemID: genmoji.map { "genmoji:\($0.id)" }))
    }
    categories.append(
      Category(
        id: "recent", title: String(localized: .pickerRecentSectionTitle),
        symbolName: "clock", firstItemID: recent.map { "recent:\($0.id)" }))
    return categories + catalogCategories
  }
}
