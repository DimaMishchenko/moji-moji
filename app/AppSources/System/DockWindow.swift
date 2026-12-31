import AppKit
import SwiftUI

final class DockWindow: NSWindow {
  private var showsDockIcon = false

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.type == .keyDown, isKeyWindow, attachedSheet == nil,
      event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
      event.characters(byApplyingModifiers: .command)?.lowercased() == "w",
      styleMask.contains(.closable)
    {
      if !event.isARepeat { performClose(nil) }
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  func present() {
    showsDockIcon = true
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    if isMiniaturized { deminiaturize(nil) }
    makeKeyAndOrderFront(nil)
  }

  func dismiss() {
    orderOut(nil)
    releaseDockIcon()
  }

  override func close() {
    super.close()
    releaseDockIcon()
  }

  private func releaseDockIcon() {
    guard showsDockIcon else { return }
    showsDockIcon = false
    if !NSApp.windows.contains(where: { ($0 as? DockWindow)?.showsDockIcon == true }) {
      NSApp.setActivationPolicy(.accessory)
    }
  }
}

extension NSWindow {
  func setFullSizeContent<Content: View>(_ rootView: Content, size: CGSize) {
    let container = NSView(frame: .init(origin: .zero, size: size))
    let host = NSHostingView(rootView: rootView.appLanguage())
    host.sizingOptions = []
    host.safeAreaRegions = []
    host.frame = container.bounds
    host.autoresizingMask = [.width, .height]
    container.addSubview(host)
    contentView = container
    setFrame(.init(origin: frame.origin, size: size), display: false)
  }
}
