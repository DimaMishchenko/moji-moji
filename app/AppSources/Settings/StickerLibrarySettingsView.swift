import AppKit
import Carbon.HIToolbox
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct StickerLibrarySettingsView: View {
  @Bindable var model: StickerLibraryModel
  var onCreateGenmoji: ((CGRect) -> Void)? = nil
  @State private var creation = NativeGenmoji.Availability.unavailable
  @State private var selection = StickerLibrarySelection()
  @State private var searchSelection: TextSelection?
  @State private var keyMonitor: Any?
  @State private var menuRequest = 0
  @State private var isImporting = false
  @State private var confirmsDeletion = false
  @State private var confirmsReset = false
  @State private var pendingDeletion: [EmojiSelection] = []
  @State private var pendingRename: EmojiSelection?
  @State private var renameText = ""
  @State private var galleryTarget = LibraryKeyboardTarget()
  @FocusState private var searchFocused: Bool
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 0) {
      if !emptyCollection {
        HStack(spacing: CGFloat.ds.spacing.sm) {
          searchField
          importActions
            .labelStyle(.iconOnly)
        }
        .padding(.horizontal, CGFloat.ds.spacing.lg)
        .padding(.top, CGFloat.ds.spacing.lg)
        .padding(.bottom, CGFloat.ds.spacing.sm)
      }
      recovery
      if model.isRefreshing || model.importing {
        ProgressView(model.importing ? localized("Importing…") : localized("Checking saved items…"))
          .controlSize(.small)
          .padding(.bottom, .ds.spacing.sm)
      }
      if emptyCollection {
        ContentUnavailableView {
          Label(
            localized(model.collection == .genmoji ? "No Genmoji" : "No Stickers"),
            systemImage: model.collection == .genmoji ? "face.smiling" : "square.grid.2x2")
        } actions: {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: .ds.spacing.xs) { importActions }.fixedSize()
            VStack(spacing: .ds.spacing.xs) { importActions }.fixedSize()
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.items.isEmpty {
        ContentUnavailableView("No Results", systemImage: "magnifyingglass")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        gallery.disabled(model.importing)
      }
    }
    .onAppear {
      model.refresh()
      if model.collection == .genmoji { creation = NativeGenmoji.availability }
      if keyMonitor == nil {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
          handleKey(event) ? nil : event
        }
      }
    }
    .onDisappear {
      if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
      keyMonitor = nil
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      if model.collection == .genmoji { creation = NativeGenmoji.availability }
    }
    .onChange(of: model.items.map(\.id)) { old, ids in
      selection.update(from: old, to: ids, focusedInGrid: galleryTarget.focused)
      if ids.isEmpty, !model.query.isEmpty, galleryTarget.focused { searchFocused = true }
    }
    .fileImporter(
      isPresented: $isImporting, allowedContentTypes: [.image], allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls): Task { await model.importFiles(urls) }
      case .failure(let error): model.errorMessage = error.localizedDescription
      }
    }
    .confirmationDialog(
      localized("Reset both collections?"), isPresented: $confirmsReset,
      titleVisibility: .visible
    ) {
      Button(localized("Reset Library"), role: .destructive) { model.resetUnreadableLibrary() }
        .keyboardShortcut(.confirmDeletion)
      Button(localized("Cancel"), role: .cancel) {}
    } message: {
      Text(
        localized(
          "Your previous library and original files will be moved together to a recovery folder. Stickers, Genmoji, favorites, and tone preferences will start empty. Recent Unicode emoji will stay."
        )
      )
    }
    .confirmationDialog(
      localized("Delete saved items?"), isPresented: $confirmsDeletion, titleVisibility: .visible
    ) {
      Button(
        pendingDeletion.count == 1 ? localized("Delete Item") : localized("Delete Items"),
        role: .destructive
      ) {
        _ = model.delete(pendingDeletion)
        pendingDeletion = []
      }
      .keyboardShortcut(.confirmDeletion)
      Button(localized("Cancel"), role: .cancel) { pendingDeletion = [] }
    } message: {
      Text(
        localized(
          "Removes the selected copies from Moji Moji, including favorites and recent history."))
    }
    .alert(
      localized("Rename Item"),
      isPresented: Binding(
        get: { pendingRename != nil },
        set: { if !$0 { pendingRename = nil } }
      ), presenting: pendingRename
    ) { item in
      TextField(localized("Name"), text: $renameText)
        .lineLimit(1)
      Button(localized("Cancel"), role: .cancel) { pendingRename = nil }
      Button(localized("Rename")) {
        model.rename(item, to: renameText)
        pendingRename = nil
      }
      .keyboardShortcut(.defaultAction)
      .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .alert(
      localized("Couldn’t Complete Action"),
      isPresented: Binding(
        get: { model.errorMessage != nil },
        set: { if !$0 { model.errorMessage = nil } }
      )
    ) {
      Button(localized("OK")) { model.errorMessage = nil }
    } message: {
      Text(model.errorMessage ?? "")
    }
  }

  private var emptyCollection: Bool {
    model.query.isEmpty && model.items.isEmpty
  }

  private var searchField: some View {
    HStack(spacing: CGFloat.ds.spacing.xs) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Color.ds.textSecondary)
        .accessibilityHidden(true)
      TextField("Search", text: $model.query, selection: $searchSelection)
        .textFieldStyle(.plain)
        .focused($searchFocused)
        .onSubmit(enterGallery)
        .accessibilityLabel(
          localized(model.collection == .genmoji ? "Search saved Genmoji" : "Search saved stickers")
        )
      if !model.query.isEmpty {
        Button("Clear search", systemImage: "xmark.circle.fill") {
          model.query = ""
          searchFocused = true
        }
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .foregroundStyle(Color.ds.textSecondary)
        .help("Clear search")
      }
    }
    .font(.ds.body)
    .padding(.horizontal, CGFloat.ds.spacing.sm)
    .frame(height: 28)
    .background(
      Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: CGFloat.ds.radius.sm)
    )
    .overlay {
      RoundedRectangle(cornerRadius: CGFloat.ds.radius.sm)
        .strokeBorder(
          searchFocused ? Color.accentColor : Color(nsColor: .separatorColor),
          lineWidth: searchFocused ? 2 : 1)
    }
    .layoutPriority(1)
  }

  private var importActions: some View {
    Group {
      if model.collection == .stickers {
        Button("Add Images") { isImporting = true }
          .keyboardShortcut("o")
          .keyboardActivatable { isImporting = true }
          .fixedSize()
      } else if creation == .needsAppleIntelligence {
        Button("Turn On Apple Intelligence…") { NativeGenmoji.openIntelligenceSettings() }
          .keyboardActivatable { NativeGenmoji.openIntelligenceSettings() }
      } else if creation == .available, let onCreateGenmoji {
        ScreenAnchoredButton(title: localized(.pickerGenmojiButtonLabel), action: onCreateGenmoji)
          .keyboardShortcut("g")
      }
      Button(action: importClipboard) {
        Label("Import from Clipboard", systemImage: "document.on.clipboard")
      }
      .keyboardActivatable { importClipboard() }
      .help(localized("Import from Clipboard") + "  ⇧⌘V")
    }
    .controlSize(.regular)
    .disabled(!canEdit)
  }

  @ViewBuilder private var recovery: some View {
    if model.needsRecovery || model.backup != nil {
      VStack(alignment: .leading, spacing: .ds.spacing.sm) {
        if model.needsRecovery {
          Label(
            "Saved library data is damaged or has changed on disk. Editing is paused.",
            systemImage: "exclamationmark.triangle")
          HStack {
            Button("Export Backup…", action: selectBackupDirectory)
              .keyboardActivatable { selectBackupDirectory() }
            Button("Reset Library…", role: .destructive) { confirmsReset = true }
              .keyboardActivatable { confirmsReset = true }
            if model.exporting { ProgressView().controlSize(.small) }
          }
          .disabled(model.exporting)
        }
        if let backup = model.backup {
          Button("Show Backup in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([backup])
          }
          .keyboardActivatable { NSWorkspace.shared.activateFileViewerSelecting([backup]) }
          .help(backup.path)
        }
      }
      .font(.callout)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, .ds.spacing.lg)
      .padding(.vertical, .ds.spacing.sm)
    }
  }

  private func selectBackupDirectory() {
    let chooser = NSOpenPanel()
    chooser.canChooseDirectories = true
    chooser.canChooseFiles = false
    chooser.canCreateDirectories = true
    chooser.prompt = localized("Export Backup")
    chooser.begin { response in
      guard response == .OK, let url = chooser.url else { return }
      Task { await model.exportBackup(to: url) }
    }
  }

  private var gallery: some View {
    GeometryReader { geometry in
      let spacing = CGFloat.ds.spacing.md
      let padding = CGFloat.ds.spacing.lg
      let columnCount = max(1, Int((geometry.size.width - 2 * padding + spacing) / (112 + spacing)))
      ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(
            columns: Array(
              repeating: GridItem(.flexible(minimum: 108, maximum: 128), spacing: spacing),
              count: columnCount),
            spacing: spacing
          ) {
            ForEach(model.items) { item in
              tile(item)
                .id(item.id)
            }
          }
          .padding(padding)
        }
        .background { ScreenAnchor(view: galleryTarget).allowsHitTesting(false) }
        .onChange(of: columnCount, initial: true) { _, count in
          galleryTarget.columnCount = count
        }
        .onChange(of: galleryTarget.focused) { _, focused in
          if focused { selection.enter(model.items.map(\.id)) }
        }
        .onChange(of: selection.focused) { _, id in
          if let id { proxy.scrollTo(id) }
        }
      }
    }
  }

  private func tile(_ item: EmojiSelection) -> some View {
    Button {
      selection.select(item.id, toggling: NSEvent.modifierFlags.contains(.command))
      galleryTarget.focus()
    } label: {
      VStack(spacing: CGFloat.ds.spacing.sm) {
        preview(item)
          .frame(width: 72, height: 72)
          .padding(CGFloat.ds.spacing.xs)
          .background {
            if selection.ids.contains(item.id) {
              RoundedRectangle(cornerRadius: CGFloat.ds.radius.md)
                .fill(Color.accentColor.opacity(0.12))
            }
          }
          .overlay {
            if galleryTarget.focused && selection.focused == item.id {
              RoundedRectangle(cornerRadius: CGFloat.ds.radius.md)
                .strokeBorder(Color.accentColor, lineWidth: 2)
            }
          }
          .overlay(alignment: .topLeading) {
            if selection.ids.contains(item.id) {
              Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.accentColor)
                .padding(.ds.spacing.xs)
            }
          }
          .overlay(alignment: .topTrailing) {
            if model.isFavorite(item) {
              Image(systemName: "star.fill")
                .font(.caption2)
                .foregroundStyle(Color.accentColor)
                .padding(.ds.spacing.xs)
                .background(.background, in: Circle())
                .padding(.ds.spacing.xs)
            }
          }
          .accessibilityHidden(true)
        Text(item.value)
          .font(.body)
          .lineLimit(2)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity, minHeight: 36, alignment: .top)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focusable(false)
    .accessibilityLabel(item.value)
    .help(item.value)
    .accessibilityAddTraits(selection.ids.contains(item.id) ? .isSelected : [])
    .accessibilityHint("Use arrow keys to move between items or open the context menu for actions.")
    .contextMenu { itemActions(item) }
    .background {
      if galleryTarget.focused, selection.focused == item.id {
        KeyboardMenuAnchor(request: menuRequest) { itemActions(item) }
      }
    }
  }

  @ViewBuilder private func itemActions(_ item: EmojiSelection) -> some View {
    Button(localized("Copy")) { Task { await model.copy(item) } }
    if canEdit {
      Button(localized("Rename…")) { requestRename(item) }
      Button(
        model.isFavorite(item)
          ? localized("Remove from Favorites") : localized("Add to Favorites")
      ) {
        model.toggleFavorite(item)
      }
      Divider()
      Button(localized("Delete…"), role: .destructive) {
        requestDeletion(selection.ids.contains(item.id) ? selectedItems : [item])
      }
    }
  }

  private func enterGallery() {
    guard let first = model.items.first, !model.importing else { return }
    selection.select(first.id)
    galleryTarget.focus()
  }

  private func importClipboard() {
    Task { await model.importClipboard() }
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    guard let window = event.window, window.isKeyWindow,
      window.identifier == MojiMojiSettingsView.windowIdentifier, window.attachedSheet == nil,
      !isImporting, !confirmsReset, !confirmsDeletion, pendingRename == nil,
      model.errorMessage == nil,
      (window.firstResponder as? NSTextView)?.hasMarkedText() != true
    else { return false }
    let modifiers = event.modifierFlags.intersection([.command, .control, .shift, .option])
    let key = event.characters(byApplyingModifiers: .command)?.lowercased()
    if modifiers == .command, key == "f", !emptyCollection {
      searchFocused = true
      searchSelection = TextSelection(range: model.query.startIndex..<model.query.endIndex)
      return true
    }
    let editingText = window.firstResponder is NSTextView
    if key == "v", canEdit,
      modifiers == [.command, .shift] || (modifiers == .command && !editingText)
    {
      if !event.isARepeat { importClipboard() }
      return true
    }
    if editingText {
      guard searchFocused, modifiers.isEmpty else { return false }
      switch Int(event.keyCode) {
      case kVK_DownArrow:
        enterGallery()
      case kVK_Escape where !model.query.isEmpty:
        model.query = ""
      default: return false
      }
      return true
    }
    guard window.firstResponder === galleryTarget, !model.importing else { return false }
    if Int(event.keyCode) == kVK_Tab, modifiers.isEmpty || modifiers == .shift {
      if modifiers == .shift {
        window.selectPreviousKeyView(galleryTarget)
      } else {
        window.selectNextKeyView(galleryTarget)
      }
      return true
    }
    if moveSelection(event, modifiers: modifiers) { return true }
    if (modifiers == .control && Int(event.keyCode) == kVK_Return)
      || (modifiers == .shift && Int(event.keyCode) == kVK_F10)
    {
      if !event.isARepeat { menuRequest += 1 }
      return true
    }
    if modifiers == .command {
      switch key {
      case "a": selection.selectAll(model.items.map(\.id))
      case "c":
        guard let item = singleSelection else { return false }
        if !event.isARepeat { Task { await model.copy(item) } }
      case "d":
        guard let item = singleSelection, canEdit else { return false }
        if !event.isARepeat { model.toggleFavorite(item) }
      default:
        guard Int(event.keyCode) == kVK_Delete else { return false }
        if !event.isARepeat { requestDeletion(selectedItems) }
      }
      return true
    }
    guard modifiers.isEmpty else { return false }
    switch Int(event.keyCode) {
    case kVK_Escape: searchFocused = true
    case kVK_Space:
      guard let focused = selection.focused else { return false }
      if !event.isARepeat { selection.select(focused, toggling: true) }
    case kVK_Return, kVK_ANSI_KeypadEnter:
      guard let item = singleSelection, canEdit else { return false }
      if !event.isARepeat { requestRename(item) }
    case kVK_Delete, kVK_ForwardDelete:
      if !event.isARepeat { requestDeletion(selectedItems) }
    default: return false
    }
    return true
  }

  private func moveSelection(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) -> Bool {
    guard modifiers == .option || modifiers.isSubset(of: [.command, .shift]) else { return false }
    let ids = model.items.map(\.id)
    let movement: StickerLibrarySelection.Movement =
      modifiers == .option ? .focus : (modifiers.contains(.shift) ? .extend : .select)
    let columnCount = galleryTarget.columnCount
    let offset: Int
    switch Int(event.keyCode) {
    case kVK_LeftArrow: offset = layoutDirection == .rightToLeft ? 1 : -1
    case kVK_RightArrow: offset = layoutDirection == .rightToLeft ? -1 : 1
    case kVK_Home: offset = -ids.count
    case kVK_End: offset = ids.count
    case kVK_UpArrow:
      if modifiers.isEmpty, let current = selection.focused,
        ids.prefix(columnCount).contains(current)
      {
        searchFocused = true
        return true
      }
      offset = modifiers.contains(.command) ? -ids.count : -columnCount
    case kVK_DownArrow: offset = modifiers.contains(.command) ? ids.count : columnCount
    default: return false
    }
    selection.move(by: offset, in: ids, movement: movement)
    return true
  }

  private func requestRename(_ item: EmojiSelection) {
    renameText = item.value
    pendingRename = item
  }

  private var selectedItems: [EmojiSelection] {
    model.items.filter { selection.ids.contains($0.id) }
  }

  private var singleSelection: EmojiSelection? {
    selection.ids.count == 1 ? selectedItems.first : nil
  }

  private var canEdit: Bool {
    !model.needsRecovery && !model.importing && !model.exporting
  }

  private func requestDeletion(_ items: [EmojiSelection]) {
    guard canEdit, !items.isEmpty else { return }
    pendingDeletion = items
    confirmsDeletion = true
  }

  @ViewBuilder private func preview(_ item: EmojiSelection) -> some View {
    if let image = model.image(for: item) {
      EmojiAssetArtwork(
        image: image, animates: !reduceMotion && item.asset?.kind == .image, size: 72)
    } else {
      Image(systemName: "photo.badge.exclamationmark")
        .font(.title2).foregroundStyle(Color.ds.textSecondary)
        .help("Original image unavailable. You can delete it or import it again.")
    }
  }
}

@Observable
private final class LibraryKeyboardTarget: NSView {
  private(set) var focused = false
  var columnCount = 1

  override var acceptsFirstResponder: Bool { true }

  func focus() {
    window?.makeFirstResponder(self)
  }

  override func becomeFirstResponder() -> Bool {
    guard super.becomeFirstResponder() else { return false }
    focused = true
    return true
  }

  override func resignFirstResponder() -> Bool {
    guard super.resignFirstResponder() else { return false }
    focused = false
    return true
  }
}
