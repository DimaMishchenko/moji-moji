import AppKit
import CoreText
import DesignSystem
import SwiftUI
import Synchronization

enum PickerCellRequest: Equatable {
  case variants(String)
  case menu(String)

  var itemID: String {
    switch self {
    case .variants(let id), .menu(let id): id
    }
  }
}

/// SwiftUI scrolls by row. One bridge per visible row keeps search edits
/// independent of the number of gestures, menus and actions on each item.
struct MojiMojiRow: NSViewRepresentable {
  let layout: MojiMojiNavigationLayout.Row
  let horizontalInset: CGFloat
  let selectedItemID: String?
  let followsSelection: Bool
  let usageStore: EmojiUsageStore?
  let onSelect: (EmojiSelection) -> Void
  let onCopy: EmojiCopyAction?
  let onRequestDeletion: (EmojiSelection) -> Void
  @Binding var cellRequest: PickerCellRequest?

  func makeNSView(context: Context) -> MojiMojiRowView {
    MojiMojiRowView()
  }

  func updateNSView(_ row: MojiMojiRowView, context: Context) {
    row.configure(
      self, rightToLeft: context.environment.layoutDirection == .rightToLeft,
      keyboardFocus: followsSelection,
      animates: !context.environment.accessibilityReduceMotion)
    row.setSelectionHint(pulse: context.environment.pulsePracticeSelection)
    if let request = cellRequest, let cell = row.cell(for: request.itemID) {
      DispatchQueue.main.async { [weak cell] in
        guard cellRequest == request, let cell, cell.item?.id == request.itemID,
          cell.window?.isVisible == true
        else { return }
        cellRequest = nil
        switch request {
        case .variants: cell.presentVariants()
        case .menu: _ = cell.accessibilityPerformShowMenu()
        }
      }
    }
  }

  static func dismantleNSView(_ view: MojiMojiRowView, coordinator: ()) {
    view.reset()
  }
}

final class MojiMojiRowView: NSView {
  override var isFlipped: Bool { true }
  private var cells: [MojiMojiCell] = []
  private var rowLayout: MojiMojiNavigationLayout.Row?
  private var inset: CGFloat = 0
  fileprivate var rightToLeft = false
  private var selectedColumn: Int?
  private var showsFocusRing = false
  private var pulse: CALayer?
  fileprivate var usageStore: EmojiUsageStore?
  fileprivate var onSelect: ((EmojiSelection) -> Void)?
  fileprivate var onCopy: EmojiCopyAction?
  fileprivate var onRequestDeletion: ((EmojiSelection) -> Void)?

  func configure(_ row: MojiMojiRow, rightToLeft: Bool, keyboardFocus: Bool, animates: Bool) {
    usageStore = row.usageStore
    onSelect = row.onSelect
    onCopy = row.onCopy
    onRequestDeletion = row.onRequestDeletion
    if rowLayout?.columns != row.layout.columns
      || rowLayout?.isKaomoji != row.layout.isKaomoji
      || inset != row.horizontalInset || self.rightToLeft != rightToLeft
    {
      inset = row.horizontalInset
      self.rightToLeft = rightToLeft
      needsLayout = true
      needsDisplay = true
    }
    rowLayout = row.layout
    while cells.count > row.layout.items.count {
      needsDisplay = true
      let cell = cells.removeLast()
      cell.reset()
      cell.removeFromSuperview()
    }
    var selected: Int?
    for (column, item) in row.layout.items.enumerated() {
      if column == cells.count {
        let cell = MojiMojiCell()
        cells.append(cell)
        addSubview(cell)
        needsLayout = true
      }
      if cells[column].item != item { needsDisplay = true }
      let isSelected = row.selectedItemID == item.id
      if isSelected { selected = column }
      cells[column]
        .configure(
          item, isSelected: isSelected, usageStore: row.usageStore, animates: animates)
    }
    let focused = keyboardFocus && selected != nil
    if selected != selectedColumn || focused != showsFocusRing {
      selectedColumn = selected
      showsFocusRing = focused
      needsDisplay = true
    }
  }

  func cell(for id: String) -> MojiMojiCell? {
    cells.first { $0.item?.id == id }
  }

  private func frame(for column: Int, selected: Bool = false) -> NSRect {
    guard let rowLayout else { return .zero }
    let rect = rowLayout.frame(
      for: column, in: bounds, inset: inset, rightToLeft: rightToLeft, selected: selected)
    return backingAlignedRect(rect, options: .alignAllEdgesNearest)
  }

