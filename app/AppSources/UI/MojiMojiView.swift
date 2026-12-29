import AppKit
import Carbon.HIToolbox
import DesignSystem
import SwiftUI

typealias PickerCopyAction = (EmojiSelection, EmojiCopyFormat, PickerSource) -> Void

struct MojiMojiView: View {
  let contentWidth: CGFloat
  let settings: AppSettings
  let updater: AppUpdater?
  let searchStore: EmojiSearchStore
  let usageStore: EmojiUsageStore
  let onSelectEmoji: (EmojiSelection, PickerSource) -> Void
  let onCreateGenmoji: (String) -> Void
  let creation: NativeGenmoji.Availability
  let defaultSkinTone: DefaultSkinTone
  let allowsRichContent: Bool
  let onClose: () -> Void
  let onCopySelection: PickerCopyAction?
  let onCloudShown: (() -> Void)?
  let onOpenSettings: ((MojiMojiSettingsView.Page, EmojiSearchSettingsDestination?) -> Void)?
  let prefilled: Bool

  @State private var query = ""
  @FocusState private var isGridFocused: Bool
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.mojiMojiPresentation) private var presentation
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.practiceHighlight) private var practiceHighlight
  @Environment(\.locale) private var locale
  let enabledSearchProviders: Set<EmojiSearchProvider>
  private let searchModels: [EmojiAsyncSearchModel]
  @State private var route: EmojiSearchRoute
  @State private var showsIntelligenceSetup = false
  @State private var showsCloudRecommendation = false
  @State private var retriedResources = false
  private var eligibleProviders: Set<EmojiSearchProvider> {
    var providers = route.providers
    for source in searchModels where source.invalidated { providers.remove(source.provider) }
    return providers
  }
  @State private var searchRevision = 0
  @State private var gridNavigationActive = false
  @State private var symbols: SymbolsPage?
  @State private var variantRequestID: String?
  @State private var navigation = MojiMojiNavigationState()
  @State private var contentCache = MojiMojiContent.Cache()

  init(
    contentWidth: CGFloat,
    settings: AppSettings,
    updater: AppUpdater? = nil,
    searchStore: EmojiSearchStore,
    usageStore: EmojiUsageStore,
    onSelectEmoji: @escaping (EmojiSelection, PickerSource) -> Void,
    onCreateGenmoji: @escaping (String) -> Void,
    onClose: @escaping () -> Void,
    initialQuery: String = "",
    allowsRichContent: Bool = true,
    defaultSkinTone: DefaultSkinTone = .yellow,
    onCopySelection: PickerCopyAction? = nil,
    searchModels: [EmojiAsyncSearchModel] = [],
    onOpenSettings: ((MojiMojiSettingsView.Page, EmojiSearchSettingsDestination?) -> Void)?,
    onCloudShown: (() -> Void)? = nil
  ) {
    let initialQuery = EmojiSearchQuery.limited(initialQuery)
    self.settings = settings
    self.updater = updater
    self.creation = allowsRichContent ? NativeGenmoji.availability : .unavailable
    self.defaultSkinTone = defaultSkinTone
    self.allowsRichContent = allowsRichContent
    self.contentWidth = contentWidth
    self.searchStore = searchStore
    self.usageStore = usageStore
    self.onSelectEmoji = onSelectEmoji
    self.onCreateGenmoji = onCreateGenmoji
    self.onClose = onClose
    self.onCopySelection = onCopySelection
    self.onCloudShown = onCloudShown
    self._query = State(initialValue: initialQuery)
    self.prefilled = !initialQuery.isEmpty
    self.enabledSearchProviders = Set(searchModels.map(\.provider))
    self.searchModels = searchModels
    self.onOpenSettings = onOpenSettings
    self._route = State(
      initialValue: EmojiSearchRoute(
        enabled: enabledSearchProviders, query: initialQuery))
  }

  var body: some View {
    let results = providerResults
    let home = content(for: results)
    let content = symbols?.content ?? home
    let hasMatches = content.sections.contains { !$0.items.isEmpty }
    let feedback = PickerSearchFeedback(
      results: symbols == nil ? results : [], hasMatches: hasMatches,
      preparing: content.isPreparing,
      prefilled: prefilled)
    let hints = hints(for: feedback, hasMatches: hasMatches)
    let canOffer =
      onOpenSettings != nil && feedback.canRecommend && !needsReload && !showsIntelligenceSetup
      && usageStore.failedDeletion == nil && !displayQuery.isEmpty

    ZStack(alignment: .top) {
      ZStack {
        browser(home, showingSymbols: false, hints: hints)
          .opacity(symbols == nil ? 1 : 0)
          .disabled(symbols != nil)
          .allowsHitTesting(symbols == nil)
          .accessibilityHidden(symbols != nil)
        if let symbols {
          browser(symbols.content, showingSymbols: true, hints: hints)
        }
      }
      .focusable()
      .focusEffectDisabled()
      .focused($isGridFocused)
      .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
        guard isGridFocused else { return .ignored }
        return handleGridArrow(press)
      }
      .onKeyPress(keys: [.space]) { press in
        guard Self.handlesArrowModifiers(press.modifiers), isGridFocused, !isComposing else {
          return .ignored
        }
        return requestVariants()
      }
      .onKeyPress(keys: [.return]) { press in
        guard Self.handlesArrowModifiers(press.modifiers), isGridFocused else { return .ignored }
        submit()
        return .handled
      }
      .onKeyPress(.escape) { escape() }
      .padding(.top, EmojiPickerMetrics.topBarHeight)
      .frame(height: EmojiPickerMetrics.expandedHeight)

      if content.isPreparing && !hasMatches {
        ProgressView("Searching…")
          .controlSize(.small)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .allowsHitTesting(false)
      }
      topBar
    }
    .frame(
      width: contentWidth,
      height: EmojiPickerMetrics.expandedHeight,
      alignment: .top
    )
    .onChange(of: needsReload, initial: true) { _, failed in
      guard failed, !retriedResources else { return }
      retriedResources = true
      searchStore.reload()
    }
    .task(
      id: LocalInput(
        query: query, preparing: searchStore.isPreparing, hasKaomoji: searchStore.kaomoji != nil)
    ) {
      await searchStore.prepareResults(for: query)
    }
    .task(id: canOffer ? searchRevision : nil) {
      showsCloudRecommendation = false
      if canOffer { await offerRecommendation() }
    }
    .onChange(of: results) { _, answers in
      for answer in answers
      where !answer.isPending && !answer.isLoading && answer.issue == nil {
        settings.pickerHints.clearRepairs(for: answer.provider)
      }
    }
    .onChange(of: isGridFocused) { _, focused in
      guard focused else { return }
      if !displayQuery.isEmpty, let presentation, let event = NSApp.currentEvent,
        event.type == .leftMouseDown || event.type == .leftMouseUp
      {
        presentation.restoreSearchFocus()
      } else {
        gridNavigationActive = true
      }
    }
    .onChange(of: ObjectIdentifier(content), initial: true) { _, _ in
      navigation.update(for: content, newQuery: false, navigating: gridNavigationActive)
      PickerPerformance.mark("ResultsPublished")
      if let selection = navigation.takePendingSelection(in: content), !isComposing,
        searchStore.loadError == nil
      {
        PickerPerformance.mark("Submit")
        onSelectEmoji(selection, .other)
      }
    }
    .task(
      id: home.providersToRequest.isEmpty
        ? nil
        : SearchInput(
          query: query, localeIdentifier: locale.identifier, searchRevision: searchRevision)
    ) {
      let query = query
      let localeIdentifier = locale.identifier
      let eligible = home.providersToRequest
      guard !eligible.isEmpty, !Task.isCancelled else { return }
      let route = route
      await withTaskGroup(of: Void.self) { group in
        for model in searchModels {
          if eligible.contains(model.provider) {
            group.addTask { @MainActor in
              guard !Task.isCancelled, self.query == query, locale.identifier == localeIdentifier
              else { return }
              await model.request(query: query, localeIdentifier: localeIdentifier, route: route)
            }
          } else {
            model.cancel()
          }
        }
      }
    }
    .onDisappear {
      navigation = MojiMojiNavigationState()
      symbols = nil
      cancelSearches(clear: true)
      contentCache.clear()
      usageStore.failedDeletion = nil
    }
  }

  private struct SymbolsPage {
    let content: MojiMojiContent
    let homeNavigation: MojiMojiNavigationState
    let followsHomeSelection: Bool
  }

  private var displayQuery: String { symbols == nil ? query : "" }

  private func browser(
    _ content: MojiMojiContent, showingSymbols: Bool, hints: [PickerHint]
  ) -> some View {
    let saved = showingSymbols ? nil : symbols
    let selected = saved?.homeNavigation ?? navigation
    return BrowserView(
      contentWidth: contentWidth,
      horizontalContentInset: EmojiPickerMetrics.gridHorizontalInset,
      usageStore: usageStore,
      searchQuery: showingSymbols ? "" : query,
      selectedItemID: showsSelection || saved != nil
        ? selected.returnTargetID(in: content.navigationLayout) : nil,
      followsSelection: saved?.followsHomeSelection ?? gridNavigationActive,
      onSelectCategory: selectCategory,
      onSelectEmoji: onSelectEmoji,
      onCopySelection: onCopySelection,
      onCloudShown: saved == nil ? onCloudShown : nil,
      content: content,
      footer: PickerFooter(hints: hints, onAction: perform, onDismiss: dismiss),
      showsSymbols: showingSymbols,
      onToggleSymbols: toggleSymbols,
      variantRequestID: $variantRequestID
    )
  }

  private func toggleSymbols() {
    variantRequestID = nil
    if let symbols {
      navigation = symbols.homeNavigation
      gridNavigationActive = symbols.followsHomeSelection
      self.symbols = nil
    } else {
      let content = MojiMojiContent(
        query: "", searchStore: searchStore, usageStore: usageStore, page: 1,
        allowsRichContent: allowsRichContent, defaultSkinTone: defaultSkinTone)
      navigation.cancelPendingSubmission()
      symbols = SymbolsPage(
        content: content, homeNavigation: navigation, followsHomeSelection: gridNavigationActive)
      navigation = MojiMojiNavigationState()
      navigation.resetSelection(in: content.navigationLayout)
      gridNavigationActive = true
    }
    presentation?.restoreSearchFocus()
    announceSelection(in: currentLayout)
  }

  private var showsHeaderClose: Bool {
    presentation?.showsHeaderClose == true
  }

  private var showsSelection: Bool {
    practiceHighlight != .off || gridNavigationActive
      || !displayQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var topBar: some View {
    HStack(spacing: EmojiPickerMetrics.headerControlSpacing) {
      NativeEmojiSearchField(
        text: Binding(get: { displayQuery }, set: updateQuery),
        onFocusSearch: { gridNavigationActive = false }, onKeyDown: handleSearchKey,
        onCopyImage: copySelectedEmojiAsImage
      )
      .controlSize(.large)
      .frame(maxWidth: .infinity)
      .frame(height: EmojiPickerMetrics.searchHeight)
      .glassEffect(.regular.tint(.black.opacity(0.075)), in: Capsule())
      if creation != .unavailable {
        Button {
          if creation == .needsAppleIntelligence {
            showsIntelligenceSetup = true
            presentation?.restoreSearchFocus()
          } else {
            onCreateGenmoji(displayQuery.trimmingCharacters(in: .whitespacesAndNewlines))
          }
        } label: {
          GenmojiButtonArtwork().offset(y: -1)
            .frame(width: EmojiPickerMetrics.actionSize, height: EmojiPickerMetrics.actionSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localized(.pickerGenmojiButtonLabel))
        .help(localized(.pickerGenmojiButtonLabel))
        .background(Color.primary.opacity(0.15), in: Circle())
      }
    }
    .padding(.leading, showsHeaderClose ? EmojiPickerMetrics.headerCloseInset : 0)
    .overlay(alignment: .leading) {
      MojiMojiNativeCloseButton(presentation: presentation)
        .frame(
          width: EmojiPickerMetrics.headerCloseSize,
          height: EmojiPickerMetrics.headerCloseSize
        )
    }
    .animation(
      reduceMotion ? nil : .easeInOut(duration: .ds.motion.quick),
      value: showsHeaderClose
    )
    .padding(.horizontal, EmojiPickerMetrics.searchHorizontalInset)
    .padding(.top, EmojiPickerMetrics.searchTopInset)
    .frame(width: contentWidth, height: EmojiPickerMetrics.topBarHeight, alignment: .topLeading)
    .background(Color.primary.opacity(0.015))
    .overlay(alignment: .top) {
      Color.clear
        .frame(height: EmojiPickerMetrics.searchTopInset)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture().onChanged { _ in presentation?.beginDrag() })
        .accessibilityHidden(true)
    }
    .overlay(alignment: .bottom) {
      Rectangle().fill(Color.primary.opacity(0.08)).frame(height: .ds.stroke.hairline)
    }
  }

  private var needsReload: Bool { searchStore.loadError != nil || searchStore.kaomojiLoadFailed }

  private func hints(for feedback: PickerSearchFeedback, hasMatches: Bool) -> [PickerHint] {
    if usageStore.failedDeletion != nil { return [.retryDeletion] }
    if showsIntelligenceSetup { return [.genmoji] }
    if retriedResources && !searchStore.isPreparing {
      if searchStore.loadError != nil && (!hasMatches || searchStore.dictionary == nil) {
        return [.reload(localized("Couldn’t load emoji"))]
      }
      if searchStore.kaomojiLoadFailed {
        return [.reload(localized("Couldn’t load kaomoji"))]
      }
    }
    guard onOpenSettings != nil else { return [] }
    let repairs = feedback.repairs.filter { settings.pickerHints.isVisible($0) }
    if !repairs.isEmpty { return PickerHint.connectionHints(repairs) }
    if feedback.canRecommend && showsCloudRecommendation { return [.recommendation] }
    if let updater, updater.canCheck, let update = updater.availableUpdate,
      settings.pickerHints.canShowUpdate()
    {
      return [.update(update)]
    }
    return []
  }

  private func offerRecommendation() async {
    guard !query.isEmpty, !isComposing,
      query.lazy.filter(\.isLetter).prefix(3).count == 3,
      settings.canRecommendCloud, settings.pickerHints.canRecommend()
    else { return }
    do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
    guard !Task.isCancelled, !isComposing, settings.canRecommendCloud,
      settings.pickerHints.canRecommend()
    else { return }
    showsCloudRecommendation = true
    settings.pickerHints.didPresentRecommendation()
  }

  private func dismiss(_ hint: PickerHint) {
    switch hint {
    case .update:
      settings.pickerHints.snoozeUpdate()
    case .recommendation:
      settings.pickerHints.snoozeRecommendation()
      showsCloudRecommendation = false
    case .reviewConnections(let repairs):
      settings.pickerHints.snooze(repairs)
    case .repair(let repair):
      settings.pickerHints.snooze([repair])
    case .genmoji:
      showsIntelligenceSetup = false
    case .retryDeletion:
      usageStore.failedDeletion = nil
    case .reload: break
    }
    presentation?.restoreSearchFocus()
  }

  private func perform(_ hint: PickerHint) {
    switch hint {
    case .update:
      guard let updater, updater.canCheck else { return }
      onClose()
      updater.checkForUpdates()
    case .recommendation:
      settings.pickerHints.snoozeRecommendation()
      onOpenSettings?(.search, .cloud)
    case .reviewConnections(let repairs):
      onOpenSettings?(.search, .repairs(repairs))
    case .repair(let repair):
      if repair.action == .retry {
        retry(repair.provider)
        presentation?.restoreSearchFocus()
      } else {
        onOpenSettings?(.search, .repairs([repair]))
      }
    case .genmoji:
      onClose()
      NativeGenmoji.openIntelligenceSettings()
    case .retryDeletion:
      usageStore.retryDeletion()
      presentation?.restoreSearchFocus()
    case .reload:
      searchStore.reload()
      presentation?.restoreSearchFocus()
    }
  }

  private func retry(_ provider: EmojiSearchProvider) {
    guard currentContent.providersToRequest.contains(provider),
      let source = searchModels.first(where: { $0.provider == provider })
    else { return }
    let input = query
    let language = locale.identifier
    let route = route
    Task {
      guard query == input, locale.identifier == language else { return }
      await source.retry(query: input, localeIdentifier: language, route: route)
    }
  }

  private func updateQuery(_ value: String) {
    let value = EmojiSearchQuery.limited(value)
    guard displayQuery != value else { return }
    symbols = nil
    showsIntelligenceSetup = false
    showsCloudRecommendation = false
    usageStore.failedDeletion = nil
    PickerPerformance.mark("Edit")
    searchRevision &+= 1
    let clearing = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    cancelSearches(clear: clearing)
    route = EmojiSearchRoute(enabled: enabledSearchProviders, query: value)
    query = value
    gridNavigationActive = false
    navigation.update(for: currentContent, newQuery: true, navigating: false)
    PickerPerformance.mark("LocalResults")
  }

  private func selectCategory(_ category: MojiMojiContent.Category) -> String? {
    let kaomoji = category.id == "kaomoji"
    if !displayQuery.isEmpty, !kaomoji || currentLayout.firstKaomoji == nil { updateQuery("") }
    let layout = currentLayout
    let itemID = kaomoji ? layout.firstKaomoji?.id : category.firstItemID
    gridNavigationActive = itemID != nil
    navigation.selectItemID(itemID)
    presentation?.restoreSearchFocus()
    announceSelection(in: layout)
    return itemID.flatMap { layout.rowID(containing: $0)?.section }
  }

  private func handleSearchKey(_ event: NSEvent, editor: NSTextView) -> Bool {
    guard event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
      !editor.hasMarkedText()
    else {
      gridNavigationActive = false
      return false
    }
    switch Int(event.keyCode) {
    case kVK_DownArrow:
      if gridNavigationActive { return moveSelection(.down) }
      guard editor.selectedRange().length == 0,
        editor.selectedRange().location == editor.string.utf16.count,
        !currentLayout.rows.isEmpty
      else { return false }
      gridNavigationActive = true
      navigation.resetSelection(in: currentLayout)
      announceSelection(in: currentLayout)
      return true
    case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow:
      guard gridNavigationActive else { return false }
      let direction: MojiMojiNavigationDirection
      switch Int(event.keyCode) {
      case kVK_UpArrow: direction = .up
      case kVK_LeftArrow: direction = layoutDirection == .rightToLeft ? .right : .left
      default: direction = layoutDirection == .rightToLeft ? .left : .right
      }
      return moveSelection(direction)
    case kVK_Space where gridNavigationActive:
      _ = requestVariants()
      return true
    case kVK_Return, kVK_ANSI_KeypadEnter:
      submit()
      return true
    case kVK_Escape:
      _ = escape()
      return true
    default:
      return false
    }
  }

  private func copySelectedEmojiAsImage() -> Bool {
    guard let onCopySelection, showsSelection, !isComposing else { return false }
    let content = currentContent
    let layout = content.navigationLayout
    guard let selection = navigation.resolvedSelection(in: layout), selection.canCopyAsImage
    else { return false }
    onCopySelection(selection, .image, content.source(for: navigation.returnTargetID(in: layout)))
    return true
  }

  private func submit() {
    guard !isComposing else { return }
    let content = currentContent
    guard let selection = navigation.submit(in: content, navigating: gridNavigationActive)
    else { return }
    PickerPerformance.mark("Submit")
    onSelectEmoji(
      selection, content.source(for: navigation.returnTargetID(in: content.navigationLayout)))
  }

  private var currentContent: MojiMojiContent { symbols?.content ?? content(for: providerResults) }

  private func content(for providerResults: [EmojiSearchProviderResult]) -> MojiMojiContent {
    let key = MojiMojiContent.Cache.Key(
      query: query, page: 0,
      indexRevision: searchStore.revision, preparing: searchStore.isPreparing,
      libraryRevision: usageStore.revision,
      providers: eligibleProviders,
      responses: providerResults)
    return contentCache.snapshot(for: key) {
      MojiMojiContent(
        query: query, searchStore: searchStore, usageStore: usageStore,
        allowsRichContent: allowsRichContent, defaultSkinTone: defaultSkinTone,
        enabledSearchProviders: key.providers, providerResults: key.responses)
    }
  }

  private var providerResults: [EmojiSearchProviderResult] {
    guard !query.isEmpty else { return [] }
    let active = eligibleProviders
    return searchModels.compactMap { source in
      guard active.contains(source.provider) else { return nil }
      return source.result(for: query, localeIdentifier: locale.identifier)
    }
  }

  private func cancelSearches(clear: Bool = false) {
    for source in searchModels {
      if clear { source.clear() } else { source.cancel() }
    }
  }

  private struct LocalInput: Equatable {
    let query: String
    let preparing: Bool
    let hasKaomoji: Bool
  }

  private struct SearchInput: Hashable {
    let query: String
    let localeIdentifier: String
    let searchRevision: Int
  }

  private var currentLayout: MojiMojiNavigationLayout {
    currentContent.navigationLayout
  }

  private var isComposing: Bool {
    (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
  }

  private func escape() -> KeyPress.Result {
    guard !isComposing else { return .ignored }
    if symbols != nil {
      toggleSymbols()
    } else if query.isEmpty {
      onClose()
    } else {
      updateQuery("")
      isGridFocused = false
      gridNavigationActive = false
      presentation?.restoreSearchFocus()
    }
    return .handled
  }

  private func requestVariants() -> KeyPress.Result {
    guard let item = currentLayout.item(for: navigation.selectedItemID),
      searchStore.catalog.hasVariants(for: item.selection)
    else { return .handled }
    variantRequestID = item.id
    return .handled
  }

  private func handleGridArrow(_ press: KeyPress) -> KeyPress.Result {
    guard Self.handlesArrowModifiers(press.modifiers), !isComposing else { return .ignored }
    let direction: MojiMojiNavigationDirection
    switch press.key {
    case .leftArrow: direction = layoutDirection == .rightToLeft ? .right : .left
    case .rightArrow: direction = layoutDirection == .rightToLeft ? .left : .right
    case .upArrow: direction = .up
    case .downArrow: direction = .down
    default: return .ignored
    }
    return moveSelection(direction) ? .handled : .ignored
  }

  nonisolated static func handlesArrowModifiers(_ modifiers: SwiftUI.EventModifiers) -> Bool {
    modifiers.isDisjoint(with: [.shift, .control, .option, .command])
  }

  private func moveSelection(_ direction: MojiMojiNavigationDirection) -> Bool {
    let layout = currentLayout

    guard !layout.rows.isEmpty else {
      return false
    }

    if navigation.move(direction, in: layout) {
      announceSelection(in: layout)
    }
    return true
  }

  private func announceSelection(in layout: MojiMojiNavigationLayout) {
    guard let item = layout.item(for: navigation.selectedItemID) else { return }

    NSAccessibility.post(
      element: NSApplication.shared,
      notification: .announcementRequested,
      userInfo: [
        .announcement: item.accessibilityLabel,
        .priority: NSAccessibilityPriorityLevel.medium.rawValue
      ]
    )
  }
}

#Preview {
  VStack {
    Spacer()
      .frame(height: .ds.spacing.xs)
    MojiMojiView(
      contentWidth: EmojiPickerMetrics.contentWidth,
      settings: AppSettings(),
      searchStore: .shared,
      usageStore: EmojiUsageStore(),
      onSelectEmoji: { _, _ in },
      onCreateGenmoji: { _ in },
      onClose: {},
      onOpenSettings: { _, _ in }
    )
    .frame(width: EmojiPickerMetrics.contentWidth, height: EmojiPickerMetrics.expandedHeight)
  }
}
