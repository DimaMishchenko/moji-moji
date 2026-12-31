import AppKit
import DesignSystem
import SwiftUI

struct OnlineMediaGrid: View {
  let model: OnlineMediaSearch
  @Environment(\.mojiMojiPresentation) private var presentation
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var scheme
  @State private var pointerAtNavigation: NSPoint?

  private var catalogPicker: some View {
    HStack(spacing: 0) {
      segment(.gifs)
      segment(.stickers)
    }
    .background {
      GeometryReader { proxy in
        Capsule()
          .fill(.clear)
          .glassEffect(
            .regular.tint(.white.opacity(scheme == .dark ? 0.12 : 0.58)).interactive(),
            in: Capsule()
          )
          .frame(width: proxy.size.width / 2)
          .frame(maxWidth: .infinity, alignment: model.catalog == .gifs ? .leading : .trailing)
      }
    }
    .padding(CGFloat.ds.spacing.xxs / 2)
    .background(Color.primary.opacity(0.075), in: Capsule())
    .animation(
      reduceMotion ? nil : .snappy(duration: 0.27, extraBounce: 0.03), value: model.catalog
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("GIFs and stickers")
  }

  private func segment(_ catalog: KlipyCatalog) -> some View {
    let destination: PickerDestination = catalog == .gifs ? .gifs : .onlineStickers
    let selected = model.catalog == catalog
    return Button {
      choose(catalog)
    } label: {
      Text(destination.title)
        .font(.ds.body.weight(selected ? .semibold : .medium))
        .lineLimit(1)
        .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.74))
        .frame(maxWidth: .infinity)
        .frame(height: EmojiPickerMetrics.searchHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focusable(false)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help(destination.help)
  }

  private func choose(_ catalog: KlipyCatalog) {
    model.switchCatalog(to: catalog)
    presentation?.restoreSearchFocus()
  }

  var body: some View {
    VStack(spacing: .ds.spacing.xs) {
      catalogPicker
        .padding(.horizontal, EmojiPickerMetrics.searchHorizontalInset)
        .padding(.top, .ds.spacing.xs)
      if !model.enabled {
        introduction
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        HStack {
          Text(model.trending ? localized("Trending") : localized("Results"))
            .accessibilityAddTraits(.isHeader)
          Spacer()
          Text(verbatim: "Powered by KLIPY")
            .foregroundStyle(Color.primary.opacity(0.68))
        }
        .font(.ds.caption.weight(.semibold))
        .padding(.horizontal, .ds.spacing.sm)
        if model.items.isEmpty {
          status.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          results.id(model.catalog)
          if model.downloadFailed {
            Label("Couldn’t load this image", systemImage: "exclamationmark.triangle")
              .font(.ds.callout)
              .padding(.bottom, .ds.spacing.sm)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var introduction: some View {
    VStack(spacing: .ds.spacing.sm) {
      Image(.onlineStickers)
        .resizable()
        .frame(width: .ds.spacing.xxl, height: .ds.spacing.xxl)
        .foregroundStyle(Color.ds.textSecondary)
        .accessibilityHidden(true)
      Text("GIFs and stickers").font(.ds.title3.weight(.semibold))
      Text(OnlineMediaSearch.disclosure)
        .foregroundStyle(Color.ds.textSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      Button("Browse KLIPY", action: model.enable)
        .keyboardShortcut(.defaultAction)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.top, .ds.spacing.xs)
    }
    .padding(.horizontal, .ds.spacing.xxl)
  }

  private var results: some View {
    ScrollViewReader { reader in
      ScrollView {
        grid
        status
          .padding(.bottom, .ds.spacing.sm)
      }
      .scrollIndicators(.hidden)
      .onChange(of: model.navigating ? model.selection : nil) {
        pointerAtNavigation = NSEvent.mouseLocation
        if let selected = model.selection { reader.scrollTo(selected) }
      }
      .onChange(of: model.menuIndex) { _, requested in
        if let requested { reader.scrollTo(requested) }
      }
    }
  }

  @ViewBuilder private var grid: some View {
    switch model.catalog {
    case .gifs:
      let layout = model.gifLayout
      HStack(alignment: .top, spacing: GIFLayout.spacing) {
        gifColumn(layout.columns[0])
        gifColumn(layout.columns[1])
      }
      .padding(.horizontal, EmojiPickerMetrics.searchHorizontalInset)
    case .stickers:
      LazyVGrid(
        columns: Array(
          repeating: GridItem(.flexible(), spacing: .ds.spacing.xxs),
          count: model.columns),
        spacing: .ds.spacing.xxs
      ) {
        ForEach(model.items.enumerated(), id: \.offset) { index, item in
          cell(item, at: index, size: CGSize(width: 84, height: 84))
            .id(index)
        }
      }
      .padding(.horizontal, EmojiPickerMetrics.gridHorizontalInset)
    }
  }

  private func gifColumn(_ tiles: [GIFLayout.Tile]) -> some View {
    LazyVStack(spacing: GIFLayout.spacing) {
      ForEach(tiles) { tile in
        cell(tile.item, at: tile.id, size: CGSize(width: GIFLayout.width, height: tile.imageHeight))
          .id(tile.id)
      }
    }
    .frame(width: GIFLayout.width, height: tiles.last?.bottom ?? 0, alignment: .top)
  }

  @ViewBuilder private var status: some View {
    switch model.phase {
    case .idle: EmptyView()
    case .loading:
      if model.items.isEmpty {
        MediaPlaceholders(columns: model.columns)
          .id(model.query)
      } else {
        ProgressView("Searching…").controlSize(.small)
      }
    case .failed(let issue):
      VStack(spacing: .ds.spacing.sm) {
        Group {
          switch issue {
          case .offline: Label("Try again when you’re online.", systemImage: "wifi.slash")
          case .rateLimited: Text("Too many requests. Try again later.")
          default: Text("Couldn’t load GIFs or stickers")
          }
        }
        .foregroundStyle(Color.ds.textSecondary)
        .multilineTextAlignment(.center)
        Button("Retry") {
          model.load()
          presentation?.restoreSearchFocus()
        }
        .help(localized("Retry") + "  ⌘R")
      }
      .padding(.horizontal, .ds.spacing.md)
    case .loaded:
      if model.hasNext {
        Button("Load more") { model.load() }
      } else if model.items.isEmpty {
        VStack(spacing: .ds.spacing.sm) {
          Text("No Results").foregroundStyle(Color.ds.textSecondary)
          if !model.trending {
            Button("Clear search") {
              model.edit("")
              presentation?.restoreSearchFocus()
            }
          }
        }
      }
    }
  }

  private func cell(_ item: KlipyItem, at index: Int, size: CGSize) -> some View {
    let gif = model.catalog == .gifs
    let highlighted = model.highlighted == index
    let label = model.label(at: index)
    return Button {
      model.select(index, action: .paste)
    } label: {
      VStack(spacing: 0) {
        OnlineMediaPreview(
          item: item, catalog: model.catalog, client: model.client,
          size: size, downloading: model.downloading == index
        ) {
          if index == model.items.count - 1, model.hasNext, model.phase == .loaded {
            model.load()
          }
        }
        .id(item)
        if let credit = item.attribution {
          Text(credit)
            .lineLimit(1)
            .truncationMode(.middle)
            .font(.ds.caption2)
            .foregroundStyle(Color.ds.textSecondary)
            .padding(.horizontal, .ds.spacing.xxs)
            .frame(height: gif ? GIFLayout.creditHeight : nil)
        }
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, gif ? 0 : .ds.spacing.xxs)
      .background(
        highlighted && !gif ? Color.accentColor.opacity(0.2) : .clear,
        in: RoundedRectangle(cornerRadius: .ds.radius.md)
      )
      .overlay {
        if highlighted && (gif || model.navigating && model.selection == index) {
          RoundedRectangle(cornerRadius: gif ? .ds.radius.sm : .ds.radius.md)
            .strokeBorder(.tint, lineWidth: model.navigating ? 2.5 : 2)
            .allowsHitTesting(false)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .focusable(false)
    .accessibilityLabel(label)
    .accessibilitySortPriority(-Double(index))
    .accessibilityAddTraits(highlighted ? .isSelected : [])
    .help(label)
    .onHover { inside in
      guard !inside || !model.navigating || pointerAtNavigation != NSEvent.mouseLocation
      else { return }
      model.hover(index, inside: inside)
    }
    .overlay {
      if model.menuIndex == index {
        KeyboardMenuAnchor(onDismiss: model.dismissMenu) {
          Button("Copy") {
            guard model.items.indices.contains(index), model.items[index] == item else { return }
            model.select(index, action: .copy)
          }
          .keyboardShortcut("c")
        }
        .accessibilityHidden(true)
      }
    }
    .contextMenu {
      Button("Copy") { model.select(index, action: .copy) }
    }
    .disabled(item.originalURL == nil)
  }
}

private struct MediaPlaceholders: View {
  let columns: Int
  @State private var waiting = false

  var body: some View {
    Grid(horizontalSpacing: GIFLayout.spacing, verticalSpacing: GIFLayout.spacing) {
      ForEach(0...columns, id: \.self) { _ in
        GridRow {
          ForEach(0..<columns, id: \.self) { _ in
            RoundedRectangle(cornerRadius: .ds.radius.sm)
              .fill(Color.primary.opacity(0.065))
          }
        }
      }
    }
    .padding(.horizontal, EmojiPickerMetrics.searchHorizontalInset)
    .overlay {
      if waiting { ProgressView().controlSize(.small) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Searching…")
    .task {
      do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
      waiting = true
    }
  }
}

private struct OnlineMediaPreview: View {
  let item: KlipyItem
  let catalog: KlipyCatalog
  let client: KlipyClient
  let size: CGSize
  let downloading: Bool
  let onVisible: () -> Void
  @State private var visible = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var image: NSImage?
  @State private var failed = false

  private var previewURLs: [URL] {
    visible ? item.previewURLs(reduceMotion: reduceMotion) : []
  }

  var body: some View {
    ZStack {
      if let image {
        EmojiAssetArtwork(
          image: image, animates: visible && !reduceMotion, size: size.height, width: size.width
        )
        .opacity(downloading ? 0.35 : 1)
      } else if failed || item.previewURL == nil {
        VStack(spacing: .ds.spacing.xxs) {
          Image(systemName: item.originalURL == nil ? "exclamationmark.triangle" : "photo")
          if !item.title.isEmpty { Text(item.title) }
        }
        .font(.ds.caption)
        .foregroundStyle(Color.ds.textSecondary)
        .lineLimit(3)
        .multilineTextAlignment(.center)
        .padding(.horizontal, .ds.spacing.xs)
      } else {
        RoundedRectangle(cornerRadius: .ds.radius.md)
          .fill(Color.primary.opacity(0.045))
      }
      if downloading { ProgressView().controlSize(.small) }
    }
    .frame(width: size.width, height: size.height)
    .background(catalog == .gifs ? Color.primary.opacity(0.055) : .clear)
    .clipShape(RoundedRectangle(cornerRadius: .ds.radius.sm))
    .animation(reduceMotion || image == nil ? nil : .easeOut(duration: 0.14), value: image != nil)
    .onScrollVisibilityChange(threshold: 0.01) { shown in
      visible = shown
      if shown { onVisible() }
    }
    .task(id: previewURLs) {
      failed = false
      guard visible else {
        image = nil
        return
      }
      do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
      for url in previewURLs {
        guard !Task.isCancelled else { return }
        guard let media = try? await client.preview(url), !Task.isCancelled else { continue }
        if let still = media.stillFrame {
          image = NSImage(cgImage: still, size: .zero)
          return
        }
        if let preview = NSImage(data: media.data) {
          image = preview
          return
        }
      }
      guard !Task.isCancelled else { return }
      image = nil
      failed = true
    }
    .accessibilityHidden(true)
  }

}
