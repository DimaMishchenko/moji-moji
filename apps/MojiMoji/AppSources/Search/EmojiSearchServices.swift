import Foundation

final class EmojiSearchServices {
  typealias ReadKey = @MainActor @Sendable (String, EmojiSearchProvider) async throws -> String?

  private let mapping: @Sendable () async throws -> EmojiCatalogMapping
  private let transport: EmojiOnlineHTTP.Transport
  private let readKey: ReadKey
  private let openAIGate: EmojiOnlineDispatchGate
  private let anthropicGate = EmojiOnlineDispatchGate()
  private let now: @Sendable () -> Date

  init(
    transport: @escaping EmojiOnlineHTTP.Transport = { try await EmojiOnlineHTTP.load($0) },
    readKey: @escaping ReadKey = {
      try await EmojiSearchCredentials.keychain(service: $0).read($1)
    },
    openAIGate: EmojiOnlineDispatchGate = EmojiOnlineDispatchGate(),
    now: @escaping @Sendable () -> Date = { Date() },
    mapping: @escaping @Sendable () async throws -> EmojiCatalogMapping = {
      try await EmojiCatalogMapping.current()
    }
  ) {
    self.mapping = mapping
    self.transport = transport
    self.readKey = readKey
    self.openAIGate = openAIGate
    self.now = now
  }

  func validate(
    _ key: String, for provider: EmojiSearchProvider, modelID: String?
  ) async throws -> EmojiSearchCredentialModel.KeyCheck {
    do {
      try await EmojiAPIKeySearchProvider.validate(
        key: key, for: provider, modelID: modelID, transport: transport)
      return .verified
    } catch {
      let issue = EmojiSearchIssue.from(error)
      guard modelID == nil,
        issue.kind == .modelUnavailable || issue.kind == .insufficientPermission,
        let api = EmojiAPIKeySearchProvider.API(provider: provider),
        let choices = try? await api.models(key: key, transport: transport)
      else { throw error }
      let alternatives = CloudModelGroups.current(in: choices)
        .filter { $0.id != api.defaultModel.id }
      guard !alternatives.isEmpty else { throw error }
      return .chooseModel(alternatives)
    }
  }

  func availableModels(
    for connection: EmojiSearchConnection, service: String
  ) async throws -> [CloudSearchModel] {
    guard let key = try await readKey(service, connection.provider),
      EmojiSearchConnection(apiKey: key, provider: connection.provider) == connection
    else { throw EmojiSearchIssue(.unreadableCredential) }
    guard let api = EmojiAPIKeySearchProvider.API(provider: connection.provider) else {
      throw EmojiSearchIssue(.rejectedCredential)
    }
    return try await api.models(key: key, transport: transport)
  }

  func apiGate(for provider: EmojiSearchProvider) -> EmojiOnlineDispatchGate {
    precondition(provider.usesAPIKey)
    return provider == .openAI ? openAIGate : anthropicGate
  }

  func models(
    settings: AppSettings, prefilled: Bool = false
  ) -> [EmojiAsyncSearchModel] {
    let enabled = settings.searchProviders(prefilled: prefilled)
    return EmojiSearchProvider.allCases.compactMap { provider in
      guard enabled.contains(provider) else { return nil }
      let model: EmojiAsyncSearchModel
      switch provider {
      case .chatGPT:
        let plan = settings.chatGPT
        guard let accountID = settings.chatGPTAccountID else { return nil }
        let slug = settings.chatGPTModel
        let speed = settings.chatGPTSpeed
        model = EmojiAsyncSearchModel(
          provider: provider,
          search: { query, locale in
            try await plan.matches(
              query: query, locale: locale, accountID: accountID, model: slug, speed: speed)
          })
      case .openAI, .anthropic:
        model = apiKeyModel(settings: settings, provider: provider, prefilled: prefilled)
      }
      settings.bindOnlineSearch(provider) { [weak model] in model?.invalidate() }
      return model
    }
  }

  private func apiKeyModel(
    settings: AppSettings, provider: EmojiSearchProvider, prefilled: Bool
  ) -> EmojiAsyncSearchModel {
    let readCredential = readKey
    let transport: EmojiOnlineHTTP.Transport = self.transport
    let gate = apiGate(for: provider)
    let currentTime: @Sendable () -> Date = self.now
    return EmojiAsyncSearchModel(
      provider: provider,
      search: { [mapping] query, locale in
        let (savedKey, selection, speed) = try await Self.apiKey(
          settings: settings, provider: provider, prefilled: prefilled, read: readCredential)
        let mapper = try await mapping()
        try Task.checkCancellation()
        let api = EmojiAPIKeySearchProvider(
          api: provider == .openAI ? .openAI : .anthropic, apiKey: savedKey, mapper: mapper,
          model: selection, speed: speed, transport: transport, gate: gate, now: currentTime)
        return try await api.matches(for: query, localeIdentifier: locale)
      })
  }

  private static func apiKey(
    settings: AppSettings, provider: EmojiSearchProvider, prefilled: Bool, read: ReadKey
  ) async throws -> (key: String, model: CloudSearchModel, speed: SearchResponseSpeed) {
    let key: String?
    do {
      key = try await read(settings.searchCredentialService, provider)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      throw EmojiSearchIssue(.unreadableCredential)
    }
    try Task.checkCancellation()
    guard let key, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      settings.disable(provider, userInitiated: false)
      throw CancellationError()
    }
    let connection = EmojiSearchConnection(apiKey: key, provider: provider)
    let requiresIdentity = prefilled || settings.sharesPrefill(with: provider)
    let verified = settings.verifyPrefill(for: provider, connection: connection)
    guard !requiresIdentity || verified else { throw CancellationError() }
    guard let connection else { throw EmojiSearchIssue(.rejectedCredential) }
    guard let model = settings.apiModel(for: connection) else {
      throw EmojiSearchIssue(.modelUnavailable)
    }
    return (key, model, settings.apiSpeed(for: connection))
  }
}
