import AccessibilitySupport
import AppKit
import Observation
import SwiftUI

@Observable
final class OnboardingController: NSObject, NSWindowDelegate {
  let settings: AppSettings
  let launchAtLogin: LaunchAtLogin
  let shortcut: SystemShortcutMonitor
  let searchStore: EmojiSearchStore
  let services: EmojiSearchServices
  private let usageStore: EmojiUsageStore

  private(set) var access = AccessibilityPermission.Status.notGranted
  private(set) var isWindowVisible = false
  private(set) var requestedAccess = false
  private(set) var shortcutPresses = 0
  private(set) var practiceSelection: EmojiSelection?
  private(set) var motion: OnboardingMotion?
  @ObservationIgnored private var hasWelcomed = false
  @ObservationIgnored private var window: DockWindow?
  @ObservationIgnored private var guide: OnboardingAccessGuide?
  private var practicePanel: NSPanel?
  @ObservationIgnored private var observation: Task<Void, Never>?

  init(
    settings: AppSettings, launchAtLogin: LaunchAtLogin, shortcut: SystemShortcutMonitor,
    searchStore: EmojiSearchStore, usageStore: EmojiUsageStore, services: EmojiSearchServices
  ) {
    self.settings = settings
    self.launchAtLogin = launchAtLogin
    self.shortcut = shortcut
    self.searchStore = searchStore
    self.usageStore = usageStore
    self.services = services
  }

  var needsShortcut: Bool {
    settings.onboarding.step == .practice || settings.onboarding.isFinished
  }

  var isKey: Bool { window?.isKeyWindow == true }
  var isPracticePickerOpen: Bool { practicePanel != nil }
  var isSettingUp: Bool { !settings.onboarding.isFinished || practiceSelection != nil }

  func resumeIfNeeded() {
    if isSettingUp || !AccessibilityPermission.isGranted { show() }
  }

  func replay() {
    guard !isSettingUp else { show(); return }
    close()
    settings.beginOnboardingReplay()
    hasWelcomed = false
    shortcut.isSuspended = true
    show()
  }

