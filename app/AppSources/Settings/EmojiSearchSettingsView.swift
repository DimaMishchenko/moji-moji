import DesignSystem
import SwiftUI

enum EmojiSearchSettingsDestination: Hashable {
  case cloud
  case repairs([PickerRepair])
}

struct SearchSettingsProgress: View {
  let title: LocalizedStringKey

  var body: some View {
    HStack(spacing: .ds.spacing.xs) {
      ProgressView().controlSize(.small)
      Text(title)
    }
    .accessibilityElement(children: .combine)
  }
}

struct EmojiSearchSettingsView: View {
  @Bindable var settings: AppSettings
  @Environment(\.openURL) private var openURL
  @Binding var destination: EmojiSearchSettingsDestination?
  @State private var connection: EmojiSearchProvider?
  @State private var guidance: EmojiSearchSettingsDestination?
  @State private var chatGPT: ChatGPTSettingsModel
  @State private var openAI: EmojiSearchCredentialModel
  @State private var anthropic: EmojiSearchCredentialModel
  @State private var showingCloudInfo = false
  private let searchServices: EmojiSearchServices

  init(
    settings: AppSettings, destination: Binding<EmojiSearchSettingsDestination?>,
    searchServices: EmojiSearchServices
  ) {
    self.settings = settings
    self.searchServices = searchServices
    self._destination = destination
    _chatGPT = State(initialValue: ChatGPTSettingsModel(settings: settings))
    let credentials = EmojiSearchCredentials.keychain(service: settings.searchCredentialService)
    _openAI = State(
      initialValue: EmojiSearchCredentialModel(
        credentials: credentials, gate: searchServices.apiGate(for: .openAI),
        validate: searchServices.validate))
    _anthropic = State(
      initialValue: EmojiSearchCredentialModel(
        credentials: credentials, gate: searchServices.apiGate(for: .anthropic),
        validate: searchServices.validate))
  }

  var body: some View {
    searchForm
      .onChange(of: destination, initial: true) { _, target in
        guard let target else { return }
        destination = nil
        if case .repairs(let requested) = target, requested.count == 1 {
          guidance = nil
          connection = requested[0].provider
        } else {
          connection = nil
          guidance = target
        }
      }
      .planUsageNotice(chatGPT, active: connection == nil)
      .sheet(item: $connection) { provider in
        connectionSettings(provider).appLanguage()
      }
      .task {
        await openAI.refreshConnection(.openAI, settings: settings)
        await anthropic.refreshConnection(.anthropic, settings: settings)
      }
      .task(id: settings.onlineProviders.contains(.chatGPT)) {
        chatGPT.cancel()
        await chatGPT.refresh()
      }
      .onDisappear { chatGPT.cancel() }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
        event in
        if (event.object as? NSWindow)?.identifier == MojiMojiSettingsView.windowIdentifier {
          connection = nil
          guidance = nil
          chatGPT.cancel()
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
        event in
        if (event.object as? NSWindow)?.identifier == MojiMojiSettingsView.windowIdentifier,
          !chatGPT.isBusy, !chatGPT.isLoadingModels
        {
          Task { await chatGPT.refresh() }
        }
      }
  }

  private var searchForm: some View {
    Form {
      Section {
        if guidance == .cloud {
          hint(
            localized("Sign in or add an API key for more matches."), symbol: "sparkles",
            tone: .suggestion)
        } else if case .repairs(let pending) = guidance {
          let names = pending.map(\.provider.shortName)
            .formatted(.list(type: .and).locale(AppLanguage.shared.locale))
          hint(localized("Search is paused for \(names)."), symbol: "pause.circle", tone: .warning)
        }
        ForEach(EmojiSearchProvider.allCases) { provider in
          providerRow(provider)
        }
      } header: {
        HStack(spacing: .ds.spacing.xs) {
          Text("Cloud")
          Button("About cloud search", systemImage: "info.circle") {
            showingCloudInfo.toggle()
          }
          .buttonStyle(.plain)
          .keyboardActivatable { showingCloudInfo.toggle() }
          .labelStyle(.iconOnly)
          .help("Cloud search, privacy and costs")
          .popover(isPresented: $showingCloudInfo) {
            VStack(alignment: .leading, spacing: .ds.spacing.sm) {
              Text("Keyword search works offline.")
              Text("Enabled providers receive your searches, language, selected text and edits.")
              Text("ChatGPT uses your plan or credits. OpenAI and Anthropic charge for API use.")
            }
            .font(.ds.body)
            .frame(width: 280, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.ds.spacing.md)
            .appLanguage()
          }
          Spacer()
          AppDocumentButton(document: .privacy).buttonStyle(.link)
        }
      } footer: {
        Text(EmojiSearchProvider.cloudDisclosure)
      }
      if settings.unconfirmedChatGPTSignOut {
        Section {
          Text(
            "Signed out on this Mac. To finish signing out, disconnect Moji Moji in ChatGPT settings."
          )
          HStack {
            if let url = ChatGPTAuthorization.usageURL {
              Link("Manage usage", destination: url)
                .keyboardActivatable { openURL(url) }
            }
            Spacer()
            Button("Dismiss") { settings.unconfirmedChatGPTSignOut = false }
              .keyboardActivatable { settings.unconfirmedChatGPTSignOut = false }
          }
        }
      }
    }
    .formStyle(.grouped)
  }

