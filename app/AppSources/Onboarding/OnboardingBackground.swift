import SwiftUI

struct OnboardingBackground: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    let sky =
      dark
      ? [Color(red: 0.07, green: 0.22, blue: 0.46), Color(red: 0.075, green: 0.11, blue: 0.26)]
      : [Color(red: 0.55, green: 0.79, blue: 0.99), Color(red: 0.89, green: 0.9, blue: 1)]
    let light = dark ? Color(red: 0.33, green: 0.43, blue: 0.82).opacity(0.7) : .white.opacity(0.83)
    let peach = dark ? Color.pink.opacity(0.18) : Color(red: 1, green: 0.9, blue: 0.81)
    let violet = dark ? Color.purple.opacity(0.5) : Color(red: 0.88, green: 0.72, blue: 0.96)

    GeometryReader { proxy in
      let width = proxy.size.width
      let height = proxy.size.height
      ZStack {
        LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .bottomTrailing)
        RadialGradient(
          colors: [light, .clear], center: .init(x: 0.53, y: 0.08),
          startRadius: 0, endRadius: width * 0.62)
        RadialGradient(
          colors: [peach, .clear], center: .init(x: 0, y: 1.04),
          startRadius: 0, endRadius: width * 0.72)
        RadialGradient(
          colors: [violet, .clear], center: .init(x: 1.03, y: 1.04),
          startRadius: 0, endRadius: width * 0.68)
        ForEach([false, true], id: \.self) { right in
          Ellipse()
            .fill(.white.opacity(0.035))
            .stroke(.white.opacity(dark ? 0.2 : 0.55), lineWidth: 1)
            .frame(width: width * 1.7, height: height * 1.39)
            .rotationEffect(.degrees(right ? -25 : 26))
            .position(x: width * (right ? 0.92 : -0.03), y: height * (right ? 1.36 : 1.29))
        }
      }
      .frame(width: width, height: height)
      .clipped()
    }
    .ignoresSafeArea()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
