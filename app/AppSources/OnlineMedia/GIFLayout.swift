import DesignSystem
import Foundation

struct GIFLayout {
  static let spacing = CGFloat.ds.spacing.sm / 2
  static let width =
    (EmojiPickerMetrics.contentWidth - 2 * EmojiPickerMetrics.searchHorizontalInset - spacing) / 2
  static let creditHeight = CGFloat.ds.spacing.md

  struct Tile: Identifiable {
    let id: Int
    let item: KlipyItem
    let top: CGFloat
    let imageHeight: CGFloat

    var bottom: CGFloat {
      top + imageHeight + (item.attribution == nil ? 0 : creditHeight)
    }

    var center: CGFloat { (top + bottom) / 2 }
  }

  private(set) var columns: [[Tile]] = [[], []]

  init(items: [KlipyItem]) {
    var heights: [CGFloat] = [0, 0]
    for (index, item) in items.enumerated() {
      let column = heights[0] <= heights[1] ? 0 : 1
      let height = (Self.width / (item.aspectRatio ?? 1)).rounded()
      let tile = Tile(
        id: index, item: item, top: heights[column],
        imageHeight: min(max(height, 44), Self.width * 2))
      columns[column].append(tile)
      heights[column] = tile.bottom + Self.spacing
    }
  }

  func neighbor(
    of index: Int, toward direction: MojiMojiNavigationDirection, returningTo previous: Int? = nil
  ) -> Int? {
    for column in columns.indices {
      let tiles = columns[column]
      guard let row = tiles.firstIndex(where: { $0.id == index }) else { continue }
      let tile = tiles[row]
      let other = columns[1 - column]
      switch direction {
      case .up:
        return row > 0 ? tiles[row - 1].id : nil
      case .down:
        if row + 1 < tiles.count { return tiles[row + 1].id }
        return other.first { $0.top > tile.bottom }?.id
      case .left, .right:
        guard column == (direction == .left ? 1 : 0) else { return nil }
        if let previous, other.contains(where: { $0.id == previous }) { return previous }
        return other.first { $0.bottom + Self.spacing / 2 >= tile.center }?.id ?? other.last?.id
      }
    }
    return nil
  }
}
