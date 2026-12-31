import Foundation

nonisolated enum UsageMetric: String, Codable, CaseIterable {
  case activeDay = "active.day"
  case activeWeek = "active.week"
  case activeMonth = "active.month"
  case pickerOpen = "picker.open"
  case pickerUsed = "picker.used"
  case pasteSent = "paste.sent"
  case pasteFallback = "paste.fallback"
  case cloudShown = "cloud.shown"
  case cloudChosen = "cloud.chosen"
  case cloudCompared = "cloud.compared"
  case cloudExclusive = "cloud.exclusive"
  case cloud = "feature.cloud"
  case emoji = "feature.emoji"
  case symbol = "feature.symbol"
  case sticker = "feature.sticker"
  case genmoji = "feature.genmoji"
  case favorites = "feature.favorites"
  case recents = "feature.recents"
  case copyImage = "feature.copy_image"
}

final class UsageStatistics {
  struct Batch: Codable, Hashable {
    let day: Date
    let release: String?

    var timestamp: Date { day.addingTimeInterval(86399) }
  }

  private struct State: Codable {
    let since: Date
    var recordingDay: Date?
    var counts: [Batch: [UsageMetric: UInt]] = [:]
    var lastActiveDay: Date?
    var firstActiveDayOfMonth: Date?
    var week: Date?
    var sawCloud = false
    var weekly: Set<UsageMetric> = []
  }

  static let storageKey = AppIdentity.bundleID + ".usageStatistics.v1"
  private static let calendar: Calendar = {
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = .gmt
    return calendar
  }()

  private let defaults: UserDefaults
  private let release: String?
  private let now: () -> Date
  private let send: (UsageMetric, UInt, Batch) -> Void
  private var state: State
  private var rollover: Task<Void, Never>?
  private var enabled = true

  init(
    since: Date, defaults: UserDefaults, release: String?,
    now: @escaping () -> Date = Date.init, send: @escaping (UsageMetric, UInt, Batch) -> Void
  ) {
    self.defaults = defaults
    self.release = release
    self.now = now
    self.send = send
    if let data = defaults.data(forKey: Self.storageKey),
      let saved = try? PropertyListDecoder().decode(State.self, from: data), saved.since == since
    {
      state = saved
    } else {
      defaults.removeObject(forKey: Self.storageKey)
      state = State(since: since)
    }
    flushCompletedDays()
  }

  deinit { rollover?.cancel() }

  func revoke() {
    enabled = false
    rollover?.cancel()
    state = State(since: state.since)
    defaults.removeObject(forKey: Self.storageKey)
  }

  fileprivate var today: Date { Self.calendar.startOfDay(for: now()) }

  fileprivate func record(
    _ metrics: [UsageMetric], opened: Date, features: Set<UsageMetric> = []
  ) {
    guard enabled else { return }
    let day = today
    sendCompletedDays(before: day)
    if !samePeriod(.weekOfYear, state.week, day) {
      state.week = day
      state.weekly.removeAll()
      state.sawCloud = false
    }
    for metric in metrics {
      switch metric {
      case .pickerOpen, .pickerUsed, .cloudShown, .cloudChosen, .cloudCompared, .cloudExclusive:
        increment(metric, on: opened)
      default:
        increment(metric, on: day)
      }
    }
    if metrics.contains(.cloudShown) { state.sawCloud = true }
    if !features.isEmpty {
      if day != state.lastActiveDay {
        increment(.activeDay, on: day)
        state.lastActiveDay = day
      }
      if !samePeriod(.month, state.firstActiveDayOfMonth, day) {
        increment(.activeMonth, on: day)
        state.firstActiveDayOfMonth = day
      }
      for metric in features.union([.activeWeek]) where state.weekly.insert(metric).inserted {
        increment(metric, on: day)
      }
    }
    if state.sawCloud, state.weekly.contains(.activeWeek), state.weekly.insert(.cloud).inserted {
      increment(.cloud, on: day)
    }
    saveAndSchedule(on: day)
  }

  private func samePeriod(_ period: Calendar.Component, _ last: Date?, _ day: Date) -> Bool {
    guard let last else { return false }
    return Self.calendar.isDate(last, equalTo: day, toGranularity: period)
  }

  private func increment(_ metric: UsageMetric, on day: Date) {
    let batch = Batch(day: day, release: release)
    state.counts[batch, default: [:]][metric, default: 0] += 1
  }

  func flushCompletedDays() {
    guard enabled else { return }
    let day = today
    sendCompletedDays(before: day)
    saveAndSchedule(on: day)
  }

  private func sendCompletedDays(before day: Date) {
    guard state.recordingDay != day else { return }
    state.recordingDay = day
    for (batch, counts) in state.counts where batch.day != day {
      state.counts.removeValue(forKey: batch)
      guard batch.day < day, day.timeIntervalSince(batch.day) <= 2 * 86400 else {
        if samePeriod(.weekOfYear, state.week, batch.day) {
          state.weekly.subtract(counts.keys)
        }
        if counts[.activeMonth] != nil, batch.day == state.firstActiveDayOfMonth {
          state.firstActiveDayOfMonth = nil
        }
        continue
      }
      for (metric, count) in counts { send(metric, count, batch) }
    }
  }

  private func saveAndSchedule(on day: Date) {
    if let data = try? PropertyListEncoder().encode(state) {
      defaults.set(data, forKey: Self.storageKey)
    }
    guard !state.counts.isEmpty, rollover == nil else { return }
    let delay = max(1, day.addingTimeInterval(86400).timeIntervalSince(now()))
    rollover = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      self?.rollover = nil
      self?.flushCompletedDays()
    }
  }
}

final class PickerUsage {
  struct Choice {
    fileprivate let picker: PickerUsage
    fileprivate let features: Set<UsageMetric>

    func pasted() { picker.complete(features, pasted: true) }
    func copied() { picker.complete(features, pasted: false) }
    func offeredFallback() { picker.record([.pasteFallback]) }
  }

  private weak var statistics: UsageStatistics?
  private var opened: Date?
  private var used = false
  private var showedCloud = false
  private var choseCloud = false

  init(statistics: UsageStatistics) {
    self.statistics = statistics
  }

  func shown() {
    guard opened == nil else { return }
    opened = statistics?.today
    record([.pickerOpen])
  }

  func cloudShown() {
    guard !showedCloud, opened != nil else { return }
    showedCloud = true
    record([.cloudShown])
  }

  func chooseOnlineMedia() -> Choice {
    Choice(picker: self, features: [])
  }

  func choose(_ item: UsageMetric, from source: PickerSource, asImage: Bool = false) -> Choice {
    var features: Set<UsageMetric> = [item]
    if asImage { features.insert(.copyImage) }
    switch source {
    case .favorites: features.insert(.favorites)
    case .recents: features.insert(.recents)
    case .cloud(let exclusive):
      cloudShown()
      if !choseCloud {
        choseCloud = true
        var metrics: [UsageMetric] = [.cloudChosen]
        if let exclusive {
          metrics.append(.cloudCompared)
          if exclusive { metrics.append(.cloudExclusive) }
        }
        record(metrics)
      }
    case .other: break
    }
    return Choice(picker: self, features: features)
  }

  private func complete(_ features: Set<UsageMetric>, pasted: Bool) {
    var metrics: [UsageMetric] = pasted ? [.pasteSent] : []
    if !used {
      used = true
      metrics.append(.pickerUsed)
    }
    record(metrics, features: features)
  }

  private func record(_ metrics: [UsageMetric], features: Set<UsageMetric> = []) {
    guard let opened else { return }
    statistics?.record(metrics, opened: opened, features: features)
  }
}
