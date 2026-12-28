import Foundation
import Testing

@testable import MojiMoji

struct UsageStatisticsTests {
  private final class Fixture {
    let suite = "MojiMoji.UsageTests." + UUID().uuidString
    let defaults: UserDefaults
    let start: Date
    var date: Date
    var sent: [Date: [UsageMetric: UInt]] = [:]
    var byRelease: [String: [UsageMetric: UInt]] = [:]

    init() throws {
      defaults = try #require(UserDefaults(suiteName: suite))
      start = try Date("2026-12-28T00:00:00Z", strategy: .iso8601)
      date = start
    }

    func statistics(since: Date? = nil, release: String? = nil) -> UsageStatistics {
      UsageStatistics(
        since: since ?? start, defaults: defaults, release: release, now: { self.date }
      ) {
        metric, count, batch in
        self.sent[batch.timestamp, default: [:]][metric, default: 0] += count
        if let release = batch.release {
          self.byRelease[release, default: [:]][metric, default: 0] += count
        }
      }
    }

    func finish() { defaults.removePersistentDomain(forName: suite) }

    func day(_ offset: Int) -> Date { start.addingTimeInterval(Double(offset) * 86400) }

    func totals(_ offset: Int) -> [UsageMetric: UInt] {
      sent[day(offset + 1).addingTimeInterval(-1)] ?? [:]
    }
  }

