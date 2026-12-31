import Carbon.HIToolbox
import Foundation
import Testing

@testable import MojiMoji

struct AppSettingsTests {
  @Test func aProfileHasOneOwnerUntilItIsClosed() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let first = root.appending(path: "first")
    let second = root.appending(path: "second")
    let owner = try #require(try AppIdentity.lockProfile(at: first))
    let other = try #require(try AppIdentity.lockProfile(at: second))
    #expect(try AppIdentity.lockProfile(at: first) == nil)
    try owner.close()
    let reopened = try #require(try AppIdentity.lockProfile(at: first))
    #expect(try AppIdentity.lockProfile(at: second) == nil)
    try reopened.close()
    try other.close()
  }

  #if DEBUG
    @Test func verificationRequiresAnExistingIsolatedDirectory() throws {
      let flag = "--verification-directory"
      let directory = URL(fileURLWithPath: "/tmp/moji-moji-\(UUID().uuidString)")
      let file = directory.appending(path: "moji-moji-file")
      let child = directory.appending(path: "moji-moji-child")
      #expect(AppIdentity.verificationDirectory(in: [flag]) == nil)
      #expect(AppIdentity.verificationDirectory(in: [flag, "/tmp"]) == nil)
      #expect(AppIdentity.verificationDirectory(in: [flag, directory.path]) == nil)
      try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      try Data().write(to: file)
      #expect(AppIdentity.verificationDirectory(in: [flag, file.path]) == nil)
      #expect(AppIdentity.verificationDirectory(in: [flag, child.path]) == nil)
      #expect(
        AppIdentity.verificationDirectory(in: [flag, directory.path])?.path
          == directory.resolvingSymlinksInPath().path)
    }
  #endif

  @Test func settingsCredentialsAndLibraryUseTheAppIdentity() throws {
    let identifier = "com.dimasike.mojimoji"
    #expect(Bundle.main.bundleIdentifier == identifier)
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults)
      settings.prefillSelectedText = false
      #expect(defaults.object(forKey: identifier + ".settings.prefill") as? Bool == false)
      #expect(settings.searchCredentialService == identifier + ".settings.search")
    }
    let directory = EmojiLibraryStorage.defaultDirectory(storageKey: "test")
    let library = directory.deletingLastPathComponent()
    #expect(library.lastPathComponent == "Library")
    #expect(library.deletingLastPathComponent().lastPathComponent == identifier)
  }

  @Test func recordingPreservesCloseAndQuitWithoutBlockingOtherShortcuts() {
    func command(_ key: Int, _ displayKey: String, with extra: Int = 0) -> AppSettings.Shortcut {
      .init(keyCode: UInt32(key), carbonModifiers: UInt32(cmdKey | extra), displayKey: displayKey)
    }
    #expect(command(kVK_ANSI_W, "W").isCloseOrQuitCommand)
    #expect(command(kVK_ANSI_Q, "Q").isCloseOrQuitCommand)
    #expect(!command(kVK_ANSI_W, "W", with: optionKey).isCloseOrQuitCommand)
    #expect(!command(kVK_ANSI_Q, "Q", with: controlKey).isCloseOrQuitCommand)
    #expect(!command(kVK_ANSI_U, "U").isCloseOrQuitCommand)
    #expect(!AppSettings.Shortcut.defaultOpen.isCloseOrQuitCommand)
  }

  @Test func shortcutConflictRollsBackOnlyToAnAvailablePreviousBinding() {
    let candidate = AppSettings.Shortcut(keyCode: 0, carbonModifiers: 1, displayKey: "A")
    let previous = AppSettings.Shortcut.defaultOpen
    var attempts: [AppSettings.Shortcut] = []
    let conflict = SystemShortcutMonitor.bind(candidate, restoring: previous) { key in
      attempts.append(key)
      return key == previous
    }
    #expect(conflict.registered == previous)
    #expect(conflict.error != nil)
    #expect(attempts == [candidate, previous])
    let unavailable = SystemShortcutMonitor.bind(candidate, restoring: previous) { _ in false }
    #expect(unavailable.registered == nil)
    #expect(unavailable.error != nil)
    let accepted = SystemShortcutMonitor.bind(candidate, restoring: previous) { _ in true }
    #expect(accepted.registered == candidate)
    #expect(accepted.error == nil)
  }

  @Test func diagnosticsAreSuggestedOnlyBeforeTheFirstChoice() throws {
    try withDefaults { defaults in
      func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "settings") }
      let initial = reopen()
      initial.onboarding.step = .diagnostics
      #expect(initial.diagnosticsSetupSelection)
      #expect(!initial.shareDiagnostics)
      #expect(initial.diagnosticsSince == nil)
      initial.onboarding.step = .cloud
      let resumed = reopen()
      #expect(resumed.diagnosticsSetupSelection)
      #expect(!resumed.shareDiagnostics)
      resumed.onboarding.step = .diagnostics
      resumed.shareDiagnostics = false
      #expect(!resumed.diagnosticsSetupSelection)
      resumed.onboarding.step = .cloud
      let declined = reopen()
      #expect(!declined.diagnosticsSetupSelection)
      #expect(declined.diagnosticsSince == nil)
      declined.shareDiagnostics = true
      #expect(reopen().diagnosticsSetupSelection)
      #expect(reopen().shareDiagnostics)
    }
  }

  @Test func usageIsIndependentOfCrashReportingAndReplaysKeepChoices() throws {
    try withDefaults { defaults in
      func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "settings") }
      let initial = reopen()
      initial.onboarding.step = .diagnostics
      #expect(initial.usageSetupSelection)
      #expect(initial.reporting == ReportingConsent())
      initial.shareUsage = false
      #expect(initial.diagnosticsSetupSelection)
      #expect(!reopen().usageSetupSelection)
      initial.shareDiagnostics = true
      let crashesOnly = reopen()
      #expect(crashesOnly.shareDiagnostics)
      #expect(!crashesOnly.shareUsage)
      crashesOnly.shareUsage = true
      let both = reopen()
      #expect(both.usageSince == crashesOnly.usageSince)
      #expect(both.diagnosticsSince == initial.diagnosticsSince)
      both.shareUsage = true
      #expect(both.usageSince == crashesOnly.usageSince)
      both.shareDiagnostics = false
      both.onboarding.finish()
      let usageOnly = reopen()
      usageOnly.beginOnboardingReplay()
      #expect(!usageOnly.diagnosticsSetupSelection)
      #expect(usageOnly.usageSetupSelection)
      defaults.set(Data([1, 2]), forKey: UsageStatistics.storageKey)
      usageOnly.shareUsage = false
      usageOnly.endOnboardingReplay()
      #expect(reopen().reporting == ReportingConsent())
      #expect(defaults.object(forKey: UsageStatistics.storageKey) == nil)
    }
  }

  @Test func existingReportConsentNeverEnablesOrSuggestsUsageOnUpgrade() throws {
    try withDefaults { defaults in
      defaults.set(Date(), forKey: "settings.diagnosticsSince")
      defaults.set("true", forKey: "settings.usageSince")
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.shareDiagnostics)
      #expect(!settings.shareUsage)
      #expect(!settings.usageSetupSelection)
      settings.onboarding.finish()
      settings.beginOnboardingReplay()
      #expect(!settings.usageSetupSelection)
    }
  }

  @Test func setupNeverSuggestsSharingAgainAfterPracticeOrOnReplay() throws {
    try withDefaults { defaults in
      func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "settings") }
      let initial = reopen()
      initial.onboarding.step = .practice
      let returning = reopen()
      returning.onboarding.step = .diagnostics
      #expect(!returning.diagnosticsSetupSelection)
      #expect(!returning.usageSetupSelection)
      returning.onboarding.step = .cloud
      let resumed = reopen()
      resumed.onboarding.step = .diagnostics
      #expect(!resumed.diagnosticsSetupSelection)
      #expect(!resumed.usageSetupSelection)
      #expect(resumed.reporting == ReportingConsent())
      resumed.onboarding.finish()
      let completed = reopen()
      completed.beginOnboardingReplay()
      completed.onboarding.step = .diagnostics
      #expect(!completed.diagnosticsSetupSelection)
      #expect(!completed.shareDiagnostics)
    }
  }

  @Test func diagnosticSharingRequiresAnExplicitChoiceAndCanBeRevokedDuringReplay() throws {
    try withDefaults { defaults in
      func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "settings") }
      let initial = reopen()
      #expect(!initial.shareDiagnostics)
      initial.configureTestConnections([.openAI])
      initial.onboarding.finish()
      #expect(!reopen().shareDiagnostics)
      initial.shareDiagnostics = true
      let restored = reopen()
      #expect(restored.shareDiagnostics)
      #expect(restored.diagnosticsSince == initial.diagnosticsSince)
      restored.beginOnboardingReplay()
      #expect(restored.shareDiagnostics)
      #expect(restored.diagnosticsSetupSelection)
      restored.shareDiagnostics = true
      #expect(restored.diagnosticsSince == initial.diagnosticsSince)
      restored.shareDiagnostics = false
      restored.endOnboardingReplay()
      let revoked = reopen()
      #expect(!revoked.shareDiagnostics)
      #expect(!revoked.diagnosticsSetupSelection)
      #expect(revoked.onboarding.isFinished)
      #expect(revoked.onlineProviders == [.openAI])
      defaults.set("true", forKey: "settings.diagnosticsSince")
      #expect(!reopen().shareDiagnostics)
    }
  }

  @Test func offlineSearchRequiresNoSetup() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.onlineProviders.isEmpty)
      #expect(settings.canRecommendCloud)
      #expect(settings.searchProviders(prefilled: false).isEmpty)
      #expect(settings.searchProviders(prefilled: true).isEmpty)
      #expect(settings.searchCredentialService == "settings.search")
      #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix("settings.") })
    }
  }

  @Test(arguments: EmojiSearchProvider.allCases)
  func turningOffCloudSearchSuppressesSetupAcrossLaunches(provider: EmojiSearchProvider) throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.canRecommendCloud)
      settings.configureTestConnections([provider])
      #expect(!settings.canRecommendCloud)
      settings.disable(provider)
      #expect(!settings.canRecommendCloud)
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.onlineProviders.isEmpty)
      #expect(!restored.canRecommendCloud)
    }
  }

  @Test(arguments: EmojiSearchProvider.allCases)
  func enablingAConnectionIncludesSelectedTextForThatIdentity(provider: EmojiSearchProvider) throws
  {
    try withDefaults { defaults in
      let initial = AppSettings(defaults: defaults, prefix: "settings")
      let id = UUID()
      let connection = try #require(
        provider == .chatGPT
          ? EmojiSearchConnection(chatGPTAccount: id)
          : EmojiSearchConnection(apiKey: "fixture-key", provider: provider))
      if provider == .chatGPT { initial.selectChatGPTAccount(id) }
      #expect(!initial.sharesPrefill(with: provider))
      initial.enable(connection)
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.verifyPrefill(for: provider, connection: connection))
      #expect(restored.searchProviders(prefilled: true) == [provider])
      #expect(
        restored.searchProviders(prefilled: false) == restored.searchProviders(prefilled: true))
      let saved = try #require(defaults.data(forKey: "settings.onlineSearch"))
      #expect(!String(decoding: saved, as: UTF8.self).contains("fixture-key"))
      let other = try #require(EmojiSearchProvider.allCases.first { $0 != provider })
      restored.credentialsWillChange(for: other)
      #expect(restored.sharesPrefill(with: provider))
      restored.credentialsWillChange(for: provider)
      #expect(!restored.sharesPrefill(with: provider))
      restored.enable(connection)
      #expect(restored.sharesPrefill(with: provider))
      restored.disable(provider)
      #expect(!restored.sharesPrefill(with: provider))
      #expect(restored.onlineProviders.isEmpty)
      restored.enable(connection)
      #expect(restored.verifyPrefill(for: provider, connection: connection))
    }
  }

  @Test func existingSearchPermissionsSurviveUntilTheUserEnablesTheConnectionAgain() throws {
    try withDefaults { defaults in
      let id = UUID()
      let approved = try #require(EmojiSearchConnection(apiKey: "saved-key", provider: .openAI))
      let data = try JSONSerialization.data(withJSONObject: [
        "enabled": ["chatGPT", "luna", "anthropic"], "accountID": id.uuidString,
        "sharing": ["luna": approved.identifier]
      ])
      defaults.set(data, forKey: "settings.onlineSearch")
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.onlineProviders == Set(EmojiSearchProvider.allCases))
      #expect(settings.searchProviders(prefilled: true) == [.openAI])
      #expect(settings.verifyPrefill(for: .openAI, connection: approved))
      let saved = try #require(EmojiSearchConnection(apiKey: "saved-key", provider: .anthropic))
      #expect(!settings.verifyPrefill(for: .anthropic, connection: saved))
      settings.chatGPTModel = "fixture-model"
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.searchProviders(prefilled: true) == [.openAI])
      restored.disable(.anthropic)
      restored.enable(saved)
      #expect(restored.searchProviders(prefilled: true) == [.openAI, .anthropic])
      restored.enable(EmojiSearchConnection(chatGPTAccount: id))
      #expect(restored.searchProviders(prefilled: true) == restored.onlineProviders)
    }
  }

  @Test func chatGPTModelChangesInvalidateResultsButKeepTheAccountBinding() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      let id = UUID()
      settings.selectChatGPTAccount(id)
      let original = EmojiSearchConnection(chatGPTAccount: id)
      settings.enable(original)
      var cancelled = false
      settings.bindOnlineSearch(.chatGPT) { cancelled = true }
      settings.chatGPTModel = "another-model"
      #expect(cancelled)
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.chatGPTModel == "another-model")
      #expect(restored.verifyPrefill(for: .chatGPT, connection: original))
      restored.selectChatGPTAccount(UUID())
      #expect(restored.chatGPTModel == nil)
      restored.enable(original)
      #expect(!restored.sharesPrefill(with: .chatGPT))
    }
  }

  @Test func firstUseAndUnconfirmedSignOutNoticesHaveIndependentLifetimes() throws {
    try withDefaults { defaults in
      let initial = AppSettings(defaults: defaults, prefix: "settings")
      #expect(!initial.confirmedPlanUsage)
      #expect(!initial.unconfirmedChatGPTSignOut)
      let first = UUID()
      initial.selectChatGPTAccount(first)
      initial.confirmedPlanUsage = true
      initial.unconfirmedChatGPTSignOut = true
      let reopened = AppSettings(defaults: defaults, prefix: "settings")
      #expect(reopened.confirmedPlanUsage)
      #expect(reopened.unconfirmedChatGPTSignOut)
      reopened.selectChatGPTAccount(UUID())
      #expect(!reopened.confirmedPlanUsage)
      reopened.selectChatGPTAccount(first)
      reopened.unconfirmedChatGPTSignOut = false
      let dismissed = AppSettings(defaults: defaults, prefix: "settings")
      #expect(!dismissed.unconfirmedChatGPTSignOut)
      #expect(dismissed.confirmedPlanUsage)
      #expect(dismissed.onlineProviders.isEmpty)
    }
  }

  @Test func corruptedSettingsNeverOptIntoCloudSearch() throws {
    try withDefaults { defaults in
      for raw in [
        "broken", #"{"provider":"other","sharePrefilled":true}"#,
        #"{"enabled":["luna","unknown"],"sharing":{}}"#,
        #"{"enabled":["luna"],"sharing":["luna"]}"#,
        #"{"enabled":["chatGPT"],"sharing":["chatGPT"]}"#,
        #"{"enabled":["luna"],"sharing":{"luna":"unverified"}}"#,
        #"{"enabled":["luna"],"sharing":{"anthropic":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}}"#,
        #"{"enabled":["chatGPT"],"sharing":{"chatGPT":"11111111-1111-1111-1111-111111111111"},"accountID":"22222222-2222-2222-2222-222222222222"}"#
      ] {
        defaults.set(Data(raw.utf8), forKey: "settings.onlineSearch")
        let settings = AppSettings(defaults: defaults, prefix: "settings")
        #expect(settings.onlineProviders.isEmpty)
        #expect(settings.searchProviders(prefilled: true).isEmpty)
      }
    }
  }

  @Test func incompleteChatGPTSetupDoesNotEnableSearchOrLoseOtherProviders() throws {
    try withDefaults { defaults in
      defaults.set(
        Data(#"{"enabled":["chatGPT","luna"],"sharing":{}}"#.utf8),
        forKey: "settings.onlineSearch")
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.onlineProviders == [.openAI])
      let connection = EmojiSearchConnection(chatGPTAccount: UUID())
      settings.enable(connection)
      #expect(settings.onlineProviders == [.openAI])
      settings.selectChatGPTAccount(UUID())
      settings.enable(connection)
      #expect(settings.onlineProviders == [.openAI])
      settings.disable(.openAI, userInitiated: false)
      #expect(settings.canRecommendCloud)
    }
  }

  @Test(arguments: ["claude-fable-5-2", "claude-mythos-5-2", "claude-opus-5-5"])
  func savedAnthropicFastRestoresAtStandardWithoutLosingTheModelOrGrant(modelID: String) throws {
    try withDefaults { defaults in
      let key = try #require(EmojiSearchConnection(apiKey: "fixture", provider: .anthropic))
      let choice: [String: Any] = [
        "keyID": key.identifier, "modelID": modelID, "name": modelID,
        "lowEffort": true, "speed": "fast", "unavailable": false
      ]
      let saved: [String: Any] = [
        "enabled": ["anthropic"], "sharing": ["anthropic": key.identifier],
        "apiChoices": ["anthropic": choice]
      ]
      defaults.set(
        try JSONSerialization.data(withJSONObject: saved), forKey: "settings.onlineSearch")
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      let model = try #require(settings.apiModel(for: key))
      #expect(model.id == modelID)
      #expect(model.supportsLowEffort)
      #expect(model.speeds == [.standard])
      #expect(settings.apiSpeed(for: key) == .standard)
      #expect(settings.verifyPrefill(for: .anthropic, connection: key))
      settings.setAPISpeed(.fast, for: key)
      #expect(settings.apiSpeed(for: key) == .standard)
    }
  }

  @Test func responseSpeedChangesCancelOnlyTheirOwnSearch() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      settings.configureTestConnections(Set(EmojiSearchProvider.allCases))
      var cancelled: [EmojiSearchProvider] = []
      for provider in EmojiSearchProvider.allCases {
        settings.bindOnlineSearch(provider) { cancelled.append(provider) }
      }
      let key = try #require(EmojiSearchConnection(apiKey: "fixture-key", provider: .openAI))
      settings.setAPISpeed(.fast, for: key)
      #expect(cancelled == [.openAI])
      let model = CloudSearchModel(id: "first", name: "First", serviceTiers: ["priority"])
      settings.setChatGPTSpeed(.ultrafast, for: model)
      #expect(settings.chatGPTSpeed == .standard)
      #expect(cancelled == [.openAI])
      settings.setChatGPTSpeed(.fast, for: model)
      #expect(cancelled == [.openAI, .chatGPT])
      #expect(settings.chatGPTModel == model.id)
      #expect(settings.sharesPrefill(with: .chatGPT))
    }
  }

  @Test func fasterProcessingStaysWithTheApprovedAccountModelAndKey() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      settings.configureTestConnections(Set(EmojiSearchProvider.allCases))
      let key = try #require(EmojiSearchConnection(apiKey: "fixture-key", provider: .openAI))
      let other = try #require(EmojiSearchConnection(apiKey: "second-key", provider: .openAI))
      let model = CloudSearchModel(id: "first", name: "First", serviceTiers: ["ultrafast"])
      settings.setAPISpeed(.fast, for: key)
      settings.setChatGPTSpeed(.ultrafast, for: model)
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.apiSpeed(for: key) == .fast)
      #expect(restored.apiSpeed(for: other) == .standard)
      #expect(restored.chatGPTSpeed == .ultrafast)
      #expect(restored.chatGPTModel == model.id)
      restored.chatGPTModel = "second"
      #expect(restored.chatGPTSpeed == .standard)
      restored.setChatGPTSpeed(.ultrafast, for: model)
      #expect(restored.chatGPTSpeed == .standard)
      restored.chatGPTModel = model.id
      restored.setChatGPTSpeed(.ultrafast, for: model)
      restored.selectChatGPTAccount(UUID())
      #expect(restored.chatGPTSpeed == .standard)
      #expect(restored.apiSpeed(for: key) == .fast)
      restored.enable(other)
      #expect(restored.apiSpeed(for: key) == .standard)
      #expect(restored.apiSpeed(for: other) == .standard)
      restored.setAPISpeed(.fast, for: key)
      #expect(restored.apiSpeed(for: key) == .standard)
      restored.setAPISpeed(.fast, for: other)
      restored.setAPISpeed(.standard, for: key)
      #expect(restored.apiSpeed(for: other) == .fast)
      restored.disable(.openAI)
      restored.enable(other)
      #expect(restored.apiSpeed(for: other) == .standard)
      let saved = try #require(defaults.data(forKey: "settings.onlineSearch"))
      #expect(!String(decoding: saved, as: UTF8.self).contains("second-key"))
    }
  }

  @Test func cloudProvidersCanBeEnabledAndRestoredIndependently() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      let providers = EmojiSearchProvider.allCases
      for mask in 0..<(1 << providers.count) {
        let expected = Set(
          providers.enumerated()
            .compactMap { position, provider in
              mask & (1 << position) == 0 ? nil : provider
            }
        )
        settings.configureTestConnections(expected)
        #expect(settings.searchProviders(prefilled: false) == expected)
        #expect(settings.searchProviders(prefilled: true) == expected)
        let restored = AppSettings(defaults: defaults, prefix: "settings")
        #expect(restored.onlineProviders == expected)
        #expect(restored.searchProviders(prefilled: true) == expected)
      }
    }
  }

  private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let suite = "MojiMoji.SearchSettingsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
  }

  @Test func languageDefaultsToSystemAndPersistsOnlyAnExplicitChoice() throws {
    try withDefaults { defaults in
      func load() -> AppSettings { AppSettings(defaults: defaults, prefix: "isolated") }
      let settings = load()
      #expect(settings.language == nil)
      settings.language = "zh-Hant"
      #expect(load().language == "zh-Hant")
      settings.language = nil
      #expect(load().language == nil)
      #expect(defaults.object(forKey: "isolated.language") == nil)
      defaults.set("unknown", forKey: "isolated.language")
      #expect(load().language == nil)
    }
  }

  @Test func kaomojiAreVisibleByDefaultAndRememberTheChoicePerProfile() throws {
    try withDefaults { defaults in
      func load() -> AppSettings { AppSettings(defaults: defaults, prefix: "settings") }
      let initial = load()
      #expect(initial.showKaomoji)
      initial.showKaomoji = false
      let reopened = load()
      #expect(!reopened.showKaomoji)
      #expect(AppSettings(defaults: defaults, prefix: "other").showKaomoji)
      reopened.showKaomoji = true
      #expect(load().showKaomoji)
    }
  }

  @Test func persistsShortcutAndPrefill() throws {
    let suite = "MojiMoji.SettingsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults, prefix: "settings")
    #expect(settings.prefillSelectedText)
    let shortcut = AppSettings.Shortcut(keyCode: 14, carbonModifiers: 768, displayKey: "E")
    settings.openShortcut = shortcut
    settings.prefillSelectedText = false
    let restored = AppSettings(defaults: defaults, prefix: "settings")
    #expect(restored.openShortcut == shortcut)
    #expect(!restored.prefillSelectedText)
  }

  @Test func previouslySavedOpeningShortcutsCannotTakeOverPickerCommands() throws {
    let suite = "MojiMoji.SettingsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    for (code, key) in [
      (kVK_ANSI_D, "D"), (kVK_ANSI_1, "1"), (kVK_ANSI_3, "3"), (kVK_ANSI_Slash, "/")
    ] {
      let shortcut = AppSettings.Shortcut(
        keyCode: UInt32(code), carbonModifiers: UInt32(cmdKey), displayKey: key)
      defaults.set(try JSONEncoder().encode(shortcut), forKey: "settings.shortcut")
      let restored = AppSettings(defaults: defaults, prefix: "settings")
      #expect(restored.openShortcut == .defaultOpen)
    }
  }

  @Test func restoredShiftCommandSlashLeavesHelpAvailable() throws {
    let suite = "MojiMoji.SettingsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let help = AppSettings.Shortcut(
      keyCode: UInt32(kVK_ANSI_Slash), carbonModifiers: UInt32(cmdKey | shiftKey), displayKey: "?")
    defaults.set(try JSONEncoder().encode(help), forKey: "settings.shortcut")
    #expect(AppSettings(defaults: defaults, prefix: "settings").openShortcut == .defaultOpen)
  }

  @Test func corruptShortcutUsesDefaultWithoutChangingHistory() throws {
    let suite = "MojiMoji.SettingsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(Data([1, 2, 3]), forKey: "settings.shortcut")
    defaults.set("kept", forKey: "other.history")
    let settings = AppSettings(defaults: defaults, prefix: "settings")
    #expect(settings.openShortcut == .defaultOpen)
    #expect(defaults.string(forKey: "other.history") == "kept")
  }
}

extension AppSettings {
  func configureTestConnections(_ providers: Set<EmojiSearchProvider>) {
    for provider in onlineProviders.subtracting(providers) { disable(provider) }
    for provider in providers {
      if provider == .chatGPT {
        let id = chatGPTAccountID ?? UUID()
        selectChatGPTAccount(id)
        enable(EmojiSearchConnection(chatGPTAccount: id))
      } else if let connection = EmojiSearchConnection(apiKey: "fixture-key", provider: provider) {
        enable(connection)
      }
    }
  }
}
