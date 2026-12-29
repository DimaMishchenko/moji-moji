import SwiftUI

nonisolated enum EmojiPickerMetrics {
  static let contentWidth: CGFloat = 320
  static let topBarHeight: CGFloat = 49.5
  static let scrollHeight: CGFloat = 386.5
  static let categoryBarHeight: CGFloat = 44
  static let searchHeight: CGFloat = 28
  static let actionSize: CGFloat = 27
  static let searchTopInset: CGFloat = 11
  static let searchHorizontalInset: CGFloat = 10
  static let headerControlSpacing: CGFloat = 8
  static let headerCloseSize: CGFloat = 28
  static let headerCloseInset = headerCloseSize + headerControlSpacing
  static let columnCount = 6
  static let emojiCellSize: CGFloat = 40
  static let emojiFontSize: CGFloat = 32
  static let kaomojiFontSize: CGFloat = 16
  static let kaomojiCellHeight: CGFloat = 32
  static let kaomojiMinimumWidth: CGFloat = 44
  static let kaomojiSpacing: CGFloat = 4
  static let kaomojiCornerRadius: CGFloat = 10
  static let kaomojiTextInset: CGFloat = 6
  static let categoryButtonSize: CGFloat = 24
  static let categorySymbolSize: CGFloat = 14
  static let searchFontSize: CGFloat = 13
  static let gridHorizontalInset: CGFloat = 8
  static let gridWidth = contentWidth - 2 * gridHorizontalInset
  static let rowSpacing: CGFloat = 4
  static let sectionSpacing: CGFloat = 14
  static let selectionSize = CGSize(width: 56, height: 42)
  static let selectionOpacity = 0.35
  static let searchResultsTopInset: CGFloat = 4
  static let browseTopInset: CGFloat = 12
  static let categoryChevronWidth: CGFloat = 18.5

  static var browserHeight: CGFloat {
    scrollHeight + categoryBarHeight
  }

  static var expandedHeight: CGFloat {
    topBarHeight + browserHeight
  }
}

extension MojiMojiNavigationLayout.Row {
  var height: CGFloat {
    isKaomoji ? EmojiPickerMetrics.kaomojiCellHeight : EmojiPickerMetrics.selectionSize.height
  }

  var selectionOverhang: CGFloat {
    isKaomoji ? 0 : (height - EmojiPickerMetrics.emojiCellSize) / 2
  }

  var spacing: CGFloat {
    isKaomoji
      ? EmojiPickerMetrics.kaomojiSpacing : EmojiPickerMetrics.rowSpacing - 2 * selectionOverhang
  }

  func frame(
    for column: Int, in bounds: CGRect, inset: CGFloat, rightToLeft: Bool, selected: Bool
  ) -> CGRect {
    let width = bounds.width - 2 * inset
    let center = center(of: column)
    let x = bounds.minX + inset + width * (rightToLeft ? 1 - center : center)
    let size: CGSize
    if isKaomoji {
      let slot = columns[column]
      let slotWidth = width * slot.upperBound - width * slot.lowerBound
      size = CGSize(width: max(0, slotWidth - EmojiPickerMetrics.kaomojiSpacing), height: height)
    } else if selected {
      size = EmojiPickerMetrics.selectionSize
    } else {
      let side = EmojiPickerMetrics.emojiCellSize
      size = CGSize(width: side, height: side)
    }
    return CGRect(
      x: x - size.width / 2, y: bounds.midY - size.height / 2, width: size.width,
      height: size.height)
  }
}
