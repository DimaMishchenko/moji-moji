import Foundation
import Observation

@Observable
final class EmojiAsyncSearchModel {
  private struct Key: Hashable {
    let query: String
    let localeIdentifier: String

    init(query: String, localeIdentifier: String) {
      self.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
      self.localeIdentifier = localeIdentifier
    }
  }

  private struct CacheEntry {
    let matches: [EmojiSelection]
    let insertedAt: ContinuousClock.Instant
  }

  private enum Phase { case idle, waiting, searching }
  private var phase = Phase.idle
  var isLoading: Bool { phase != .idle }
  private(set) var invalidated = false
  private var connectionIssue: EmojiSearchIssue?
  private(set) var issue: EmojiSearchIssue?
  private var visibleKey: Key?
  private var visibleMatches: [EmojiSelection] = []
  @ObservationIgnored private var requestID: UInt = 0
  @ObservationIgnored private var nextExpiration: ContinuousClock.Instant?
  @ObservationIgnored private var operation: Task<[EmojiSelection], Error>?
  @ObservationIgnored private var cache: [Key: CacheEntry] = [:]
  @ObservationIgnored private var recency: [Key] = []
  private let search: @Sendable (String, String) async throws -> [EmojiSelection]
  let debounce: Duration
  let provider: EmojiSearchProvider
  private let cacheCapacity: Int
  private let cacheTTL: Duration
  private let now: () -> ContinuousClock.Instant

  init(
    provider: EmojiSearchProvider,
    search: @escaping @Sendable (String, String) async throws -> [EmojiSelection],
    debounce: Duration = .milliseconds(300),
    cacheCapacity: Int = 64,
    cacheTTL: Duration = .seconds(300),
    now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
  ) {
    self.search = search
    self.provider = provider
    self.debounce = max(.zero, debounce)
    self.cacheCapacity = max(0, cacheCapacity)
    self.cacheTTL = max(.zero, cacheTTL)
    self.now = now
  }

  func request(
    query: String, localeIdentifier: String,
    route: EmojiSearchRoute
  ) async {
    guard !invalidated, !Task.isCancelled else { return }
    let key = Key(query: query, localeIdentifier: localeIdentifier)
    if visibleKey == key, operation?.isCancelled == false, EmojiSearchQuery.accepts(query),
      route.allows(provider, for: key.query)
    {
      return
    }
    cancel()
    guard EmojiSearchQuery.accepts(query) else {
      issue = EmojiSearchIssue(.inputTooLong)
      return
    }
    guard !key.query.isEmpty else {
      discardCache()
      return
    }
    let id = requestID
    guard route.allows(provider, for: key.query) else { return }
    visibleKey = key
    if let connectionIssue {
      issue = connectionIssue
      return
    }
    if let cached = cachedMatches(for: key) {
      visibleMatches = cached
      return
    }

    let search = search
    let debounce = debounce
    phase = debounce > .zero ? .waiting : .searching
    let task = Task { [weak self] in
      if debounce > .zero {
        try await Task.sleep(for: debounce)
        guard let self, self.requestID == id else { throw CancellationError() }
        self.phase = .searching
      }
      try Task.checkCancellation()
      PickerPerformance.mark("ProviderStarted")
      defer { PickerPerformance.mark("ProviderFinished") }
      return try await search(key.query, key.localeIdentifier)
    }
    operation = task

    await withTaskCancellationHandler {
      do {
        let results = try await task.value
        guard requestID == id, !Task.isCancelled, !task.isCancelled else { return }
        visibleMatches = results
        store(results, for: key)
        phase = .idle
        operation = nil
      } catch {
        guard requestID == id, !Task.isCancelled, !task.isCancelled else { return }
        phase = .idle
        operation = nil
        if !(error is CancellationError) {
          let failure = EmojiSearchIssue.from(error)
          if failure.blocksConnection { connectionIssue = failure }
          issue = failure
        }
      }
    } onCancel: {
      task.cancel()
      Task { @MainActor [weak self] in
        guard let self, self.requestID == id else { return }
        self.cancel()
      }
    }
  }

  func retry(query: String, localeIdentifier: String, route: EmojiSearchRoute) async {
    guard !invalidated, visibleKey == Key(query: query, localeIdentifier: localeIdentifier),
      let issue, issue.kind == .timedOut,
      issue.retryAt.map({ $0 <= Date() }) ?? true
    else { return }
    await request(query: query, localeIdentifier: localeIdentifier, route: route)
  }

  func matches(for query: String, localeIdentifier: String) -> [EmojiSelection] {
    guard EmojiSearchQuery.accepts(query) else { return [] }
    let key = Key(query: query, localeIdentifier: localeIdentifier)
    guard !key.query.isEmpty, visibleKey == key else { return [] }
    return visibleMatches
  }

  func result(
    for query: String, localeIdentifier: String
  ) -> EmojiSearchProviderResult {
    guard !invalidated, EmojiSearchQuery.accepts(query) else {
      return EmojiSearchProviderResult(provider: provider, matches: [])
    }
    let key = Key(query: query, localeIdentifier: localeIdentifier)
    guard !key.query.isEmpty else {
      return EmojiSearchProviderResult(provider: provider, matches: [])
    }
    if let connectionIssue {
      return EmojiSearchProviderResult(provider: provider, matches: [], issue: connectionIssue)
    }
    guard visibleKey == key else {
      return EmojiSearchProviderResult(provider: provider, matches: [], isPending: true)
    }
    return EmojiSearchProviderResult(
      provider: provider, matches: visibleMatches, isLoading: phase == .searching,
      isPending: phase == .waiting, issue: issue)
  }

  func invalidate() {
    invalidated = true
    connectionIssue = nil
    clear()
  }

  func clear() {
    cancel()
    discardCache()
  }

  private func discardCache() {
    cache.removeAll()
    recency.removeAll()
    nextExpiration = nil
  }

  func cancel() {
    requestID &+= 1
    guard operation != nil || visibleKey != nil || issue != nil else { return }
    operation?.cancel()
    operation = nil
    visibleKey = nil
    visibleMatches = []
    phase = .idle
    issue = nil
  }

  private func cachedMatches(for key: Key) -> [EmojiSelection]? {
    let instant = now()
    if let nextExpiration, instant >= nextExpiration {
      cache = cache.filter { $0.value.insertedAt.duration(to: instant) < cacheTTL }
      recency.removeAll { cache[$0] == nil }
      self.nextExpiration = cache.values.map(\.insertedAt).min()?.advanced(by: cacheTTL)
    }
    guard let entry = cache[key] else { return nil }
    recency.removeAll { $0 == key }
    recency.append(key)
    return entry.matches
  }

  private func store(_ matches: [EmojiSelection], for key: Key) {
    guard cacheCapacity > 0, cacheTTL > .zero else { return }
    let instant = now()
    if nextExpiration == nil { nextExpiration = instant.advanced(by: cacheTTL) }
    cache[key] = CacheEntry(matches: matches, insertedAt: instant)
    recency.removeAll { $0 == key }
    recency.append(key)
    while recency.count > cacheCapacity {
      cache[recency.removeFirst()] = nil
    }
  }
}
