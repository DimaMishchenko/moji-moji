import Foundation

nonisolated enum KaomojiLayout {
  private static let width = EmojiPickerMetrics.gridWidth

  static func rows(for items: [MojiMojiItem]) -> [[ClosedRange<CGFloat>]] {
    let minimums = items.map { item in
      let text = (item.kaomojiWidth * 2).rounded(.up) / 2
      let button = max(
        EmojiPickerMetrics.kaomojiMinimumWidth, text + 2 * EmojiPickerMetrics.kaomojiTextInset)
      return min(width, button + EmojiPickerMetrics.kaomojiSpacing)
    }
    return pack(minimums)
      .map { row in
        var edge: CGFloat = 0
        return row.map { slot in
          let start = edge
          edge += slot
          return (start / width)...(edge / width)
        }
      }
  }

  private static func pack(_ minimums: [CGFloat]) -> [[CGFloat]] {
    var rows: [[CGFloat]] = []
    var start = 0
    var used: CGFloat = 0
    for (index, minimum) in minimums.enumerated() {
      if used + minimum > width {
        rows.append(distribute(minimums[start..<index]))
        start = index
        used = 0
      }
      used += minimum
    }
    if start < minimums.count { rows.append(distribute(minimums[start...])) }
    let singles = rows.count { $0.count == 1 }
    guard singles > 0 else { return rows }
    return balancedRows(minimums, fewerSinglesThan: singles) ?? rows
  }

  private static func balancedRows(
    _ minimums: [CGFloat], fewerSinglesThan singles: Int
  ) -> [[CGFloat]]? {
    typealias Cost = (rows: Int, singles: Int, squaredWidths: CGFloat)
    var costs = [Cost](repeating: (0, 0, 0), count: minimums.count + 1)
    var best = [[CGFloat]](repeating: [], count: minimums.count)
    for index in minimums.indices.reversed() {
      var required: CGFloat = 0
      costs[index] = (.max, .max, .greatestFiniteMagnitude)
      for end in (index + 1)...minimums.count {
        required += minimums[end - 1]
        if required > width { break }
        let row = distribute(minimums[index..<end])
        let next = costs[end]
        let cost: Cost = (
          next.rows + 1, next.singles + (row.count == 1 ? 1 : 0),
          next.squaredWidths + row.reduce(0) { $0 + $1 * $1 }
        )
        if cost <= costs[index] {
          costs[index] = cost
          best[index] = row
        }
      }
    }
    guard costs[0].singles < singles else { return nil }
    var rows: [[CGFloat]] = []
    var start = 0
    while start < minimums.count {
      let row = best[start]
      rows.append(row)
      start += row.count
    }
    return rows
  }

  private static func distribute(_ minimums: ArraySlice<CGFloat>) -> [CGFloat] {
    var slots = Array(minimums)
    let widestFirst = slots.indices.sorted { slots[$0] > slots[$1] }
    var remaining = width
    for (rank, index) in widestFirst.enumerated() {
      let share = (remaining * 2 / CGFloat(slots.count - rank)).rounded(.down) / 2
      slots[index] = max(slots[index], share)
      remaining -= slots[index]
    }
    return slots
  }
}
