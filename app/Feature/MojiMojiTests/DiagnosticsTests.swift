import Foundation
@_spi(Private) import SentrySwift
import Testing

@testable import MojiMoji

struct DiagnosticsTests {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private let endpoint =
    "https://" + String(repeating: "a", count: 32) + "@o1.ingest.de.sentry.io/2"

  @Test func withdrawalCancelsQueuedRequestsAndRequestsCreatedDuringSDKShutdown() throws {
    let options = Options()
    options.dsn = endpoint
    let reporting = try #require(ReportingSession(options: options))
    let session = try #require(options.urlSession)
    let request = URLRequest(url: try #require(URL(string: "about:blank")))
    let queued = session.dataTask(with: request) { _, _, _ in }
    #expect(queued.state == .suspended)
    reporting.stop {
      #expect(options.urlSession === session)
      #expect(options.parsedDsn != nil)
    }
    let late = session.dataTask(with: request) { _, _, _ in }
    for task in [queued, late] {
      #expect([URLSessionTask.State.canceling, .completed].contains(task.state))
      task.resume()
      #expect(task.state != .running)
    }
  }

  @Test func sessionLivesUntilTheTransportReleasesItsDestination() throws {
    weak var owner: ReportingSession?
    try autoreleasepool {
      let destination = try autoreleasepool {
        let options = Options()
        options.dsn = endpoint
        let reporting = try #require(ReportingSession(options: options))
        owner = reporting
        let destination = try #require(options.parsedDsn)
        reporting.stop {}
        return destination
      }
      withExtendedLifetime(destination) {
        #expect(owner != nil)
      }
    }
    #expect(owner == nil)
  }

  @Test func retainedStartupOptionsDoNotPinAClosedSession() throws {
    let options = Options()
    options.dsn = endpoint
    weak var owner: ReportingSession?
    try autoreleasepool {
      let reporting = try #require(ReportingSession(options: options))
      owner = reporting
      reporting.stop {}
    }
    withExtendedLifetime(options) {
      #expect(owner == nil)
      #expect(options.urlSession == nil)
      #expect(options.parsedDsn == nil)
    }
  }

  @Test func endpointAcceptsOnlyPublicEUProjectKeys() {
    #expect(Diagnostics.validEndpoint(endpoint))
    for invalid in [
      "", "private-token", endpoint + "?secret=value", endpoint + "/path", endpoint + "\n",
      endpoint.replacing(".de.", with: "."), endpoint.replacing("@", with: ":password@"),
      endpoint.replacing("https:", with: "http:"), endpoint.replacing(".io/", with: ".io.test/")
    ] {
      #expect(!Diagnostics.validEndpoint(invalid))
    }
  }

  @Test func onlyMetricKitCrashAndHangReportsAreEnabled() {
    let options = Diagnostics.options(consent: .init(reports: start))
    #expect(options.experimental.metrickit.enabledDiagnosticReports == [.crash, .hang])
    #expect(options.experimental.metrickit.enabledMetricReports.isEmpty)
    #expect(!options.enableMetricKitRawPayload)
    #expect(!options.enableCrashHandler)
    #expect(!options.enableAppHangTracking)
    #expect(!options.enableWatchdogTerminationTracking)
    #expect(!options.enableScopePersistence)
    #expect(!options.enableAutoSessionTracking)
    #expect(!options.enableSwizzling)
    #expect(!options.enableNetworkTracking)
    #expect(!options.enableCaptureFailedRequests)
    #expect(!options.enableNetworkBreadcrumbs)
    #expect(!options.enableAutoBreadcrumbTracking)
    #expect(!options.enableAutoPerformanceTracing)
    #expect(!options.enableLogs)
    #expect(!options.sendClientReports)
    #expect(!options.sendDefaultPii)
    #expect(options.maxBreadcrumbs == 0)
    #expect(options.maxAttachmentSize == 0)
    #expect(options.beforeSendMetric != nil)
  }

  @Test func olderReportsAndUnexpectedEventsAreDiscarded() throws {
    let filter = try #require(Diagnostics.options(consent: .init(reports: start)).beforeSend)
    #expect(filter(Event(level: .error)) == nil)
    #expect(filter(diagnostic("unexpected")) == nil)
    let event = diagnostic("MXCrashDiagnostic")
    event.timestamp = start.addingTimeInterval(-1)
    #expect(filter(event) == nil)
    event.timestamp = nil
    #expect(filter(event) == nil)
    event.timestamp = start
    event.exceptions?.first?.stacktrace?.frames.first?.instructionAddress = "text"
    #expect(filter(event) == nil)
  }

  @Test func consentGatesEachTransportIndependently() throws {
    let metric = testMetric()
    var caches: Set<String> = []
    for reports in [false, true] {
      for usage in [false, true] {
        let consent = ReportingConsent(reports: reports ? start : nil, usage: usage ? start : nil)
        caches.insert(consent.cacheName)
        let options = Diagnostics.options(consent: consent)
        let eventFilter = try #require(options.beforeSend)
        let metricFilter = try #require(options.beforeSendMetric)
        #expect((eventFilter(diagnostic("MXCrashDiagnostic")) != nil) == reports)
        #expect((metricFilter(metric) != nil) == usage)
        #expect(options.experimental.metrickit.enabledDiagnosticReports.isEmpty == !reports)
        #expect(options.experimental.metrickit.enabledMetricReports.isEmpty)
        #expect(!options.enableAutoSessionTracking)
        #expect(!options.enableLogs)
        #expect(!options.sendDefaultPii)
      }
    }
    #expect(caches.count == 4)
  }

  @Test func onlyApprovedDailyCountersCanLeaveTheApp() throws {
    let filter = try #require(Diagnostics.options(consent: .init(usage: start)).beforeSendMetric)
    var metric = testMetric()
    for name in UsageMetric.allCases {
      metric.name = name.rawValue
      let clean = try #require(filter(metric))
      #expect(clean.name == name.rawValue)
      #expect(clean.value == .counter(7))
      #expect(clean.unit == nil)
      #expect(clean.spanId == nil)
      #expect(clean.traceId.sentryIdString != metric.traceId.sentryIdString)
      #expect(clean.attributes == ["sentry.release": .string("com.dimasike.mojimoji@0.1.0+1")])
    }
    metric.attributes["usage.release"] = nil
    #expect(filter(metric) == nil)
    metric.attributes["usage.release"] = .string("private")
    #expect(filter(metric)?.attributes.isEmpty == true)
    metric.name = "picker.open.private"
    #expect(filter(metric) == nil)
    metric.name = "picker.open"
    for value in [SentryMetricValue.gauge(1), .distribution(1), .counter(0)] {
      metric.value = value
      #expect(filter(metric) == nil)
    }
    metric.value = .counter(2)
    metric.timestamp = start.addingTimeInterval(53)
    #expect(filter(metric) == nil)
    metric.timestamp = testMetric().timestamp.addingTimeInterval(-86400)
    #expect(filter(metric) == nil)
  }

  @Test func usageCountsTheLastFractionOfTheConsentDayButNoEarlierDay() throws {
    let metric = testMetric()
    let since = metric.timestamp.addingTimeInterval(0.5)
    let filter = try #require(Diagnostics.options(consent: .init(usage: since)).beforeSendMetric)
    #expect(filter(metric) != nil)
    var earlier = metric
    earlier.timestamp.addTimeInterval(-86400)
    #expect(filter(earlier) == nil)
    let midnight = metric.timestamp.addingTimeInterval(1)
    let next = try #require(Diagnostics.options(consent: .init(usage: midnight)).beforeSendMetric)
    #expect(next(metric) == nil)
  }

  private func testMetric() -> SentryMetric {
    let day = (start.timeIntervalSince1970 / 86400).rounded(.down)
    return SentryMetric(
      timestamp: Date(timeIntervalSince1970: day * 86400 + 86399),
      traceId: SentryId(), name: "picker.open", value: .counter(7), unit: .millisecond,
      attributes: [
        "user.id": .string("installation"), "device.model": .string("model"),
        "search": .string("private"), "sentry.release": .string("com.dimasike.mojimoji@0.2.0+2"),
        "usage.release": .string("com.dimasike.mojimoji@0.1.0+1")
      ])
  }

  @Test(arguments: ["MXCrashDiagnostic", "mx_hang_diagnostic"])
  func reportsContainOnlySymbolicationAndVersionData(_ mechanism: String) throws {
    let filter = try #require(Diagnostics.options(consent: .init(reports: start)).beforeSend)
    let event = diagnostic(mechanism)
    let report = try #require(filter(event))
    let exception = try #require(report.exceptions?.first)
    let crash = mechanism == "MXCrashDiagnostic"
    #expect(report.level == (crash ? .error : .warning))
    #expect(exception.type == (crash ? "MXCrashDiagnostic" : "MXHangDiagnostic"))
    #expect(exception.mechanism?.handled?.boolValue == !crash)
    #expect(report.timestamp == start)
    #expect(report.releaseName == "com.dimasike.mojimoji@0.1.0+1")
    #expect(report.context?["os"]?["version"] as? String == "26.0")
    #expect(report.debugMeta?.count == 1)
    #expect(report.debugMeta?.first?.codeFile == "MojiMoji")
    #expect(report.debugMeta?.first?.debugID == event.debugMeta?.first?.debugID)
    #expect(exception.stacktrace?.frames.first?.instructionAddress == "0x100000abc")
    #expect(exception.stacktrace?.frames.first?.imageAddress == "0x100000000")
    #expect(report.user == nil)
    #expect(report.breadcrumbs == nil)
    #expect(report.threads == nil)
    let serialized = try JSONSerialization.data(withJSONObject: report.serialize())
    #expect(!String(decoding: serialized, as: UTF8.self).contains("private"))
    event.releaseName = "private"
    event.context = ["os": ["version": "private"]]
    event.debugMeta?.first?.codeFile = "/Users/private/MojiMoji"
    let malformed = try #require(filter(event))
    #expect(malformed.releaseName == nil)
    #expect(malformed.context == nil)
    #expect(malformed.debugMeta?.first?.codeFile == nil)
  }

  private func diagnostic(_ mechanism: String) -> Event {
    let frame = Frame()
    frame.instructionAddress = "0x100000abc"
    frame.imageAddress = "0x100000000"
    frame.fileName = "/Users/private/Source.swift"
    frame.function = "private"
    frame.vars = ["text": "private"]
    let image = DebugMeta()
    image.debugID = UUID().uuidString
    image.imageAddress = frame.imageAddress
    image.codeFile = "MojiMoji"
    let unrelated = DebugMeta()
    unrelated.debugID = UUID().uuidString
    unrelated.imageAddress = "0x200000000"
    unrelated.codeFile = "private"
    let exception = Exception(value: "private", type: "private")
    exception.mechanism = Mechanism(type: mechanism)
    exception.mechanism?.data = ["message": "private"]
    exception.stacktrace = SentryStacktrace(frames: [frame], registers: ["private": "private"])
    let event = Event(level: .fatal)
    event.timestamp = start
    event.user = User(userId: "private")
    event.extra = ["search": "private"]
    event.tags = ["application": "private"]
    event.context = ["os": ["version": "26.0", "name": "private"], "device": ["id": "private"]]
    event.releaseName = "com.dimasike.mojimoji@0.1.0+1"
    event.debugMeta = [image, unrelated]
    event.exceptions = [exception]
    return event
  }
}
