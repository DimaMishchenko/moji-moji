import Foundation

enum MojiMojiNavigationDirection {
  case left
  case right
  case up
  case down
}

struct MojiMojiNavigationState: Equatable, Sendable {
  private(set) var selectedItemID: String?
  private var horizontalPosition: CGFloat?
  private var preservesTarget = false
  private var waitingForLocalResult = false

  mutating func update(for content: MojiMojiContent, newQuery: Bool, navigating: Bool) {
    let layout = content.navigationLayout
    if newQuery || navigating { waitingForLocalResult = false }
    let keepsSelection = !newQuery && (navigating || preservesTarget)
    if keepsSelection {
      clampSelection(in: layout)
    } else {
      selectItemID(defaultItem(in: layout)?.id)
    }
    preservesTarget =
      selectedItemID != nil
      && (keepsSelection || !content.isPreparing)
  }

  mutating func selectItemID(_ selectedItemID: String?) {
    self.selectedItemID = selectedItemID
    horizontalPosition = nil
  }

  mutating func resetSelection(in layout: MojiMojiNavigationLayout) {
    selectItemID(layout.firstItem?.id)
  }

  private func defaultItem(in layout: MojiMojiNavigationLayout) -> MojiMojiItem? {
    guard let local = layout.firstLocalItem, !local.selection.isKaomoji else {
      return layout.firstItem
    }
    return local
  }

  mutating func clampSelection(in layout: MojiMojiNavigationLayout) {
    guard layout.position(of: selectedItemID) == nil else { return }
    if let selectedItemID,
      let section = ["favorites", "recent"]
        .first(where: {
          selectedItemID.hasPrefix("\($0):kaomoji:")
        }),
      let next = layout.rows(in: "kaomoji:\(section)").first?.items.first ?? layout.firstKaomoji
    {
      selectItemID(next.id)
    } else {
      resetSelection(in: layout)
    }
  }

  mutating func move(
    _ direction: MojiMojiNavigationDirection,
    in layout: MojiMojiNavigationLayout
  ) -> Bool {
    guard let current = layout.position(of: selectedItemID) else {
      resetSelection(in: layout)
      return selectedItemID != nil
    }
    let row = layout.rows[current.row]
    let next: MojiMojiItem
    switch direction {
    case .left, .right:
      let column = current.column + (direction == .left ? -1 : 1)
      guard (0..<row.items.count).contains(column) else { return false }
      horizontalPosition = nil
      next = row.item(at: column)
    case .up, .down:
      let index = current.row + (direction == .up ? -1 : 1)
      guard layout.rows.indices.contains(index) else { return false }
      let position = horizontalPosition ?? row.center(of: current.column)
      horizontalPosition = position
      next = layout.rows[index].item(nearest: position)
    }
    selectedItemID = next.id
    return true
  }

  mutating func submit(in content: MojiMojiContent, navigating: Bool) -> EmojiSelection? {
    waitingForLocalResult = content.isPreparing && !navigating
    return waitingForLocalResult ? nil : resolvedSelection(in: content.navigationLayout)
  }

  mutating func cancelPendingSubmission() {
    waitingForLocalResult = false
  }

  mutating func takePendingSelection(in content: MojiMojiContent) -> EmojiSelection? {
    guard waitingForLocalResult, !content.isPreparing else { return nil }
    waitingForLocalResult = false
    return content.navigationLayout.firstLocalItem?.selection
  }

  func returnTargetID(in layout: MojiMojiNavigationLayout) -> String? {
    selectedItemID ?? defaultItem(in: layout)?.id
  }

  func resolvedSelection(in layout: MojiMojiNavigationLayout) -> EmojiSelection? {
    layout.item(for: returnTargetID(in: layout))?.selection
  }
}

struct MojiMojiNavigationLayout: Equatable, Sendable {
  struct RowID: Hashable {
    let section: String
    let index: Int
  }

  struct Row: Identifiable, Equatable, Sendable {
    let id: RowID
    let items: ArraySlice<MojiMojiItem>
    let columnCount: Int

    var isKaomoji: Bool { items.first?.selection.isKaomoji == true }

    func center(of column: Int) -> CGFloat {
      (CGFloat(column) + 0.5) / CGFloat(columnCount)
    }

    func item(at column: Int) -> MojiMojiItem {
      items[items.startIndex + column]
    }

    func item(nearest position: CGFloat) -> MojiMojiItem {
      let column = Int(ceil(position * CGFloat(columnCount))) - 1
      return item(at: min(max(column, 0), items.count - 1))
    }
  }

  fileprivate struct Position: Equatable {
    let row: Int
    let column: Int
  }

  let rows: [Row]
  let firstLocalItem: MojiMojiItem?
  private let sectionRanges: [String: Range<Int>]
  private let positions: [String: Position]

  init(sections: [MojiMojiContent.Section], columnCount: Int) {
    var rows: [Row] = []
    var ranges: [String: Range<Int>] = [:]
    var positions: [String: Position] = [:]
    positions.reserveCapacity(sections.reduce(0) { $0 + $1.items.count })
    var firstLocal: MojiMojiItem?
    for section in sections where columnCount > 0 && !section.items.isEmpty {
      let items = section.items
      if section.cloudProvider == nil, firstLocal == nil { firstLocal = items.first }
      let firstRow = rows.count
      let isKaomoji = items[0].selection.isKaomoji
      var start = 0
      while start < items.endIndex {
        let columns: Int
        if isKaomoji {
          let pair = start + 1 < items.endIndex && !items[start].isWide && !items[start + 1].isWide
          columns = pair ? 2 : 1
        } else {
          columns = columnCount
        }
        let end = min(start + columns, items.endIndex)
        let id = RowID(section: section.id, index: rows.count - firstRow)
        let row = Row(id: id, items: items[start..<end], columnCount: columns)
        for (column, item) in row.items.enumerated() {
          positions[item.id] = Position(row: rows.count, column: column)
        }
        rows.append(row)
        start = end
      }
      ranges[section.id] = firstRow..<rows.count
    }
    self.rows = rows
    self.positions = positions
    sectionRanges = ranges
    firstLocalItem = firstLocal
  }

  var items: [MojiMojiItem] { rows.flatMap(\.items) }
  var firstItem: MojiMojiItem? { rows.first?.items.first }

  var firstKaomoji: MojiMojiItem? {
    rows.first(where: \.isKaomoji)?.items.first
  }

  func rows(in section: String) -> ArraySlice<Row> {
    rows[sectionRanges[section] ?? 0..<0]
  }

  func rowID(containing itemID: String) -> RowID? {
    positions[itemID].map { rows[$0.row].id }
  }

  func item(for itemID: String?) -> MojiMojiItem? {
    position(of: itemID).map { rows[$0.row].item(at: $0.column) }
  }

  fileprivate func position(of itemID: String?) -> Position? {
    itemID.flatMap { positions[$0] }
  }
}
