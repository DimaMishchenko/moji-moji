import Foundation
import Testing

@testable import MojiMoji

struct GIFLayoutTests {
  @Test func shortestColumnPlacementPreservesOrderAndSpacing() {
    let layout = layout([2, 0.5, 2, 1, 0.75, 1])
    let left = layout.columns[0]
    let right = layout.columns[1]
    #expect(left.map(\.id) == [0, 2, 3, 5])
    #expect(right.map(\.id) == [1, 4])
    #expect(left.first?.imageHeight == (GIFLayout.width / 2).rounded())
    #expect(right.first?.imageHeight == GIFLayout.width * 2)
    #expect(left.first?.top == 0 && right.first?.top == 0)
    for column in layout.columns {
      for (a, b) in zip(column, column.dropFirst()) {
        #expect(b.top == a.bottom + GIFLayout.spacing)
      }
    }
    let ordered = layout.columns.flatMap { $0 }.sorted { $0.id < $1.id }
    #expect(ordered.map(\.top) == ordered.map(\.top).sorted())
    #expect(ordered.map(\.item.id) == (0..<6).map(String.init))
    #expect(
      2 * GIFLayout.width + GIFLayout.spacing
        == EmojiPickerMetrics.contentWidth - 2 * EmojiPickerMetrics.searchHorizontalInset)
  }

  @Test func creditsCountTowardTheNextPlacement() {
    let layout = layout([1, 1, 1], credited: 0)
    #expect(layout.columns[0].map(\.id) == [0])
    #expect(layout.columns[1].map(\.id) == [1, 2])
    #expect(layout.columns[0].first?.bottom == GIFLayout.width + GIFLayout.creditHeight)
  }

  @Test func missingAndExtremeDimensionsStillProduceNavigableTiles() {
    let layout = layout([nil, 1000, 0.001])
    let tiles = layout.columns.flatMap { $0 }.sorted { $0.id < $1.id }
    #expect(tiles.map(\.imageHeight) == [GIFLayout.width, 44, GIFLayout.width * 2])
    #expect(layout.neighbor(of: 99, toward: .right) == nil)
    #expect(GIFLayout(items: []).neighbor(of: 0, toward: .down) == nil)
  }

  @Test func verticalMovementStaysInTheColumnAndHorizontalMovementFollowsTheTileCenter() {
    let layout = layout([2, 0.5, 2, 1, 0.75, 1])
    #expect(layout.neighbor(of: 0, toward: .down) == 2)
    #expect(layout.neighbor(of: 2, toward: .down) == 3)
    #expect(layout.neighbor(of: 3, toward: .up) == 2)
    #expect(layout.neighbor(of: 3, toward: .right) == 1)
    #expect(layout.neighbor(of: 1, toward: .left) == 2)
    #expect(layout.neighbor(of: 1, toward: .down) == 4)
    #expect(layout.neighbor(of: 1, toward: .right) == nil)
    #expect(layout.neighbor(of: 1, toward: .up) == nil)
    #expect(layout.neighbor(of: 0, toward: .left) == nil)
  }

  @Test func appendingAPageDoesNotMoveExistingResults() {
    let first = layout([1, 0.75, 2, 0.6, 1.7])
    let more = layout([1, 0.75, 2, 0.6, 1.7, 0.8, 1, 2, 1.1])
    for column in first.columns.indices {
      let prefix = more.columns[column].prefix(first.columns[column].count)
      #expect(prefix.map(\.id) == first.columns[column].map(\.id))
      #expect(prefix.map(\.top) == first.columns[column].map(\.top))
    }
  }

  private func layout(_ ratios: [CGFloat?], credited: Int? = nil) -> GIFLayout {
    let url = URL(fileURLWithPath: "/sample.gif")
    return GIFLayout(
      items: ratios.enumerated()
        .map { index, ratio in
          KlipyItem(
            id: String(index), title: "GIF \(index)",
            attribution: credited == index ? "Artist" : nil,
            stillURL: nil, previewURL: url, originalURL: url, aspectRatio: ratio)
        })
  }
}
