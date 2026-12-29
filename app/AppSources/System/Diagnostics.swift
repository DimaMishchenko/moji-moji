import Foundation
import SentrySwift
import Synchronization

nonisolated struct ReportingConsent: Equatable {
  var reports: Date?
  var usage: Date?

  var cacheName: String {
    [reports, usage]
      .map { date in
        date.map { String($0.timeIntervalSinceReferenceDate.bitPattern) } ?? "off"
      }
      .joined(separator: "-")
  }
}

nonisolated private final class ReportingRequests: NSObject, URLSessionTaskDelegate {
  private let pending = Mutex<NSHashTable<URLSessionTask>?>(.weakObjects())

  func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
    let allowed = pending.withLock { tasks in
      guard let tasks else { return false }
      tasks.add(task)
      return true
    }
    if !allowed { task.cancel() }
  }

  func cancel() {
    let tasks = pending.withLock { tasks in
      defer { tasks = nil }
      return tasks?.allObjects ?? []
    }
    for task in tasks { task.cancel() }
  }
}

final class ReportingSession {
  private static var sessionKey: UInt8 = 0
  private let requests = ReportingRequests()
  private let session: URLSession
  private weak var options: Options?

  init?(options: Options) {
    guard let destination = options.parsedDsn else { return nil }
    self.options = options
    session = URLSession(configuration: .ephemeral, delegate: requests, delegateQueue: nil)
    options.urlSession = session
    objc_setAssociatedObject(
      destination, &Self.sessionKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
  }

  func stop(closingSDK close: () -> Void) {
    requests.cancel()
    close()
    options?.urlSession = nil
    options?.parsedDsn = nil
  }

  deinit { session.invalidateAndCancel() }
}

final class Diagnostics {
  #if DEBUG
    private static let endpoint: String? = nil
    static let isAvailable = ProcessInfo.processInfo.arguments.contains("--verification-directory")
  #else
    private static let endpoint =
      (Bundle.main.object(forInfoDictionaryKey: "MojiSentryDSN") as? String)
      .flatMap { validEndpoint($0) ? $0 : nil }
    static var isAvailable: Bool { endpoint != nil }
  #endif

  private static let cache = URL.cachesDirectory.appending(path: AppIdentity.bundleID)
    .appending(path: "Diagnostics", directoryHint: .isDirectory)

  private var active: (consent: ReportingConsent, session: ReportingSession)?
  private(set) var usage: UsageStatistics?

  static func validEndpoint(_ value: String) -> Bool {
    value.wholeMatch(of: /https:\/\/[0-9a-f]{32}@o[0-9]+\.ingest\.de\.sentry\.io\/[0-9]+/) != nil
  }

  func update(_ consent: ReportingConsent) {
    guard let endpoint = Self.endpoint else { return }
    guard active?.consent != consent else { return }
    if active?.consent.usage != consent.usage {
      usage?.revoke()
      usage = nil
    }
    if consent.usage == nil {
      UserDefaults.standard.removeObject(forKey: UsageStatistics.storageKey)
    }
    if active != nil || consent == ReportingConsent() { stop() }
    guard consent != ReportingConsent() else { return }
    let options = Self.options(consent: consent)
    options.dsn = endpoint
    guard let session = ReportingSession(options: options) else { return }
    active = (consent, session)
    options.cacheDirectoryPath = Self.cache.appending(path: consent.cacheName).path
    SentrySDK.start(options: options)
    if let since = consent.usage, usage == nil {
      usage = UsageStatistics(since: since, defaults: .standard, release: options.releaseName) {
        metric, count, batch in
        let options = SentryMetricOptions(
          attributes: ["usage.release": batch.release ?? ""], timestamp: batch.timestamp)
        SentrySDK.metrics.count(metric.rawValue, value: count, options: options)
      }
    }
  }

  private func stop() {
    if let active {
      active.session.stop(closingSDK: SentrySDK.close)
      self.active = nil
    }
    try? FileManager.default.removeItem(at: Self.cache)
  }

