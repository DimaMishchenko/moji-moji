import Foundation
import SwiftUI
import Testing

@testable import MojiMoji

@Suite struct MojiMojiNavigationStateTests {
  @Test(arguments: [2, 3, 6])
  func mediaAndVariantArrowsRespectVisibleRows(columns: Int) {
    let count = columns * 2 + 1
    func moved(_ direction: MojiMojiNavigationDirection, _ index: Int) -> Int? {
      direction.adjacentIndex(to: index, count: count, columns: columns)
    }
    #expect(moved(.up, columns - 1) == nil)
    #expect(moved(.left, columns) == nil)
    #expect(moved(.right, columns - 1) == nil)
    #expect(moved(.right, columns) == columns + 1)
    #expect(moved(.left, columns + 1) == columns)
    #expect(moved(.down, columns - 1) == count - 2)
    #expect(moved(.down, count - 2) == count - 1)
    #expect(moved(.up, count - 1) == columns)
    #expect(moved(.right, count - 1) == nil)
    #expect(moved(.down, count - 1) == nil)
    #expect(moved(.left, count) == nil)
    #expect(moved(.right, -1) == nil)
  }

  @Test func tabVisitsOnlyAvailableResultsAndNoticeControlsInBothDirections() {
    let hints: [PickerHint] = [.genmoji, .reload("Unavailable")]
    let stops: [PickerKeyboardFocus] = [
      .search, .results, .hint(.genmoji, .action), .hint(.genmoji, .dismiss),
      .hint(.reload("Unavailable"), .action), .search
    ]
    for (from, to) in zip(stops, stops.dropFirst()) {
      #expect(from.next(backward: false, hasResults: true, hints: hints) == to)
      #expect(to.next(backward: true, hasResults: true, hints: hints) == from)
    }
    let search = PickerKeyboardFocus.search
    #expect(search.next(backward: false, hasResults: false, hints: hints) == stops[2])
    #expect(search.next(backward: true, hasResults: false, hints: hints) == stops[4])
    #expect(search.next(backward: false, hasResults: false, hints: []) == .search)
    #expect(stops[3].next(backward: true, hasResults: true, hints: []) == .results)
  }

  @Test(arguments: [1, 5, 6, 7, 10, EmojiCatalogMapping.maximumOnlineMatches])
  func allProviderResultsHaveVisibleRowsAndReturnTargets(count: Int) throws {
    let items = makeItems(count)
    let layout = MojiMojiNavigationLayout(
      sections: [.init(id: "luna", title: "", items: items, cloudProvider: .openAI)],
      columnCount: 6)
    #expect(layout.rows.count == (count + 5) / 6)
    #expect(layout.rows(in: "luna").flatMap(\.items) == items)
    var state = MojiMojiNavigationState()
    for (index, item) in items.enumerated() {
      state.selectItemID(item.id)
      #expect(state.resolvedSelection(in: layout) == item.selection)
      let row = try #require(layout.rowID(containing: item.id))
      #expect(row == .init(section: "luna", index: index / 6))
      #expect(layout.rows[row.index].column(of: item.id) == index % 6)
    }
    let atEnd = state.move(.down, in: layout)
    #expect(!atEnd)
  }

  @Test func returnUsesLocalByDefaultAndCannotSubmitAMissingItem() {
    let items = makeItems(12)
    let layout = MojiMojiNavigationLayout(
      sections: [
        .init(id: "luna", title: "", items: Array(items.prefix(9)), cloudProvider: .openAI),
        .init(id: "local", title: "", items: Array(items.suffix(3)))
      ], columnCount: 6)
    var state = MojiMojiNavigationState()
    #expect(state.returnTargetID(in: layout) == items[9].id)
    #expect(state.resolvedSelection(in: layout) == items[9].selection)
    state.selectItemID(items[7].id)
    #expect(state.resolvedSelection(in: layout) == items[7].selection)
    state.selectItemID("removed")
    #expect(state.resolvedSelection(in: layout) == nil)
  }