  @Test func dailyAggregationCountsOnlyCompletedActionsAndDeduplicatesOverlappingFeatures() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let picker = PickerUsage(statistics: stats)
    picker.shown()
    picker.shown()
    picker.choose(.sticker, from: .favorites).copied()
    picker.choose(.sticker, from: .favorites).copied()
    picker.choose(.emoji, from: .recents, asImage: true).copied()
    picker.choose(.symbol, from: .other).pasted()
    let another = PickerUsage(statistics: stats)
    another.shown()
    let offer = another.choose(.genmoji, from: .other)
    offer.offeredFallback()
    offer.copied()
    let canceled = PickerUsage(statistics: stats)
    canceled.shown()
    _ = canceled.choose(.emoji, from: .other)
    #expect(f.sent.isEmpty)
    f.date = f.day(1)
    stats.flushCompletedDays()
    stats.flushCompletedDays()
    #expect(f.sent.count == 1)
    #expect(
      f.totals(0) == [
        .pickerOpen: 3, .pickerUsed: 2, .pasteFallback: 1, .pasteSent: 1, .activeDay: 1,
        .activeWeek: 1, .activeMonth: 1, .favorites: 1, .sticker: 1, .symbol: 1,
        .genmoji: 1, .copyImage: 1, .emoji: 1, .recents: 1
      ])
  }

  @Test func cloudUsesVisibleOpeningsAndFirstChoiceWithAnEligibleComparison() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let ignored = PickerUsage(statistics: stats)
    ignored.shown()
    ignored.cloudShown()
    ignored.cloudShown()
    for exclusive in [true, false, nil] as [Bool?] {
      let picker = PickerUsage(statistics: stats)
      picker.shown()
      picker.choose(.emoji, from: .cloud(exclusive: exclusive)).copied()
      picker.choose(.emoji, from: .cloud(exclusive: true)).copied()
      picker.cloudShown()
    }
    f.date = f.day(1)
    stats.flushCompletedDays()
    #expect(
      f.totals(0) == [
        .pickerOpen: 4, .pickerUsed: 3, .cloudShown: 4, .cloudChosen: 3, .cloudCompared: 2,
        .cloudExclusive: 1, .cloud: 1, .emoji: 1, .activeDay: 1, .activeWeek: 1, .activeMonth: 1
      ])
  }

  @Test func aCloudResultOrUnfinishedCopyAloneDoesNotMakeAnInstallationActive() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let picker = PickerUsage(statistics: stats)
    picker.shown()
    picker.cloudShown()
    _ = picker.choose(.emoji, from: .other, asImage: true)
    f.date = f.day(1)
    stats.flushCompletedDays()
    #expect(f.totals(0) == [.pickerOpen: 1, .cloudShown: 1])
    let another = PickerUsage(statistics: stats)
    another.shown()
    another.choose(.symbol, from: .other).pasted()
    f.date = f.day(2)
    stats.flushCompletedDays()
    #expect(f.totals(1)[.cloud] == 1)
    #expect(f.totals(1)[.activeWeek] == 1)
  }

  @Test func aRestartAndCalendarBoundariesKeepDailyWeeklyAndMonthlyCountsDistinct() throws {
    let f = try Fixture()
    defer { f.finish() }
    func usePicker(on offset: Int) {
      f.date = f.day(offset)
      let stats = f.statistics()
      let picker = PickerUsage(statistics: stats)
      picker.shown()
      picker.choose(.emoji, from: .favorites).pasted()
      withExtendedLifetime(stats) {}
    }
    for day in [0, 0, 1, 3, 4, 6, 7] { usePicker(on: day) }
    f.date = f.day(8)
    _ = f.statistics()
    #expect(f.totals(0)[.pickerOpen] == 2)
    #expect(f.totals(0)[.pasteSent] == 2)
    for day in [0, 1, 3, 4, 6, 7] {
      #expect(f.totals(day)[.activeDay] == 1)
      #expect(f.totals(day)[.activeWeek] == ([0, 7].contains(day) ? 1 : nil))
      #expect(f.totals(day)[.favorites] == ([0, 7].contains(day) ? 1 : nil))
      #expect(f.totals(day)[.activeMonth] == ([0, 4].contains(day) ? 1 : nil))
    }
    #expect(f.sent.count == 6)
  }

  @Test func lateActionsWaitForTheNextDailyBatchAndKeepTheOpeningDay() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let picker = PickerUsage(statistics: stats)
    picker.shown()
    f.date = f.day(1)
    stats.flushCompletedDays()
    #expect(f.totals(0) == [.pickerOpen: 1])
    f.date = f.day(1).addingTimeInterval(14400)
    picker.cloudShown()
    #expect(f.totals(0) == [.pickerOpen: 1])
    f.date.addTimeInterval(60)
    picker.choose(.emoji, from: .cloud(exclusive: true)).copied()
    #expect(f.totals(0) == [.pickerOpen: 1])
    let restarted = f.statistics()
    #expect(f.totals(0) == [.pickerOpen: 1])
    #expect(f.totals(1).isEmpty)
    f.date = f.day(2)
    restarted.flushCompletedDays()
    #expect(
      f.totals(0) == [
        .pickerOpen: 1, .pickerUsed: 1, .cloudShown: 1, .cloudChosen: 1, .cloudCompared: 1,
        .cloudExclusive: 1
      ])
    #expect(
      f.totals(1) == [
        .activeDay: 1, .activeWeek: 1, .activeMonth: 1, .cloud: 1, .emoji: 1
      ])
  }

  @Test func expiringALateOutcomeCannotResetMonthlyActivityAlreadyReported() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let original = PickerUsage(statistics: stats)
    original.shown()
    original.choose(.emoji, from: .other).copied()
    let delayed = PickerUsage(statistics: stats)
    delayed.shown()
    f.date = f.day(1)
    stats.flushCompletedDays()
    #expect(f.totals(0)[.activeMonth] == 1)
    f.date = f.day(2)
    delayed.choose(.symbol, from: .other).copied()
    f.date = f.day(3)
    let another = PickerUsage(statistics: stats)
    another.shown()
    another.choose(.emoji, from: .other).copied()
    f.date = f.day(4)
    stats.flushCompletedDays()
    #expect(f.totals(0)[.pickerUsed] == 1)
    #expect(f.totals(2)[.activeMonth] == nil)
    #expect(f.totals(3)[.activeMonth] == nil)
  }

  @Test func updatesPreserveTheReleaseThatRecordedEachActionWithoutRepeatingActivity() throws {
    let f = try Fixture()
    defer { f.finish() }
    for version in ["first", "second"] {
      let stats = f.statistics(release: version)
      let picker = PickerUsage(statistics: stats)
      picker.shown()
      picker.choose(.emoji, from: .recents).copied()
      withExtendedLifetime(stats) {}
    }
    #expect(f.sent.isEmpty)
    f.date = f.day(1)
    _ = f.statistics(release: "third")
    #expect(
      f.byRelease["first"] == [
        .pickerOpen: 1, .pickerUsed: 1, .emoji: 1, .recents: 1, .activeDay: 1,
        .activeWeek: 1, .activeMonth: 1
      ])
    #expect(f.byRelease["second"] == [.pickerOpen: 1, .pickerUsed: 1])
    #expect(f.byRelease["third"] == nil)
  }

  @Test func anExpiredBatchCannotSuppressLaterActivityInTheSameWeekOrMonth() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    for day in [0, 3] {
      f.date = f.day(day)
      let picker = PickerUsage(statistics: stats)
      picker.shown()
      picker.choose(.symbol, from: .favorites).pasted()
    }
    #expect(f.sent.isEmpty)
    f.date = f.day(4)
    stats.flushCompletedDays()
    #expect(
      f.totals(3) == [
        .pickerOpen: 1, .pickerUsed: 1, .pasteSent: 1, .symbol: 1, .favorites: 1,
        .activeDay: 1, .activeWeek: 1, .activeMonth: 1
      ])
  }

  @Test func revokingConsentDropsQueuedAndInFlightActions() throws {
    let f = try Fixture()
    defer { f.finish() }
    let stats = f.statistics()
    let picker = PickerUsage(statistics: stats)
    picker.shown()
    let choice = picker.choose(.emoji, from: .cloud(exclusive: true))
    stats.revoke()
    choice.pasted()
    choice.copied()
    choice.offeredFallback()
    f.date = f.day(1)
    stats.flushCompletedDays()
    #expect(f.defaults.data(forKey: UsageStatistics.storageKey) == nil)
    #expect(f.sent.isEmpty)
    _ = f.statistics(since: f.date)
    #expect(f.sent.isEmpty)
  }

  @Test func staleDataAndPreviousConsentPeriodsAreDiscarded() throws {
    for delay in [1, 3] {
      let f = try Fixture()
      defer { f.finish() }
      let stats = f.statistics()
      let picker = PickerUsage(statistics: stats)
      picker.shown()
      picker.choose(.symbol, from: .other).copied()
      f.date = f.day(delay)
      _ = f.statistics(since: delay == 1 ? f.date : f.start)
      #expect(f.sent.isEmpty)
      withExtendedLifetime(stats) {}
    }
  }
}
