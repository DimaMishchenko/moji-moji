import AppKit
import DesignSystem
import SwiftUI

struct AboutView: View {
  var copyright: String?

  private let email = "dimasike.dev@gmail.com"
  private let repository = "DimaMishchenko/moji-moji"
  private var repositoryURL: String { "https://github.com/\(repository)" }

  @State private var copiedEmail = false
  @Environment(\.openURL) private var openURL

  private var version: String? {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    if let version, let build { return "\(version) (\(build))" }
    return version ?? build
  }

  var body: some View {
    ScrollView {
      VStack(spacing: .ds.spacing.xl) {
        identity
        support
        VStack(spacing: .ds.spacing.sm) {
          documents
          if let copyright {
            Text(verbatim: copyright)
              .font(.ds.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      .frame(maxWidth: 472)
      .padding(.horizontal, .ds.spacing.lg)
      .padding(.top, .ds.spacing.xxl)
      .padding(.bottom, .ds.spacing.xl)
      .frame(maxWidth: .infinity)
      .background(alignment: .top) {
        OnboardingBackground()
          .frame(height: 228)
          .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom))
      }
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private var identity: some View {
    VStack(spacing: .ds.spacing.xxs) {
      ZStack {
        companion("🚀", size: 25, x: -158, y: 8, tilt: -15)
        companion("🐱", size: 38, x: -96, y: -16, tilt: -12)
        companion("❤️", size: 22, x: -78, y: 31, tilt: 12)
        companion("🦋", size: 26, x: 83, y: -26, tilt: 14)
        companion("👋", size: 38, x: 100, y: 18, tilt: 10)
        companion("🔍", size: 24, x: 163, y: -8, tilt: 14)
        OnboardingAppIcon(size: 108)
      }
      .accessibilityHidden(true)
      Text(.appName)
        .font(.system(size: 30, weight: .bold, design: .rounded))
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: .ds.spacing.xs) {
        if let version {
          Text("Version \(version)")
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
          Text(verbatim: "·").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        if let website = URL(string: "https://dimasike.com") {
          Link("Made by Dimasike", destination: website)
            .keyboardActivatable { openURL(website) }
        }
      }
      HStack(spacing: .ds.spacing.sm) {
        AppDocumentButton(document: .help, systemImage: "questionmark.circle")
        if let source = URL(string: repositoryURL) {
          Link(destination: source) {
            Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
          }
          .keyboardActivatable { openURL(source) }
        }
      }
      .labelStyle(.titleAndIcon)
      .buttonStyle(.bordered)
      .buttonBorderShape(.capsule)
      .controlSize(.large)
      .padding(.top, .ds.spacing.sm)
    }
  }

  private func companion(
    _ emoji: String, size: CGFloat, x: CGFloat, y: CGFloat, tilt: Double
  ) -> some View {
    Text(verbatim: emoji)
      .font(.system(size: size))
      .rotationEffect(.degrees(tilt))
      .shadow(.ds.raised)
      .offset(x: x, y: y)
  }

  private var support: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.xs) {
      Text("Support")
        .font(.ds.headline)
        .accessibilityAddTraits(.isHeader)
        .padding(.leading, .ds.spacing.xs)
      VStack(spacing: 0) {
        HStack(spacing: .ds.spacing.xs) {
          contact(Text("Email"), icon: "envelope.fill", address: email, url: "mailto:\(email)")
          copyEmail
        }
        Divider().padding(.leading, .ds.spacing.xxl)
        contact(
          Text("GitHub Issues"), icon: "ladybug.fill", address: repository,
          url: "\(repositoryURL)/issues")
        Divider().padding(.leading, .ds.spacing.xxl)
        contact(
          Text(verbatim: "X"), icon: "at", address: "@dimasike_", url: "https://x.com/dimasike_")
      }
      .padding(.horizontal, .ds.spacing.md)
      .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: .ds.radius.lg))
    }
  }

  private var copyEmail: some View {
    Button("Copy Email", systemImage: copiedEmail ? "checkmark" : "doc.on.doc", action: copyAddress)
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      .keyboardActivatable { copyAddress() }
      .frame(width: .ds.spacing.lg, height: .ds.spacing.xl)
      .help("Copy Email")
      .task(id: copiedEmail) {
        guard copiedEmail else { return }
        try? await Task.sleep(for: .seconds(2))
        copiedEmail = false
      }
  }

  private func copyAddress() {
    let board = NSPasteboard.general
    board.clearContents()
    copiedEmail = board.setString(email, forType: .string)
  }

  @ViewBuilder private func contact(
    _ title: Text, icon: String, address: String, url: String
  ) -> some View {
    if let destination = URL(string: url) {
      Link(destination: destination) {
        HStack(spacing: .ds.spacing.sm) {
          Image(systemName: icon)
            .foregroundStyle(.secondary)
            .frame(width: .ds.spacing.lg)
            .accessibilityHidden(true)
          title
          Spacer(minLength: .ds.spacing.xs)
          HStack(spacing: .ds.spacing.xs) {
            Text(verbatim: address)
              .foregroundStyle(Color.ds.link)
              .lineLimit(1)
            if destination.scheme == "https" {
              Image(systemName: "arrow.up.forward")
                .font(.ds.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: .ds.spacing.lg)
                .accessibilityHidden(true)
            }
          }
          .layoutPriority(1)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .keyboardActivatable { openURL(destination) }
    }
  }

  private var documents: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: .ds.spacing.md) { documentLinks }
        .fixedSize()
      VStack(spacing: .ds.spacing.sm) { documentLinks }
    }
    .buttonStyle(.link)
    .font(.ds.callout)
  }

  @ViewBuilder private var documentLinks: some View {
    AppDocumentButton(document: .privacy)
    AppDocumentButton(document: .terms)
    AppDocumentButton(document: .acknowledgements)
  }
}
