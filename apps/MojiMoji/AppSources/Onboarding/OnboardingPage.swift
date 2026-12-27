import DesignSystem
import SwiftUI

extension NSWindow {
  func showOnboardingContent<Content: View>(_ rootView: Content, size: CGSize) {
    let container = NSView(frame: .init(origin: .zero, size: size))
    let host = NSHostingView(rootView: rootView.appLanguage())
    host.sizingOptions = []
    host.safeAreaRegions = []
    host.frame = container.bounds
    host.autoresizingMask = [.width, .height]
    container.addSubview(host)
    contentView = container
    setFrame(.init(origin: frame.origin, size: size), display: false)
  }
}

struct OnboardingPage<Content: View>: View {
  let onBack: (() -> Void)?
  private let content: Content

  init(onBack: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
    self.onBack = onBack
    self.content = content()
  }

  var body: some View {
    GeometryReader { space in
      ScrollView {
        content
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity, minHeight: space.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollClipDisabled()
    }
    .padding(.horizontal, 48)
    .padding(.top, 51)
    .padding(.bottom, 29)
    .overlay(alignment: .topLeading) {
      if let onBack {
        Button(action: onBack) {
          Image(systemName: "chevron.backward")
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 28, height: 28)
            .onboardingCard(cornerRadius: 14)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
        .keyboardShortcut("[", modifiers: .command)
        .help("Back")
        .padding(.leading, 82)
        .padding(.top, 3)
      }
    }
  }
}

struct OnboardingHeading: View {
  let title: String
  let subtitle: String?

  init(_ title: String, subtitle: String? = nil) {
    self.title = title
    self.subtitle = subtitle
  }

  var body: some View {
    VStack(spacing: .ds.spacing.sm) {
      Text(title)
        .font(.system(size: 34, weight: .bold, design: .rounded))
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .tracking(-0.75)
        .accessibilityAddTraits(.isHeader)
      if let subtitle {
        Text(subtitle)
          .font(.system(size: 17))
          .foregroundStyle(.secondary)
          .lineSpacing(2)
          .frame(maxWidth: 510)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .multilineTextAlignment(.center)
  }
}

struct OnboardingAppIcon: View {
  let size: CGFloat

  var body: some View {
    Image(nsImage: NSApp.applicationIconImage)
      .resizable()
      .interpolation(.high)
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

struct OnboardingPrimaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    OnboardingButton(configuration: configuration, primary: true)
  }
}

struct OnboardingSecondaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    OnboardingButton(configuration: configuration, primary: false)
  }
}

private struct OnboardingButton: View {
  let configuration: ButtonStyleConfiguration
  let primary: Bool
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hovered = false

  var body: some View {
    let light = primary == (colorScheme == .dark)
    let ink = Color(red: 0.065, green: 0.125, blue: 0.24)
    configuration.label
      .font(.system(size: 15, weight: .semibold))
      .foregroundStyle(light ? ink : Color.white)
      .padding(.horizontal, primary ? 25 : 21)
      .frame(minWidth: primary ? 139 : nil, minHeight: 44)
      .background((light ? Color.white : ink).opacity(primary ? 1 : 0.82), in: .capsule)
      .overlay {
        if !primary {
          Capsule().strokeBorder(.white.opacity(light ? 0.8 : 0.25), lineWidth: 1)
        }
      }
      .contentShape(.capsule)
      .shadow(color: .black.opacity(primary ? 0.12 : 0.065), radius: 8, y: 4)
      .opacity(isEnabled ? 1 : 0.46)
      .brightness(hovered && isEnabled ? (light ? -0.035 : 0.08) : 0)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
      .onHover { hovered = $0 }
  }
}

extension View {
  func onboardingToolbarInset() -> some View {
    modifier(OnboardingToolbarInset())
  }

  func onboardingCard(cornerRadius: CGFloat = 18) -> some View {
    modifier(OnboardingCard(cornerRadius: cornerRadius))
  }
}

private struct OnboardingToolbarInset: ViewModifier {
  @Environment(\.layoutDirection) private var layoutDirection

  func body(content: Content) -> some View {
    let systemIsRTL = NSApp.userInterfaceLayoutDirection == .rightToLeft
    let nearWindowControls = systemIsRTL != (layoutDirection == .rightToLeft)
    content.padding(.trailing, nearWindowControls ? 82 : .ds.spacing.lg)
  }
}

private struct OnboardingCard: ViewModifier {
  let cornerRadius: CGFloat
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var opaque

  func body(content: Content) -> some View {
    let dark = scheme == .dark
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    content.background {
      shape
        .fill(
          (dark ? Color(red: 0.09, green: 0.14, blue: 0.25) : .white).opacity(opaque ? 1 : 0.78)
        )
        .overlay(shape.strokeBorder(.white.opacity(dark ? 0.18 : 0.82)))
        .shadow(.ds.raised)
    }
  }
}
