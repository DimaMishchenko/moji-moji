import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

struct EmojiSearchFeedbackTests {
  @Test func dictionaryMatchesAreAvailableWhileCloudSearchIsPending() throws {
    try withStore { search, store in
      let immediate = MojiMojiContent(query: "coffee", searchStore: search, usageStore: store)
      #expect(immediate.sections.map(\.title) == ["", "Kaomoji"])
      #expect(immediate.sections.first?.isLoading == false)
      #expect(immediate.sections.first?.isPending == false)
      let pending = EmojiSearchProviderResult(provider: .openAI, matches: [], isPending: true)
      let content = MojiMojiContent(
        query: "coffee", searchStore: search, usageStore: store,
        enabledSearchProviders: [.openAI], providerResults: [pending])
      #expect(content.sections.first?.isPending == true)
      #expect(content.navigationLayout.firstLocalItem?.selection.value == "☕")
      #expect(content.navigationLayout.items == immediate.navigationLayout.items)
    }
  }

  @Test func onlyPendingCloudWorkReservesSpace() throws {
    try withStore { search, store in
      func content(_ result: EmojiSearchProviderResult) -> MojiMojiContent {
        MojiMojiContent(
          query: "qxxwvvq", searchStore: search, usageStore: store,
          enabledSearchProviders: [.openAI], providerResults: [result])
      }
      for result in [
        EmojiSearchProviderResult(provider: .openAI, matches: [], isPending: true),
        EmojiSearchProviderResult(provider: .openAI, matches: [], isLoading: true)
      ] {
        let pending = content(result)
        #expect(pending.sections.count == 1)
        #expect(pending.sections.first?.isLoading == true)
        #expect(pending.sections.first?.isPending == result.isPending)
        #expect(pending.navigationLayout.items.isEmpty)
      }
      #expect(content(.init(provider: .openAI, matches: [])).sections.isEmpty)
    }
  }

  @Test func pendingOrProtectedSearchNeverSuggestsSetup() {
    let pending = EmojiSearchProviderResult(provider: .anthropic, matches: [], isPending: true)
    let loading = EmojiSearchProviderResult(provider: .chatGPT, matches: [], isLoading: true)
    #expect(!feedback([pending]).canRecommend)
    #expect(!feedback([loading]).canRecommend)
    #expect(!feedback([], preparing: true).canRecommend)
    #expect(!feedback([], hasMatches: true).canRecommend)
    #expect(!feedback([], prefilled: true).canRecommend)
    #expect(feedback([]).canRecommend)
  }

  @Test func silentFailuresDoNotBecomeRecommendations() {
    for kind in [
      EmojiSearchIssue.Kind.offline, .rateLimited, .malformedResponse, .unavailable,
      .refusal, .modelUnavailable, .inputTooLong, .planRestricted, .planConfiguration,
      .connectionStorage
    ] {
      let result = feedback([failure(.chatGPT, kind)])
      #expect(result.repairs.isEmpty)
      #expect(!result.canRecommend)
    }
    for provider in [EmojiSearchProvider.openAI, .anthropic] {
      let result = feedback([failure(provider, .unreadableCredential)])
      #expect(result.repairs.isEmpty)
      #expect(!result.canRecommend)
    }
  }

  @Test func connectionRepairsStayActionableWithoutHidingOtherSources() throws {
    let answers = [failure(.chatGPT, .signIn), failure(.openAI, .rejectedCredential)]
    let repairs = feedback(answers, hasMatches: true).repairs
    #expect(repairs.map(\.action) == [.signIn, .updateKey])
    #expect(repairs.map(\.provider) == [.chatGPT, .openAI])
    #expect(PickerHint.connectionHints(repairs) == repairs.map(PickerHint.repair))
    let three = feedback(answers + [failure(.anthropic, .quotaExceeded)]).repairs
    #expect(PickerHint.connectionHints(three) == [.reviewConnections(three)])
    try withStore { search, store in
      let content = MojiMojiContent(
        query: "coffee", searchStore: search, usageStore: store,
        enabledSearchProviders: [.openAI, .chatGPT], providerResults: answers)
      let local = MojiMojiContent(query: "coffee", searchStore: search, usageStore: store)
      #expect(content.navigationLayout.items == local.navigationLayout.items)
      #expect(content.navigationLayout.items.first?.selection.value == "☕")
      #expect(content.sections.map(\.title) == ["", "Kaomoji"])
    }
  }

