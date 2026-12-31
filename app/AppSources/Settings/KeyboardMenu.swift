import AppKit
import SwiftUI

struct KeyboardMenu<Content: View, Label: View>: View {
  @ViewBuilder let content: () -> Content
  @ViewBuilder let label: () -> Label
  @State private var request = 0

  var body: some View {
    Menu(content: content, label: label)
      .background { KeyboardMenuAnchor(request: request, content: content) }
      .keyboardActivatable { request += 1 }
  }
}

struct KeyboardMenuAnchor<Content: View>: View {
  var request: Int?
  var onDismiss: (() -> Void)?
  @ViewBuilder let content: () -> Content
  @State private var anchor = NSView()

  var body: some View {
    ScreenAnchor(view: anchor)
      .allowsHitTesting(false)
      .onChange(of: request, initial: request == nil) {
        Task { @MainActor in
          await Task.yield()
          defer { onDismiss?() }
          guard anchor.window?.isKeyWindow == true else { return }
          let menu = NSHostingMenu(rootView: content().appLanguage())
          menu.minimumWidth = anchor.bounds.width
          menu.popUp(positioning: nil, at: .zero, in: anchor)
        }
      }
  }
}
