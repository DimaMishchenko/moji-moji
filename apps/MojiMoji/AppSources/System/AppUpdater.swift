import Combine
import Foundation
import Observation
import Sparkle

@Observable
final class AppUpdater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(
    startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
  @ObservationIgnored private var observations = Set<AnyCancellable>()

  private(set) var canCheck = false
  private(set) var automaticChecks = false
  private(set) var automaticInstalls = false
  private(set) var lastCheck: Date?
  private(set) var availableVersion: String?
  let installedVersion: String

  static func startIfConfigured() -> AppUpdater? {
    guard let info = Bundle.main.infoDictionary,
      let feed = info["SUFeedURL"] as? String, !feed.isEmpty,
      let version = info["CFBundleShortVersionString"] as? String,
      let build = info["CFBundleVersion"] as? String
    else { return nil }
    return AppUpdater(installedVersion: "\(version) (\(build))")
  }

  private init(installedVersion: String) {
    self.installedVersion = installedVersion
    super.init()
    observe(\.canCheckForUpdates, as: \.canCheck)
    observe(\.automaticallyChecksForUpdates, as: \.automaticChecks)
    observe(\.automaticallyDownloadsUpdates, as: \.automaticInstalls)
    observe(\.lastUpdateCheckDate, as: \.lastCheck)
  }

  private func observe<Value>(
    _ source: KeyPath<SPUUpdater, Value>, as target: ReferenceWritableKeyPath<AppUpdater, Value>
  ) {
    controller.updater.publisher(for: source)
      .sink { [weak self] value in self?[keyPath: target] = value }
      .store(in: &observations)
  }

  var actionTitle: String {
    if let availableVersion { return String(localized: "Update to \(availableVersion)…") }
    return String(localized: "Check for Updates…")
  }

  func checkForUpdates() {
    guard canCheck else { return }
    controller.checkForUpdates(nil)
  }

  func setAutomaticChecks(_ enabled: Bool) {
    controller.updater.automaticallyChecksForUpdates = enabled
  }

  func setAutomaticInstalls(_ enabled: Bool) {
    controller.updater.automaticallyDownloadsUpdates = enabled
  }

  var supportsGentleScheduledUpdateReminders: Bool { true }

  func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool {
    false
  }

  func standardUserDriverWillHandleShowingUpdate(
    _ handled: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    if !handled { availableVersion = update.displayVersionString }
  }

  func standardUserDriverWillFinishUpdateSession() {
    availableVersion = nil
  }

  func updater(
    _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
    immediateInstallationBlock: @escaping () -> Void
  ) -> Bool {
    availableVersion = item.displayVersionString
    return false
  }
}