  nonisolated static func options(consent: ReportingConsent) -> Options {
    let options = Options()
    options.enableCrashHandler = false
    options.enableAppHangTracking = false
    options.enableWatchdogTerminationTracking = false
    options.experimental.metrickit.enabledDiagnosticReports =
      consent.reports == nil ? [] : [.crash, .hang]
    options.enableMetricKitRawPayload = false
    options.enableAutoSessionTracking = false
    options.shutdownTimeInterval = 0
    options.enableScopePersistence = false
    options.enableAutoPerformanceTracing = false
    options.enableSwizzling = false
    options.enableNetworkTracking = false
    options.enableNetworkBreadcrumbs = false
    options.enableCaptureFailedRequests = false
    options.enableAutoBreadcrumbTracking = false
    options.maxBreadcrumbs = 0
    options.maxAttachmentSize = 0
    options.attachStacktrace = false
    options.sendDefaultPii = false
    options.sendClientReports = false
    options.beforeSendMetric = { metric in
      guard let since = consent.usage, metric.timestamp.addingTimeInterval(1) > since,
        metric.timestamp.timeIntervalSince1970.truncatingRemainder(dividingBy: 86400) == 86399,
        UsageMetric(rawValue: metric.name) != nil,
        case .string(let release) = metric.attributes["usage.release"],
        case .counter(let count) = metric.value, count > 0
      else { return nil }
      var clean = metric
      clean.attributes = [:]
      if validRelease(release) {
        clean.attributes["sentry.release"] = .string(release)
      }
      clean.unit = nil
      clean.spanId = nil
      clean.traceId = SentryId()
      return clean
    }
    options.beforeSend = { event in
      guard let since = consent.reports else { return nil }
      return report(from: event, consentSince: since)
    }
    return options
  }

  private nonisolated static func validRelease(_ value: String) -> Bool {
    value.wholeMatch(of: /com\.dimasike\.mojimoji@[0-9]+(?:\.[0-9]+)*\+[0-9]+/) != nil
  }

  private nonisolated static func report(from event: Event, consentSince: Date) -> Event? {
    guard let timestamp = event.timestamp, timestamp >= consentSince,
      let source = event.exceptions?.first, let mechanism = source.mechanism?.type,
      let stack = source.stacktrace
    else { return nil }

    let crash: Bool
    switch mechanism {
    case "MXCrashDiagnostic": crash = true
    case "mx_hang_diagnostic": crash = false
    default: return nil
    }
    let frames = stack.frames.compactMap(cleanFrame)
    guard !frames.isEmpty else { return nil }
    let exception = Exception(value: nil, type: crash ? "MXCrashDiagnostic" : "MXHangDiagnostic")
    exception.mechanism = Mechanism(type: mechanism)
    exception.mechanism?.handled = NSNumber(value: !crash)
    exception.stacktrace = SentryStacktrace(frames: frames, registers: [:])
    let report = Event(level: crash ? .error : .warning)
    report.eventId = event.eventId
    report.environment = "production"
    report.timestamp = timestamp
    report.exceptions = [exception]
    if let release = event.releaseName, validRelease(release) {
      report.releaseName = release
    }
    if let version = event.context?["os"]?["version"] as? String,
      version.wholeMatch(of: /[0-9.]+/) != nil
    {
      report.context = ["os": ["name": "macOS", "version": version]]
    }
    let addresses = Set(frames.compactMap(\.imageAddress))
    report.debugMeta = event.debugMeta?
      .compactMap { image in
        guard let address = image.imageAddress, addresses.contains(address),
          let id = image.debugID.flatMap(UUID.init(uuidString:))
        else { return nil }
        let clean = DebugMeta()
        clean.debugID = id.uuidString
        clean.type = "macho"
        clean.imageAddress = address
        if image.codeFile == "MojiMoji" || image.codeFile == "AccessibilitySupport" {
          clean.codeFile = image.codeFile
        }
        return clean
      }
    return report
  }

  private nonisolated static func cleanFrame(_ frame: Frame) -> Frame? {
    guard let address = frame.instructionAddress,
      address.wholeMatch(of: /0x[0-9a-fA-F]{1,16}/) != nil
    else { return nil }
    let clean = Frame()
    clean.instructionAddress = address
    if let image = frame.imageAddress, image.wholeMatch(of: /0x[0-9a-fA-F]{1,16}/) != nil {
      clean.imageAddress = image
    }
    clean.inApp = frame.inApp
    clean.sampleCount = frame.sampleCount
    clean.parentIndex = frame.parentIndex
    return clean
  }
}
