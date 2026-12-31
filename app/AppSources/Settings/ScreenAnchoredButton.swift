import AppKit
import SwiftUI

struct ScreenAnchoredButton: View {
  let title: String
  let action: (CGRect) -> Void
  @State private var anchor = NSView()

  var body: some View {
    Button(title, action: activate)
      .fixedSize()
      .background { ScreenAnchor(view: anchor).allowsHitTesting(false) }
      .keyboardActivatable(activate)
  }

  private func activate() {
    guard let window = anchor.window else { return }
    action(window.convertToScreen(anchor.convert(anchor.bounds, to: nil)))
  }
}

struct ScreenAnchor: NSViewRepresentable {
  let view: NSView

  func makeNSView(context: Context) -> NSView { view }
  func updateNSView(_ nsView: NSView, context: Context) {}

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }
}
