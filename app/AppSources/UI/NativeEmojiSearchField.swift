import AppKit
import SwiftUI

enum CopyImageShortcut {
  static let key = "c"
  static let modifiers: NSEvent.ModifierFlags = [.command, .shift]

  static func matches(_ event: NSEvent) -> Bool {
    event.modifierFlags.intersection([.command, .control, .option, .shift]) == modifiers
      && event.characters(byApplyingModifiers: .command)?.lowercased() == key
  }
}

struct NativeEmojiSearchField: NSViewRepresentable {
  @Environment(\.mojiMojiPresentation) private var presentation
  @Binding var text: String
  let onFocusSearch: () -> Void
  let onKeyDown: (NSEvent, NSTextView) -> Bool
  let onCopyImage: () -> Bool
  var isMediaSearch = false
  var showsSearchFocus = true
  let onShortcut: (NSEvent) -> Bool

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  func makeNSView(context: Context) -> NSSearchField {
    let field = EmojiSearchField()
    field.font = .systemFont(ofSize: EmojiPickerMetrics.searchFontSize)
    field.controlSize = .large
    field.drawsBackground = false
    field.backgroundColor = .clear
    field.cell?.isScrollable = true
    field.maximumRecents = 0
    field.sendsSearchStringImmediately = true
    field.sendsWholeSearchString = false
    field.delegate = context.coordinator
    field.target = context.coordinator
    field.action = #selector(Coordinator.searchChanged(_:))
    context.coordinator.installMonitor(for: field)
    presentation?.searchField = field
    return field
  }

  func updateNSView(_ field: NSSearchField, context: Context) {
    let switching = context.coordinator.parent.isMediaSearch != isMediaSearch
    if switching, let field = field as? EmojiSearchField {
      if isMediaSearch {
        context.coordinator.emojiSelection =
          field.currentEditor()?.selectedRange ?? field.previousSelection
      }
      field.abortEditing()
      (field.cell as? EmojiSearchFieldCell)?.resetEditor()
      field.previousSelection = isMediaSearch ? nil : context.coordinator.emojiSelection
    }
    context.coordinator.parent = self
    let becameEnabled = !context.coordinator.enabled && context.environment.isEnabled
    context.coordinator.enabled = context.environment.isEnabled
    field.isEnabled = context.environment.isEnabled
    let ring: NSFocusRingType = showsSearchFocus ? .default : .none
    if field.focusRingType != ring { field.focusRingType = ring }
    if switching || context.coordinator.locale != context.environment.locale {
      context.coordinator.locale = context.environment.locale
      let rightToLeft = context.environment.layoutDirection == .rightToLeft
      field.userInterfaceLayoutDirection = rightToLeft ? .rightToLeft : .leftToRight
      field.alignment = rightToLeft ? .right : .left
      field.placeholderString =
        isMediaSearch ? "Search KLIPY" : localized(.pickerSearchPlaceholder)
      field.setAccessibilityLabel(field.placeholderString)
      field.setAccessibilityHelp(
        localized("Search up to \(EmojiSearchQuery.maximumCharacters) characters."))
      if let cell = field.cell as? NSSearchFieldCell {
        cell.searchButtonCell?.setAccessibilityLabel(localized("Search"))
        cell.cancelButtonCell?.setAccessibilityLabel(localized("Clear search"))
      }
    }
    if switching || context.coordinator.renderedText != text,
      (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
    {
      context.coordinator.renderedText = text
      if field.stringValue != text { field.stringValue = text }
    }
    if switching || becameEnabled {
      let selection =
        isMediaSearch
        ? NSRange(location: text.utf16.count, length: 0) : context.coordinator.emojiSelection
      Self.restoreFocus(to: field, selection: selection)
    }
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize, nsView: NSSearchField, context: Context
  ) -> CGSize? {
    CGSize(width: proposal.width ?? 265, height: EmojiPickerMetrics.searchHeight)
  }

  static func dismantleNSView(_ field: NSSearchField, coordinator: Coordinator) {
    coordinator.stop()
    field.delegate = nil
    field.target = nil
    field.action = nil
  }

  static func restoreFocus(to field: NSSearchField?, selection: NSRange? = nil) {
    DispatchQueue.main.async { [weak field] in
      guard let field = field as? EmojiSearchField, field.isEnabled, let window = field.window,
        window.isKeyWindow, field.currentEditor() == nil || selection != nil
      else { return }
      if field.currentEditor() == nil { window.makeFirstResponder(field) }
      if let editor = field.currentEditor() as? NSTextView,
        let range = selection ?? field.previousSelection,
        NSMaxRange(range) <= editor.string.utf16.count
      {
        editor.setSelectedRange(range)
      }
    }
  }

  final class Coordinator: NSObject, NSSearchFieldDelegate {
    var parent: NativeEmojiSearchField
    var locale: Locale?
    var renderedText: String?
    var enabled = true
    var emojiSelection: NSRange?
    private var monitor: Any?

    init(parent: NativeEmojiSearchField) {
      self.parent = parent
    }

    func installMonitor(for field: NSSearchField) {
      monitor = NSEvent.addLocalMonitorForEvents(
        matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
      ) { [weak self, weak field] event in
        guard let self, let field, let window = field.window, event.window === window else {
          return event
        }
        if event.type != .keyDown {
          if field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
            parent.onFocusSearch()
          } else if let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText() {
            (field as? EmojiSearchField)?.previousSelection = editor.selectedRange()
          }
          return event
        }
        if EmojiVariantAnchor.handlesKeyboard(in: window) { return event }
        if parent.onShortcut(event) {
          if let editor = field.currentEditor() as? NSTextView {
            (field as? EmojiSearchField)?.previousSelection = editor.selectedRange()
          }
          return nil
        }
        if CopyImageShortcut.matches(event) {
          if event.isARepeat { return nil }
          return parent.onCopyImage() ? nil : event
        }
        guard let editor = field.currentEditor() as? NSTextView,
          window.firstResponder === editor
        else { return event }
        return parent.onKeyDown(event, editor) ? nil : event
      }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
      parent.onFocusSearch()
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSSearchField else { return }
      searchChanged(field)
    }

    @objc func searchChanged(_ field: NSSearchField) {
      guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
      let value = EmojiSearchQuery.limited(field.stringValue)
      if value != field.stringValue { field.stringValue = value }
      if parent.text != value { parent.text = value }
    }

    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
  }
}

