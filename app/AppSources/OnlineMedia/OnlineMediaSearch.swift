import Foundation
import Observation

nonisolated extension KlipyClient {
  static let configured: KlipyClient? = {
    #if DEBUG
      if let override = ProcessInfo.processInfo.environment["KLIPY_API_KEY"] {
        return configured(key: override)
      }
    #endif
    return configured(key: Bundle.main.object(forInfoDictionaryKey: "MojiKlipyAPIKey") as? String)
  }()

  static func configured(key: String?) -> KlipyClient? {
    guard let key, acceptsKey(key) else {
      return nil
    }
    return KlipyClient(apiKey: key)
  }
}

@Observable
final class OnlineMediaSearch {
  enum Action { case paste, copy }

  enum Phase: Equatable {
    case idle, loading, loaded, failed(KlipyError)
  }

  typealias Selection = (KlipyMedia, TextPasteController.Session.Request, Action) -> Void

  var columns: Int { catalog == .gifs ? 2 : 3 }
  static let resultLimit = 10 * KlipyClient.pageSize
  static var disclosure: String {
    localized("KLIPY powers this search. It receives your search terms and language as you browse.")
  }

  let client: KlipyClient
  private let settings: AppSettings
  private let session: TextPasteController.Session
  private let onSelect: Selection
  private let debounce: Duration
  @ObservationIgnored private var search: Task<Void, Never>?
  @ObservationIgnored private var download: Task<Void, Never>?
  private var previousColumnSelection: Int?
  private var locale = ""
  private var page = 1
  private var previousPageIDs: [String] = []

  private(set) var isOpen = false
  private(set) var catalog: KlipyCatalog = .gifs
  private(set) var query = ""
  private(set) var items: [KlipyItem] = [] {
    didSet {
      if catalog == .gifs { gifLayout = GIFLayout(items: items) }
    }
  }
  private(set) var gifLayout = GIFLayout(items: [])
  private(set) var phase: Phase = .idle
  private(set) var hasNext = false
  private(set) var selection: Int?
  private(set) var navigating = false
  private(set) var menuIndex: Int?
  private var hovered: Int?
  private(set) var downloading: Int?
  private(set) var downloadFailed = false

