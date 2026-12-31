import AppKit
import DesignSystem
import ObjectiveC
import SwiftUI

struct BrowserView: View {
  static let preferredHeight = EmojiPickerMetrics.browserHeight

  let contentWidth: CGFloat
  let horizontalContentInset: CGFloat
  let usageStore: EmojiUsageStore
  let searchQuery: String
  let selectedItemID: String?
  let followsSelection: Bool
  let onSelectCategory: (MojiMojiContent.Category) -> String?
  let onSelectEmoji: (EmojiSelection, PickerSource) -> Void
  let onCopySelection: PickerCopyAction?
  let onCloudShown: (() -> Void)?
  let content: MojiMojiContent
  let footer: PickerFooter
  let showsSymbols: Bool
  let onToggleSymbols: () -> Void
  @Binding var categoryRequestID: String?
  @Binding var cellRequest: PickerCellRequest?

  private let catalog = EmojiBrowserCatalog.shared
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.pickerGuide) private var guide
  @Environment(\.colorScheme) private var colorScheme
  @State private var visibleSectionIDs: [String] = []
  @State private var activeCategoryID: String?
  @State private var pendingDeletion: EmojiSelection?
  @State private var scrollPosition = ScrollPosition()
  @State private var scrolledAwayFromTop = false
  @State private var manuallyScrolled = false

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(alignment: .leading, spacing: EmojiPickerMetrics.sectionSpacing) {
          ForEach(content.sections) { section in
            sectionView(section).id(section.id)
          }
        }
        .scrollTargetLayout()
        .padding(.horizontal, horizontalContentInset)
        .padding(.bottom, .ds.spacing.xs)
      }
      .contentMargins(
        .top,
        isSearching ? EmojiPickerMetrics.searchResultsTopInset : EmojiPickerMetrics.browseTopInset,
        for: .scrollContent
      )
      .scrollPosition($scrollPosition)
      .id(isSearching)
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top > 0.5
      } action: { _, scrolled in
        scrolledAwayFromTop = scrolled
      }
      .onScrollPhaseChange { _, phase in
        if phase == .interacting {
          activeCategoryID = nil
          manuallyScrolled = true
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if guide?.isPracticing != true {
          VStack(spacing: 0) {
            footer
            categoryBar
              .padding(.horizontal, showsSymbols ? 12 : 5)
              .frame(width: contentWidth, height: EmojiPickerMetrics.categoryBarHeight)
          }
          .background(.ultraThinMaterial)
          .disabled(guide != nil)
        }
      }
      .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) {
        visibleSectionIDs = $0
      }
      .onChange(of: categoryRequestID) { _, requested in
        guard let requested else { return }
        categoryRequestID = nil
        if let category = content.categories.first(where: { $0.id == requested }) {
          selectCategory(category)
        }
      }
      .onChange(of: cellRequest) { _, request in
        guard manuallyScrolled, let request,
          let row = content.navigationLayout.rowID(containing: request.itemID)
        else { return }
        manuallyScrolled = false
        proxy.scrollTo(row)
      }
      .onChange(of: searchQuery) {
        manuallyScrolled = false
        guard isSearching else { return }
        if activeCategoryID != nil || scrolledAwayFromTop { scrollPosition.scrollTo(edge: .top) }
        activeCategoryID = nil
      }
      .onChange(of: scrollTarget) { previous, target in
        guard let target else { return }
        if target.row.section == activeCategoryID, target.row.index == 0 { return }
        activeCategoryID = nil
        let rows = content.navigationLayout.rows
        if target.item == rows.last?.items.last?.id, target.row != rows.first?.id {
          manuallyScrolled = false
          scrollPosition.scrollTo(id: target.row.section, anchor: .bottom)
          return
        }
        if target.item == rows.first?.items.first?.id {
          manuallyScrolled = false
          scrollPosition.scrollTo(edge: .top)
          return
        }
        if previous?.item == target.item {
          if !manuallyScrolled { proxy.scrollTo(target.row) }
          return
        }
        manuallyScrolled = false
        withAnimation(reduceMotion ? nil : .snappy(duration: .ds.motion.quick)) {
          proxy.scrollTo(target.row)
        }
      }
    }
    .frame(width: contentWidth, height: Self.preferredHeight)
    .confirmationDialog(
      localized("Delete saved items?"),
      isPresented: Binding(
        get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
      titleVisibility: .visible, presenting: pendingDeletion
    ) { item in
      Button(localized("Delete Item"), role: .destructive) { usageStore.deleteImported(item) }
        .keyboardShortcut(.confirmDeletion)
      Button(localized("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(
        localized(
          "Removes the selected copies from Moji Moji, including favorites and recent history."))
    }
  }

  private struct ScrollTarget: Equatable {
    let item: String
    let row: MojiMojiNavigationLayout.RowID
    let rowsAboveSection: Int
    let hints: [PickerHint]
  }

  private var scrollTarget: ScrollTarget? {
    guard followsSelection || (isSearching && content.sections.first?.cloudProvider != nil),
      let selectedItemID,
      let row = content.navigationLayout.rowID(containing: selectedItemID)
    else { return nil }
    let preceding = content.sections.prefix { $0.id != row.section }
    let rowsAbove = preceding.reduce(0) {
      $0 + max(1, content.navigationLayout.rows(in: $1.id).count)
    }
    return ScrollTarget(
      item: selectedItemID, row: row, rowsAboveSection: rowsAbove, hints: footer.hints)
  }

  private var isSearching: Bool {
    !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var highlightedCategoryID: String? {
    let selected = manuallyScrolled ? nil : scrollTarget?.row.section
    guard !isSearching || selected != nil, let sectionID = selected ?? visibleSectionIDs.first
    else { return nil }
    if content.navigationLayout.rows(in: sectionID).first?.isKaomoji == true { return "kaomoji" }
    return isSearching ? nil : sectionID
  }

  private var animatedPlaceholder: String? {
    guard !reduceMotion else { return nil }
    return content.sections.first { $0.isLoading && !$0.isPending }?.id
  }

  private func sectionView(_ section: MojiMojiContent.Section) -> some View {
    VStack(alignment: .leading, spacing: .ds.spacing.xs) {
      let rows = content.navigationLayout.rows(in: section.id)
      let cloud = section.cloudProvider
      if !section.title.isEmpty {
        Group {
          if let cloud {
            Text(cloud.sourceName)
              .accessibilityHint(cloud.disclosure)
              .help(cloud.disclosure)
          } else {
            Text(section.title)
          }
        }
        .accessibilityAddTraits(.isHeader)
        .font(.ds.caption.weight(.semibold))
        .foregroundStyle(colorScheme == .light ? Color.ds.raw.black : Color.ds.textPrimary)
        .padding(.horizontal, .ds.spacing.xs)
      }
      if section.isLoading {
        SearchSkeleton(animating: section.id == animatedPlaceholder)
          .accessibilityRepresentation {
            ProgressView()
              .accessibilityLabel("Searching \(section.title)")
          }
          .accessibilityHidden(section.isPending)
      }
      if let first = rows.first {
        LazyVStack(spacing: first.spacing) {
          ForEach(rows) { row in
            let pickerRow = MojiMojiRow(
              layout: row, horizontalInset: horizontalContentInset,
              selectedItemID: selectedItemID, followsSelection: followsSelection,
              usageStore: guide == nil ? usageStore : nil,
              onSelect: { selection in
                onSelectEmoji(selection, content.source(for: selection, in: section))
              },
              onCopy: copyAction(in: section), onRequestDeletion: { pendingDeletion = $0 },
              cellRequest: $cellRequest
            )
            .frame(width: contentWidth, height: row.height)
            .id(row.id)
            if cloud != nil, let onCloudShown {
              pickerRow.onScrollVisibilityChange { visible in
                if visible { onCloudShown() }
              }
            } else {
              pickerRow
            }
          }
        }
        .frame(height: CGFloat(rows.count) * (first.height + first.spacing) - first.spacing)
        .padding(.horizontal, -horizontalContentInset)
        .padding(.vertical, -first.selectionOverhang)
      }
    }
  }

  private func copyAction(in section: MojiMojiContent.Section) -> EmojiCopyAction? {
    guard let onCopySelection else { return nil }
    return { selection, format in
      onCopySelection(selection, format, content.source(for: selection, in: section))
    }
  }

  private func selectCategory(_ section: MojiMojiContent.Category) {
    manuallyScrolled = false
    activeCategoryID = onSelectCategory(section)
    withAnimation(reduceMotion || isSearching ? nil : .snappy(duration: .ds.motion.quick)) {
      if let activeCategoryID {
        scrollPosition.scrollTo(id: activeCategoryID, anchor: .top)
      } else {
        scrollPosition.scrollTo(edge: .top)
      }
    }
  }

  private var categoryBar: some View {
    let highlighted = highlightedCategoryID
    return HStack(spacing: .zero) {
      if showsSymbols {
        pageButton(forward: false)
      }
      ForEach(content.categories) { section in
        let isSelected = highlighted == section.id
        let isKaomoji = section.id == "kaomoji"
        let fixedWidth = showsSymbols || isKaomoji
        Button {
          selectCategory(section)
        } label: {
          Group {
            if isKaomoji {
              Text(verbatim: section.symbolName)
                .font(.system(size: 12, weight: .medium))
                .tracking(-0.7)
                .fixedSize()
                .environment(\.layoutDirection, .leftToRight)
            } else if let image = catalog.categoryImages[section.id] {
              Image(nsImage: image).renderingMode(.template)
            } else {
              NativeCategoryArtwork.icon(section.symbolName)
            }
          }
          .foregroundStyle(Color.ds.textPrimary)
          .frame(
            width: EmojiPickerMetrics.categoryButtonSize,
            height: EmojiPickerMetrics.categoryButtonSize
          )
          .background {
            Circle().fill(isSelected ? Color.ds.textPrimary.opacity(0.12) : .clear)
          }
          .frame(width: fixedWidth ? 26 : nil)
          .frame(maxWidth: fixedWidth ? nil : .infinity)
          .frame(height: EmojiPickerMetrics.categoryBarHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(categoryHelp(section))

      }
      if !showsSymbols && !catalog.symbolSections.isEmpty {
        pageButton(forward: true)
      }
      if showsSymbols { Spacer(minLength: 0) }
    }
  }

  private func categoryHelp(_ section: MojiMojiContent.Category) -> String {
    switch section.id {
    case "imported": PickerDestination.yourStickers.help
    case "genmoji": PickerDestination.savedGenmoji.help
    case "kaomoji": PickerDestination.kaomoji.help
    default: section.title + "  ⌘[  ⌘]"
    }
  }

  private func pageButton(forward: Bool) -> some View {
    Button(action: onToggleSymbols) {
      NativeCategoryArtwork.icon(forward ? "chevron.forward" : "chevron.backward")
        .foregroundStyle(Color.ds.textPrimary)
        .frame(
          width: forward ? EmojiPickerMetrics.categoryChevronWidth : 22.5,
          height: EmojiPickerMetrics.categoryBarHeight
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(localized(forward ? "Forward" : "Back"))
    .help(
      forward
        ? PickerDestination.symbols.help
        : localized("Emoji") + "  " + PickerDestination.symbols.shortcut
    )
  }
}

private struct SearchSkeleton: View {
  let animating: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  private static let symbols = [
    "face.smiling.inverse", "heart.fill", "sparkle", "cloud.fill", "leaf.fill", "star.fill"
  ]
  private let reach = 2.0

  var body: some View {
    Group {
      if animating {
        let end = Double(Self.symbols.count - 1) + reach
        KeyframeAnimator(initialValue: -reach, repeating: true) { position in
          row(highlight: position)
        } keyframes: { _ in
          MoveKeyframe(-reach)
          LinearKeyframe(end, duration: (end + reach) * Double.ds.motion.standard)
        }
      } else {
        row(highlight: -reach)
      }
    }
    .frame(height: EmojiPickerMetrics.emojiCellSize)
    .allowsHitTesting(false)
  }

  private func row(highlight: Double) -> some View {
    let size = EmojiPickerMetrics.emojiFontSize * 0.78
    let opacity = contrast == .increased ? 0.26 : 0.14
    return HStack(spacing: 0) {
      ForEach(Self.symbols.indices, id: \.self) { index in
        let distance = min(abs(highlight - Double(index)) / reach, 1)
        let emphasis = (1 + cos(.pi * distance)) / 2
        Image(systemName: Self.symbols[index])
          .resizable()
          .scaledToFit()
          .foregroundStyle(Color.primary.opacity(opacity + emphasis * 0.13).gradient)
          .frame(width: size, height: size)
          .frame(maxWidth: .infinity)
      }
    }
  }
}

enum NativeCategoryArtwork {
  @ViewBuilder static func icon(_ symbol: String) -> some View {
    if let image = images[symbol] {
      Image(nsImage: image).renderingMode(.template)
    } else {
      Image(systemName: symbol).font(.system(size: EmojiPickerMetrics.categorySymbolSize))
    }
  }

  private static let images: [String: NSImage] = {
    guard NativePickerSupport.enabled else { return [:] }
    let symbols = [
      ("clock", "clock", "Recents"),
      ("face.smiling", "emoji.face.grinning", "People"),
      ("dog", "emoji.dog.face", "Nature"),
      ("fork.knife", "emoji.apple", "FoodAndDrink"),
      ("soccerball", "emoji.soccer.ball", "Activity"),
      ("car", "emoji.automobile", "TravelAndPlaces"),
      ("lightbulb", "lightbulb", "Objects"),
      ("heart", "emoji.heart", "Symbols"),
      ("flag", "flag", "Flags"),
      ("face.smiling.inverse", "sticker", "Custom")
    ]
    let selector = NSSelectorFromString("imageWithPrivateSystemSymbolName:")
    let method = class_getClassMethod(NSImage.self, selector)
    let supported =
      method.flatMap(method_getTypeEncoding).map { String(cString: $0) }
      == "@24@0:8@16"
    return Dictionary(
      uniqueKeysWithValues: symbols.compactMap { key, symbol, asset in
        if supported,
          let image = NSImage.perform(selector, with: symbol)?.takeUnretainedValue() as? NSImage
        {
          return (key, image)
        }
        return NSImage(named: "NativeCategory" + asset).map { (key, $0) }
      })
  }()
}