  override func layout() {
    super.layout()
    for (column, cell) in cells.enumerated() {
      cell.frame = frame(for: column)
    }
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
    needsDisplay = true
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  private var selectionRect: NSRect? {
    selectedColumn.map { frame(for: $0, selected: true) }
  }

  private var cornerRadius: CGFloat {
    rowLayout?.isKaomoji == true
      ? EmojiPickerMetrics.kaomojiCornerRadius : EmojiPickerMetrics.selectionSize.height / 2
  }

  func setSelectionHint(pulse animate: Bool) {
    guard animate, let rect = selectionRect, let layer else {
      pulse?.removeFromSuperlayer()
      pulse = nil
      return
    }
    if let pulse {
      pulse.frame = rect
      return
    }
    let ring = CALayer()
    ring.frame = rect
    ring.cornerRadius = cornerRadius
    ring.borderColor = NSColor.controlAccentColor.cgColor
    ring.borderWidth = 3
    ring.opacity = 0
    layer.addSublayer(ring)
    pulse = ring
    let animation = CABasicAnimation(keyPath: "opacity")
    animation.fromValue = 0
    animation.toValue = 1
    animation.duration = PickerGuide.pulseDuration / 2
    animation.autoreverses = true
    animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    ring.add(animation, forKey: "pulse")
  }

  override func draw(_ dirtyRect: NSRect) {
    defer {
      if showsFocusRing, let rect = selectionRect?.insetBy(dx: 1, dy: 1) {
        let ring = NSBezierPath(
          roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        NSColor.controlAccentColor.setStroke()
        ring.lineWidth = 2
        ring.stroke()
      }
    }
    if rowLayout?.isKaomoji == true {
      let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      for (column, cell) in cells.enumerated() where cell.frame.intersects(dirtyRect) {
        guard let glyph = cell.kaomojiGlyph else { continue }
        let opacity =
          column == selectedColumn ? EmojiPickerMetrics.selectionOpacity : dark ? 0.07 : 0.05
        fill(cell.frame, opacity: opacity)
        glyph.draw(in: cell.frame)
      }
      return
    }
    if let rect = selectionRect { fill(rect, opacity: EmojiPickerMetrics.selectionOpacity) }
    // A Core Animation display list can have a 1:1 transform on a Retina
    // window. Use the actual backing size for a pixel-aligned cached image.
    let scale = window?.backingScaleFactor ?? convertToBacking(NSSize(width: 1, height: 1)).width
    for cell in cells where cell.frame.intersects(dirtyRect) {
      guard let selection = cell.item?.selection, selection.asset == nil else { continue }
      EmojiGlyph.draw(selection, in: cell.frame, scale: scale)
    }
  }

  private func fill(_ rect: NSRect, opacity: CGFloat) {
    NSColor.labelColor.withAlphaComponent(opacity).setFill()
    NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
  }

  func reset() {
    setSelectionHint(pulse: false)
    selectedColumn = nil
    showsFocusRing = false
    rowLayout = nil
    for cell in cells { cell.reset() }
    onSelect = nil
    onCopy = nil
    onRequestDeletion = nil
    usageStore = nil
  }
}

final class MojiMojiCell: NSView {
  private(set) var item: MojiMojiItem?
  private(set) var kaomojiGlyph: KaomojiGlyph?
  private var row: MojiMojiRowView? { superview as? MojiMojiRowView }
  private var anchor: EmojiVariantAnchor?
  private var artwork: NSImageView?
  private var press: NSPoint?
  private var selected = false
  private var hasVariants = false

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  func configure(
    _ item: MojiMojiItem, isSelected: Bool, usageStore: EmojiUsageStore?, animates: Bool
  ) {
    if selected != isSelected {
      selected = isSelected
      setAccessibilitySelected(selected)
    }
    if self.item != item {
      if self.item == nil {
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
      }
      reset()
      self.item = item
      setAccessibilityLabel(item.accessibilityLabel)
      if item.selection.isKaomoji {
        kaomojiGlyph = KaomojiGlyph(item.selection.value)
        toolTip = item.accessibilityLabel
      } else if usageStore != nil, EmojiBrowserCatalog.shared.hasVariants(for: item.selection) {
        hasVariants = true
        setAccessibilityCustomActions([
          NSAccessibilityCustomAction(name: localized("Variants")) { [weak self] in
            guard let self, self.item == item else { return false }
            self.presentVariants()
            return true
          }
        ])
      }
    }
    guard let asset = item.selection.asset, let usageStore else { return }
    let image = usageStore.image(for: item.selection)
    let view: NSImageView
    if let artwork {
      view = artwork
    } else {
      view = NSImageView()
      view.imageScaling = .scaleProportionallyUpOrDown
      view.setAccessibilityElement(false)
      artwork = view
      addSubview(view)
      needsLayout = true
    }
    if let image {
      if view.image !== image { view.image = image }
      view.animates = animates && asset.kind == .image
      toolTip = nil
    } else {
      view.image = NSImage(
        systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
      view.animates = false
      toolTip = localized("Original image unavailable. You can delete it or import it again.")
    }
  }

  func reset() {
    press = nil
    item = nil
    kaomojiGlyph = nil
    toolTip = nil
    if let anchor {
      anchor.cancel()
      anchor.removeFromSuperview()
      self.anchor = nil
    }
    if hasVariants {
      hasVariants = false
      setAccessibilityCustomActions(nil)
    }
    if let artwork {
      artwork.animates = false
      artwork.removeFromSuperview()
      self.artwork = nil
    }
  }

  override func layout() {
    super.layout()
    let side = EmojiPickerMetrics.emojiFontSize
    artwork?.frame = NSRect(
      x: bounds.midX - side / 2, y: bounds.midY - side / 2 + 1, width: side, height: side)
  }

  private func variantAnchor() -> EmojiVariantAnchor? {
    guard hasVariants, let item else { return nil }
    if let anchor { return anchor }
    let anchor = EmojiVariantAnchor(frame: bounds)
    anchor.autoresizingMask = [.width, .height]
    anchor.identity = item.id
    anchor.selection = item.selection
    anchor.onSelect = { [weak self] variant in
      guard let self, self.item == item, let row = self.row,
        let base = EmojiBrowserCatalog.shared.base(for: item.selection)
      else { return }
      if row.usageStore?.setPreferredSelection(variant, for: base) == false { NSSound.beep() }
      row.onSelect?(variant)
    }
    self.anchor = anchor
    addSubview(anchor)
    return anchor
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    super.hitTest(point) == nil ? nil : self
  }

  override func mouseDown(with event: NSEvent) {
    press = event.locationInWindow
    if let window {
      variantAnchor()?.beginPress(at: window.convertPoint(toScreen: event.locationInWindow))
    }
  }

  override func mouseDragged(with event: NSEvent) {
    if let press, hypot(press.x - event.locationInWindow.x, press.y - event.locationInWindow.y) > 6
    {
      self.press = nil
    }
  }

  override func mouseUp(with event: NSEvent) {
    defer { press = nil }
    guard press != nil, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    _ = accessibilityPerformPress()
  }

  override func accessibilityPerformPress() -> Bool {
    guard let item, let select = row?.onSelect, window?.isVisible == true else { return false }
    select(item.selection)
    return true
  }

  func presentVariants() {
    press = nil
    variantAnchor()?.present(tracking: false)
  }

  override func accessibilityPerformShowMenu() -> Bool {
    guard let menu = contextMenu() else { return false }
    return menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX, y: bounds.midY), in: self)
  }

  override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

  private enum Command: Int { case variants, favorite, recent, copy, copyImage, delete }

  private func contextMenu() -> NSMenu? {
    guard let item, let row, let usageStore = row.usageStore else { return nil }
    let menu = NSMenu()
    menu.userInterfaceLayoutDirection = row.rightToLeft ? .rightToLeft : .leftToRight
    func add(_ title: String, _ command: Command) {
      let entry = menu.addItem(
        withTitle: title, action: #selector(performCommand(_:)), keyEquivalent: "")
      entry.target = self
      entry.tag = command.rawValue
      entry.representedObject = item
      switch command {
      case .copyImage:
        entry.keyEquivalent = CopyImageShortcut.key
        entry.keyEquivalentModifierMask = CopyImageShortcut.modifiers
      case .copy: entry.keyEquivalent = "c"
      case .favorite: entry.keyEquivalent = "d"
      case .variants:
        entry.keyEquivalent = " "
        entry.keyEquivalentModifierMask = []
      case .recent, .delete: break
      }
    }
    if hasVariants { add(localized(.pickerVariantsMenuTitle), .variants) }
    add(
      usageStore.isFavorite(item.selection)
        ? localized("Remove from Favorites") : localized("Add to Favorites"),
      .favorite)
    if item.id.hasPrefix("recent:") { add(localized("Remove from Recents"), .recent) }
    if row.onCopy != nil {
      add(localized("Copy"), .copy)
      if item.selection.canCopyAsImage { add(localized("Copy as Image"), .copyImage) }
    }
    if usageStore.canDeleteImported(item.selection) {
      menu.addItem(.separator())
      add(localized("Delete…"), .delete)
    }
    return menu
  }

  @objc private func performCommand(_ sender: NSMenuItem) {
    guard let expected = sender.representedObject as? MojiMojiItem, expected == item,
      let row, let usageStore = row.usageStore, let command = Command(rawValue: sender.tag)
    else { return }
    let selection = expected.selection
    switch command {
    case .variants: presentVariants()
    case .favorite: if !usageStore.toggleFavorite(selection) { NSSound.beep() }
    case .recent: usageStore.removeRecent(selection)
    case .copy: row.onCopy?(selection, .original)
    case .copyImage: row.onCopy?(selection, .image)
    case .delete: row.onRequestDeletion?(selection)
    }
  }
}

nonisolated struct KaomojiGlyph {
  private static let font = NSFont.systemFont(ofSize: EmojiPickerMetrics.kaomojiFontSize)
  private let line: CTLine
  let bounds: CGRect

  init(_ value: String) {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: Self.font, .ligature: 0,
      .writingDirection: [
        NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.override.rawValue
      ],
      kCTForegroundColorFromContextAttributeName as NSAttributedString.Key: true
    ]
    line = CTLineCreateWithAttributedString(
      NSAttributedString(string: value, attributes: attributes))
    bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
  }

  @MainActor func draw(in frame: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext, !bounds.isEmpty else { return }
    let scale = min(
      1, (frame.width - 2 * EmojiPickerMetrics.kaomojiTextInset) / bounds.width,
      (frame.height - 4) / bounds.height)
    context.saveGState()
    context.setFillColor(NSColor.labelColor.cgColor)
    context.translateBy(x: frame.midX, y: frame.midY)
    context.scaleBy(x: scale, y: -scale)
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
    CTLineDraw(line, context)
    context.restoreGState()
  }
}

/// Core Text decodes a color bitmap on every draw, even for an existing line.
/// Cache just the catalog artwork at the destination display scale. Neither
/// user text nor library images pass through this renderer.
enum EmojiGlyph {
  private static let renderer = Renderer(
    side: EmojiPickerMetrics.emojiCellSize, fontSize: EmojiPickerMetrics.emojiFontSize)