  private func hint(_ text: String, symbol: String, tone: PickerHintView.Tone) -> some View {
    HStack(spacing: .ds.spacing.sm) {
      Image(systemName: symbol)
        .font(.ds.body.weight(.semibold))
        .foregroundStyle(tone.ink)
        .frame(width: .ds.spacing.xl, height: .ds.spacing.xl)
        .background(tone.tint.opacity(0.13), in: Circle())
        .accessibilityHidden(true)
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        guidance = nil
      } label: {
        Image(systemName: "xmark")
          .foregroundStyle(Color.ds.textPrimary.opacity(0.78))
          .frame(width: .ds.spacing.xl, height: .ds.spacing.xl)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .keyboardActivatable { guidance = nil }
      .accessibilityLabel("Dismiss hint")
      .help("Dismiss hint")
    }
  }

  private func providerRow(_ provider: EmojiSearchProvider) -> some View {
    let enabled = settings.onlineProviders.contains(provider)
    let saved = provider == .chatGPT ? !chatGPT.needsAuthorization : keyModel(provider).hasSavedKey
    let accessFailed = provider.usesAPIKey && keyModel(provider).readFailed
    let needsKey = provider.usesAPIKey && keyModel(provider).requiresNewKey
    let title = actionTitle(for: provider, saved: saved)
    return HStack {
      Text(provider.sourceName)
        .help(provider.disclosure)
      Spacer()
      Button(title) { showConnection(provider) }
        .keyboardActivatable { showConnection(provider) }
        .accessibilityLabel(title + " " + provider.sourceName)
        .accessibilityHint(provider.disclosure)
      if enabled || (saved && !needsKey && !accessFailed) {
        let active = Binding(
          get: { settings.onlineProviders.contains(provider) },
          set: { setEnabled($0, for: provider) })
        Toggle(provider.sourceName, isOn: active)
          .keyboardActivatable { active.wrappedValue.toggle() }
          .labelsHidden()
          .help(provider.disclosure)
      }
    }
    .disabled(provider == .chatGPT ? chatGPT.isDisconnecting : keyModel(provider).isBusy)
  }

  private func showConnection(_ provider: EmojiSearchProvider) {
    if guidance == .cloud { guidance = nil }
    connection = provider
  }

  private func setEnabled(_ active: Bool, for provider: EmojiSearchProvider) {
    if !active {
      settings.disable(provider)
      completeRepair(for: provider)
    } else if let ready = provider == .chatGPT
      ? chatGPT.connection : keyModel(provider).connection
    {
      if provider == .chatGPT {
        chatGPT.enable(ready)
      } else {
        settings.enable(ready)
      }
    } else {
      connection = provider
    }
  }

  private func actionTitle(for provider: EmojiSearchProvider, saved: Bool) -> String {
    if provider.usesAPIKey, keyModel(provider).readFailed { return localized("Review…") }
    if case .repairs(let pending) = guidance,
      let repair = pending.first(where: { $0.provider == provider })
    {
      switch repair.action {
      case .signIn: return localized("Sign In Again…")
      case .allowPlan: return localized("Allow Plan Access…")
      case .usage: return localized("Check Usage…")
      case .updateKey: return localized("Replace Key…")
      case .keyAccess: return localized("Review…")
      case .quota, .billing: return localized("Check Billing…")
      case .retry: break
      }
    }
    if provider == .chatGPT {
      if chatGPT.recovery == .reviewUsage { return localized("Check Usage…") }
      if chatGPT.recovery == .allowPlan { return localized("Allow Plan Access…") }
      if chatGPT.recovery == .signIn { return localized("Sign In Again…") }
    } else {
      let model = keyModel(provider)
      if model.requiresNewKey { return localized("Replace Key…") }
      if model.blocked == .insufficientPermission { return localized("Review…") }
      if model.blocked?.requiresBillingReview == true { return localized("Check Billing…") }
    }
    if saved { return localized("Manage…") }
    return provider == .chatGPT ? localized("Sign In…") : localized("Add Key…")
  }

