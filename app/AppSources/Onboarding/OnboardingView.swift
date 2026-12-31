import DesignSystem
import SwiftUI

struct OnboardingView: View {
  static let size = CGSize(width: 688, height: 548)
  let controller: OnboardingController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var settings: AppSettings { controller.settings }

  var body: some View {
    ZStack {
      OnboardingBackground()
        .zIndex(-1)
      setup
    }
    .font(.system(size: 15))
    .tint(Color.ds.link)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .ignoresSafeArea()
    .animation(
      reduceMotion ? nil : .easeInOut(duration: .ds.motion.standard),
      value: settings.onboarding.step)
  }

  @ViewBuilder private var setup: some View {
    switch settings.onboarding.step {
    case .welcome:
      OnboardingWelcomeView(
        motion: controller.motion?.timeline, isVisible: controller.isWindowVisible,
        onSelect: controller.stopMotion, onContinue: controller.showLanguages
      )
      .id(AppLanguage.shared.locale)
      .overlay(alignment: .topTrailing) {
        KeyboardMenu {
          LanguagePicker(settings: settings).pickerStyle(.inline)
        } label: {
          Label("Language", systemImage: "globe")
            .font(.system(size: 17, weight: .medium))
            .frame(width: 32, height: 32)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("Language")
        .padding(.top, .ds.spacing.sm)
        .onboardingToolbarInset()
      }
    case .languages:
      OnboardingLanguagesView(
        onBack: { settings.onboarding.step = .welcome }, onContinue: controller.beginSetup
      )
      .id(AppLanguage.shared.locale)
    case _ where controller.access != .granted:
      OnboardingPermissionView(controller: controller)
    case .mac:
      OnboardingMacView(controller: controller)
    case .cloud:
      @Bindable var settings = settings
      OnboardingCloudView(
        settings: settings, checkpoint: $settings.onboarding.cloud,
        services: controller.services,
        onBack: { settings.onboarding.step = .mac }, onFinish: controller.continueAfterCloud)
    case .diagnostics:
      OnboardingDiagnosticsView(
        settings: settings,
        onBack: { settings.onboarding.step = settings.onlineProviders.isEmpty ? .cloud : .mac },
        onContinue: controller.startPractice)
    case .practice:
      ZStack {
        if controller.isPracticePickerOpen {
          OnboardingPickerView(controller: controller)
            .zIndex(1)
            .transition(
              reduceMotion
                ? .identity
                : .asymmetric(
                  insertion: .opacity.combined(with: .scale(scale: 0.86))
                    .combined(with: .offset(y: 18))
                    .animation(.spring(duration: 0.44, bounce: 0.14).delay(0.06)),
                  removal: .opacity.combined(with: .scale(scale: 0.94))))
        } else {
          OnboardingShortcutView(controller: controller)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
        }
      }
      .animation(
        reduceMotion ? nil : .easeInOut(duration: 0.18),
        value: controller.isPracticePickerOpen)
    case .finished:
      if let selection = controller.practiceSelection {
        OnboardingCompletionView(
          selection: selection, shortcut: settings.openShortcut,
          departing: controller.motion != nil, onDone: controller.done)
      }
    }
  }
}

struct OnboardingPermissionView: View {
  let controller: OnboardingController
  @State private var details = false
  @State private var failedToOpen = false

  private var limited: Bool { controller.access == .limited }
  private var repair: Bool { controller.settings.onboarding.step != .mac }
  private var showsPreview: Bool {
    if #available(macOS 27.3, *) { return !limited }
    return false
  }

  private var back: (() -> Void)? {
    guard !limited, !repair, !controller.requestedAccess else { return nil }
    return controller.showLanguages
  }

  private var title: String {
    if limited { return localized("Full access is required.") }
    if repair { return localized("Restore full access.") }
    return controller.requestedAccess
      ? localized("Allow access to continue.") : localized("Use Moji Moji in any app.")
  }