  @Test func timeoutRetryIsOnlyOfferedForAnOtherwiseCompleteMiss() {
    let timeout = failure(.chatGPT, .timedOut)
    #expect(feedback([timeout]).repairs.map(\.action) == [.retry])
    #expect(feedback([timeout, failure(.openAI, .timedOut)]).repairs.count == 1)
    #expect(feedback([timeout], hasMatches: true).repairs.isEmpty)
    #expect(feedback([timeout], preparing: true).repairs.isEmpty)
    #expect(
      feedback([timeout, .init(provider: .openAI, matches: [], isPending: true)]).repairs.isEmpty)
    #expect(
      feedback([timeout, failure(.openAI, .rejectedCredential)]).repairs.map(\.action) == [
        .updateKey
      ]
    )
    #expect(
      feedback([failure(.chatGPT, .planLimit)], hasMatches: true).repairs.map(\.action) == [.usage])
  }

  @Test func showingCloudSetupWaitsOneDayAndDismissingItWaitsThirty() throws {
    try withHistory { load, now in
      let day: TimeInterval = 86_400
      let history = load()
      #expect(history.canRecommend(now: now))
      history.didPresentRecommendation(now: now)
      #expect(!load().canRecommend(now: now + day - 1))
      #expect(load().canRecommend(now: now + day))

      let dismissed = now + 60
      history.snoozeRecommendation(now: dismissed)
      history.didPresentRecommendation(now: dismissed + 1)
      #expect(!load().canRecommend(now: dismissed + 30 * day - 1))
      #expect(load().canRecommend(now: dismissed + 30 * day))
    }
  }

  @Test func updateSnoozeSurvivesRelaunchForExactlyOneDay() throws {
    try withHistory { load, now in
      let history = load()
      #expect(history.canShowUpdate(now: now))
      history.snoozeUpdate(now: now)
      #expect(!history.canShowUpdate(now: now))
      #expect(!load().canShowUpdate(now: now + 86_399))
      #expect(load().canShowUpdate(now: now + 86_400))
      #expect(load().canRecommend(now: now))
      let repair = try #require(feedback([failure(.openAI, .rejectedCredential)]).repairs.first)
      #expect(load().isVisible(repair, now: now))
      load().snooze([repair], now: now + 10)
      load().snoozeRecommendation(now: now + 20)
      #expect(!load().canShowUpdate(now: now + 21))
      #expect(load().canShowUpdate(now: now + 86_400))
      #expect(!load().isVisible(repair, now: now + 86_400))
      #expect(!load().canRecommend(now: now + 86_400))
    }
  }

  @Test func repairsRequireAnActionForTheCorrectBillingPath() {
    for provider in [EmojiSearchProvider.openAI, .anthropic] {
      #expect(
        feedback([failure(provider, .quotaExceeded)], hasMatches: true).repairs.map(\.action) == [
          .quota
        ])
      #expect(
        feedback([failure(provider, .insufficientPermission)]).repairs.map(\.action) == [.keyAccess]
      )
      #expect(feedback([failure(provider, .planLimit)]).repairs.isEmpty)
      #expect(feedback([failure(provider, .rateLimited)]).repairs.isEmpty)
    }
    #expect(feedback([failure(.chatGPT, .quotaExceeded)]).repairs.isEmpty)
    #expect(feedback([failure(.anthropic, .billingProblem)]).repairs.map(\.action) == [.billing])
    #expect(feedback([failure(.openAI, .billingProblem)]).repairs.isEmpty)
    #expect(feedback([failure(.chatGPT, .planPermission)]).repairs.map(\.action) == [.allowPlan])
  }

  @Test func repairsAreQuietPerConnectionUntilTomorrowOrRecovery() throws {
    try withHistory { load, now in
      let credentials = feedback([
        failure(.openAI, .rejectedCredential), failure(.anthropic, .rejectedCredential)
      ])
      .repairs
      let other = try #require(feedback([failure(.openAI, .quotaExceeded)]).repairs.first)
      load().snooze([credentials[0]], now: now)
      #expect(!load().isVisible(credentials[0], now: now + 86_399))
      #expect(load().isVisible(credentials[1], now: now))
      #expect(load().isVisible(other, now: now))
      #expect(load().isVisible(credentials[0], now: now + 86_400))
      load().snooze(credentials, now: now)
      load().clearRepairs(for: .openAI)
      #expect(load().isVisible(credentials[0], now: now))
      #expect(!load().isVisible(credentials[1], now: now))
    }
  }

  private func feedback(
    _ answers: [EmojiSearchProviderResult], hasMatches: Bool = false,
    preparing: Bool = false, prefilled: Bool = false
  ) -> PickerSearchFeedback {
    PickerSearchFeedback(
      results: answers, hasMatches: hasMatches, preparing: preparing, prefilled: prefilled)
  }

  private func failure(
    _ source: EmojiSearchProvider, _ kind: EmojiSearchIssue.Kind
  ) -> EmojiSearchProviderResult {
    .init(provider: source, matches: [], issue: .init(kind))
  }

  private func withHistory(_ operation: (() -> PickerHintHistory, Date) throws -> Void) throws {
    let suite = "MojiMoji.HintHistory.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try operation(
      { PickerHintHistory(defaults: defaults, key: "history") }, Date(timeIntervalSince1970: 123456)
    )
  }

  private func withStore(_ operation: (EmojiSearchStore, EmojiUsageStore) throws -> Void) throws {
    let suite = "MojiMoji.SearchFeedback.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    let search = try EmojiSearchStore(dictionary: EmojiDictionary(), catalog: EmojiBrowserCatalog())
    try operation(search, EmojiUsageStore(defaults: defaults, libraryDirectory: directory))
  }
}