  private func completeRepair(for provider: EmojiSearchProvider) {
    guard case .repairs(let pending) = guidance else { return }
    if settings.onlineProviders.contains(provider) {
      if provider == .chatGPT {
        guard !chatGPT.needsAuthorization, chatGPT.recovery == nil else { return }
      } else {
        let model = keyModel(provider)
        guard !model.readFailed, model.blocked == nil else { return }
      }
    }
    let remaining = pending.filter { $0.provider != provider }
    guidance = remaining.isEmpty ? nil : .repairs(remaining)
  }

  private func connectionSettings(_ provider: EmojiSearchProvider) -> some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      Text(provider.sourceName).font(.ds.title3.bold())
      if provider == .chatGPT {
        chatGPTSettings
      } else {
        APIKeySettings(
          settings: settings, provider: provider, model: keyModel(provider),
          services: searchServices)
      }
    }
    .frame(width: 380, alignment: .leading)
    .padding(.ds.spacing.lg)
    .onAppear {
      if provider == .chatGPT { chatGPT.openConnectionSettings() }
    }
    .onDisappear {
      completeRepair(for: provider)
      if provider == .chatGPT { chatGPT.closeConnectionSettings() }
    }
    .planUsageNotice(chatGPT, active: provider == .chatGPT)
  }

  @ViewBuilder private var chatGPTSettings: some View {
    ChatGPTSearchSettings(settings: settings, model: chatGPT)
    if !chatGPT.needsAuthorization && !chatGPT.addingAccount { Divider() }
    HStack {
      if !chatGPT.needsAuthorization, !chatGPT.addingAccount, chatGPT.recovery != .reviewUsage,
        let usage = ChatGPTAuthorization.usageURL
      {
        Link("Manage usage", destination: usage)
          .keyboardActivatable { openURL(usage) }
      }
      Spacer()
      if !chatGPT.isConnecting && !chatGPT.addingAccount {
        if chatGPT.needsAuthorization {
          Button("Cancel") { connection = nil }
            .keyboardShortcut(.cancelAction)
        } else {
          Button("Done") { connection = nil }
            .keyboardShortcut(.defaultAction)
            .tint(Color.searchAction)
            .disabled(chatGPT.isBusy)
        }
      }
    }
  }

  private func keyModel(_ provider: EmojiSearchProvider) -> EmojiSearchCredentialModel {
    provider == .openAI ? openAI : anthropic
  }

}

private extension View {
  func planUsageNotice(_ model: ChatGPTSettingsModel, active: Bool) -> some View {
    @Bindable var chatGPT = model
    return alert(
      localized("Use your ChatGPT plan"),
      isPresented: active ? $chatGPT.showConfirmation : .constant(false)
    ) {
      Button(localized("Got it"), action: chatGPT.acknowledgePlanUsage)
    } message: {
      Text(
        localized(
          "\(EmojiSearchProvider.chatGPT.disclosure) Cloud searches count toward your plan."))
    }
  }
}

private extension Color {
  static var searchAction: Color {
    Color.ds.primary.mix(with: Color.ds.raw.black, by: 0.23, in: .device)
  }
}

private struct APIKeySettings: View {
  let settings: AppSettings
  let provider: EmojiSearchProvider
  let model: EmojiSearchCredentialModel
  let services: EmojiSearchServices
  @State private var draftModel: CloudSearchModel?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var key = ""
  @State private var requestedReplacement = false
  @State private var saveTask: Task<Void, Never>?
  @FocusState private var keyFocused: Bool

  private var replacing: Bool { requestedReplacement || model.requiresNewKey }
  private var editing: Bool { replacing || !model.hasSavedKey }

