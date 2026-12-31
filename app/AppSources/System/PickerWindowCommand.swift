import AppKit
import SwiftUI

enum PickerDestination: String, CaseIterable {
  case emoji = "1"
  case kaomoji = "2"
  case gifs = "3"
  case onlineStickers = "4"
  case symbols = "5"
  case yourStickers = "6"
  case savedGenmoji = "7"

  var shortcut: String { "⌘" + rawValue }
  var help: String { title + "  " + shortcut }

  var title: String {
    switch self {
    case .emoji: localized("Emoji")
    case .kaomoji: localized("Kaomoji")
    case .gifs: localized("GIFs")
    case .onlineStickers: localized("Stickers")
    case .symbols: localized(.emojiCategorySymbols)
    case .yourStickers: localized("Your stickers")
    case .savedGenmoji: localized("Saved Genmoji")
    }
  }
}

enum PickerWindowCommand: String {
  case settings = ","
  case shortcuts = "/"

  init?(event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard event.type == .keyDown, modifiers == .command || modifiers == [.command, .shift],
      let key = event.characters(byApplyingModifiers: modifiers)
    else { return nil }
    self.init(rawValue: key)
  }

  var page: MojiMojiSettingsView.Page {
    switch self {
    case .settings: .general
    case .shortcuts: .shortcuts
    }
  }
}

extension KeyboardShortcut {
  static let confirmDeletion = KeyboardShortcut("\u{7F}", modifiers: .command)
}

extension View {
  func keyboardActivatable(_ action: @escaping () -> Void) -> some View {
    modifier(KeyboardActivation(action: action))
  }
}

private struct KeyboardActivation: ViewModifier {
  let action: () -> Void
  @Environment(\.isEnabled) private var enabled
  @FocusState private var focused: Bool

  func body(content: Content) -> some View {
    if NSApp.isFullKeyboardAccessEnabled {
      content
    } else {
      content
        .focusable(enabled, interactions: .edit)
        .focused($focused)
        .onKeyPress(.space, phases: .down) { press in
          guard enabled, focused, press.modifiers.isEmpty else { return .ignored }
          action()
          return .handled
        }
    }
  }
}
