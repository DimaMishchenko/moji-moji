import AccessibilitySupport
import AppKit
import SwiftUI

nonisolated enum AppIdentity {
  static let bundleID = Bundle.main.bundleIdentifier ?? "com.dimasike.mojimoji"
  static let applicationSupport = URL.applicationSupportDirectory
    .appending(path: bundleID, directoryHint: .isDirectory)

  static func lockProfile(at directory: URL) throws -> FileHandle? {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let descriptor = open(
      directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_EXLOCK | O_NONBLOCK)
    guard descriptor >= 0 else {
      let code = errno
      if code == EWOULDBLOCK { return nil }
      throw NSError(
        domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: directory.path])
    }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }

  #if DEBUG
    static func verificationDirectory(in arguments: [String]) -> URL? {
      guard let index = arguments.firstIndex(of: "--verification-directory"),
        index + 1 < arguments.count
      else { return nil }
      let directory = URL(fileURLWithPath: arguments[index + 1]).standardizedFileURL
        .resolvingSymlinksInPath()
      let temporary = URL(fileURLWithPath: "/tmp").resolvingSymlinksInPath()
      guard directory.deletingLastPathComponent().path == temporary.path,
        directory.lastPathComponent.hasPrefix("moji-moji-"),
        (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
      else { return nil }
      return directory
    }
  #endif
}

@main
struct App: SwiftUI.App {
  @NSApplicationDelegateAdaptor(AppLifecycle.self) private var lifecycle
  @State private var needsClipboardRecovery = false
  @State private var pendingCopy: TextPasteController.PendingCopy?
  private let deliveryNotice = DeliveryNotice()
  @State private var settings: AppSettings
  @State private var onboarding: OnboardingController?
  @State private var updater: AppUpdater?
  @State private var started = false
  @State private var panel: MojiMojiPanel<MojiMojiView>?
  @State private var settingsWindow: DockWindow?
  @State private var aboutWindow: DockWindow?
  @State private var helpWindow: DockWindow?
  @State private var settingsPage: MojiMojiSettingsView.Page? = .general
  @State private var searchDestination: EmojiSearchSettingsDestination?
  @State private var sessionID = UUID()
  @State private var opening: Task<Void, Never>?
  @State private var genmojiCapture: GenmojiCaptureSession?
  private let usesSystemIntegration: Bool
  private let profileLock: FileHandle?
  private let searchStore = EmojiSearchStore.shared
  private let usageStore: EmojiUsageStore
  private let systemShortcutMonitor = SystemShortcutMonitor()
  private let launchAtLogin: LaunchAtLogin
  private let searchServices = EmojiSearchServices()
  private let diagnostics = Diagnostics()
  #if DEBUG
    @State private var didOpenVerificationWindow = false
    private var verificationLaunch: VerificationLaunch?
    private var verificationAppearance: NSAppearance.Name?
    private var verificationShortcut = false

    private enum VerificationLaunch {
      case settings(MojiMojiSettingsView.Page)
      case picker(String)
    }
  #endif

  private var registersShortcut: Bool {
    #if DEBUG
      if verificationShortcut { return true }
    #endif
    return usesSystemIntegration
  }

  private static func openProfile(at directory: URL) -> FileHandle {
    do {
      if let lock = try AppIdentity.lockProfile(at: directory) { return lock }
      FileHandle.standardError.write(Data("Moji Moji is already using this profile.\n".utf8))
      exit(EXIT_SUCCESS)
    } catch {
      NSAlert(error: error).runModal()
      exit(EX_CANTCREAT)
    }
  }