  @Test func defaultReturnPrioritizesEmojiAndExplicitSelectionCanStillChooseTheFace() {
    let items = makeItems(2)
    let text = face("ಠ_ಠ")
    let cloud = MojiMojiContent.Section(
      id: "luna", title: "", items: [items[0]], cloudProvider: .openAI)
    let local = MojiMojiContent.Section(id: "search", title: "", items: [items[1]])
    let faces = MojiMojiContent.Section(id: "kaomoji", title: "", items: [text])
    for (sections, expected) in [
      ([cloud, local, faces], items[1]), ([cloud, faces], items[0]), ([faces], text)
    ] {
      var state = MojiMojiNavigationState()
      let layout = MojiMojiNavigationLayout(sections: sections, columnCount: 6)
      #expect(state.resolvedSelection(in: layout) == expected.selection)
      state.selectItemID(layout.firstKaomoji?.id)
      #expect(state.resolvedSelection(in: layout) == text.selection)
      #expect(layout.firstEmoji == (expected == text ? nil : expected))
    }
  }

  @Test func emojiShortcutSkipsSavedImagesSymbolsAndKaomojiInSearch() {
    let asset = EmojiAssetReference(kind: .image, identifier: "cat", typeIdentifier: "public.png")
    let sticker = MojiMojiItem(
      id: "cat", selection: EmojiSelection(id: "cat", value: "cat", asset: asset),
      accessibilityLabel: "Cat")
    let symbol = MojiMojiItem(
      id: "star", selection: EmojiSelection(symbol: "☆"), accessibilityLabel: "Star")
    let emoji = makeItems(1)[0]
    let faces = MojiMojiContent.Section(id: "kaomoji", title: "", items: [face("ಠ_ಠ")])
    for (hits, expected) in [([sticker, symbol], nil), ([sticker, emoji, symbol], emoji)] {
      let layout = MojiMojiNavigationLayout(
        sections: [.init(id: "search", title: "", items: hits), faces], columnCount: 6)
      #expect(layout.firstEmoji == expected)
    }
  }

  @Test func verticalMovementVisitsEveryProviderRowAndSkipsPlaceholders() {
    let items = makeItems(30)
    let layout = MojiMojiNavigationLayout(
      sections: [
        .init(id: "plan", title: "", items: Array(items[..<10]), cloudProvider: .chatGPT),
        .init(id: "luna", title: "", items: [], cloudProvider: .openAI, isLoading: true),
        .init(id: "haiku", title: "", items: Array(items[10..<22]), cloudProvider: .anthropic),
        .init(id: "local", title: "", items: Array(items[22...]))
      ], columnCount: 6)
    #expect(layout.rows.map { $0.items.count } == [6, 4, 6, 6, 6, 2])
    #expect(layout.rows(in: "luna").isEmpty)
    var state = MojiMojiNavigationState()
    state.selectItemID(items[5].id)
    for index in [9, 15, 21, 27, 29] {
      let moved = state.move(.down, in: layout)
      #expect(moved)
      #expect(state.selectedItemID == items[index].id)
    }
    for index in [27, 21, 15, 9, 5] {
      let moved = state.move(.up, in: layout)
      #expect(moved)
      #expect(state.selectedItemID == items[index].id)
    }
  }