  static func prepareFirstPage() async {
    guard let section = EmojiBrowserCatalog.shared.sections.first,
      let scale = NSScreen.main?.backingScaleFactor
    else { return }
    let count =
      EmojiPickerMetrics.columnCount
      * Int(
        ceil(
          EmojiPickerMetrics.scrollHeight
            / (EmojiPickerMetrics.emojiCellSize + EmojiPickerMetrics.rowSpacing)))
    let values = section.items.prefix(count).map(\.selection.value)
    await renderer.prepare(values, scale: scale)
  }

  static func draw(_ selection: EmojiSelection, in frame: NSRect, scale: CGFloat) {
    if !selection.isSymbol,
      let context = NSGraphicsContext.current?.cgContext,
      let image = renderer.image(for: selection.value, scale: scale)
    {
      context.saveGState()
      context.translateBy(x: frame.minX, y: frame.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(image, in: CGRect(origin: .zero, size: frame.size))
      context.restoreGState()
      return
    }
    let value = selection.value as NSString
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: EmojiPickerMetrics.emojiFontSize),
      .foregroundColor: NSColor.textColor
    ]
    let size = value.size(withAttributes: attributes)
    value.draw(
      at: NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + 1),
      withAttributes: attributes)
  }

  private nonisolated final class Renderer: Sendable {
    private let side: CGFloat
    private let fontSize: CGFloat
    private let images: Mutex<NSCache<NSString, CGImage>>

    init(side: CGFloat, fontSize: CGFloat) {
      self.side = side
      self.fontSize = fontSize
      let cache = NSCache<NSString, CGImage>()
      cache.countLimit = 512
      cache.totalCostLimit = 12 * 1_048_576
      images = Mutex(cache)
    }

    @concurrent func prepare(_ values: [String], scale: CGFloat) async {
      for value in values {
        guard !Task.isCancelled else { return }
        autoreleasepool { _ = image(for: value, scale: scale) }
      }
    }

    func image(for value: String, scale: CGFloat) -> CGImage? {
      guard scale > 0, scale <= 4 else { return nil }
      let pixels = Int((side * scale).rounded(.up))
      let key = "\(pixels):\(value)" as NSString
      if let image = images.withLock({ $0.object(forKey: key) }) { return image }

      guard
        let image = EmojiBitmap.render(
          value, pixels: pixels, fontSize: fontSize * CGFloat(pixels) / side)
      else { return nil }
      images.withLock { $0.setObject(image, forKey: key, cost: image.bytesPerRow * pixels) }
      return image
    }
  }
}

struct EmojiAssetArtwork: NSViewRepresentable {
  let image: NSImage
  let animates: Bool
  var size: CGFloat = EmojiPickerMetrics.emojiFontSize
  var width: CGFloat?

  func makeNSView(context: Context) -> NSImageView {
    let view = NSImageView()
    view.imageScaling = .scaleProportionallyUpOrDown
    view.setAccessibilityElement(false)
    return view
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize, nsView: NSImageView, context: Context
  ) -> CGSize? {
    CGSize(width: width ?? size, height: size)
  }

  func updateNSView(_ view: NSImageView, context: Context) {
    if view.image !== image { view.image = image }
    view.animates = animates
  }
}
