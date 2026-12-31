import AppKit
import DesignSystem
import SwiftUI

final class OnboardingAccessGuide {
  private let panel: NSPanel
  private let settings: AppSettings
  private let onBack: () -> Void
  private var limited: Bool
  private var settingsBounds: NSRect?
  private var placementAttempts = 0

  init(limited: Bool, settings: AppSettings, onBack: @escaping () -> Void) {
    self.limited = limited
    self.settings = settings
    self.onBack = onBack
    let size: CGSize
    if #available(macOS 27.3, *) {
      size = .init(width: 396, height: 550)
    } else {
      size = .init(width: 320, height: 292)
    }
    panel = NSPanel(
      contentRect: .init(origin: .zero, size: size),
      styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
      backing: .buffered, defer: false)
    updateTitle()
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.isReleasedWhenClosed = false
    panel.isRestorable = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    configureContent()
  }

  func updateTitle() {
    panel.title = localized("Moji Moji Access Guide")
  }

  private func configureContent() {
    panel.setFullSizeContent(
      AccessGuideContent(limited: limited, settings: settings, onBack: onBack),
      size: panel.frame.size)
  }

  func show(beside window: NSWindow) {
    let visible = window.screen?.visibleFrame ?? window.frame
    place(in: visible, beside: nil)
    panel.level = .floating
    panel.orderFrontRegardless()
    followSettings()
  }

  func close() { panel.close() }

  func setLimited(_ limited: Bool) {
    guard limited != self.limited else { return }
    self.limited = limited
    configureContent()
  }

  func followSettings() {
    let workspace = NSWorkspace.shared
    let inSettings =
      workspace.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences"
    panel.level = inSettings || NSApp.isActive ? .floating : .normal
    if !inSettings, NSApp.isActive, NSApp.keyWindow == nil, panel.isVisible {
      panel.makeKey()
    }
    guard inSettings, placementAttempts < 8,
      let pid = workspace.frontmostApplication?.processIdentifier
    else { return }
    placementAttempts += 1
    guard let bounds = Self.settingsWindowBounds(for: pid), bounds != settingsBounds,
      let screen = NSScreen.screens.first(where: {
        $0.frame.contains(CGPoint(x: bounds.midX, y: bounds.midY))
      })
    else { return }
    settingsBounds = bounds
    place(in: screen.visibleFrame, beside: bounds)
  }

  private static func settingsWindowBounds(for pid: pid_t) -> CGRect? {
    guard
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    for window in windows {
      guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
        window[kCGWindowLayer as String] as? Int == 0,
        let raw = window[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: raw),
        frame.width > 500, frame.height > 360
      else { continue }
      return MojiMojiPanelGeometry.appKitRect(
        fromTopLeftRect: frame, primaryScreenHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }
    return nil
  }

  private func place(in visible: CGRect, beside settings: CGRect?) {
    let gap: CGFloat = 12
    let width = panel.frame.width
    let height = panel.frame.height
    let left = visible.minX + gap
    let right = visible.maxX - gap - width
    var x = left
    if let settings {
      if settings.minX - width - gap >= left {
        x = settings.minX - width - gap
      } else if settings.maxX + gap <= right {
        x = settings.maxX + gap
      } else if visible.maxX - settings.maxX > settings.minX - visible.minX {
        x = right
      }
    }
    let y = (settings ?? visible).midY - height / 2
    panel.setFrameOrigin(
      .init(x: x, y: max(visible.minY + gap, min(y, visible.maxY - height - gap))))
  }
}

private struct AccessGuideContent: View {
  let limited: Bool
  let settings: AppSettings
  let onBack: () -> Void
  private enum Detail { case help, explanation }
  @State private var detail: Detail?

  var body: some View {
    Group {
      if #available(macOS 27.3, *) {
        VStack(spacing: .ds.spacing.sm) {
          header
          ScrollView {
            instructions
              .fixedSize(horizontal: false, vertical: true)
              .padding(.vertical, .ds.spacing.xs)
          }
          .scrollBounceBehavior(.basedOnSize)
          .scrollClipDisabled()
          .defaultScrollAnchor(.center, for: .alignment)
          if detail == nil {
            Button {
              detail = .explanation
            } label: {
              Label("Why five warnings?", systemImage: "hand.raised")
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, .ds.spacing.md)
                .multilineTextAlignment(.center)
                .padding(.vertical, .ds.spacing.xs)
                .frame(minHeight: 32)
                .background(.regularMaterial, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .keyboardActivatable { detail = .explanation }
          } else {
            Button("Show steps") { detail = nil }
              .buttonStyle(OnboardingSecondaryButtonStyle())
              .keyboardActivatable { detail = nil }
          }
        }
        .padding(.horizontal, .ds.spacing.md)
        .padding(.vertical, .ds.spacing.lg)
      } else {
        switchGuide
      }
    }
    .font(.system(size: 15))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { OnboardingBackground() }
    .ignoresSafeArea()
  }

