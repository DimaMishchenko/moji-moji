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
  @Environment(\.pickerGuide) private var guide
  @Environment(\.locale) private var locale
  let enabledSearchProviders: Set<EmojiSearchProvider>
  private let searchModels: [EmojiAsyncSearchModel]
  private let onlineMedia: OnlineMediaSearch?
  private var showingMedia: Bool { onlineMedia?.isOpen == true }
  private var canShowMedia: Bool {
    onlineMedia?.available == true || guide?.shows(.online) == true
  }
  private var canCreateGenmoji: Bool {
    creation != .unavailable || guide?.shows(.genmoji) == true
  }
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
  @State private var keyboardFocus = PickerKeyboardFocus.search
  private var gridNavigationActive: Bool { keyboardFocus == .results }
  @State private var symbols: SymbolsPage?
  @State private var categoryRequestID: String?
  @State private var cellRequest: PickerCellRequest?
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
    onlineMedia: OnlineMediaSearch? = nil,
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
    self.onlineMedia = allowsRichContent ? onlineMedia : nil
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
    let practice = guide?
      .feedback(
        query: query, content: content,
        selection: navigation.resolvedSelection(in: content.navigationLayout),
        dictionaryFailed: searchStore.dictionaryFailed)
    let gridLocked = showingMedia || practice?.hasMatches == false
    let feedback = PickerSearchFeedback(
      results: symbols == nil ? results : [], hasMatches: hasMatches,
      preparing: content.isPreparing,
      prefilled: prefilled)
    let hints = hints(for: feedback, hasMatches: hasMatches)
    let canOffer =
      !showingMedia && onOpenSettings != nil && feedback.canRecommend && !needsReload
      && !showsIntelligenceSetup
      && usageStore.failedDeletion == nil && !displayQuery.isEmpty

    ZStack(alignment: .top) {
      ZStack {
        browser(home, showingSymbols: false, hints: hints)
          .opacity(symbols == nil ? 1 : 0)
          .disabled(symbols != nil)
          .allowsHitTesting(symbols == nil)
          .accessibilityHidden(true, isEnabled: symbols != nil)
        if let symbols {
          browser(symbols.content, showingSymbols: true, hints: hints)
        }
      }
      .focusable(!gridLocked)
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
      .opacity(showingMedia ? 0 : guide?.isPracticing == true && practice == .empty ? 0.42 : 1)
      .disabled(gridLocked)
      .scrollDisabled(gridLocked)
      .allowsHitTesting(!gridLocked)
      .accessibilityHidden(true, isEnabled: gridLocked)

      if let onlineMedia, showingMedia {
        OnlineMediaGrid(model: onlineMedia)
          .padding(.top, EmojiPickerMetrics.topBarHeight)
      } else if practice == .unavailable {
        VStack(spacing: .ds.spacing.sm) {
          Text("Couldn’t load emoji")
            .font(.ds.headline)
          Button("Retry", action: retryPractice)
            .keyboardShortcut(.defaultAction)
            .keyboardActivatable(retryPractice)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if practice == .noResults {
        VStack(spacing: .ds.spacing.sm) {
          Text(verbatim: "🧐").font(.system(size: 48)).accessibilityHidden(true)
          Text("Try another word or phrase.")
            .font(.ds.headline)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, .ds.spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
      } else if content.isPreparing && !hasMatches {
        ProgressView("Searching…")
          .controlSize(.small)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .allowsHitTesting(false)
      }
      topBar(hints: hints)
    }
    .frame(
      width: contentWidth,
      height: EmojiPickerMetrics.expandedHeight,
      alignment: .top
    )
    .onChange(of: onlineMedia?.available) { _, available in
      if available == false { onlineMedia?.close() }
    }
    .onChange(of: guide?.isPracticing) { _, practicing in
      if practicing == false {
        updateQuery("")
        keyboardFocus = .search
      }
    }
    .onChange(of: practice, initial: true) { _, state in
      if let state { guide?.practice = state }
    }
    .onChange(of: onlineMedia?.catalog) {
      if showingMedia { presentation?.restoreSearchFocus() }
    }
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
    .onChange(of: hints) {
      if case .hint(let hint, _) = keyboardFocus, !hints.contains(hint) {
        keyboardFocus = .search
      }
    }
    .onChange(of: isGridFocused) { _, focused in
      guard focused, !showingMedia else { return }
      if !displayQuery.isEmpty, let presentation, let event = NSApp.currentEvent,
        event.type == .leftMouseDown || event.type == .leftMouseUp
      {
        presentation.restoreSearchFocus()
      } else {
        keyboardFocus = .results
      }
    }
    .onChange(of: navigation.selectedItemID) { _, selected in
      if cellRequest?.itemID != selected { cellRequest = nil }
    }
    .onChange(of: ObjectIdentifier(content), initial: true) { _, _ in
      navigation.update(for: content, newQuery: false, navigating: gridNavigationActive)
      PickerPerformance.mark("ResultsPublished")
      if !showingMedia, let selection = navigation.takePendingSelection(in: content),
        !isComposing,
        searchStore.loadError == nil
      {
        PickerPerformance.mark("Submit")
        choose(selection, .other)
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
      onlineMedia?.close()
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
      onSelectEmoji: choose,
      onCopySelection: onCopySelection,
      onCloudShown: saved == nil && !showingMedia ? onCloudShown : nil,
      content: content,
      footer: PickerFooter(
        hints: hints, onAction: perform, onDismiss: dismiss, focus: keyboardFocus),
      showsSymbols: showingSymbols,
      onToggleSymbols: toggleSymbols,
      categoryRequestID: saved == nil ? $categoryRequestID : .constant(nil),
      cellRequest: saved == nil && !showingMedia ? $cellRequest : .constant(nil)
    )
  }

  private func toggleSymbols() {
    cellRequest = nil
    if let symbols {
      navigation = symbols.homeNavigation
      keyboardFocus = symbols.followsHomeSelection ? .results : .search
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
      keyboardFocus = .results
    }
    presentation?.restoreSearchFocus()
    announceSelection(in: currentLayout)
  }

  private var showsHeaderClose: Bool {
    presentation?.showsHeaderClose == true
  }

  private var showsSelection: Bool {
    gridNavigationActive
      || !displayQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func topBar(hints: [PickerHint]) -> some View {
    HStack(spacing: EmojiPickerMetrics.headerControlSpacing) {
      if showingMedia {
        Button {
          onlineMedia?.close()
        } label: {
          Image(systemName: "chevron.backward")
            .font(.ds.headline)
            .frame(width: EmojiPickerMetrics.actionSize, height: EmojiPickerMetrics.actionSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
        .help(localized("Back") + "  ⎋")
      }
      searchField(hints: hints)
        .disabled(guide?.isPracticing == false || showingMedia && onlineMedia?.enabled == false)
        .controlSize(.large)
        .frame(maxWidth: .infinity)
        .frame(height: EmojiPickerMetrics.searchHeight)
        .glassEffect(.regular.tint(.black.opacity(0.075)), in: Capsule())
        .overlay {
          if guide?.selected == .search || guide?.isPracticing == true && guide?.practice == .empty
          {
            GuideHighlight()
          } else if let onlineMedia, showingMedia, onlineMedia.enabled, !onlineMedia.navigating {
            Capsule()
              .stroke(.tint.opacity(0.9), lineWidth: 1.5)
              .padding(-1)
              .allowsHitTesting(false)
          }
        }
        .help(localized("Search") + "  ⌘F")
      if canShowMedia, !showingMedia {
        Button {
          openMedia(.gifs)
        } label: {
          Image(.onlineStickers)
            .resizable()
            .frame(width: 19, height: 19)
            .frame(width: EmojiPickerMetrics.actionSize, height: EmojiPickerMetrics.actionSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("GIFs and stickers")
        .help(PickerDestination.gifs.help + "    " + PickerDestination.onlineStickers.help)
        .background(Color.primary.opacity(0.15), in: Circle())
        .overlay { if guide?.selected == .online { GuideHighlight() } }
      }
      if !showingMedia, canCreateGenmoji {
        Button(action: createGenmoji) {
          GenmojiButtonArtwork().offset(y: -1)
            .frame(width: EmojiPickerMetrics.actionSize, height: EmojiPickerMetrics.actionSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localized(.pickerGenmojiButtonLabel))
        .help(localized(.pickerGenmojiButtonLabel) + "  ⌘G")
        .background(Color.primary.opacity(0.15), in: Circle())
        .overlay { if guide?.selected == .genmoji { GuideHighlight() } }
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

  private func searchField(hints: [PickerHint]) -> NativeEmojiSearchField {
    if let onlineMedia, showingMedia {
      return NativeEmojiSearchField(
        text: Binding(get: { onlineMedia.query }, set: onlineMedia.edit),
        onFocusSearch: onlineMedia.focusSearch, onKeyDown: handleMediaKey,
        onCopyImage: {
          guard let index = onlineMedia.highlighted, !isComposing else { return false }
          return onlineMedia.select(index, action: .copy)
        },
        isMediaSearch: true, showsSearchFocus: false,
        onShortcut: { handlePickerShortcut($0, hints: hints) }
      )
    }
    return NativeEmojiSearchField(
      text: Binding(get: { displayQuery }, set: updateQuery),
      onFocusSearch: { keyboardFocus = .search }, onKeyDown: handleSearchKey,
      onCopyImage: { copySelection(.image) },
      showsSearchFocus: guide == nil && keyboardFocus == .search,
      onShortcut: { handlePickerShortcut($0, hints: hints) }
    )
  }

  private func createGenmoji() {
    guard guide == nil else { return }
    if creation == .needsAppleIntelligence {
      showsIntelligenceSetup = true
      presentation?.restoreSearchFocus()
    } else {
      onCreateGenmoji(displayQuery.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  private func openMedia(_ catalog: KlipyCatalog) {
    guard guide == nil, let onlineMedia, onlineMedia.available else { return }
    navigation.cancelPendingSubmission()
    cellRequest = nil
    isGridFocused = false
    onlineMedia.open(catalog, locale: locale.identifier, query: displayQuery, prefilled: prefilled)
  }

  private func showEmoji() {
    onlineMedia?.close()
    if symbols != nil { toggleSymbols() }
    navigation.cancelPendingSubmission()
    presentation?.restoreSearchFocus()
  }

  private func retryPractice() {
    guard guide?.isPracticing == true, searchStore.dictionaryFailed else { return }
    searchStore.reload()
    presentation?.restoreSearchFocus()
  }

  private func handlePracticeShortcut(_ event: NSEvent, guide: PickerGuide) -> Bool {
    if settings.openShortcut.matches(event) || AppSettings.Shortcut.defaultOpen.matches(event) {
      return true
    }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    let key = Int(event.keyCode)
    let command =
      modifiers == .command ? event.characters(byApplyingModifiers: .command)?.lowercased() : nil
    if command == "[" || modifiers.isEmpty && key == kVK_Escape {
      if !event.isARepeat {
        if command == "[" { onClose() } else { _ = escape() }
      }
      return true
    }
    if !guide.isPracticing {
      if modifiers.isEmpty, key == kVK_Return || key == kVK_ANSI_KeypadEnter {
        if !event.isARepeat { guide.advance() }
        return true
      }
      if key == kVK_Tab || key == kVK_Space { return false }
      return modifiers.isEmpty || command == "f" || PickerWindowCommand(event: event) != nil
    }
    if searchStore.dictionaryFailed, modifiers.isEmpty,
      key == kVK_Return || key == kVK_ANSI_KeypadEnter
    {
      if !event.isARepeat { retryPractice() }
      return true
    }
    if command == "f" {
      presentation?.searchField?.selectText(nil)
      keyboardFocus = .search
      return true
    }
    if key == kVK_Tab, modifiers.isEmpty || modifiers == .shift {
      if guide.practice.hasMatches {
        advanceFocus(backward: modifiers == .shift, hints: [])
      } else {
        presentation?.restoreSearchFocus()
      }
      return true
    }
    if key == kVK_UpArrow || key == kVK_DownArrow, modifiers == .command, gridNavigationActive {
      return jumpToBoundary(last: key == kVK_DownArrow)
    }
    return PickerWindowCommand(event: event) != nil
      || modifiers == .control && (key == kVK_Return || key == kVK_ANSI_KeypadEnter)
      || modifiers == .shift && key == kVK_F10
  }

  private func handlePickerShortcut(_ event: NSEvent, hints: [PickerHint]) -> Bool {
    guard !isComposing else { return false }
    if let guide { return handlePracticeShortcut(event, guide: guide) }
    if let command = PickerWindowCommand(event: event), let onOpenSettings {
      if !event.isARepeat { onOpenSettings(command.page, nil) }
      return true
    }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if modifiers.isEmpty, showingMedia, Int(event.keyCode) == kVK_Escape {
      onlineMedia?.close()
      return true
    }
    let key = Int(event.keyCode)
    if modifiers.isEmpty, key == kVK_Return || key == kVK_ANSI_KeypadEnter,
      let onlineMedia, showingMedia, !onlineMedia.enabled
    {
      if !event.isARepeat { onlineMedia.enable() }
      return true
    }
    if key == kVK_Tab, modifiers.isEmpty || modifiers == .shift {
      advanceFocus(backward: modifiers == .shift, hints: hints)
      return true
    }
    if (modifiers == .control && (key == kVK_Return || key == kVK_ANSI_KeypadEnter))
      || (modifiers == .shift && key == kVK_F10)
    {
      if event.isARepeat { return true }
      return showItemMenu()
    }
    if !showingMedia, case .hint(let hint, let control) = keyboardFocus {
      if modifiers.isEmpty {
        switch key {
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
          guard !event.isARepeat, hints.contains(hint) else { return true }
          keyboardFocus = .search
          if control == .action { perform(hint) } else { dismiss(hint) }
          return true
        case kVK_Escape:
          keyboardFocus = .search
          presentation?.restoreSearchFocus()
          return true
        default: break
        }
      }
      keyboardFocus = .search
    }
    guard modifiers == .command else { return false }
    if key == kVK_UpArrow || key == kVK_DownArrow {
      return jumpToBoundary(last: key == kVK_DownArrow)
    }
    guard let command = event.characters(byApplyingModifiers: .command)?.lowercased() else {
      return false
    }
    if let destination = PickerDestination(rawValue: command) {
      return event.isARepeat || switchTo(destination)
    }
    switch command {
    case "w":
      if !event.isARepeat { onClose() }
    case "[" where !showingMedia: stepCategory(backward: true)
    case "]" where !showingMedia: stepCategory(backward: false)
    case "f":
      guard let field = presentation?.searchField, field.isEnabled else { return false }
      field.selectText(nil)
      keyboardFocus = .search
      onlineMedia?.focusSearch()
    case "g" where !showingMedia && canCreateGenmoji:
      if !event.isARepeat { createGenmoji() }
    case "r" where showingMedia:
      guard let onlineMedia, case .failed = onlineMedia.phase else { return false }
      onlineMedia.load()
    case "c":
      guard (presentation?.searchField?.currentEditor()?.selectedRange.length ?? 0) == 0
      else { return false }
      if event.isARepeat { return true }
      if showingMedia, let onlineMedia {
        guard let index = onlineMedia.highlighted else { return false }
        return onlineMedia.select(index, action: .copy)
      }
      return copySelection(.original)
    case "d" where !showingMedia && showsSelection:
      guard let selection = navigation.resolvedSelection(in: currentLayout) else { return false }
      if !event.isARepeat && !usageStore.toggleFavorite(selection) { NSSound.beep() }
    default: return false
    }
    return true
  }

  private func switchTo(_ destination: PickerDestination) -> Bool {
    switch destination {
    case .emoji:
      showEmoji()
      let layout = currentLayout
      if !query.isEmpty, let item = layout.firstEmoji {
        keyboardFocus = .results
        navigation.selectItemID(item.id)
        announceSelection(in: layout)
      } else if query.isEmpty || !layout.rows.isEmpty {
        categoryRequestID = searchStore.catalog.sections.first(where: { !$0.items.isEmpty })?.id
      }
    case .kaomoji where searchStore.kaomoji != nil: jumpToCategory("kaomoji")
    case .gifs where canShowMedia: openMedia(.gifs)
    case .onlineStickers where canShowMedia: openMedia(.stickers)
    case .symbols where !searchStore.catalog.symbolSections.isEmpty:
      let returningToSymbols = showingMedia && symbols != nil
      onlineMedia?.close()
      if returningToSymbols {
        presentation?.restoreSearchFocus()
        announceSelection(in: currentLayout)
      } else {
        toggleSymbols()
      }
    case .yourStickers where allowsRichContent: jumpToCategory("imported")
    case .savedGenmoji where allowsRichContent: jumpToCategory("genmoji")
    default: return false
    }
    return true
  }

  private func advanceFocus(backward: Bool, hints: [PickerHint]) {
    defer { presentation?.restoreSearchFocus() }
    if let onlineMedia, showingMedia {
      if onlineMedia.navigating {
        onlineMedia.focusSearch()
      } else if onlineMedia.move(.down) {
        beginKeyboardNavigation()
        announce(onlineMedia.label(at: 0))
      }
      return
    }
    let layout = currentLayout
    let next = keyboardFocus.next(
      backward: backward, hasResults: !layout.rows.isEmpty, hints: hints)
    keyboardFocus = next
    navigation.cancelPendingSubmission()
    switch next {
    case .search:
      announce(localized("Search"))
    case .results:
      beginKeyboardNavigation()
      navigation.clampSelection(in: layout)
      announceSelection(in: layout)
    case .hint(let hint, let control):
      let title = control == .action ? hint.content.action : localized("Dismiss")
      announce(title + " " + hint.content.text)
    }
  }

  private func beginKeyboardNavigation() {
    guard let editor = presentation?.searchField?.currentEditor() else { return }
    editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
  }

  private func showItemMenu() -> Bool {
    if let onlineMedia, showingMedia {
      return onlineMedia.requestMenu()
    }
    let layout = currentLayout
    guard let id = navigation.returnTargetID(in: layout), layout.item(for: id) != nil
    else { return false }
    keyboardFocus = .results
    navigation.cancelPendingSubmission()
    navigation.selectItemID(id)
    cellRequest = .menu(id)
    return true
  }

  private func jumpToBoundary(last: Bool) -> Bool {
    if let onlineMedia, showingMedia {
      guard onlineMedia.jumpToBoundary(last: last) != nil, let index = onlineMedia.selection else {
        return false
      }
      announce(onlineMedia.label(at: index))
      return true
    }
    guard gridNavigationActive else { return false }
    let layout = currentLayout
    guard let item = last ? layout.rows.last?.items.last : layout.firstItem else { return false }
    navigation.selectItemID(item.id)
    announceSelection(in: layout)
    return true
  }

  private func jumpToCategory(_ id: String) {
    showEmoji()
    categoryRequestID = id
  }

  private func stepCategory(backward: Bool) {
    let categories = currentContent.categories.filter { $0.firstItemID != nil }
    guard !categories.isEmpty else { return }
    let section = navigation.selectedItemID.flatMap { id in
      let layout = currentLayout
      return layout.item(for: id)?.selection.isKaomoji == true
        ? "kaomoji" : layout.rowID(containing: id)?.section
    }
    let index = categories.firstIndex(where: { $0.id == section }) ?? (backward ? 0 : -1)
    let step = backward ? categories.count - 1 : 1
    categoryRequestID = categories[(index + step) % categories.count].id
  }

  private func handleMediaKey(_ event: NSEvent, editor: NSTextView) -> Bool {
    guard let onlineMedia, onlineMedia.enabled else { return false }
    guard !editor.hasMarkedText(),
      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    else {
      if onlineMedia.navigating { onlineMedia.focusSearch() }
      return false
    }
    let direction: MojiMojiNavigationDirection
    switch Int(event.keyCode) {
    case kVK_Return, kVK_ANSI_KeypadEnter:
      guard !event.isARepeat else { return true }
      if let index = onlineMedia.highlighted {
        onlineMedia.select(index, action: .paste)
      } else if case .failed = onlineMedia.phase {
        onlineMedia.load()
      }
      return true
    case kVK_DownArrow:
      guard
        onlineMedia.navigating
          || editor.selectedRange() == NSRange(location: editor.string.utf16.count, length: 0)
      else { return false }
      direction = .down
    case kVK_UpArrow: direction = .up
    case kVK_LeftArrow: direction = layoutDirection == .rightToLeft ? .right : .left
    case kVK_RightArrow: direction = layoutDirection == .rightToLeft ? .left : .right
    default: return false
    }
    guard onlineMedia.move(direction) else { return false }
    if let index = onlineMedia.selection {
      announce(onlineMedia.label(at: index))
    }
    return true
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
    guard displayQuery != value, guide?.isPracticing != false || value.isEmpty else { return }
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
    keyboardFocus = .search
    navigation.update(for: currentContent, newQuery: true, navigating: false)
    PickerPerformance.mark("LocalResults")
  }

  private func selectCategory(_ category: MojiMojiContent.Category) -> String? {
    if let onOpenSettings, category.opensEmptyLibrary(in: usageStore) {
      onOpenSettings(category.id == "imported" ? .stickers : .genmoji, nil)
      return nil
    }
    let kaomoji = category.id == "kaomoji"
    if !displayQuery.isEmpty, !kaomoji || currentLayout.firstKaomoji == nil { updateQuery("") }
    let layout = currentLayout
    let itemID = kaomoji ? layout.firstKaomoji?.id : category.firstItemID
    keyboardFocus = itemID == nil ? .search : .results
    navigation.selectItemID(itemID)
    presentation?.restoreSearchFocus()
    announceSelection(in: layout)
    return itemID.flatMap { layout.rowID(containing: $0)?.section }
  }

  private func handleSearchKey(_ event: NSEvent, editor: NSTextView) -> Bool {
    guard event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
      !editor.hasMarkedText()
    else {
      keyboardFocus = .search
      return false
    }
    switch Int(event.keyCode) {
    case kVK_DownArrow:
      if gridNavigationActive { return moveSelection(.down) }
      let range = editor.selectedRange()
      guard range.length == 0,
        NSMaxRange(range) == editor.string.utf16.count,
        !currentLayout.rows.isEmpty
      else { return false }
      if guide?.practice.hasMatches == false { return true }
      keyboardFocus = .results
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
      if !event.isARepeat { _ = requestVariants() }
      return true
    case kVK_Return, kVK_ANSI_KeypadEnter:
      if !event.isARepeat { submit() }
      return true
    case kVK_Escape:
      _ = escape()
      return true
    default:
      return false
    }
  }

  private func copySelection(_ format: EmojiCopyFormat) -> Bool {
    guard let onCopySelection, showsSelection, !isComposing else { return false }
    let content = currentContent
    let layout = content.navigationLayout
    guard let selection = navigation.resolvedSelection(in: layout),
      format == .original || selection.canCopyAsImage
    else { return false }
    onCopySelection(selection, format, content.source(for: navigation.returnTargetID(in: layout)))
    return true
  }

  private func choose(_ selection: EmojiSelection, _ source: PickerSource) {
    if let guide {
      guard !isComposing, guide.accepts(selection, query: query, content: currentContent) else {
        return
      }
    }
    onSelectEmoji(selection, source)
  }

  private func submit() {
    guard !isComposing, guide?.practice.hasMatches != false else { return }
    let content = currentContent
    guard let selection = navigation.submit(in: content, navigating: gridNavigationActive)
    else { return }
    PickerPerformance.mark("Submit")
    choose(selection, content.source(for: navigation.returnTargetID(in: content.navigationLayout)))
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
        practice: guide != nil, enabledSearchProviders: key.providers,
        providerResults: key.responses)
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
      keyboardFocus = .search
      presentation?.restoreSearchFocus()
    }
    return .handled
  }

  private func requestVariants() -> KeyPress.Result {
    guard guide == nil, let item = currentLayout.item(for: navigation.selectedItemID),
      searchStore.catalog.hasVariants(for: item.selection)
    else { return .handled }
    cellRequest = .variants(item.id)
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
    } else if direction == .up {
      keyboardFocus = .search
      isGridFocused = false
      presentation?.restoreSearchFocus()
      announce(localized("Search"))
    }
    return true
  }

  private func announceSelection(in layout: MojiMojiNavigationLayout) {
    guard let item = layout.item(for: navigation.selectedItemID) else { return }
    announce(item.accessibilityLabel)
  }

  private func announce(_ label: String) {
    NSAccessibility.post(
      element: NSApplication.shared,
      notification: .announcementRequested,
      userInfo: [
        .announcement: label,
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
