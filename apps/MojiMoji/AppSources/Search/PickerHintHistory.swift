import Foundation
import Observation

struct PickerRepair: Hashable {
  enum Action: String {
    case signIn, updateKey, keyAccess, allowPlan, usage, quota, billing, retry

    var title: String {
      switch self {
      case .signIn: localized("Sign In…")
      case .updateKey, .keyAccess: localized("Update…")
      case .allowPlan, .billing: localized("Review…")
      case .usage: localized("Usage…")
      case .quota: localized("Billing…")
      case .retry: localized("Retry")
      }
    }
  }

  let provider: EmojiSearchProvider
  let action: Action

  init?(_ result: EmojiSearchProviderResult, allowRetry: Bool) {
    guard let issue = result.issue, !result.isPending, !result.isLoading else { return nil }
    provider = result.provider
    switch (result.provider, issue.kind) {
    case (.chatGPT, .signIn): action = .signIn
    case (.chatGPT, .planPermission): action = .allowPlan
    case (.chatGPT, .planLimit): action = .usage
    case (_, .rejectedCredential) where provider.usesAPIKey: action = .updateKey
    case (_, .insufficientPermission) where provider.usesAPIKey: action = .keyAccess
    case (_, .quotaExceeded) where provider.usesAPIKey: action = .quota
    case (.anthropic, .billingProblem): action = .billing
    case (_, .timedOut) where allowRetry: action = .retry
    default: return nil
    }
  }

  fileprivate var key: String { provider.rawValue + "." + action.rawValue }
}

struct PickerSearchFeedback: Equatable {
  let repairs: [PickerRepair]
  let canRecommend: Bool

  init(
    results: [EmojiSearchProviderResult], hasMatches: Bool, preparing: Bool, prefilled: Bool
  ) {
    let miss = !hasMatches && !preparing && !results.contains { $0.isPending || $0.isLoading }
    let failure = results.contains { $0.issue != nil }
    canRecommend = miss && !prefilled && !failure
    let actions = results.compactMap { PickerRepair($0, allowRetry: miss) }
    let persistent = actions.filter { $0.action != .retry }
    repairs = persistent.isEmpty ? Array(actions.prefix(1)) : persistent
  }
}

@Observable
final class PickerHintHistory {
  private struct State: Codable {
    var nextRecommendation: Date?
    var nextUpdateReminder: Date?
    var snoozedRepairs: [String: Date] = [:]
  }

  private let defaults: UserDefaults
  private let key: String
  private var state: State
  private static let day: TimeInterval = 24 * 60 * 60

  init(defaults: UserDefaults, key: String) {
    self.defaults = defaults
    self.key = key
    state =
      defaults.data(forKey: key)
      .flatMap {
        try? JSONDecoder().decode(State.self, from: $0)
      } ?? State()
  }

  func canRecommend(now: Date = .now) -> Bool {
    state.nextRecommendation.map { now >= $0 } ?? true
  }

  func didPresentRecommendation(now: Date = .now) {
    guard canRecommend(now: now) else { return }
    state.nextRecommendation = now.addingTimeInterval(Self.day)
    save()
  }

  func snoozeRecommendation(now: Date = .now) {
    state.nextRecommendation = now.addingTimeInterval(30 * Self.day)
    save()
  }

  func canShowUpdate(now: Date = .now) -> Bool {
    state.nextUpdateReminder.map { now >= $0 } ?? true
  }

  func snoozeUpdate(now: Date = .now) {
    state.nextUpdateReminder = now.addingTimeInterval(Self.day)
    save()
  }

  func isVisible(_ repair: PickerRepair, now: Date = .now) -> Bool {
    state.snoozedRepairs[repair.key].map { now >= $0 } ?? true
  }

  func snooze(_ repairs: [PickerRepair], now: Date = .now) {
    for repair in repairs {
      state.snoozedRepairs[repair.key] = now.addingTimeInterval(Self.day)
    }
    save()
  }

  func clearRepairs(for provider: EmojiSearchProvider) {
    let remaining = state.snoozedRepairs.filter { !$0.key.hasPrefix(provider.rawValue + ".") }
    guard remaining.count != state.snoozedRepairs.count else { return }
    state.snoozedRepairs = remaining
    save()
  }

  private func save() {
    if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: key) }
  }
}
