import AppKit
import SwiftUI

@main
struct InstallerBackground: View {
  private static let size = CGSize(width: 620, height: 352)
  private let centerX = Self.size.width / 2
  private let ink = Color(red: 0.065, green: 0.125, blue: 0.24)

  var body: some View {
    ZStack {
      OnboardingBackground()
        .frame(height: Self.size.height + 96)
        .frame(height: Self.size.height, alignment: .top)
      wordmark.position(x: centerX, y: 54)
      Capsule()
        .fill(.white.opacity(0.62))
        .strokeBorder(.white.opacity(0.8))
        .shadow(color: ink.opacity(0.08), radius: 14, y: 7)
        .frame(width: 514, height: 180)
        .position(x: centerX, y: 191)
      HStack(spacing: 12) {
        trail
        Text(verbatim: "➡️")
          .font(.system(size: 51))
          .shadow(color: ink.opacity(0.16), radius: 7, y: 5)
        trail.rotationEffect(.degrees(180))
      }
      .position(x: centerX, y: 178)
      Text("Drag **Moji Moji** to **Applications**.")
        .font(.system(size: 17))
        .tracking(-0.2)
        .position(x: centerX, y: 313)
    }
    .foregroundStyle(ink)
    .environment(\.colorScheme, .light)
    .frame(width: Self.size.width, height: Self.size.height)
    .clipped()
  }

  private var wordmark: some View {
    HStack(spacing: 6) {
      Text(verbatim: "Moji")
      HStack(spacing: -3) {
        Text(verbatim: "👉").rotationEffect(.degrees(4))
        Text(verbatim: "👈").rotationEffect(.degrees(-4))
      }
      .font(.system(size: 38))
      .offset(y: 3)
      Text(verbatim: "Moji")
    }
    .font(.system(size: 42, weight: .bold, design: .rounded))
    .tracking(-1.1)
    .shadow(color: ink.opacity(0.13), radius: 5, y: 3)
  }

  private var trail: some View {
    HStack(spacing: 11) {
      ForEach(0..<3) { index in
        Circle()
          .fill(ink.opacity(0.17 + 0.11 * Double(index)))
          .frame(width: 5, height: 5)
      }
    }
  }

  @MainActor
  static func main() throws {
    let image = NSImage(size: size)
    let renderer = ImageRenderer(content: Self())
    renderer.isOpaque = true
    for scale in [1.0, 2.0] {
      renderer.scale = scale
      guard let bitmap = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
      let representation = NSBitmapImageRep(cgImage: bitmap)
      representation.size = size
      image.addRepresentation(representation)
    }
    guard let data = image.tiffRepresentation(using: .lzw, factor: 1) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
  }
}
