import AppKit

let names = [
  "sticker", "apple.intelligence", "clock", "emoji.face.grinning", "emoji.dog.face",
  "emoji.apple", "emoji.soccer.ball", "emoji.automobile", "lightbulb", "emoji.heart", "flag",
  "chevron.right"
]
let selector = NSSelectorFromString("imageWithPrivateSystemSymbolName:")
guard let method = class_getClassMethod(NSImage.self, selector),
  method_getTypeEncoding(method).map({ String(cString: $0) }) == "@24@0:8@16"
else { fatalError("Missing Mac picker symbol support") }
let spacing = 160
let width = spacing * names.count
let height = 116
guard
  let canvas = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: canvas)
else { fatalError("Could not create the category strip") }
NSGraphicsContext.current = context
context.imageInterpolation = .high
for (offset, name) in names.enumerated() {
  guard let symbol = NSImage.perform(selector, with: name)?.takeUnretainedValue() as? NSImage,
    let image = symbol.withSymbolConfiguration(.init(pointSize: 88, weight: .regular))
  else { fatalError("Missing Mac picker symbol: \(name)") }
  let size = image.size
  let factor = (name == "chevron.right" ? 80 : 92) / max(size.width, size.height)
  let frame = NSRect(
    x: CGFloat(offset * spacing + spacing / 2) - size.width * factor / 2,
    y: CGFloat(height) / 2 - size.height * factor / 2,
    width: size.width * factor, height: size.height * factor)
  image.draw(in: frame)
}
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill(using: .sourceIn)
NSGraphicsContext.current = nil
guard let png = canvas.representation(using: .png, properties: [:]) else {
  fatalError("Could not encode the category strip")
}
let output = URL(fileURLWithPath: "tmp/categories.png")
try FileManager.default.createDirectory(
  at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
try png.write(to: output)