  @ViewBuilder private var instructions: some View {
    switch detail {
    case .help:
      help
    case .explanation:
      VStack(spacing: .ds.spacing.md) {
        Text(AccessFacts.scope)
          .font(.system(size: 14))
          .multilineTextAlignment(.center)
        AccessFacts(searchesSelection: settings.prefillSelectedText, compact: true)
      }
    case nil:
      if limited { limitedSteps } else { FullAccessSteps() }
    }
  }

  private var title: String {
    switch detail {
    case .help: localized("Need help?")
    case .explanation: localized("Why five warnings?")
    case nil: limited ? localized("Switch to full access") : localized("Allow full access")
    }
  }

  private var header: some View {
    Text(title).font(.system(size: 20, weight: .bold, design: .rounded))
      .accessibilityAddTraits(.isHeader)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 30)
      .padding(.horizontal, 38)
      .overlay(alignment: .leading) { backButton }
      .overlay(alignment: .trailing) {
        if detail == nil && !limited {
          headerButton(localized("Need help?"), symbol: "questionmark") { detail = .help }
            .help("Can’t find Moji Moji?")
        }
      }
  }

  private var backButton: some View {
    headerButton(
      detail == nil ? localized("Back to Moji Moji") : localized("Back to steps"),
      symbol: "chevron.backward"
    ) {
      if detail == nil { onBack() } else { detail = nil }
    }
    .keyboardShortcut(.cancelAction)
  }

  private func headerButton(
    _ title: String, symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .semibold))
        .frame(width: 30, height: 30)
        .background(.regularMaterial, in: .circle)
        .contentShape(.circle)
    }
    .buttonStyle(.plain)
    .keyboardActivatable(action)
    .accessibilityLabel(title)
  }

  private var limitedSteps: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      Text("“Always” covers only the apps you chose.")
        .font(.system(size: 14))
      Divider()
      step(1, localized("Click Done if the list is open"))
      step(2, localized("Select Moji Moji in the main list"))
      VStack(alignment: .leading, spacing: .ds.spacing.xs) {
        appRow
        listControls(removing: true)
      }
      .padding(.leading, 32)
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isStaticText)
      .accessibilityLabel("Select \(appName) before clicking minus.")
      Divider()
      step(3, localized("Click − and confirm removal"))
      Text("This clears the permission. We’ll help you add Moji Moji back.")
        .font(.system(size: 14))
        .padding(.leading, 32)
    }
    .padding(.ds.spacing.lg)
    .onboardingCard(cornerRadius: 20)
  }

  private var help: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      Label("Can’t find the app?", systemImage: "magnifyingglass")
        .fontWeight(.semibold)
        .accessibilityAddTraits(.isHeader)
      Text("Click **+** and **Choose App**. Select \(appName), then click **Add**.")
      showInFinder
      Divider()
      Label("Clicked Choose Apps?", systemImage: "list.bullet")
        .fontWeight(.semibold)
        .accessibilityAddTraits(.isHeader)
      Text(
        "Click **Done**. If \(appName) is in the main list, select it and click **−**. Then add it again."
      )
    }
    .padding(.ds.spacing.lg)
    .onboardingCard(cornerRadius: 20)
  }

  private var showInFinder: some View {
    let reveal = {
      NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
    return Button("Show in Finder", action: reveal)
      .buttonStyle(.link)
      .keyboardActivatable(reveal)
  }

  private var switchGuide: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      HStack(spacing: .ds.spacing.xs) {
        backButton
        OnboardingAppIcon(size: 34)
        Text(.appName).font(.system(size: 16, weight: .semibold))
      }
      if detail == .help {
        Text("Click + and choose this copy of Moji Moji. You can find it in Finder.")
        VStack(alignment: .leading, spacing: .ds.spacing.sm) {
          showInFinder
          Button("Show steps") { detail = nil }
            .buttonStyle(.link)
            .keyboardActivatable { detail = nil }
        }
      } else {
        Text("Turn on Moji Moji.")
          .font(.system(size: 22, weight: .bold, design: .rounded))
          .accessibilityAddTraits(.isHeader)
        Text("Use the switch beside our icon. Confirm if macOS asks.")
          .foregroundStyle(.secondary)
        Button("Can’t find Moji Moji?") { detail = .help }
          .buttonStyle(.link)
          .keyboardActivatable { detail = .help }
      }
    }
    .padding(.horizontal, .ds.spacing.lg)
  }

}