  @Test func kaomojiRowsPreserveRankingAndMapEachItemToItsVisualRow() {
    let saved = face("T_T")
    let matches = [#"¯\_(ツ)_/¯"#, "ಠ_ಠ", "(⌐■_■)", "( ͡° ͜ʖ ͡°)", "(╯°□°）╯︵ ┻━┻"].map(face)
    let layout = MojiMojiNavigationLayout(
      sections: [
        .init(id: "flags", title: "", items: makeItems(7)),
        .init(id: "kaomoji:favorites", title: "", items: [saved]),
        .init(id: "kaomoji", title: "", items: matches)
      ], columnCount: 6)
    #expect(layout.firstKaomoji == saved)
    let rows = layout.rows(in: "kaomoji")
    #expect(rows.flatMap(\.items) == matches)
    #expect(rows.map { $0.items.count } == [3, 2])
    for (index, row) in rows.enumerated() {
      #expect(row.id == .init(section: "kaomoji", index: index))
      for item in row.items {
        #expect(layout.rowID(containing: item.id) == row.id)
        #expect(layout.item(for: item.id) == item)
      }
    }
  }

  @Test func compactRowsFitSixShortFacesAndBalanceAnOtherwiseIsolatedLastFace() {
    let faces = [":)", ";)", "XD", ":P", ":(", "<3", ":-)"].map(face)
    for (count, expected) in [(6, [6]), (7, [4, 3])] {
      let items = Array(faces.prefix(count))
      let layout = MojiMojiNavigationLayout(
        sections: [.init(id: "kaomoji:ascii", title: "", items: items)], columnCount: 6)
      #expect(layout.rows.map { $0.items.count } == expected)
      #expect(layout.items == items)
      for row in layout.rows {
        #expect(row.columns.count == row.items.count)
        #expect(row.columns.first?.lowerBound == 0)
        #expect(row.columns.last?.upperBound == 1)
      }
    }
  }

  @Test func verticalMovementFollowsTheSelectedFaceWhenFavoritesReflow() throws {
    let favorites = [":)", ";)", "XD", ":P", ":(", "<3", ":-)"].map(face)
    let recents = [";-)", ":')", ":-P", ":-(", "<33", ":D"].map(face)
    func layout(_ saved: [MojiMojiItem]) -> MojiMojiNavigationLayout {
      MojiMojiNavigationLayout(
        sections: [
          .init(id: "kaomoji:favorites", title: "", items: saved),
          .init(id: "kaomoji:recent", title: "", items: recents)
        ], columnCount: 6)
    }
    let before = layout(favorites)
    let after = layout(Array(favorites.dropLast()))
    var state = MojiMojiNavigationState()
    state.selectItemID(favorites[0].id)
    _ = state.move(.down, in: before)
    try #require(state.selectedItemID == favorites[4].id)
    state.clampSelection(in: after)
    #expect(state.selectedItemID == favorites[4].id)
    _ = state.move(.down, in: after)
    #expect(state.selectedItemID == recents[4].id)
    _ = state.move(.up, in: after)
    #expect(state.selectedItemID == favorites[4].id)
  }

  @Test(arguments: 0..<6)
  func arrowsPreserveHorizontalPositionAcrossTextAndEmojiRows(column: Int) {
    let flags = makeItems(6)
    let pair = [face("(⌒▽⌒)"), face("(＾▽＾)")]
    let wide = face("(╯°□°）╯︵ ┻━┻")
    let next = [face("(T_T)"), face("(>_<)")]
    let layout = MojiMojiNavigationLayout(
      sections: [
        .init(id: "flags", title: "", items: flags),
        .init(id: "kaomoji", title: "", items: pair),
        .init(id: "kaomoji:flips", title: "", items: [wide]),
        .init(id: "kaomoji:sad", title: "", items: next)
      ], columnCount: 6)
    var state = MojiMojiNavigationState()
    state.selectItemID(flags[column].id)
    let side = column / 3
    for (direction, expected) in [
      (MojiMojiNavigationDirection.down, pair[side]), (.down, wide), (.down, next[side]),
      (.up, wide), (.up, pair[side]), (.up, flags[column])
    ] {
      let moved = state.move(direction, in: layout)
      #expect(moved)
      #expect(state.selectedItemID == expected.id)
      #expect(state.resolvedSelection(in: layout) == expected.selection)
      state.clampSelection(in: layout)
      if expected.id == wide.id {
        let blocked = state.move(side == 0 ? .left : .right, in: layout)
        #expect(!blocked)
      }
    }
    _ = state.move(.down, in: layout)
    _ = state.move(side == 0 ? .right : .left, in: layout)
    _ = state.move(.up, in: layout)
    #expect(state.selectedItemID == flags[side == 0 ? 4 : 1].id)
  }

  @Test func arrowsFollowTheVisibleBoundsOfUnequalButtons() throws {
    let flags = makeItems(6)
    let faces = [":)", "(╯°□°）╯︵ ┻━┻", ":("].map(face)
    let layout = MojiMojiNavigationLayout(
      sections: [
        .init(id: "flags", title: "", items: flags),
        .init(id: "kaomoji", title: "", items: faces)
      ], columnCount: 6)
    try #require(layout.rows.count == 2)
    var state = MojiMojiNavigationState()
    for (flag, target) in zip(flags, [0, 1, 1, 1, 1, 2]) {
      state.selectItemID(flag.id)
      let down = state.move(.down, in: layout)
      #expect(down)
      #expect(state.resolvedSelection(in: layout) == faces[target].selection)
      let up = state.move(.up, in: layout)
      #expect(up)
      #expect(state.selectedItemID == flag.id)
    }
  }

  @Test func kaomojiHitTargetsMatchSelectionAndMirrorWithoutChangingTheText() throws {
    let faces = [face("T_T"), face("(╯°□°）╯︵ ┻━┻")]
    let layout = MojiMojiNavigationLayout(
      sections: [.init(id: "kaomoji", title: "", items: faces)], columnCount: 6)
    let pair = try #require(layout.rows.first)
    try #require(pair.items.count == 2)
    let bounds = CGRect(x: 0, y: 0, width: EmojiPickerMetrics.contentWidth, height: pair.height)
    let inset = EmojiPickerMetrics.gridHorizontalInset
    #expect(EmojiPickerMetrics.kaomojiFontSize == 16)
    #expect(pair.height == 32)
    #expect(pair.spacing == 4)
    func rect(_ index: Int, rtl: Bool = false, selected: Bool = false) -> CGRect {
      pair.frame(for: index, in: bounds, inset: inset, rightToLeft: rtl, selected: selected)
    }
    #expect(rect(0).width < rect(1).width)
    #expect(rect(0).minX == 10)
    #expect(rect(1).minX - rect(0).maxX == pair.spacing)
    #expect(rect(1).maxX == 310)
    for column in faces.indices {
      let normal = rect(column)
      #expect(normal == rect(column, selected: true))
      #expect(normal.width >= faces[column].kaomojiWidth + 2 * EmojiPickerMetrics.kaomojiTextInset)
      let mirrored = rect(column, rtl: true)
      #expect(mirrored.width == normal.width)
      #expect(abs(mirrored.minX - (bounds.width - normal.maxX)) < 0.001)
      #expect(mirrored == rect(column, rtl: true, selected: true))
    }
  }

  @Test func resetSelectionDefaultsToFirstItem() {
    var state = MojiMojiNavigationState()
    let layout = makeLayout(rowCounts: [3])

    state.resetSelection(in: layout)

    #expect(state.selectedItemID == layout.items.first?.id)
    #expect(state.resolvedSelection(in: layout) == layout.items.first?.selection)
  }

  @Test func scrollAnchorBelongsToTheSelectedRowAcrossPartialSections() {
    let rows = makeLayout(rowCounts: [2, 6, 4]).rows.map { Array($0.items) }
    let sections = [
      MojiMojiContent.Section(id: "first", title: "", items: rows[0]),
      MojiMojiContent.Section(id: "next", title: "", items: rows[1] + rows[2])
    ]
    let layout = MojiMojiNavigationLayout(sections: sections, columnCount: 6)
    for (index, row) in rows.enumerated() {
      let expected = MojiMojiNavigationLayout.RowID(
        section: index == 0 ? "first" : "next", index: index == 2 ? 1 : 0)
      for item in row {
        #expect(layout.rowID(containing: item.id) == expected)
      }
    }
    #expect(layout.rowID(containing: "removed") == nil)
  }

  @Test func horizontalMovementClampsAtRowEdges() {
    var state = MojiMojiNavigationState()
    let layout = makeLayout(rowCounts: [6, 6])

    state.selectItemID(layout.rows[0].item(at: 5).id)
    let movedRight = state.move(.right, in: layout)
    #expect(!movedRight)
    #expect(state.selectedItemID == layout.rows[0].item(at: 5).id)

    state.selectItemID(layout.rows[1].item(at: 0).id)
    let movedLeft = state.move(.left, in: layout)
    #expect(!movedLeft)
    #expect(state.selectedItemID == layout.rows[1].item(at: 0).id)
  }

  @Test func verticalMovementPreservesColumnAndClampsInPartialRow() {
    var state = MojiMojiNavigationState()
    let layout = makeLayout(rowCounts: [6, 3])

    state.selectItemID(layout.rows[0].item(at: 1).id)
    let movedDown = state.move(.down, in: layout)
    #expect(movedDown)
    #expect(state.selectedItemID == layout.rows[1].item(at: 1).id)

    state.selectItemID(layout.rows[0].item(at: 5).id)
    let movedDownToPartialRow = state.move(.down, in: layout)
    #expect(movedDownToPartialRow)
    #expect(state.selectedItemID == layout.rows[1].item(at: 2).id)

    let movedUp = state.move(.up, in: layout)
    #expect(movedUp)
    #expect(state.selectedItemID == layout.rows[0].item(at: 5).id)
  }

  @Test func verticalMovementCrossesIndependentVisualSectionsByRow() {
    var state = MojiMojiNavigationState()
    let layout = makeLayout(rowCounts: [2, 6, 4])

    state.selectItemID(layout.rows[0].item(at: 1).id)
    let movedToNextSection = state.move(.down, in: layout)
    #expect(movedToNextSection)
    #expect(state.selectedItemID == layout.rows[1].item(at: 1).id)

    state.selectItemID(layout.rows[1].item(at: 5).id)
    let movedToPartialSection = state.move(.down, in: layout)
    #expect(movedToPartialSection)
    #expect(state.selectedItemID == layout.rows[2].item(at: 3).id)
  }

  @Test func clampSelectionFallsBackWhenTheCurrentItemDisappears() {
    var state = MojiMojiNavigationState()
    let originalLayout = makeLayout(rowCounts: [4])
    let nextLayout = MojiMojiNavigationLayout(
      sections: [.init(id: "updated", title: "", items: Array(originalLayout.items.dropFirst(2)))],
      columnCount: 6)

    state.selectItemID(originalLayout.items[1].id)
    state.clampSelection(in: nextLayout)

    #expect(state.selectedItemID == nextLayout.items.first?.id)
  }

  @Test func emptyLayoutsClearSelectionAndIgnoreMovement() {
    var state = MojiMojiNavigationState()
    let layout = MojiMojiNavigationLayout(sections: [], columnCount: 6)

    state.resetSelection(in: layout)
    #expect(state.selectedItemID == nil)
    let didMove = state.move(.right, in: layout)
    #expect(!didMove)
    #expect(state.resolvedSelection(in: layout) == nil)
  }

  @Test func arrowModifierPolicyPreservesTextEditingShortcuts() {
    #expect(MojiMojiView.handlesArrowModifiers([]))
    #expect(MojiMojiView.handlesArrowModifiers(.capsLock))
    #expect(MojiMojiView.handlesArrowModifiers(.numericPad))
    #expect(!MojiMojiView.handlesArrowModifiers(.shift))
    #expect(!MojiMojiView.handlesArrowModifiers(.control))
    #expect(!MojiMojiView.handlesArrowModifiers(.option))
    #expect(!MojiMojiView.handlesArrowModifiers(.command))
  }
}

private func face(_ value: String) -> MojiMojiItem {
  let selection = EmojiSelection(kaomoji: value)
  return MojiMojiItem(id: selection.id, selection: selection, accessibilityLabel: value)
}

private func makeItems(_ count: Int) -> [MojiMojiItem] {
  (0..<count)
    .map { index in
      MojiMojiItem(
        id: "item-\(index)", selection: EmojiSelection(id: "emoji-\(index)", value: "\(index)"),
        accessibilityLabel: "item \(index)")
    }
}

private func makeLayout(rowCounts: [Int]) -> MojiMojiNavigationLayout {
  var items = makeItems(rowCounts.reduce(0, +))[...]
  let sections = rowCounts.enumerated()
    .map { index, count in
      defer { items.removeFirst(count) }
      return MojiMojiContent.Section(
        id: "section-\(index)", title: "", items: Array(items.prefix(count)))
    }
  return MojiMojiNavigationLayout(sections: sections, columnCount: 6)
}