  init() {
    if CommandLine.arguments.dropFirst().elementsEqual(["--verify-launch"]) {
      guard AppIdentity.bundleID == "com.dimasike.mojimoji.rehearsal" else { exit(EX_USAGE) }
      print(AppIdentity.bundleID)
      exit(EXIT_SUCCESS)
    }
    let environment = ProcessInfo.processInfo.environment
    if environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil {
      let name = "MojiMoji.HostTests." + UUID().uuidString
      let directory = FileManager.default.temporaryDirectory.appending(path: name)
      guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure() }
      profileLock = nil
      usesSystemIntegration = false
      launchAtLogin = LaunchAtLogin(verificationDefaults: defaults)
      _settings = State(
        initialValue: AppSettings(
          defaults: defaults, prefix: name, credentialService: name, credentialDirectory: directory)
      )
      usageStore = EmojiUsageStore(
        defaults: defaults, storageKey: name, libraryDirectory: directory)
      return
    }
    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      if arguments.contains(where: { $0.hasPrefix("--verification-") }) {
        guard let directory = AppIdentity.verificationDirectory(in: arguments) else {
          FileHandle.standardError.write(
            Data("Expected an existing /tmp/moji-moji-* directory.\n".utf8))
          exit(EX_USAGE)
        }
        profileLock = Self.openProfile(at: directory)
        verificationShortcut = arguments.contains("--verification-shortcut")
        PickerPerformance.traceToStandardError = arguments.contains("--verification-timing")
        PickerPerformance.mark("Initialize")
        NativePickerSupport.enabled = !arguments.contains("--verification-no-native")
        if let appearanceIndex = arguments.firstIndex(of: "--verification-appearance"),
          appearanceIndex + 1 < arguments.count
        {
          switch arguments[appearanceIndex + 1] {
          case "light": verificationAppearance = .aqua
          case "dark": verificationAppearance = .darkAqua
          case "dark-contrast": verificationAppearance = .accessibilityHighContrastDarkAqua
          case "light-contrast": verificationAppearance = .accessibilityHighContrastAqua
          default: break
          }
        }
        if arguments.contains("--verification-open-shortcuts") {
          verificationLaunch = .settings(.shortcuts)
        } else if arguments.contains("--verification-open-settings") {
          verificationLaunch = .settings(.general)
        } else if let queryIndex = arguments.firstIndex(of: "--verification-query"),
          queryIndex + 1 < arguments.count
        {
          verificationLaunch = .picker(arguments[queryIndex + 1])
        }
        let suite = AppIdentity.bundleID + ".verification." + directory.lastPathComponent
        guard let defaults = UserDefaults(suiteName: suite) else { preconditionFailure() }
        usesSystemIntegration = false
        launchAtLogin = LaunchAtLogin(verificationDefaults: defaults)
        _settings = State(
          initialValue: AppSettings(
            defaults: defaults, prefix: "verification.settings",
            credentialService: suite + ".search", credentialDirectory: directory))
        usageStore = EmojiUsageStore(
          defaults: defaults, storageKey: "verification.history",
          libraryDirectory: directory.appendingPathComponent("library"),
          preparesInBackground: true)
        return
      }
    #endif
    profileLock = Self.openProfile(at: AppIdentity.applicationSupport)
    usesSystemIntegration = true
    launchAtLogin = LaunchAtLogin()
    usageStore = EmojiUsageStore(preparesInBackground: true)
    _settings = State(initialValue: AppSettings())
  }

  var body: some Scene {
    MenuBarExtra {
      if let onboarding, onboarding.isSettingUp {
        Button(localized("Continue Setup…")) { onboarding.show() }
      } else {
        Button(localized(.menuOpen)) { openMojiMoji() }
      }
      if needsClipboardRecovery {
        Button(localized("Retry Clipboard Restore")) {
          if !TextPasteController.session.restorePendingClipboard() {
            deliveryNotice.prepareForMenu()
            deliveryNotice.show(
              localized("Couldn’t restore the clipboard"), symbol: "doc.on.clipboard", tone: .error)
          }
        }
      }
      if canCopyLastSelection {
        Button(localized("Copy Last Selection")) {
          deliveryNotice.prepareForMenu()
          copyLastSelection()
        }
        Button(localized("Discard Last Selection")) {
          deliveryNotice.dismiss()
          pendingCopy = nil
        }
      }
      if let error = settings.registrationError { Text(error.message) }
      Divider()
      if onboarding?.isSettingUp != true {
        Button(localized("Settings…")) { openSettings() }.keyboardShortcut(",")
        Button(localized("Keyboard Shortcuts")) { openSettings(page: .shortcuts) }
          .keyboardShortcut("/")
      }
      Button(AppDocument.help.title, action: openHelp)
      if let updater {
        updateButton(updater)
        Divider()
      }
      Button(localized(.menuQuit)) { NSApp.terminate(nil) }.keyboardShortcut("q")
    } label: {
      Label {
        Text(.appName)
      } icon: {
        if needsClipboardRecovery || pendingCopy != nil || settings.registrationError != nil {
          Image(systemName: "exclamationmark.triangle")
        } else {
          Image(.menuBarIcon)
        }
      }
      .accessibilityLabel(Text(.appName))
      .help(Text(.appName))
      .task {
        let environment = ProcessInfo.processInfo.environment
        guard !started, environment["XCTestConfigurationFilePath"] == nil,
          environment["XCTestBundlePath"] == nil
        else { return }
        started = true
        applyLanguage()
        updater = AppUpdater.startIfConfigured()
        #if DEBUG
          if let verificationAppearance {
            NSApp.appearance = NSAppearance(named: verificationAppearance)
          }
          if verificationLaunch == nil { prepareOnboarding() }
        #else
          prepareOnboarding()
        #endif
        TextPasteController.session.recoveryChanged = { needsClipboardRecovery = $0 }
        if registersShortcut {
          systemShortcutMonitor.onRegistrationChanged = { settings.registrationError = $0 }
          systemShortcutMonitor.shortcut = settings.openShortcut
          systemShortcutMonitor.onShortcutRestored = { settings.openShortcut = $0 }
          systemShortcutMonitor.start { openMojiMoji() }
          PickerPerformance.mark(
            settings.registrationError == nil ? "ShortcutReady" : "ShortcutFailed")
        }
        onboarding?.resumeIfNeeded()
        #if DEBUG
          if !didOpenVerificationWindow, let verificationLaunch {
            didOpenVerificationWindow = true
            switch verificationLaunch {
            case .settings(let page):
              if settings.onboarding.isFinished { prepareOnboarding() }
              openSettings(page: page)
            case .picker(let query): openMojiMoji(queryOverride: query)
            }
          }
        #endif
        await searchStore.waitUntilPrepared()
        PickerPerformance.mark("CatalogReady")
        await EmojiGlyph.prepareFirstPage()
      }
      .onChange(of: settings.openShortcut, initial: true) { _, shortcut in
        systemShortcutMonitor.shortcut = shortcut
      }
      .onChange(of: settings.language) { applyLanguage() }
      .onChange(of: settings.showKaomoji) { _, enabled in
        searchStore.prepare(showKaomoji: enabled)
      }
      .onChange(of: settings.reporting, initial: true) { _, consent in
        if usesSystemIntegration { diagnostics.update(consent) }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
      ) { _ in
        applyLanguage()
      }
      .onChange(of: canCopyLastSelection) { _, available in
        if !available, pendingCopy != nil {
          deliveryNotice.dismiss()
          pendingCopy = nil
        }
      }
    }
    .menuBarExtraStyle(.menu)
    .commands {
      CommandGroup(replacing: .appInfo) {
        Button(localized("About Moji Moji"), action: openAbout)
      }
      CommandGroup(after: .appInfo) {
        if let updater { updateButton(updater) }
      }
      CommandGroup(replacing: .appSettings) {
        if onboarding?.isSettingUp != true {
          Button(localized("Settings…")) { openSettings(page: .general) }
            .keyboardShortcut(",")
          Button(localized("Keyboard Shortcuts")) { openSettings(page: .shortcuts) }
            .keyboardShortcut("/")
        }
      }
      CommandGroup(replacing: .help) {
        Button(AppDocument.help.title, action: openHelp)
          .keyboardShortcut("?", modifiers: .command)
      }
    }
  }

  private func updateButton(_ updater: AppUpdater) -> some View {
    Button(updater.actionTitle, action: updater.checkForUpdates)
      .disabled(!updater.canCheck)
  }

  private func applyLanguage() {
    AppLanguage.shared.select(settings.language)
    aboutWindow?.title = localized("About Moji Moji")
    helpWindow?.title = AppDocument.help.title
    onboarding?.updateWindowTitles()
    searchStore.prepare(showKaomoji: settings.showKaomoji)
  }

  private func prepareOnboarding() {
    let controller = OnboardingController(
      settings: settings, launchAtLogin: launchAtLogin, shortcut: systemShortcutMonitor,
      searchStore: searchStore, usageStore: usageStore, services: searchServices)
    onboarding = controller
    lifecycle.onboarding = controller
    systemShortcutMonitor.isSuspended = !controller.needsShortcut
  }

  private func endPickerSession() {
    deliveryNotice.dismiss()
    opening?.cancel()
    opening = nil
    sessionID = UUID()
    genmojiCapture?.cancel()
    genmojiCapture = nil
    panel?.close()
    panel = nil
  }

  private func openMojiMoji(queryOverride: String? = nil) {
    if queryOverride == nil, let onboarding, onboarding.isSettingUp {
      onboarding.handleSetupShortcut()
      return
    }
    let initiatingApp = NSWorkspace.shared.frontmostApplication
    endPickerSession()
    if queryOverride == nil, onboarding?.requireAccess() == true { return }
    PickerPerformance.mark("Open")
    let request = sessionID
    pendingCopy = nil
    usageStore.refreshLibrary()
    PickerPerformance.mark("LibraryChecked")
    opening = Task {
      guard !Task.isCancelled, request == sessionID,
        queryOverride != nil || initiatingApp == NSWorkspace.shared.frontmostApplication
      else { return }
      let anchor = queryOverride == nil ? await TextAnchorResolver.anchorRect() : nil
      guard !Task.isCancelled, request == sessionID,
        queryOverride != nil || initiatingApp == NSWorkspace.shared.frontmostApplication
      else { return }
      PickerPerformance.mark(anchor == nil ? "FallbackAnchor" : "Anchor")
      let captured =
        queryOverride == nil && initiatingApp != nil && AccessibilityPermission.isGranted
        ? InsertionDestination.capture(includeSelectedText: settings.prefillSelectedText) : nil
      guard !Task.isCancelled, request == sessionID,
        queryOverride != nil || initiatingApp == NSWorkspace.shared.frontmostApplication,
        captured == nil || captured?.application == initiatingApp
      else { return }
      if queryOverride == nil, onboarding?.requireAccess() == true { return }
      PickerPerformance.mark("RecipientChecked")
      let appKitAnchor = anchor.map {
        MojiMojiPanelGeometry.appKitRect(
          fromTopLeftRect: $0, primaryScreenHeight: NSScreen.screens.first?.frame.maxY ?? 0)
      }
      presentPicker(
        request: request, appKitAnchor: appKitAnchor, captured: captured,
        queryOverride: queryOverride)
    }
  }

  private func presentPicker(
    request: UUID, appKitAnchor: CGRect?, captured: InsertionDestination?, queryOverride: String?
  ) {
    let recipient = captured?.application ?? NSWorkspace.shared.frontmostApplication
    let size = CGSize(
      width: EmojiPickerMetrics.contentWidth, height: EmojiPickerMetrics.expandedHeight)
    let initialQuery = queryOverride ?? captured?.selectedText ?? ""
    let prefilled = !initialQuery.isEmpty
    let searchModels = searchServices.models(settings: settings, prefilled: prefilled)
    let usage = queryOverride == nil ? diagnostics.usage.map { PickerUsage(statistics: $0) } : nil
    let onlineMedia = (captured?.allowsRichContent == false ? nil : KlipyClient.configured)
      .map {
        client in
        OnlineMediaSearch(client: client, settings: settings) { media, write, action in
          guard sessionID == request, let picker = self.panel else { return }
          let payload = TextPasteController.Payload(media: media)
          let choice = usage?.chooseOnlineMedia()
          switch action {
          case .paste:
            picker.close()
            deliverMedia(payload, to: captured, request: write, usage: choice)
          case .copy:
            deliveryNotice.prepare(.beside(picker.pickerFrame), recipient: recipient)
            if !copyToClipboard(
              payload, request: write, usage: choice, isCurrent: { sessionID == request })
            {
              showCopyFailure(for: write)
            }
          }
        }
      }
    let panel = MojiMojiPanel(
      contentSize: size,
      onClose: { frame in
        PickerPerformance.mark("Closed")
        onlineMedia?.close()
        for model in searchModels { model.invalidate() }
        guard sessionID == request else { return }
        deliveryNotice.prepare(.inPicker(frame, anchor: appKitAnchor), recipient: recipient)
        self.panel = nil
      }
    ) { close in
      MojiMojiView(
        contentWidth: size.width,
        settings: settings,
        updater: updater,
        searchStore: searchStore,
        usageStore: usageStore,
        onSelectEmoji: { selection, source in
          guard request == sessionID else { return }
          let choice = usage?.choose(feature(for: selection), from: source)
          close()
          deliver(selection, to: captured, usage: choice)
        },
        onCreateGenmoji: { prompt in
          guard request == sessionID else { return }
          settingsWindow?.dismiss()
          close()
          createGenmoji(
            prompt: prompt, destination: captured, appKitAnchor: appKitAnchor,
            usage: usage?.choose(.genmoji, from: .other))
        },
        onClose: close,
        initialQuery: initialQuery,
        allowsRichContent: captured?.allowsRichContent ?? true,
        defaultSkinTone: settings.defaultSkinTone,
        onCopySelection: { selection, format, source in
          guard sessionID == request, let frame = self.panel?.pickerFrame else { return }
          deliveryNotice.prepare(.beside(frame), recipient: recipient)
          let choice = usage?
            .choose(feature(for: selection), from: source, asImage: format == .image)
          copy(selection, as: format, usage: choice)
        },
        searchModels: searchModels,
        onlineMedia: onlineMedia,
        onOpenSettings: { page, destination in
          guard request == sessionID else { return }
          openSettings(page: page, destination: destination)
        },
        onCloudShown: usage?.cloudShown
      )
    }
    self.panel = panel
    PickerPerformance.mark("PanelBuilt")
    panel.show(appKitAnchor: appKitAnchor)
    if panel.isVisible { usage?.shown() }
    PickerPerformance.mark("Shown")
  }

  private func feature(for selection: EmojiSelection) -> UsageMetric {
    if selection.asset != nil { return usageStore.isGenmoji(selection) ? .genmoji : .sticker }
    return selection.isSymbol || selection.isKaomoji ? .symbol : .emoji
  }

  private func createGenmoji(
    prompt: String, destination: InsertionDestination?, appKitAnchor: CGRect?,
    usage: PickerUsage.Choice? = nil,
    onFinish: (() -> Void)? = nil
  ) {
    genmojiCapture?.cancel()
    if onFinish != nil, let appKitAnchor {
      deliveryNotice.prepare(.beside(appKitAnchor), recipient: .current)
    }
    let request = sessionID
    let capture = GenmojiCaptureSession()
    genmojiCapture = capture
    capture.onCapture = { glyph in
      guard sessionID == request else { return }
      genmojiCapture = nil
      do {
        let selection = try usageStore.importAdaptiveGlyph(glyph, asGenmoji: true)
        if let onFinish {
          onFinish()
        } else {
          deliver(selection, to: destination, usage: usage, afterGenmoji: true)
        }
      } catch {
        let full = error as? EmojiLibraryStorage.LibraryError == .quotaExceeded
        let message =
          full
          ? localized("Library full. Genmoji wasn’t saved.") : localized("Couldn’t save Genmoji")
        Task {
          let payload = await TextPasteController.Payload.prepare(unsaved: glyph)
          await waitForCreatorToClose()
          guard sessionID == request else { return }
          _ = destination?.activatedForDelivery(afterGenmoji: true)
          onFinish?()
          guard let payload else {
            deliveryNotice.show(message, symbol: "archivebox", tone: .error)
            return
          }
          deliveryNotice.show(
            message, symbol: "archivebox", actionTitle: localized("Copy"),
            action: {
              guard sessionID == request else { return }
              let write = TextPasteController.session.beginRequest()
              if !copyToClipboard(
                payload, request: write, usage: usage, isCurrent: { sessionID == request }),
                sessionID == request
              {
                showCopyFailure(for: write)
              }
            })
        }
      }
    }
    capture.onCancel = {
      guard sessionID == request else { return }
      genmojiCapture = nil
      _ = destination?.activatedForDelivery(afterGenmoji: true)
      onFinish?()
    }
    capture.onError = { failure in
      guard sessionID == request else { return }
      genmojiCapture = nil
      Task {
        await waitForCreatorToClose()
        guard sessionID == request else { return }
        _ = destination?.activatedForDelivery(afterGenmoji: true)
        onFinish?()
        let text = localized("Couldn’t open Genmoji")
        let symbol = "exclamationmark.triangle"
        if failure == .creatorEntryUnavailable || failure == .prohibitedActivationPolicy {
          deliveryNotice.show(text, symbol: symbol, tone: .error)
          return
        }
        deliveryNotice.show(
          text, symbol: symbol, tone: .error, actionTitle: localized("Retry"),
          action: {
            guard sessionID == request else { return }
            createGenmoji(
              prompt: prompt, destination: destination, appKitAnchor: appKitAnchor,
              usage: usage, onFinish: onFinish)
          })
      }
    }
    #if DEBUG
      capture.onDiagnostic = { diagnostic in
        FileHandle.standardError.write(
          Data("Genmoji capture: \(diagnostic.phase.rawValue) \(diagnostic.message)\n".utf8))
      }
    #endif
    capture.start(prompt: prompt, anchorRect: appKitAnchor)
  }

  private func waitForCreatorToClose() async {
    for _ in 0..<25 {
      guard GenmojiCaptureSession.paletteIsFrontmost else { return }
      do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
    }
  }

  private func deliver(
    _ selection: EmojiSelection, to destination: InsertionDestination?,
    usage: PickerUsage.Choice?, afterGenmoji: Bool = false
  ) {
    guard hasDeliveryAccess(to: destination) else { return }
    let request = sessionID
    let session = TextPasteController.session
    let write = session.beginRequest()
    PickerPerformance.mark("Delivery")
    Task {
      if afterGenmoji { await waitForCreatorToClose() }
      guard sessionID == request, session.isPending(write), hasDeliveryAccess(to: destination)
      else { return }
      let canInsert =
        destination?.initialSelectedRange != nil
        && (selection.asset == nil || destination?.allowsRichContent == true)
      let recipient =
        canInsert ? destination?.activatedForDelivery(afterGenmoji: afterGenmoji) : nil
      if recipient != nil { PickerPerformance.mark("RecipientActivated") }
      let deadline = ContinuousClock.now.advanced(by: .milliseconds(20))
      guard let (delivery, payload) = await prepareDelivery(selection, request: write) else {
        showUnavailableOriginal(selection, session: request, write: write)
        return
      }
      guard sessionID == request, hasDeliveryAccess(to: destination) else { return }
      if !canInsert {
        offerCopy(selection, usage: usage, reason: localized("Can’t insert here"))
        return
      }
      if let recipient,
        await paste(
          payload, to: recipient, request: write, firstAttempt: deadline,
          isCurrent: { sessionID == request && usageStore.contains(delivery) })
      {
        usageStore.record(delivery)
        usage?.pasted()
        return
      }
      guard sessionID == request, session.isUninterrupted(write), usageStore.contains(delivery),
        hasDeliveryAccess(to: destination)
      else { return }
      usage?.offeredFallback()
      offerCopy(
        selection, usage: usage,
        reason: session.couldNotPreserveClipboard
          ? localized("Couldn’t back up the clipboard") : localized("Couldn’t insert item"))
    }
  }

  private func paste(
    _ payload: TextPasteController.Payload, to recipient: InsertionDestination,
    request: TextPasteController.Session.Request, firstAttempt: ContinuousClock.Instant,
    isCurrent: () -> Bool
  ) async -> Bool {
    let session = TextPasteController.session
    var deadline = firstAttempt
    for _ in 0..<25 {
      do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return false }
      guard isCurrent(), session.isPending(request), hasDeliveryAccess(to: recipient) else {
        return false
      }
      let result = session.paste(
        payload, to: recipient, request: request, focusRestored: true, isCurrent: isCurrent)
      if result == .dispatched { return true }
      guard result == .awaitingFocus, session.isPending(request), isCurrent(),
        recipient.restoreFocus()
      else { break }
      deadline = .now.advanced(by: .milliseconds(20))
    }
    return false
  }

  private func deliverMedia(
    _ payload: TextPasteController.Payload, to destination: InsertionDestination?,
    request write: TextPasteController.Session.Request, usage: PickerUsage.Choice?
  ) {
    let origin = sessionID
    let session = TextPasteController.session
    let current = { sessionID == origin && settings.onlineMediaAccess == .allowed }
    guard session.isPending(write), current(), hasDeliveryAccess(to: destination) else { return }
    let canInsert =
      destination?.initialSelectedRange != nil && destination?.allowsRichContent == true
    let recipient = canInsert ? destination?.activatedForDelivery(afterGenmoji: false) : nil
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(20))
    Task {
      if let recipient,
        await paste(
          payload, to: recipient, request: write, firstAttempt: deadline, isCurrent: current)
      {
        usage?.pasted()
        return
      }
      guard current(), session.isUninterrupted(write), hasDeliveryAccess(to: destination) else {
        return
      }
      usage?.offeredFallback()
      let failure =
        session.couldNotPreserveClipboard
        ? localized("Couldn’t back up the clipboard") : localized("Couldn’t insert item")
      pendingCopy = .online(payload, usage)
      deliveryNotice.show(
        canInsert ? failure : localized("Can’t insert here"), symbol: "doc.on.doc",
        actionTitle: localized("Copy"),
        action: copyLastSelection, onDismiss: { pendingCopy = nil })
    }
  }

  private var canCopyLastSelection: Bool {
    pendingCopy?.isAvailable(settings: settings, library: usageStore) == true
  }

  private func copyLastSelection() {
    guard let pendingCopy, canCopyLastSelection else { return }
    self.pendingCopy = nil
    switch pendingCopy {
    case .local(let selection, let usage):
      copy(selection, usage: usage)
    case .online(let payload, let usage):
      let origin = sessionID
      let request = TextPasteController.session.beginRequest()
      let current = { sessionID == origin && settings.onlineMediaAccess == .allowed }
      if !copyToClipboard(payload, request: request, usage: usage, isCurrent: current) {
        showCopyFailure(for: request)
      }
    }
  }

  private func hasDeliveryAccess(to destination: InsertionDestination?) -> Bool {
    guard let onboarding, !AccessibilityPermission.isGranted else { return true }
    if destination == nil || NSApp.isActive
      || NSWorkspace.shared.frontmostApplication == destination?.application
    {
      onboarding.show()
    }
    return false
  }

  private func prepareDelivery(
    _ selection: EmojiSelection, as format: EmojiCopyFormat = .original,
    request: TextPasteController.Session.Request
  ) async -> (EmojiUsageStore.Delivery, TextPasteController.Payload)? {
    let session = TextPasteController.session
    guard session.isPending(request), let delivery = await usageStore.delivery(for: selection),
      session.isPending(request), usageStore.contains(delivery),
      let payload = await TextPasteController.Payload.prepare(
        selection, data: delivery.data, format: format),
      session.isPending(request), usageStore.contains(delivery)
    else { return nil }
    return (delivery, payload)
  }

  private func showUnavailableOriginal(
    _ selection: EmojiSelection, session: UUID, write: TextPasteController.Session.Request
  ) {
    guard sessionID == session, TextPasteController.session.isPending(write),
      selection.asset != nil, usageStore.containsOriginal(selection)
    else { return }
    usageStore.refreshLibrary()
    let page: MojiMojiSettingsView.Page = usageStore.isGenmoji(selection) ? .genmoji : .stickers
    deliveryNotice.show(
      localized("Original unavailable"), symbol: "exclamationmark.triangle", tone: .error,
      actionTitle: page.title + "…",
      action: {
        guard sessionID == session, usageStore.containsOriginal(selection) else { return }
        openSettings(page: page)
      })
  }

  private func offerCopy(_ selection: EmojiSelection, usage: PickerUsage.Choice?, reason: String) {
    let request = sessionID
    deliveryNotice.show(
      reason, symbol: "doc.on.doc", actionTitle: localized("Copy"),
      action: {
        guard sessionID == request, usageStore.containsOriginal(selection) else { return }
        copy(selection, usage: usage)
      },
      onLeave: {
        guard sessionID == request, usageStore.containsOriginal(selection) else { return }
        pendingCopy = .local(selection, usage)
      })
  }

  private func copy(
    _ selection: EmojiSelection, as format: EmojiCopyFormat = .original, usage: PickerUsage.Choice?
  ) {
    let origin = sessionID
    let write = TextPasteController.session.beginRequest()
    Task {
      guard let (delivery, payload) = await prepareDelivery(selection, as: format, request: write)
      else {
        guard sessionID == origin else { return }
        switch format {
        case .original: showUnavailableOriginal(selection, session: origin, write: write)
        case .image: showCopyFailure(for: write)
        }
        return
      }
      let current = { sessionID == origin && usageStore.contains(delivery) }
      guard !copyToClipboard(payload, request: write, usage: usage, isCurrent: current), current()
      else { return }
      showCopyFailure(for: write)
    }
  }

  private func showCopyFailure(for request: TextPasteController.Session.Request) {
    guard TextPasteController.session.isUninterrupted(request) else { return }
    deliveryNotice.show(localized("Couldn’t copy item"), symbol: "doc.on.doc", tone: .error)
  }

  private func copyToClipboard(_ selection: EmojiSelection) async -> Bool {
    let session = TextPasteController.session
    let origin = sessionID
    let request = session.beginRequest()
    let current = { sessionID == origin && usageStore.containsOriginal(selection) }
    guard let (_, payload) = await prepareDelivery(selection, request: request) else {
      return !session.isUninterrupted(request) || !current()
    }
    return copyToClipboard(payload, request: request, isCurrent: current)
      || !session.isUninterrupted(request) || !current()
  }

  private func copyToClipboard(
    _ payload: TextPasteController.Payload, request: TextPasteController.Session.Request,
    usage: PickerUsage.Choice? = nil,
    isCurrent: () -> Bool
  ) -> Bool {
    let session = TextPasteController.session
    guard isCurrent(), session.isPending(request) else { return false }
    if session.copy(payload, request: request, isCurrent: isCurrent) {
      usage?.copied()
      return true
    }
    guard session.couldNotPreserveClipboard, isCurrent(), session.isPending(request) else {
      return false
    }
    let alert = NSAlert()
    alert.messageText = localized("Replace the Clipboard?")
    alert.informativeText = localized("Your current clipboard can’t be restored if copying fails.")
    alert.addButton(withTitle: localized("Cancel"))
    alert.addButton(withTitle: localized("Replace Clipboard")).hasDestructiveAction = true
    guard alert.runModal() == .alertSecondButtonReturn else { return true }
    guard session.replaceClipboard(payload, request: request, isCurrent: isCurrent) else {
      return false
    }
    usage?.copied()
    return true
  }

  private func openAbout() {
    endPickerSession()
    if aboutWindow == nil {
      let size = NSSize(width: 528, height: 520)
      let window = DockWindow(
        contentRect: .init(origin: .zero, size: size),
        styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
      window.title = localized("About Moji Moji")
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.isMovableByWindowBackground = true
      window.isReleasedWhenClosed = false
      window.isRestorable = false
      let copyright =
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
      window.setFullSizeContent(AboutView(copyright: copyright), size: size)
      window.center()
      aboutWindow = window
    }
    aboutWindow?.present()
    NSApp.activate()
  }

  private func openHelp() {
    endPickerSession()
    if helpWindow == nil {
      let window = DockWindow(
        contentRect: .init(x: 0, y: 0, width: 540, height: 520),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered, defer: false)
      window.title = AppDocument.help.title
      window.minSize = NSSize(width: 400, height: 340)
      window.isReleasedWhenClosed = false
      window.contentViewController = NSHostingController(
        rootView: AppDocumentView(document: .help).appLanguage())
      window.setContentSize(NSSize(width: 540, height: 520))
      window.center()
      helpWindow = window
    }
    helpWindow?.present()
    NSApp.activate()
  }

  private func openSettings(
    page: MojiMojiSettingsView.Page? = nil, destination: EmojiSearchSettingsDestination? = nil
  ) {
    if let page { settingsPage = page }
    let initiatingApplication = NSWorkspace.shared.frontmostApplication
    endPickerSession()
    let request = sessionID
    usageStore.refreshLibrary()
    if settingsWindow == nil {
      let window = DockWindow(
        contentRect: .init(x: 0, y: 0, width: 800, height: 580),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered, defer: false)
      window.title = localized("Moji Moji Settings")
      window.identifier = MojiMojiSettingsView.windowIdentifier
      window.minSize = NSSize(width: 740, height: 560)
      window.isReleasedWhenClosed = false
      window.contentViewController = NSHostingController(
        rootView: MojiMojiSettingsView(
          settings: settings, launchAtLogin: launchAtLogin, updater: updater,
          restoreAccess: onboarding?.show,
          replayOnboarding: {
            endPickerSession()
            if onboarding == nil { prepareOnboarding() }
            onboarding?.replay()
            settingsWindow?.dismiss()
          },
          clearHistory: { usageStore.clearHistory() },
          setShortcutRecording: { recording in
            if !recording { systemShortcutMonitor.shortcut = settings.openShortcut }
            systemShortcutMonitor.isSuspended = recording || onboarding?.needsShortcut == false
          },
          page: $settingsPage, searchDestination: $searchDestination,
          library: StickerLibraryModel(
            store: usageStore,
            copy: copyToClipboard),
          genmojiLibrary: StickerLibraryModel(
            store: usageStore, collection: .genmoji,
            copy: copyToClipboard),
          onCreateGenmoji: { anchor in
            sessionID = UUID()
            createGenmoji(
              prompt: "", destination: nil,
              appKitAnchor: CGRect(
                x: anchor.midX, y: anchor.minY, width: 1, height: anchor.height),
              onFinish: restoreSettingsAfterGenmoji)
          },
          searchServices: searchServices
        )
        .appLanguage())
      window.center()
      settingsWindow = window
    }
    guard let window = settingsWindow else { return }
    RunLoop.main.perform(inModes: [.default]) {
      MainActor.assumeIsolated {
        _ = Task { @MainActor in
          guard sessionID == request, settingsWindow === window,
            canFinishSettingsRequest(from: initiatingApplication)
          else { return }
          window.present()
          guard sessionID == request, settingsWindow === window, window.isVisible,
            canFinishSettingsRequest(from: initiatingApplication)
          else { return }
          NSApp.activate(ignoringOtherApps: true)
          for _ in 0..<25 {
            guard sessionID == request, settingsWindow === window, window.isVisible,
              canFinishSettingsRequest(from: initiatingApplication)
            else { return }
            if NSApp.isActive,
              NSWorkspace.shared.frontmostApplication?.processIdentifier
                == ProcessInfo.processInfo.processIdentifier
            {
              window.makeKeyAndOrderFront(nil)
              searchDestination = destination
              return
            }
            do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
          }
        }
      }
    }
  }

  private func canFinishSettingsRequest(from initiatingApplication: NSRunningApplication?) -> Bool {
    guard let foreground = NSWorkspace.shared.frontmostApplication else { return false }
    return foreground.processIdentifier == ProcessInfo.processInfo.processIdentifier
      || foreground.processIdentifier == initiatingApplication?.processIdentifier
  }

  private func restoreSettingsAfterGenmoji() {
    guard settingsWindow?.isVisible == true else { return }
    let foreground = NSWorkspace.shared.frontmostApplication
    if foreground?.processIdentifier == ProcessInfo.processInfo.processIdentifier
      || foreground?.bundleIdentifier == "com.apple.CharacterPaletteIM"
    {
      NSApp.activate()
      settingsWindow?.makeKeyAndOrderFront(nil)
    } else {
      settingsWindow?.orderBack(nil)
    }
  }

}

private final class AppLifecycle: NSObject, NSApplicationDelegate {
  weak var onboarding: OnboardingController?

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if let window = sender.windows.first(where: { $0 is DockWindow && $0.isMiniaturized }) {
      window.deminiaturize(nil)
      return true
    }
    if sender.windows.contains(where: { $0 is DockWindow && $0.isVisible }) { return true }
    onboarding?.resumeIfNeeded()
    return false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !TextPasteController.session.restorePendingClipboard() else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = localized("Couldn’t Restore Clipboard")
    alert.informativeText =
      localized("Cancel to retry from the menu bar. Quitting discards the saved clipboard.")
    alert.addButton(withTitle: localized("Cancel"))
    alert.addButton(withTitle: localized("Quit Anyway")).hasDestructiveAction = true
    return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    TextPasteController.session.restorePendingClipboard()
  }
}