  var available: Bool { settings.showOnlineMedia }
  var enabled: Bool { settings.onlineMediaAccess == .allowed }
  var highlighted: Int? { hovered ?? selection }
  var trending: Bool { query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  func label(at index: Int) -> String {
    guard items.indices.contains(index) else {
      return catalog == .gifs ? localized("GIFs") : localized("Stickers")
    }
    let item = items[index]
    let title: String
    if !item.title.isEmpty {
      title = item.title
    } else if catalog == .gifs {
      title = localized("GIF \(index + 1) of \(items.count)")
    } else {
      title = localized("Sticker \(index + 1) of \(items.count)")
    }
    let issue = item.originalURL == nil ? localized("Couldn’t load this image") : nil
    return [title, item.attribution, issue].compactMap { $0 }.joined(separator: " · ")
  }

  init(
    client: KlipyClient, settings: AppSettings,
    session: TextPasteController.Session = TextPasteController.session,
    debounce: Duration = .milliseconds(300), onSelect: @escaping Selection
  ) {
    self.client = client
    self.settings = settings
    self.session = session
    self.debounce = debounce
    self.onSelect = onSelect
  }

  func open(
    _ catalog: KlipyCatalog = .gifs, locale: String, query: String = "", prefilled: Bool = false
  ) {
    guard available else { return }
    if isOpen {
      switchCatalog(to: catalog)
      return
    }
    isOpen = true
    self.catalog = catalog
    self.locale = locale
    self.query = prefilled ? "" : EmojiSearchQuery.limited(query)
    if enabled { load() }
  }

  func switchCatalog(to catalog: KlipyCatalog) {
    guard isOpen, available, self.catalog != catalog else { return }
    reset()
    self.catalog = catalog
    if enabled { load() }
  }

  func enable() {
    guard isOpen, settings.onlineMediaAccess == .ask else { return }
    settings.onlineMediaAccess = .allowed
    load()
  }

  func close() {
    isOpen = false
    reset()
    query = ""
  }

  func edit(_ text: String) {
    guard isOpen, enabled else { return }
    let text = EmojiSearchQuery.limited(text)
    guard text != query else { return }
    let changed = EmojiSearchQuery.normalized(text) != EmojiSearchQuery.normalized(query)
    query = text
    guard changed else {
      focusSearch()
      cancelDownload()
      return
    }
    reset()
    load(delay: trending ? .zero : debounce)
  }

  private func cancelDownload() {
    download?.cancel()
    download = nil
    downloading = nil
    downloadFailed = false
  }

  private func reset() {
    search?.cancel()
    search = nil
    cancelDownload()
    items = []
    phase = .idle
    page = 1
    previousPageIDs = []
    hasNext = false
    focusSearch()
  }

  func load(delay: Duration = .zero) {
    guard isOpen, enabled, phase != .loading, phase != .loaded || hasNext else { return }
    phase = .loading
    search = Task { [client, catalog, query, page, locale, weak self] in
      do {
        if delay > .zero { try await Task.sleep(for: delay) }
        guard !Task.isCancelled, self?.enabled == true else { return }
        let result = try await client.items(in: catalog, query: query, page: page, locale: locale)
        guard let self, !Task.isCancelled, enabled else { return }
        let ids = result.items.map(\.id)
        items.append(contentsOf: result.items.prefix(Self.resultLimit - items.count))
        hasNext = result.hasNext && ids != previousPageIDs && items.count < Self.resultLimit
        previousPageIDs = ids
        self.page += 1
        phase = .loaded
        if page == 1 { focusSearch() }
      } catch {
        guard let self, !Task.isCancelled, enabled else { return }
        if (error as? URLError)?.code == .notConnectedToInternet {
          phase = .failed(.offline)
        } else {
          phase = .failed(error as? KlipyError ?? .unavailable)
        }
      }
    }
  }

  func focusSearch() {
    navigating = false
    previousColumnSelection = nil
    hovered = nil
    menuIndex = nil
    selection = trending || items.isEmpty ? nil : 0
  }

  func requestMenu() -> Bool {
    guard let index = highlighted ?? items.indices.first, items[index].originalURL != nil else {
      return false
    }
    navigate(to: index)
    menuIndex = index
    return true
  }

  func dismissMenu() {
    menuIndex = nil
  }

  func jumpToBoundary(last: Bool) -> KlipyItem? {
    guard navigating, !items.isEmpty else { return nil }
    let index = last ? items.count - 1 : 0
    navigate(to: index)
    return items[index]
  }

  private func navigate(to index: Int, fromColumn previous: Int? = nil) {
    previousColumnSelection = previous
    hovered = nil
    menuIndex = nil
    navigating = true
    selection = index
  }

  func hover(_ index: Int, inside: Bool) {
    if inside, items.indices.contains(index) {
      hovered = index
    } else if hovered == index {
      hovered = nil
    }
  }

  func move(_ direction: MojiMojiNavigationDirection) -> Bool {
    guard !items.isEmpty else { return false }
    guard navigating, let selection else {
      guard direction == .down else { return false }
      navigate(to: 0)
      return true
    }
    let next =
      catalog == .gifs
      ? gifLayout.neighbor(of: selection, toward: direction, returningTo: previousColumnSelection)
      : direction.adjacentIndex(to: selection, count: items.count, columns: columns)
    if let next {
      let crossing = catalog == .gifs && (direction == .left || direction == .right)
      navigate(to: next, fromColumn: crossing ? selection : nil)
    } else if direction == .up {
      focusSearch()
    } else {
      navigate(to: selection, fromColumn: previousColumnSelection)
    }
    return true
  }

  @discardableResult
  func select(_ index: Int, action: Action) -> Bool {
    guard isOpen, enabled, items.indices.contains(index), downloading == nil else {
      return false
    }
    guard let url = items[index].originalURL else {
      downloadFailed = true
      return true
    }
    let write = session.beginRequest()
    downloading = index
    downloadFailed = false
    download = Task { [client, weak self] in
      do {
        let media = try await client.media(url)
        guard let self, !Task.isCancelled, enabled else { return }
        downloading = nil
        download = nil
        guard session.isPending(write) else { return }
        onSelect(media, write, action)
      } catch {
        guard let self, !Task.isCancelled, enabled else { return }
        downloading = nil
        download = nil
        downloadFailed = true
      }
    }
    return true
  }
}