/// Let NSSearchField configure the cell during initialization. Replacing it
/// afterwards loses the editable, selectable, bezel and field-editor defaults.
private final class EmojiSearchField: NSSearchField {
  var previousSelection: NSRange?
  private var hasDrawn = false

  override func layout() {
    let editor = currentEditor() as? NSTextView
    let width = editor?.visibleRect.width
    super.layout()
    if let editor, let width, editor.visibleRect.width < width {
      editor.scrollRangeToVisible(editor.selectedRange())
    }
  }

  override func viewWillDraw() {
    super.viewWillDraw()
    if !hasDrawn {
      hasDrawn = true
      PickerPerformance.mark("FirstDraw")
    }
  }

  override class var cellClass: AnyClass? {
    get { EmojiSearchFieldCell.self }
    set {}
  }
}

private final class EmojiSearchFieldCell: NSSearchFieldCell {
  private var editor = EmojiSearchFieldEditor()

  func resetEditor() {
    editor = EmojiSearchFieldEditor()
  }

  override func fieldEditor(for controlView: NSView) -> NSTextView? {
    editor.isFieldEditor = true
    editor.isRichText = false
    editor.allowsUndo = true
    return editor
  }
}

private final class EmojiSearchFieldEditor: NSTextView {
  private let history = UndoManager()
  override var undoManager: UndoManager? { history }

  // AppKit can paste directly into text storage without calling insertText.
  // Route the plain-text paste through the same range-aware edit as typing;
  // clipping the entire field afterwards would erase the suffix and reset Undo.
  override func readSelection(
    from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType
  )
    -> Bool
  {
    guard isEditable, let text = pasteboard.string(forType: .string) else { return false }
    breakUndoCoalescing()
    insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    breakUndoCoalescing()
    return true
  }

  override func insertText(_ insertString: Any, replacementRange: NSRange) {
    let replacement: String
    if let value = insertString as? NSAttributedString {
      replacement = value.string
    } else if let value = insertString as? String {
      replacement = value
    } else {
      return
    }
    let range: NSRange
    if replacementRange.location != NSNotFound {
      range = replacementRange
    } else {
      range = hasMarkedText() ? markedRange() : selectedRange()
    }
    guard let selected = EmojiSearchQuery.editableRange(range, in: string) else {
      return
    }
    let prefix = String(string[..<selected.lowerBound])
    let suffix = String(string[selected.upperBound...])
    let edit = EmojiSearchQuery.edit(previous: string, range: range, replacement: replacement)
    if EmojiSearchQuery.accepts(prefix + suffix) {
      let insertedEnd = edit.text.utf16.count - suffix.utf16.count
      let acceptedRange = NSRange(
        location: prefix.utf16.count, length: max(0, insertedEnd - prefix.utf16.count))
      // A rejected keystroke at capacity must not add an empty undo operation.
      if acceptedRange.length == 0 && range.length == 0 && !hasMarkedText() { return }
      let accepted = (edit.text as NSString).substring(with: acceptedRange)
      super.insertText(accepted, replacementRange: range)
    } else {
      super
        .insertText(
          edit.text, replacementRange: NSRange(location: 0, length: string.utf16.count))
    }
    setSelectedRange(edit.selection)
  }
}