  private var subtitle: String {
    if limited {
      return localized("Only some apps are allowed. We’ll show you how to switch to full access.")
    }
    if showsPreview { return localized("Full access lets the picker insert emoji at your cursor.") }
    if #available(macOS 27, *) {
      return localized("Turn on Moji Moji in Device Control and Data Access.")
    }
    return localized("Turn on Moji Moji in Accessibility.")
  }

  var body: some View {
    OnboardingPage(onBack: back) {
      VStack(spacing: showsPreview ? .ds.spacing.sm : .ds.spacing.xxl) {
        OnboardingHeading(title, subtitle: subtitle)
        if showsPreview {
          OnboardingAccessPreview(isVisible: controller.isWindowVisible && !details)
          VStack(spacing: .ds.spacing.xxs) {
            Text("macOS shows five warnings for one permission.")
              .fontWeight(.semibold)
            Text(
              "Moji Moji doesn’t scan your photos, read your browsing history or log keystrokes."
            )
            .foregroundStyle(.primary.opacity(0.8))
            .frame(maxWidth: 510)
          }
          .fixedSize(horizontal: false, vertical: true)
        } else {
          OnboardingAppIcon(size: 94)
        }
        VStack(spacing: .ds.spacing.sm) {
          Button("Open System Settings") {
            failedToOpen = !controller.openAccessSettings()
          }
          .buttonStyle(OnboardingPrimaryButtonStyle())
          .keyboardShortcut(.defaultAction)
          Button(PermissionExplanation.title) { details = true }
            .buttonStyle(.link)
            .keyboardActivatable { details = true }
        }
      }
    }
    .opacity(details ? 0 : 1)
    .disabled(details)
    .accessibilityHidden(details)
    .overlay {
      if details {
        PermissionExplanation(searchesSelection: controller.settings.prefillSelectedText) {
          details = false
        }
      }
    }
    .onboardingPrivacyPolicy()
    .alert(localized("Couldn’t open System Settings"), isPresented: $failedToOpen) {
      Button(localized("OK"), role: .cancel) {}
    } message: {
      Text(localized("Open Privacy & Security in System Settings to allow Moji Moji."))
    }
  }
}

private struct OnboardingMacView: View {
  let controller: OnboardingController
  private enum Detail { case permission, privacy, login }
  @State private var detail: Detail?
  private var login: LaunchAtLogin { controller.launchAtLogin }
  private var search: EmojiSearchStore { controller.searchStore }
  private var localSearch: Bool { search.loadError == nil && !search.isPreparing }

  var body: some View {
    Group {
      switch detail {
      case .permission:
        PermissionExplanation(searchesSelection: controller.settings.prefillSelectedText) {
          detail = nil
        }
      case .privacy:
        privacy
      case .login:
        loginDetails
      case nil:
        checklist
      }
    }
    .onAppear { login.refresh() }
  }

  private var checklist: some View {
    OnboardingPage(onBack: controller.showLanguages) {
      VStack(spacing: 0) {
        OnboardingAppIcon(size: 82)
        OnboardingHeading(localized("On this Mac"))
          .padding(.top, .ds.spacing.xs)
        VStack(spacing: 0) {
          row(permissionName, enabled: true) {
            info(localized("Permission details"), .permission)
          }
          Divider()
          row(localized("Offline keyword search"), enabled: localSearch) {
            if !localSearch {
              Text(search.isPreparing ? localized("Preparing…") : localized("Unavailable"))
                .foregroundStyle(.secondary)
            }
            info(localized("On-device privacy"), .privacy)
          }
          Divider()
          row(localized("Launch at login"), enabled: login.setupSelection) {
            if login.needsApproval || login.errorMessage != nil {
              Button("Review") { detail = .login }
                .buttonStyle(.link)
                .keyboardActivatable { detail = .login }
            } else {
              Toggle(
                "Launch at login",
                isOn: Binding(get: { login.setupSelection }, set: login.setSetupSelection)
              )
              .labelsHidden()
              .toggleStyle(.switch)
              .keyboardActivatable { login.setSetupSelection(!login.setupSelection) }
            }
          }
        }
        .padding(.horizontal, .ds.spacing.lg)
        .frame(width: 420)
        .onboardingCard(cornerRadius: 20)
        .padding(.top, 28)
        Button("Continue") {
          guard !controller.requireAccess() else { return }
          guard login.enableByDefaultIfNeeded() else { detail = .login; return }
          controller.continueAfterMac()
        }
        .buttonStyle(OnboardingPrimaryButtonStyle())
        .keyboardShortcut(.defaultAction)
        .padding(.top, 38)
      }
    }
  }

