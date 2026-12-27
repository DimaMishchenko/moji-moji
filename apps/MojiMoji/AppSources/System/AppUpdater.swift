import Combine
import Foundation
import Observation
import Sparkle

struct AppUpdate: Hashable {
  let version: String
  let installsOnQuit: Bool
}

@Observable
final class AppUpdater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(
    startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
  @ObservationIgnored private var observations = Set<AnyCancellable>()

  private(set) var canCheck = false
  private(set) var automaticInstalls = false
  private(set) var lastCheck: Date?
  private(set) var availableUpdate: AppUpdate?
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
    if !controller.updater.automaticallyChecksForUpdates {
      controller.updater.automaticallyChecksForUpdates = true
    }
    controller.startUpdater()
    observe(\.canCheckForUpdates, as: \.canCheck)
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
    if let availableUpdate { return String(localized: "Update to \(availableUpdate.version)…") }
    return String(localized: "Check for Updates…")
  }

  func checkForUpdates() {
    guard canCheck else { return }
    controller.checkForUpdates(nil)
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
    guard !handled else { return }
    availableUpdate = AppUpdate(
      version: update.displayVersionString, installsOnQuit: state.stage == .installing)
  }

  func standardUserDriverWillFinishUpdateSession() {
    availableUpdate = nil
  }

  func updater(
    _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
    immediateInstallationBlock: @escaping () -> Void
  ) -> Bool {
    availableUpdate = AppUpdate(version: item.displayVersionString, installsOnQuit: true)
    return false
  }
}
