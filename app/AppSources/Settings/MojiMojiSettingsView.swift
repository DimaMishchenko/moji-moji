import AccessibilitySupport
import AppKit
import Carbon.HIToolbox
import DesignSystem
import SwiftUI

struct MojiMojiSettingsView: View {
  static let windowIdentifier = NSUserInterfaceItemIdentifier("MojiMoji.Settings")
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.locale) private var locale
  @Bindable var settings: AppSettings
  let launchAtLogin: LaunchAtLogin
  let updater: AppUpdater?
  let restoreAccess: (() -> Void)?
  let replayOnboarding: () -> Void
  let clearHistory: () -> Void
  let setShortcutRecording: (Bool) -> Void
  @State private var recording = false
  @State private var keyboardMonitor: Any?
  @State private var recordingError: String?
  @State private var recordingWindowNumber: Int?
  @State private var accessibilityStatus = AccessibilityPermission.status
  @State private var failedToOpenAccessibility = false

  nonisolated enum Page: CaseIterable, Identifiable {
    case general, search, stickers, genmoji, shortcuts, about

    var id: Self { self }
    var title: String {
      title(includesGIFs: KlipyClient.configured != nil)
    }

    func title(includesGIFs: Bool) -> String {
      switch self {
      case .general: localized("General")
      case .search: localized("Search")
      case .stickers: includesGIFs ? localized("Stickers & GIFs") : localized("Stickers")
      case .genmoji: localized("Genmoji")
      case .shortcuts: localized("Shortcuts")
      case .about: localized("About")
      }
    }

    var symbol: String {
      switch self {
      case .general: "gearshape"
      case .search: "magnifyingglass"
      case .stickers: "square.grid.2x2"
      case .genmoji: "apple.intelligence"
      case .shortcuts: "keyboard"
      case .about: "info.circle"
      }
    }
  }

  @Binding var page: Page?
  @Binding var searchDestination: EmojiSearchSettingsDestination?
  @State private var confirmsClearHistory = false
  let library: StickerLibraryModel
  let genmojiLibrary: StickerLibraryModel
  let onCreateGenmoji: ((CGRect) -> Void)?
  let searchServices: EmojiSearchServices

  var body: some View {
    NavigationSplitView(columnVisibility: .constant(.all)) {
      List(Page.allCases, selection: $page) { page in
        NavigationLink(value: page) {
          Label(page.title, systemImage: page.symbol)
            .lineLimit(1)
            .minimumScaleFactor(0.9)
        }
      }
      .frame(minWidth: 180)
      .navigationSplitViewColumnWidth(min: 180, ideal: 190, max: 240)
      .toolbar(removing: .sidebarToggle)
      .accessibilityLabel(Text(.appName))
    } detail: {
      Group {
        switch page ?? .general {
        case .general: generalSettings
        case .search:
          EmojiSearchSettingsView(
            settings: settings, destination: $searchDestination,
            searchServices: searchServices)
        case .stickers:
          VStack(spacing: 0) {
            if KlipyClient.configured != nil {
              onlineMediaSetting
              Divider()
            }
            StickerLibrarySettingsView(model: library)
          }
        case .genmoji:
          StickerLibrarySettingsView(model: genmojiLibrary, onCreateGenmoji: onCreateGenmoji)
        case .shortcuts:
          KeyboardShortcutsView(settings: settings)
        case .about: AboutView()
        }
      }
      .id(page)
      .navigationTitle((page ?? .general).title)
    }
    .id(layoutDirection)
    .frame(minWidth: 740, minHeight: 520)
    .background {
      Button("Open Settings") { page = .general }
        .keyboardShortcut(",")
        .disabled(recording)
        .hidden()
      Button("Keyboard Shortcuts") { page = .shortcuts }
        .keyboardShortcut("/")
        .disabled(recording)
        .hidden()
      ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, destination in
        Button(destination.title) { page = destination }
          .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
          .disabled(recording)
          .hidden()
      }
    }
    .onChange(of: page) { _, _ in stopRecording() }
    .onDisappear { stopRecording() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      notification in
      if (notification.object as? NSWindow)?.windowNumber == recordingWindowNumber {
        stopRecording()
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
    ) { _ in stopRecording() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in refreshSystemSettings() }
  }

  private var onlineMediaSetting: some View {
    Toggle(isOn: $settings.showOnlineMedia) {
      VStack(alignment: .leading, spacing: .ds.spacing.xxs) {
        Text("Show GIFs and online stickers")
        Text("Find GIFs and stickers from KLIPY in the picker.")
          .font(.ds.caption)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch)
    .keyboardActivatable { settings.showOnlineMedia.toggle() }
    .controlSize(.regular)
    .padding(.horizontal, .ds.spacing.lg)
    .padding(.vertical, .ds.spacing.md)
  }

  private var kaomojiHelp: Text {
    guard let symbol = EmojiSearchStore.shared.kaomoji?.dictionary.catalogSymbol else {
      return Text("Show kaomoji")
    }
    return Text("Show text faces like \(symbol) when browsing and searching.")
  }

  private var generalSettings: some View {
    Form {
      Section {
        LabeledContent("Language") {
          KeyboardMenu {
            LanguagePicker(settings: settings).pickerStyle(.inline)
          } label: {
            Text(settings.language.map(AppLanguage.name) ?? localized("System Default"))
          }
          .fixedSize()
          .accessibilityLabel("Language")
        }
      }
      Section("Picker") {
        LabeledContent("Keyboard shortcut") {
          Button(recording ? localized("Press a shortcut…") : settings.openShortcut.label) {
            startRecording()
          }
          .accessibilityLabel("Record opening shortcut")
          .accessibilityValue(
            recording
              ? localized("Press a shortcut")
              : AppSettings.Shortcut.spokenLabel(settings.openShortcut.label)
          )
          .help("Change the keyboard shortcut")
          .keyboardActivatable(startRecording)
          if recording {
            Button(localized("Cancel"), action: stopRecording)
          } else if settings.openShortcut != .defaultOpen {
            Button("Reset") { settings.openShortcut = .defaultOpen }
              .keyboardActivatable { settings.openShortcut = .defaultOpen }
              .help("Restore \(AppSettings.Shortcut.defaultOpen.label)")
          }
        }
        if let error = recordingError ?? settings.registrationError?.message {
          Label(error, systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color.ds.danger)
        }
        Toggle("Search selected text", isOn: $settings.prefillSelectedText)
          .keyboardActivatable { settings.prefillSelectedText.toggle() }
          .help(
            "Open the picker with your selection. Cloud providers can receive the text and edits."
          )
        Toggle("Show kaomoji", isOn: $settings.showKaomoji)
          .keyboardActivatable { settings.showKaomoji.toggle() }
          .help(kaomojiHelp)
        Picker("Default skin tone", selection: $settings.defaultSkinTone) {
          ForEach(DefaultSkinTone.allCases) { tone in
            Text(tone.hand).tag(tone).accessibilityLabel(tone.label)
          }
        }
        .pickerStyle(.segmented)
        .focusable(interactions: .edit)
        .onMoveCommand { direction in
          guard direction == .left || direction == .right,
            let current = DefaultSkinTone.allCases.firstIndex(of: settings.defaultSkinTone)
          else { return }
          let forward = (direction == .right) == (layoutDirection == .leftToRight)
          let next = current + (forward ? 1 : -1)
          if DefaultSkinTone.allCases.indices.contains(next) {
            settings.defaultSkinTone = DefaultSkinTone.allCases[next]
          }
        }
      }
      Section {
        Toggle(
          "Launch at login",
          isOn: Binding(get: { launchAtLogin.isEnabled }, set: launchAtLogin.setEnabled)
        )
        .disabled(!launchAtLogin.canRegister)
        .keyboardActivatable {
          if launchAtLogin.canRegister { launchAtLogin.setEnabled(!launchAtLogin.isEnabled) }
        }
        .help("Start Moji Moji when you log in to your Mac.")
        if launchAtLogin.needsApproval {
          LabeledContent("Approval required") {
            Button("Open Login Items…", action: launchAtLogin.openLoginItems)
              .keyboardActivatable(launchAtLogin.openLoginItems)
          }
        } else if let error = launchAtLogin.errorMessage {
          Label(error, systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color.ds.danger)
        }
        LabeledContent("Accessibility") {
          Image(
            systemName: accessibilityStatus == .granted
              ? "checkmark.circle.fill" : "exclamationmark.circle"
          )
          .foregroundStyle(
            accessibilityStatus == .granted ? Color.ds.success : Color.ds.textPrimary
          )
          .accessibilityHidden(true)
          Text(accessibilityStatusText)
            .foregroundStyle(Color.ds.textPrimary)
          if #available(macOS 27.3, *), accessibilityStatus != .granted, let restoreAccess {
            Button("Restore Access…", action: restoreAccess)
              .keyboardActivatable(restoreAccess)
          } else {
            Button("System Settings…", action: openAccessibility)
              .keyboardActivatable(openAccessibility)
              .accessibilityLabel("Open Accessibility Settings")
          }
        }
        .help("Accessibility lets Moji Moji open at the cursor and insert emoji in other apps.")
        if failedToOpenAccessibility {
          Label(
            "Open Privacy & Security in System Settings.", systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(Color.ds.danger)
        }
        if library.needsHistoryRecovery {
          Label(
            "Clear unreadable history to save recents again.",
            systemImage: "exclamationmark.triangle")
        }
        LabeledContent("Recents") {
          Button("Clear…") { confirmsClearHistory = true }
            .keyboardActivatable { confirmsClearHistory = true }
            .accessibilityLabel(localized("Clear Recents"))
        }
        LabeledContent("Onboarding") {
          Button("Replay…", action: replay)
            .keyboardActivatable(replay)
            .accessibilityLabel("Replay onboarding")
            .help("Run setup again with your current settings.")
        }
      }
      if Diagnostics.isAvailable {
        Section {
          ReportingToggle(kind: .reports, isOn: $settings.shareDiagnostics)
          ReportingToggle(kind: .usage, isOn: $settings.shareUsage)
        } footer: {
          AppDocumentButton(document: .privacy).buttonStyle(.link)
        }
      }
      if let updater {
        Section("Updates") {
          HStack {
            VStack(alignment: .leading, spacing: .zero) {
              Text(verbatim: "Moji Moji \(updater.installedVersion)")
              Group {
                if let lastCheck = updater.lastCheck {
                  let date = lastCheck.formatted(
                    Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
                  Text("Checks daily · Last checked \(date)")
                } else {
                  Text("Checks for updates daily")
                }
              }
              .font(.caption)
              .foregroundStyle(Color.ds.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(updater.actionTitle, action: updater.checkForUpdates)
              .keyboardActivatable(updater.checkForUpdates)
              .disabled(!updater.canCheck)
          }
          let installHint = localized(
            "Download updates in the background and install them when Moji Moji quits.")
          Toggle(
            isOn: Binding(get: { updater.automaticInstalls }, set: updater.setAutomaticInstalls)
          ) {
            Text("Automatically install updates")
            Text(installHint)
          }
          .accessibilityLabel("Automatically install updates")
          .keyboardActivatable { updater.setAutomaticInstalls(!updater.automaticInstalls) }
          .accessibilityHint(installHint)
        }
      }
    }
    .formStyle(.grouped)
    .onAppear(perform: refreshSystemSettings)
    .confirmationDialog(
      localized("Clear recents?"), isPresented: $confirmsClearHistory, titleVisibility: .visible
    ) {
      Button(localized("Clear Recents"), role: .destructive, action: clearHistory)
        .keyboardShortcut(.confirmDeletion)
      Button(localized("Cancel"), role: .cancel) {}
    } message: {
      Text(localized("Saved items and favorites will stay."))
    }
  }

  private var accessibilityStatusText: String {
    switch accessibilityStatus {
    case .granted: localized("Allowed")
    case .limited: localized("Limited")
    case .notGranted: localized("Not allowed")
    }
  }

  private func replay() {
    stopRecording()
    replayOnboarding()
  }

  private func openAccessibility() {
    failedToOpenAccessibility = !AccessibilitySettings.open()
  }

  private func refreshSystemSettings() {
    accessibilityStatus = AccessibilityPermission.status
    if accessibilityStatus == .granted { failedToOpenAccessibility = false }
    launchAtLogin.refresh()
  }

  private func startRecording() {
    stopRecording()
    recording = true
    recordingWindowNumber = NSApp.keyWindow?.windowNumber
    setShortcutRecording(true)
    keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if event.keyCode == UInt16(kVK_Escape) { stopRecording(); return nil }
      guard let shortcut = AppSettings.Shortcut.recorded(from: event) else {
        recordingError = localized("Include Command, Control or Option.")
        return nil
      }
      if shortcut.isCloseOrQuitCommand {
        stopRecording()
        return event
      }
      if PickerWindowCommand(event: event) != nil
        || ShortcutReference(settings: settings).usesForAnotherAction(shortcut)
      {
        recordingError = localized(
          "Use another shortcut to keep this command available in Moji Moji.")
        return nil
      }
      settings.openShortcut = shortcut
      stopRecording()
      return nil
    }
  }

  private func stopRecording() {
    recordingError = nil
    if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
    keyboardMonitor = nil
    recording = false
    recordingWindowNumber = nil
    setShortcutRecording(false)
  }
}