  func show() {
    if practiceSelection != nil && motion != nil { return }
    if window == nil {
      requestedAccess = !settings.onboarding.step.isIntroduction
      if requestedAccess { access = AccessibilityPermission.status }
      guard !settings.onboarding.isFinished || access != .granted else { return }
      let window = DockWindow(
        contentRect: .init(origin: .zero, size: OnboardingView.size),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      window.identifier = NSUserInterfaceItemIdentifier("MojiMoji.Onboarding")
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.isMovableByWindowBackground = true
      window.isReleasedWhenClosed = false
      window.isRestorable = false
      window.center()
      if settings.onboarding.step == .welcome && !hasWelcomed {
        hasWelcomed = true
        motion = OnboardingMotion(in: window, scene: .welcome) { [weak self] in self?.stopMotion() }
      }
      window.setFullSizeContent(OnboardingView(controller: self), size: OnboardingView.size)
      window.delegate = self
      self.window = window
      updateWindowTitles()
      observeAccess()
      bringForward()
      motion?.play()
      return
    }
    motion?.finish()
    dismissGuide()
    bringForward()
  }

  func updateWindowTitles() {
    window?.title = localized("Set Up Moji Moji")
    guide?.updateTitle()
  }

  private func bringForward() {
    guard let window else { return }
    window.present()
    NSApp.activate(ignoringOtherApps: true)
  }

  func stopMotion() {
    guard let motion else { return }
    motion.stop()
    self.motion = nil
    window?.alphaValue = 1
    window?.animationBehavior = .default
  }

  func done(_ pick: OnboardingPick?) {
    guard motion == nil else { return }
    guard let window, let pick,
      let farewell = OnboardingMotion(
        in: window, scene: .done(pick),
        finish: { [weak self] in
          self?.close()
        })
    else { close(); return }
    motion = farewell
    farewell.play()
  }

  func close() { window?.close() }

  func windowDidResignKey(_ notification: Notification) {
    motion?.finish()
  }

  func windowDidChangeScreen(_ notification: Notification) {
    motion?.screenDidChange()
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    isWindowVisible = window?.occlusionState.contains(.visible) == true
  }

  func windowWillClose(_ notification: Notification) {
    guard let closing = notification.object as? NSWindow, closing === window else { return }
    motion?.stop()
    motion = nil
    observation?.cancel()
    observation = nil
    dismissGuide()
    practicePanel?.close()
    practicePanel = nil
    closing.delegate = nil
    closing.contentView = nil
    window = nil
    isWindowVisible = false
    practiceSelection = nil
    if settings.isReplayingOnboarding {
      settings.endOnboardingReplay()
      shortcut.isSuspended = false
    }
  }

  func windowDidBecomeKey(_ notification: Notification) {
    launchAtLogin.refresh()
    checkAccess()
  }

  func showLanguages() {
    stopMotion()
    settings.onboarding.step = .languages
  }

  func beginSetup() {
    access = AccessibilityPermission.status
    settings.onboarding.step = .mac
  }

  func openAccessSettings() -> Bool {
    requestedAccess = true
    guard AccessibilitySettings.open(), let window else { return false }
    let guide = OnboardingAccessGuide(limited: access == .limited, settings: settings) {
      [weak self] in self?.show()
    }
    self.guide = guide
    guide.show(beside: window)
    window.orderOut(nil)
    return true
  }

  private func dismissGuide() {
    guide?.close()
    guide = nil
  }

  private func observeAccess() {
    observation = Task { [weak self] in
      while let self, !Task.isCancelled {
        let observingSetup = self.access == .granted
        do {
          try await Task.sleep(for: .milliseconds(observingSetup ? 1800 : 550))
        } catch { return }
        guard !Task.isCancelled else { return }
        self.checkAccess()
        self.guide?.followSettings()
      }
    }
  }

  private func checkAccess() {
    guard !settings.onboarding.step.isIntroduction, window != nil else { return }
    let current = AccessibilityPermission.status
    guard access != current else { return }
    access = current
    if current == .granted {
      let foreground = NSWorkspace.shared.frontmostApplication
      let canActivate =
        NSApp.isActive || foreground?.bundleIdentifier == "com.apple.systempreferences"
      dismissGuide()
      if settings.onboarding.isFinished {
        close()
      } else if canActivate {
        bringForward()
      } else {
        window?.orderBack(nil)
      }
    } else {
      requestedAccess = true
      stopMotion()
      practicePanel?.close()
      practiceSelection = nil
      guide?.setLimited(current == .limited)
    }
  }

  func requireAccess() -> Bool {
    guard !AccessibilityPermission.isGranted else { return false }
    checkAccess()
    show()
    return true
  }

  func handleSetupShortcut() {
    guard practiceSelection == nil else { return }
    if let practicePanel { practicePanel.close(); return }
    guard settings.onboarding.step == .practice, isKey else { show(); return }
    if !requireAccess() { shortcutPresses += 1 }
  }

  func continueAfterMac() {
    guard !requireAccess() else { return }
    settings.onboarding.continueAfterMac(
      hasCloud: !settings.onlineProviders.isEmpty, diagnosticsAvailable: Diagnostics.isAvailable)
    shortcut.isSuspended = !needsShortcut
  }

  func continueAfterCloud() {
    guard settings.onboarding.step == .cloud, access == .granted, window != nil else { return }
    settings.onboarding.continueAfterCloud(diagnosticsAvailable: Diagnostics.isAvailable)
    shortcut.isSuspended = !needsShortcut
  }

  func startPractice(sharingReports: Bool, sharingUsage: Bool) {
    guard settings.onboarding.step == .diagnostics, !requireAccess() else { return }
    settings.shareDiagnostics = sharingReports
    settings.shareUsage = sharingUsage
    settings.onboarding.step = .practice
    shortcut.isSuspended = false
  }

  func reviewDiagnostics() {
    settings.onboarding.step = .diagnostics
    shortcut.isSuspended = true
  }

  func openPracticePicker() {
    guard settings.onboarding.step == .practice, let window, window.isKeyWindow,
      practicePanel == nil, !requireAccess()
    else { return }
    let size = CGSize(
      width: EmojiPickerMetrics.contentWidth, height: EmojiPickerMetrics.expandedHeight)
    let panel = MojiMojiPanel(
      contentSize: size,
      onClose: { [weak self] _ in
        self?.practicePanel = nil
      }
    ) { [weak self] close in
      if let self {
        MojiMojiView(
          contentWidth: size.width, settings: settings, searchStore: searchStore,
          usageStore: usageStore,
          onSelectEmoji: { selection, _ in self.finishPractice(selection) },
          onCreateGenmoji: { _ in },
          onClose: close, allowsRichContent: false, defaultSkinTone: settings.defaultSkinTone,
          searchModels: [], onOpenSettings: nil
        )
        .modifier(PracticePickerGuidance())
      }
    }
    practicePanel = panel
    panel.show(
      appKitAnchor: CGRect(
        x: window.frame.midX, y: window.frame.maxY - OnboardingView.practiceHeaderHeight,
        width: 1, height: 1))
  }

  private func finishPractice(_ selection: EmojiSelection) {
    guard practicePanel != nil, selection.asset == nil, !requireAccess() else { return }
    practiceSelection = selection
    settings.onboarding.finish()
    practicePanel?.close()
    bringForward()
  }
}
