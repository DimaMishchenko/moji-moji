import AppKit
import Observation

@Observable
final class StickerLibraryModel {
  enum Collection {
    case stickers
    case genmoji
  }

  private var searchText = ""
  var query: String {
    get { searchText }
    set { searchText = EmojiSearchQuery.limited(newValue) }
  }
  var isRefreshing: Bool { store.isRefreshing }
  var needsRecovery: Bool { store.needsLibraryRecovery }
  var needsHistoryRecovery: Bool { store.needsHistoryRecovery }
  var exporting: Bool { store.exporting }
  var importing: Bool { store.importing }
  private(set) var backup: URL?
  let collection: Collection
  var errorMessage: String?

  private let store: EmojiUsageStore
  private let copySelection: (EmojiSelection) async -> Bool
  private let readClipboard: () throws -> RichContentImport.ReadReport

  init(
    store: EmojiUsageStore,
    collection: Collection = .stickers,
    copy: @escaping (EmojiSelection) async -> Bool,
    readClipboard: @escaping () throws -> RichContentImport.ReadReport = {
      try RichContentImport.readReport()
    }
  ) {
    self.store = store
    self.collection = collection
    self.copySelection = copy
    self.readClipboard = readClipboard
  }

  var items: [EmojiSelection] {
    let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return store.importedSelections.filter { selection in
      let matchesCollection = store.isGenmoji(selection) == (collection == .genmoji)
      return matchesCollection
        && (search.isEmpty || selection.value.localizedStandardContains(search))
    }
  }

  func refresh() {
    store.refreshLibrary()
  }

  func image(for selection: EmojiSelection) -> NSImage? {
    store.image(for: selection)
  }

  func isFavorite(_ selection: EmojiSelection) -> Bool {
    store.isFavorite(selection)
  }

  func toggleFavorite(_ selection: EmojiSelection) {
    clearError()
    guard store.toggleFavorite(selection) else {
      errorMessage =
        localized(
          "Could not update the favorite. Check that the original image is available and the local library is writable, then try again."
        )
      return
    }
  }

  func exportBackup(to directory: URL) async {
    clearError()
    do {
      backup = try await store.exportBackup(to: directory)
    } catch {
      errorMessage = localized("Couldn’t back up the library. \(error.localizedDescription)")
    }
  }

  func resetUnreadableLibrary() {
    clearError()
    do {
      backup = try store.resetUnreadableLibrary()
      query = ""
    } catch {
      errorMessage = localized("Couldn’t reset the library. \(error.localizedDescription)")
    }
  }

  func importClipboard() async {
    clearError()
    do {
      let report = try readClipboard()
      let contents = report.contents
      guard !contents.isEmpty || !report.failures.isEmpty else {
        errorMessage = localized("\(clipboardInstruction), then try importing again.")
        return
      }
      await importBatch(
        contents.map(EmojiLibraryImport.Input.init), decodingFailures: report.failures)
    } catch {
      errorMessage =
        localized(
          "Could not import from the clipboard. \(clipboardInstruction) and try again. \(error.localizedDescription)"
        )
    }
  }

  func importFiles(_ urls: [URL]) async {
    clearError()
    guard !urls.isEmpty else { return }
    guard collection == .stickers else {
      let page = MojiMojiSettingsView.Page.stickers.title
      errorMessage =
        localized(
          "Import images in \(page). To add a Genmoji, copy it and choose Import from Clipboard.")
      return
    }
    await importBatch(urls.map(EmojiLibraryImport.Input.file))
  }

  @discardableResult
  func delete(_ selections: [EmojiSelection]) -> Bool {
    clearError()
    let result = store.deleteImported(selections)
    if !result.failures.isEmpty {
      let items = result.failures.sorted()
        .formatted(.list(type: .and).locale(AppLanguage.shared.locale))
      errorMessage = localized("Couldn’t remove \(items).")
    }
    return result.succeeded
  }

  @discardableResult
  func rename(_ selection: EmojiSelection, to name: String) -> EmojiSelection? {
    clearError()
    do {
      return try store.renameImported(selection, to: name)
    } catch {
      errorMessage =
        localized(
          "Could not rename \(selection.value). Enter a nonempty name, check that the local library is writable, and try again. \(error.localizedDescription)"
        )
      return nil
    }
  }

  func copy(_ selection: EmojiSelection) async {
    clearError()
    if !(await copySelection(selection)) {
      errorMessage =
        localized(
          "Could not copy this item. Check that the clipboard has not changed and the original is available, then try again."
        )
    }
  }

  private var clipboardInstruction: String {
    collection == .genmoji
      ? localized("Copy an original Genmoji") : localized("Copy a supported image or Genmoji")
  }

  private func clearError() {
    errorMessage = nil
  }

  private func importBatch(
    _ inputs: [EmojiLibraryImport.Input], decodingFailures: [String] = []
  ) async {
    do {
      let report = try await store.importBatch(inputs, asGenmoji: collection == .genmoji)
      let failures = decodingFailures + report.failures
      if !failures.isEmpty {
        let imported = report.imported
        let summary =
          imported == 1
          ? localized(
            "Imported \(imported) item; \(report.duplicates) already in the library; \(failures.count) failed."
          )
          : localized(
            "Imported \(imported) items; \(report.duplicates) already in the library; \(failures.count) failed."
          )
        let next = localized(
          "\(clipboardInstruction), check library space and write access, then retry the failed items."
        )
        errorMessage = ([summary, ""] + failures + [next]).joined(separator: "\n")
      }
    } catch {
      errorMessage = localized("Couldn’t save the imported items. \(error.localizedDescription)")
    }
  }
}