  var body: some View {
    VStack(alignment: .leading, spacing: .ds.spacing.md) {
      if model.readFailed {
        Text("Unlock your Keychain and try again.")
        HStack {
          Spacer()
          Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
          Button("Retry") { Task { await refresh() } }
            .keyboardShortcut(.defaultAction)
            .tint(Color.searchAction)
            .disabled(model.isBusy)
        }
      } else {
        if editing {
          Text(editPrompt).fixedSize(horizontal: false, vertical: true)
          let keyLabel = replacing ? localized("New API key") : localized("API key")
          SecureField(keyLabel, text: $key)
            .focused($keyFocused)
            .accessibilityLabel(keyLabel)
            .disabled(model.isBusy)
            .onChange(of: model.isBusy, initial: true) { _, busy in
              if !busy { keyFocused = true }
            }
            .help("Checked with the provider before saving in Keychain on this Mac.")
            .onSubmit(save)
            .onChange(of: key) {
              draftModel = nil
              model.clearDraftModels()
            }
          if let credits = OnboardingAPI(provider)?.creditsURL {
            Link("You may have free API credits", destination: credits)
              .keyboardActivatable { openURL(credits) }
          }
          if !model.draftModels.isEmpty {
            CloudModelPicker(
              models: model.draftModels, selected: draftModel, select: { draftModel = $0 },
              choosingForSetup: true
            )
            .disabled(model.isBusy)
          }
        } else if model.blocked?.requiresBillingReview == true {
          Text(
            model.blocked == .quotaExceeded
              ? localized("Check your API credits and spending limit, then resume search.")
              : localized("Check your payment method, then resume search.")
          )
          .fixedSize(horizontal: false, vertical: true)
          HStack {
            if let url = provider.apiBillingURL {
              Link("Manage billing", destination: url)
                .keyboardActivatable { openURL(url) }
            }
            Spacer()
            Button("Resume Search", action: resume)
              .keyboardActivatable { resume() }
          }
        } else if let connection = model.connection {
          APIModelSettings(
            settings: settings, services: services, connection: connection, credentials: model
          )
          .id(connection.identifier)
        }
        if let message = model.message {
          Label(message, systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color.ds.textPrimary, PickerHintView.Tone.error.ink)
            .fixedSize(horizontal: false, vertical: true)
          if model.validationIssue?.requiresBillingReview == true, let url = provider.apiBillingURL
          {
            Link("Manage billing", destination: url)
              .keyboardActivatable { openURL(url) }
          }
        }
        if !editing { Divider() }
        controls
      }
    }
    .task { await refresh() }
    .onDisappear { discardDraft() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
      if (event.object as? NSWindow)?.identifier == MojiMojiSettingsView.windowIdentifier {
        discardDraft()
      }
    }
  }

  private var editPrompt: String {
    if replacing, model.message == nil {
      if model.blocked == .rejectedCredential {
        return localized("The saved key was rejected. Enter a new key.")
      }
      if model.blocked == .insufficientPermission {
        return EmojiSearchCredentialModel.validationMessage(
          for: provider, issue: .insufficientPermission)
      }
    }
    return provider.disclosure
  }

  private var controls: some View {
    HStack {
      if editing {
        if model.isValidating {
          SearchSettingsProgress(title: "Checking key…")
        } else if model.requiresNewKey {
          removeKey
            .keyboardActivatable { remove() }
        }
        Spacer()
        Button("Cancel") {
          discardDraft()
          if requestedReplacement {
            requestedReplacement = false
            Task { await refresh() }
          } else {
            dismiss()
          }
        }
        .keyboardShortcut(.cancelAction)
        .disabled(model.isBusy && !model.isValidating)
        Button(replacing ? localized("Save Key") : localized("Save & Enable"), action: save)
          .keyboardShortcut(.defaultAction)
          .tint(Color.searchAction)
          .disabled(
            model.isBusy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || (!model.draftModels.isEmpty && draftModel == nil))
      } else {
        KeyboardMenu {
          Button(localized("Replace Key…")) { requestedReplacement = true }
          removeKey
        } label: {
          Text("Manage Key")
        }
        .fixedSize()
        Spacer()
        Button("Done") { dismiss() }
          .keyboardShortcut(.defaultAction)
          .tint(Color.searchAction)
      }
    }
    .disabled(!editing && model.isBusy)
  }

  private var removeKey: some View {
    Button(localized("Remove Key"), role: .destructive, action: remove)
      .disabled(model.isBusy)
  }

  private func resume() {
    Task {
      await model.resumeSearch()
      settings.pickerHints.clearRepairs(for: provider)
    }
  }

  private func refresh() async {
    await model.refreshConnection(provider, settings: settings)
  }

  private func discardDraft() {
    saveTask?.cancel()
    saveTask = nil
    model.clearDraftModels()
    draftModel = nil
    key = ""
  }

  private func remove() {
    guard !model.isBusy else { return }
    Task {
      if await model.remove(provider: provider, settings: settings) {
        dismiss()
      }
    }
  }

  private func save() {
    let draft = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !model.isBusy, saveTask == nil, !draft.isEmpty,
      model.draftModels.isEmpty || draftModel != nil
    else { return }
    let choice = draftModel
    let activate = !replacing || settings.onlineProviders.contains(provider)
    saveTask = Task {
      defer { saveTask = nil }
      guard await model.save(draft, provider: provider, modelID: choice?.id, settings: settings),
        let connection = model.connection
      else {
        return
      }
      if activate { settings.enable(connection) }
      if let choice { settings.selectAPIModel(choice, for: connection) }
      key = ""
      requestedReplacement = false
    }
  }
}