struct FullAccessSteps: View {
  var previewStep: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      if previewStep == nil || previewStep == 1 {
        step(1, localized("Click + and select Moji Moji"))
        HStack(spacing: .ds.spacing.sm) {
          listControls(removing: false)
          VStack(alignment: .leading, spacing: .ds.spacing.xxs) {
            Text("Recently Requested")
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(.secondary)
              .padding(.leading, .ds.spacing.xs)
            appRow
          }
        }
        .padding(.horizontal, .ds.spacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Find \(appName) under Recently Requested in the Add menu.")
      }
      if previewStep == nil { Divider() }
      if previewStep == nil || previewStep == 2 {
        step(2, localized("Click the gray button on the left"))
        overrideButtons
      }
      if previewStep == nil { Divider() }
      if previewStep == nil || previewStep == 3 {
        step(3, localized("Review all five warnings"))
        Text("Click **OK** for each warning as you scroll down. Then click **Allow**.")
          .font(.system(size: 14))
          .padding(.leading, 32)
        Label("Confirm on your Mac", systemImage: "touchid")
          .font(.system(size: 14, weight: .medium))
          .padding(.leading, 32)
          .accessibilityLabel("Confirm with Touch ID or your Mac password.")
      }
    }
    .multilineTextAlignment(.leading)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, .ds.spacing.md)
    .padding(.vertical, .ds.spacing.lg)
    .onboardingCard(cornerRadius: 20)
  }

  private var overrideButtons: some View {
    HStack(spacing: .ds.spacing.xxs) {
      dialogLabel(localized("Override System Protections"))
        .overlay { highlight }
        .overlay(alignment: .bottomTrailing) {
          Image(systemName: "cursorarrow")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.primary)
            .shadow(color: .init(nsColor: .windowBackgroundColor), radius: 1)
            .offset(x: 4, y: 12)
        }
      Spacer(minLength: .ds.spacing.xxs)
      dialogLabel(localized(.permissionDialogCancel))
      dialogLabel(localized("Choose Apps"), primary: true).opacity(0.65)
    }
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel("Choose Override System Protections at the bottom left.")
  }

  private func dialogLabel(_ text: String, primary: Bool = false) -> some View {
    Text(text)
      .font(.system(size: previewStep == nil ? 11 : 13, weight: .medium))
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, 5)
      .padding(.horizontal, 5)
      .frame(minHeight: 24)
      .foregroundStyle(primary ? Color.white : .primary)
      .background(primary ? Color.blue : .primary.opacity(0.1), in: .rect(cornerRadius: 7))
  }

}

private extension View {
  var appName: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? ProcessInfo.processInfo.processName
  }

  var appRow: some View {
    HStack(spacing: .ds.spacing.xs) {
      OnboardingAppIcon(size: 24)
      Text(appName)
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, .ds.spacing.xs)
    .padding(.vertical, .ds.spacing.xxs)
    .background(.tint.opacity(0.13), in: .rect(cornerRadius: 7))
    .overlay { highlight }
  }

  func listControls(removing: Bool) -> some View {
    HStack(spacing: 0) {
      Image(systemName: "plus").frame(width: 26, height: 24)
        .overlay { if !removing { highlight } }
      Image(systemName: "minus").frame(width: 26, height: 24)
        .overlay { if removing { highlight } }
    }
    .font(.system(size: 13, weight: .medium))
    .background(.primary.opacity(0.08), in: .rect(cornerRadius: 7))
  }

  var highlight: some View {
    RoundedRectangle(cornerRadius: 7).strokeBorder(.tint, lineWidth: 2)
  }

  func step(_ number: Int, _ label: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: .ds.spacing.xs) {
      Text(number, format: .number)
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .frame(width: 24, height: 24)
        .foregroundStyle(Color.ds.link)
        .background(Color.ds.primary.opacity(0.12), in: .circle)
      Text(label).fontWeight(.semibold)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}
