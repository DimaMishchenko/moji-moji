import DesignSystem
import SwiftUI

struct OnboardingDiagnosticsView: View {
  let settings: AppSettings
  let onBack: () -> Void
  let onContinue: (Bool, Bool) -> Void
  @State private var reports: Bool?
  @State private var usage: Bool?

  var body: some View {
    let shareReports = reports ?? settings.diagnosticsSetupSelection
    let shareUsage = usage ?? settings.usageSetupSelection
    let asksForConsent =
      (shareReports && !settings.shareDiagnostics) || (shareUsage && !settings.shareUsage)
    OnboardingPage(onBack: onBack) {
      VStack(spacing: .ds.spacing.xl) {
        VStack(spacing: .ds.spacing.md) {
          Text(verbatim: "❤️‍🩹")
            .font(.system(size: 76))
            .accessibilityHidden(true)
          OnboardingHeading(localized("Help improve Moji Moji."))
          Text("Nothing you type, select or copy is included.")
            .foregroundStyle(Color.ds.textSecondary.mix(with: .primary, by: 0.25))
            .fixedSize(horizontal: false, vertical: true)
        }
        VStack(spacing: .ds.spacing.md) {
          ReportingToggle(
            kind: .reports,
            isOn: Binding(get: { shareReports }) { enabled in
              reports = enabled
              if !enabled { settings.shareDiagnostics = false }
            },
            shortcut: KeyboardShortcut("1"))
          Divider()
          ReportingToggle(
            kind: .usage,
            isOn: Binding(get: { shareUsage }) { enabled in
              usage = enabled
              if !enabled { settings.shareUsage = false }
            },
            shortcut: KeyboardShortcut("2"))
        }
        .font(.system(size: 17, weight: .semibold))
        .padding(.ds.spacing.lg)
        .frame(maxWidth: 440)
        .onboardingCard()
        Button(asksForConsent ? localized("Share and continue") : localized("Continue")) {
          onContinue(shareReports, shareUsage)
        }
        .buttonStyle(OnboardingPrimaryButtonStyle())
        .keyboardShortcut(
          asksForConsent ? KeyboardShortcut(.return, modifiers: .command) : .defaultAction
        )
        .keyboardActivatable { onContinue(shareReports, shareUsage) }
      }
    }
    .onboardingPrivacyPolicy()
  }
}

struct ReportingToggle: View {
  enum Kind { case reports, usage }
  let kind: Kind
  @Binding var isOn: Bool
  var shortcut: KeyboardShortcut?
  @State private var showingDetails = false

  var body: some View {
    let title =
      kind == .reports
      ? localized("Share crash and freeze reports") : localized("Share usage statistics")
    let info = kind == .reports ? localized("What gets sent?") : localized("What’s counted?")
    HStack(spacing: .ds.spacing.xs) {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
      Button(info, systemImage: "info.circle") { showingDetails.toggle() }
        .labelStyle(.iconOnly)
        .buttonStyle(.link)
        .keyboardActivatable { showingDetails.toggle() }
        .font(.system(size: 16))
        .help(info)
        .popover(isPresented: $showingDetails) {
          disclosure
            .font(.ds.body)
            .frame(width: 290, alignment: .leading)
            .padding(.ds.spacing.lg)
            .appLanguage()
        }
      Spacer(minLength: .ds.spacing.sm)
      Toggle(title, isOn: $isOn)
        .labelsHidden()
        .toggleStyle(.switch)
        .keyboardShortcut(shortcut)
        .keyboardActivatable { isOn.toggle() }
        .accessibilitySortPriority(1)
    }
    .accessibilityElement(children: .contain)
    .multilineTextAlignment(.leading)
  }

  private var disclosure: some View {
    Grid(alignment: .leading, horizontalSpacing: .ds.spacing.sm, verticalSpacing: .ds.spacing.sm) {
      switch kind {
      case .reports:
        GridRow(alignment: .firstTextBaseline) {
          Image(systemName: "doc.text").gridColumnAlignment(.center)
          Text("Stack traces and software versions.")
        }
        GridRow(alignment: .firstTextBaseline) {
          Image(systemName: "lock")
          Text("No searches, selected text or clipboard contents.")
        }
      case .usage:
        GridRow(alignment: .firstTextBaseline) {
          Image(systemName: "chart.bar").gridColumnAlignment(.center)
          Text("Picker activity, feature use and paste issues.")
        }
        GridRow(alignment: .firstTextBaseline) {
          Image(systemName: "lock")
          Text("No search text, selected items or persistent device ID.")
        }
      }
    }
    .accessibilityElement(children: .combine)
    .fixedSize(horizontal: false, vertical: true)
  }
}
