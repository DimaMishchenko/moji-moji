import Carbon.HIToolbox
import Foundation
import Testing

@testable import MojiMoji

struct OnboardingProgressTests {
  @Test func replayIsTemporaryAndKeepsTheCompletedProfile() throws {
    let suite = "MojiMoji.OnboardingReplay.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "setup") }
    let settings = reopen()
    settings.onboarding.step = .cloud
    settings.beginOnboardingReplay()
    #expect(!settings.isReplayingOnboarding)
    #expect(settings.onboarding.step == .cloud)

    let id = UUID()
    settings.selectChatGPTAccount(id)
    settings.enable(EmojiSearchConnection(chatGPTAccount: id))
    settings.openShortcut = .init(
      keyCode: UInt32(kVK_ANSI_U), carbonModifiers: UInt32(cmdKey | optionKey), displayKey: "U")
    settings.prefillSelectedText = false
    settings.onboarding.finish()
    let saved = defaults.data(forKey: "setup.onboarding.v1")
    for step in [
      OnboardingProgress.Step.welcome, .languages, .mac, .cloud, .diagnostics, .practice, .finished
    ] {
      settings.beginOnboardingReplay()
      #expect(settings.isReplayingOnboarding)
      #expect(settings.onboarding == OnboardingProgress())
      settings.onboarding.step = step
      #expect(defaults.data(forKey: "setup.onboarding.v1") == saved)
      let restored = reopen()
      #expect(restored.onboarding.isFinished)
      #expect(!restored.isReplayingOnboarding)
      #expect(restored.openShortcut == settings.openShortcut)
      #expect(!restored.prefillSelectedText)
      #expect(restored.chatGPTAccountID == id)
      #expect(restored.onlineProviders == [.chatGPT])
      settings.endOnboardingReplay()
      #expect(!settings.isReplayingOnboarding)
      #expect(settings.onboarding.isFinished)
    }
  }

  @Test func reopeningRestoresOnlyTheSavedCheckpoint() throws {
    let suite = "MojiMoji.OnboardingProgress.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "setup") }
    let initial = reopen()
    #expect(initial.onboarding == OnboardingProgress())
    #expect(initial.prefillSelectedText)
    #expect(initial.openShortcut == .defaultOpen)

    initial.onboarding.step = .languages
    #expect(reopen().onboarding.step == .languages)
    initial.onboarding.step = .mac
    #expect(reopen().onboarding.step == .mac)
    initial.onboarding.continueAfterMac(hasCloud: false, diagnosticsAvailable: true)
    #expect(reopen().onboarding.step == .cloud)
    let id = UUID()
    let paths: [OnboardingCloudCheckpoint] = [
      .intro, .chatGPT(.sol), .api(.openAI, from: .sol), .api(.anthropic, from: nil),
      .review(account: id, preferred: .sol), .notice(account: id, model: .luna)
    ]
    for path in paths {
      initial.onboarding.cloud = path
      let restored = reopen()
      #expect(restored.onboarding == initial.onboarding)
      #expect(restored.onlineProviders.isEmpty)
      #expect(restored.chatGPTAccountID == nil)
    }

    initial.onboarding.continueAfterCloud(diagnosticsAvailable: true)
    #expect(initial.onboarding == OnboardingProgress(step: .diagnostics))
    initial.onboarding.step = .practice
    initial.openShortcut = .init(
      keyCode: UInt32(kVK_ANSI_U), carbonModifiers: UInt32(controlKey | optionKey | cmdKey),
      displayKey: "U")
    let practice = reopen()
    #expect(practice.onboarding.step == .practice)
    #expect(practice.onboarding.cloud == .intro)
    #expect(practice.openShortcut == initial.openShortcut)
    practice.onboarding.finish()
    let completed = reopen()
    #expect(completed.onboarding == OnboardingProgress(step: .finished))
    #expect(completed.openShortcut == initial.openShortcut)
    #expect(completed.prefillSelectedText)
    #expect(completed.onlineProviders.isEmpty)
  }

  @Test func missingOrUnknownStateNeverSkipsSetup() {
    #expect(OnboardingProgress.load(nil, diagnosticsAvailable: true).step == .welcome)
    #expect(OnboardingProgress.load(Data([0xFF]), diagnosticsAvailable: true).step == .welcome)
    let changed = Data(#"{"step":"future","cloud":{"intro":{}}}"#.utf8)
    #expect(OnboardingProgress.load(changed, diagnosticsAvailable: true) == OnboardingProgress())
  }

  @Test(arguments: [true, false], [true, false])
  func diagnosticsFollowCloudSetupWhenAvailable(hasCloud: Bool, available: Bool) {
    var progress = OnboardingProgress(step: .mac)
    progress.continueAfterMac(hasCloud: hasCloud, diagnosticsAvailable: available)
    if !hasCloud {
      #expect(progress.step == .cloud)
      progress.cloud = .api(.openAI, from: nil)
      progress.continueAfterCloud(diagnosticsAvailable: available)
    }
    #expect(progress == OnboardingProgress(step: available ? .diagnostics : .practice))
  }

  @Test func diagnosticsResumeOnlyWhenAvailableAndNeverReopenCompletedSetup() throws {
    let pending = try JSONEncoder().encode(OnboardingProgress(step: .diagnostics))
    #expect(OnboardingProgress.load(pending, diagnosticsAvailable: true).step == .diagnostics)
    #expect(OnboardingProgress.load(pending, diagnosticsAvailable: false).step == .practice)
    for step in [OnboardingProgress.Step.practice, .finished] {
      let existing = try JSONEncoder().encode(OnboardingProgress(step: step))
      #expect(OnboardingProgress.load(existing, diagnosticsAvailable: true).step == step)
    }
  }

  @Test func keepingSearchLocalSurvivesRelaunchAndAllowsALaterOptIn() throws {
    let suite = "MojiMoji.LocalChoice.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func reopen() -> AppSettings { AppSettings(defaults: defaults, prefix: "setup") }
    let settings = reopen()
    #expect(settings.canRecommendCloud)
    settings.keepSearchLocal()
    let restored = reopen()
    #expect(!restored.canRecommendCloud)
    #expect(restored.onlineProviders.isEmpty)
    restored.enable(try #require(EmojiSearchConnection(apiKey: "fixture-key", provider: .openAI)))
    #expect(reopen().onlineProviders == [.openAI])
    restored.disable(.openAI, userInitiated: false)
    #expect(reopen().canRecommendCloud)
  }

  @Test func returningToPracticePreservesProviderAndSharingChoices() throws {
    let suite = "MojiMoji.Practice.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults, prefix: "practice")
    let id = UUID()
    settings.selectChatGPTAccount(id)
    settings.enable(EmojiSearchConnection(chatGPTAccount: id))
    for provider in [EmojiSearchProvider.openAI, .anthropic] {
      settings.enable(
        try #require(EmojiSearchConnection(apiKey: "fixture-key", provider: provider)))
    }
    settings.credentialsWillChange(for: .anthropic)
    settings.onboarding.continueAfterCloud(diagnosticsAvailable: false)
    let restored = AppSettings(defaults: defaults, prefix: "practice")
    #expect(restored.onboarding == OnboardingProgress(step: .practice))
    #expect(restored.chatGPTAccountID == id)
    #expect(restored.onlineProviders == Set(EmojiSearchProvider.allCases))
    #expect(restored.searchProviders(prefilled: true) == [.chatGPT, .openAI])
    restored.onboarding.finish()
    #expect(AppSettings(defaults: defaults, prefix: "practice").onboarding.isFinished)
  }
}