  private var permissionName: String {
    if #available(macOS 27.3, *) { return localized("Full Mac access") }
    return localized("Accessibility permission")
  }

  private func row<Trailing: View>(
    _ title: String, enabled: Bool, @ViewBuilder trailing: () -> Trailing
  ) -> some View {
    HStack(spacing: .ds.spacing.sm) {
      Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
        .font(.system(size: 21))
        .foregroundStyle(enabled ? Color.ds.success : Color.ds.textSecondary)
        .accessibilityHidden(true)
      Text(title).font(.system(size: 17, weight: .medium))
        .accessibilityValue(enabled ? localized("On") : localized("Off"))
      Spacer()
      trailing()
    }
    .frame(height: 62)
  }

  private func info(_ label: String, _ destination: Detail) -> some View {
    Button {
      detail = destination
    } label: {
      Image(systemName: "info.circle").font(.system(size: 17))
        .frame(width: 32, height: 32)
        .contentShape(.rect)
    }
    .buttonStyle(.link)
    .keyboardActivatable { detail = destination }
    .accessibilityLabel(label)
    .help(label)
  }

  private var privacy: some View {
    OnboardingPage(onBack: { detail = nil }) {
      VStack(spacing: .ds.spacing.xl) {
        OnboardingAppIcon(size: 78)
        OnboardingHeading(localized("Search on your Mac."))
        VStack(spacing: 0) {
          privacyRow(
            "🔎", localized("Your searches"), localized("Moji Moji doesn’t save a search history."))
          Divider()
          privacyRow(
            "📋", localized("The clipboard"),
            localized("Used for pasting and restored when possible."))
          Divider()
          privacyRow(
            "🔒", localized("Selected text"),
            localized("Stays on this Mac until you enable cloud search."))
        }
        .padding(.horizontal, .ds.spacing.lg)
        .frame(width: 440)
        .onboardingCard()
        Button("Got it") { detail = nil }
          .buttonStyle(OnboardingPrimaryButtonStyle())
          .keyboardShortcut(.defaultAction)
      }
    }
    .onboardingPrivacyPolicy()
  }

  private func privacyRow(_ emoji: String, _ title: String, _ text: String) -> some View {
    HStack(spacing: .ds.spacing.md) {
      Text(emoji).font(.system(size: 27)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: .ds.spacing.xxs) {
        Text(title).fontWeight(.semibold)
        Text(text).font(.system(size: 14)).foregroundStyle(.secondary)
      }
      Spacer()
    }
    .multilineTextAlignment(.leading)
    .frame(height: 67)
    .accessibilityElement(children: .combine)
  }

  private var loginDetails: some View {
    OnboardingPage(onBack: { detail = nil }) {
      VStack(spacing: .ds.spacing.xxl) {
        OnboardingAppIcon(size: 84)
        OnboardingHeading(
          login.errorMessage ?? localized("Allow launch at login."),
          subtitle: localized("You can keep using the picker either way."))
        HStack(spacing: .ds.spacing.sm) {
          Button("Later") { detail = nil }
            .buttonStyle(OnboardingSecondaryButtonStyle())
            .keyboardShortcut(.cancelAction)
            .keyboardActivatable { detail = nil }
          if login.needsApproval || login.canRegister {
            Button(login.needsApproval ? localized("Open Login Items") : localized("Try again")) {
              if login.needsApproval {
                login.openLoginItems()
              } else {
                login.setEnabled(!login.isEnabled)
              }
              detail = nil
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
          }
        }
      }
    }
  }
}
