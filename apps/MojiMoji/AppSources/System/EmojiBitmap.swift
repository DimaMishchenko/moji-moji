import CoreText
import Foundation

nonisolated enum EmojiBitmap {
  private static let space =
    CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

  static func render(_ value: String, pixels: Int, fontSize: CGFloat) -> CGImage? {
    let flags =
      CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard
      let bitmap = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: flags)
    else { return nil }
    let font = CTFontCreateWithName("AppleColorEmoji" as CFString, fontSize, nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: value, attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
    let bounds = CTLineGetImageBounds(line, bitmap)
    guard !bounds.isEmpty else { return nil }
    let center = CGFloat(pixels) / 2
    bitmap.textPosition = CGPoint(
      x: (center - bounds.midX).rounded(), y: (center - bounds.midY).rounded())
    bitmap.interpolationQuality = .high
    CTLineDraw(line, bitmap)
    return bitmap.makeImage()
  }
}
