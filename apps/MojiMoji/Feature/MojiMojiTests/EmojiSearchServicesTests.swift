import EmojiDictionary
import Foundation
import Synchronization
import Testing

@testable import MojiMoji

struct EmojiSearchServicesTests {
  @Test(arguments: EmojiSearchProvider.allCases)
  func prefilledPickerUsesOnlyAuthorizedConnections(provider: EmojiSearchProvider) async throws {
    try await withSettings { settings in
      let services = EmojiSearchServices(readKey: { _, _ in
        Issue.record("Opening the picker must not read a credential before a search")
        return nil
      })
      #expect(settings.searchProviders(prefilled: true).isEmpty)
      #expect(services.models(settings: settings, prefilled: true).isEmpty)
      settings.configureTestConnections([provider])
      #expect(settings.searchProviders(prefilled: true) == [provider])
      for prefilled in [false, true] {
        let models = services.models(settings: settings, prefilled: prefilled)
        #expect(models.map(\.provider) == [provider])
        #expect(models.first?.debounce == .milliseconds(300))
      }
      settings.disable(provider)
      #expect(services.models(settings: settings, prefilled: true).isEmpty)
    }
  }

  @Test func disablingWhileLoadingDictionaryPreventsDispatch() async throws {
    try await withSettings { settings in
      settings.configureTestConnections([.openAI])
      let services = EmojiSearchServices(
        transport: { _ in
          Issue.record("A disabled provider received a query")
          throw CancellationError()
        },
        readKey: { _, _ in "fixture-key" },
        mapping: {
          settings.disable(.openAI)
          return try EmojiCatalogMapping.test
        })
      let model = try #require(services.models(settings: settings, prefilled: true).first)
      await model.request(query: "fixture selection", localeIdentifier: "en")
      #expect(model.invalidated)
      #expect(model.issue == nil)
      #expect(settings.onlineProviders.isEmpty)
    }
  }

  @Test func keywordSearchNeedsNoConnectionOrCredentials() async throws {
    try await withSettings { settings in
      let services = EmojiSearchServices(
        transport: { _ in
          Issue.record("Keyword search requested a network connection")
          throw CancellationError()
        },
        readKey: { _, _ in
          Issue.record("Keyword search requested credentials")
          return nil
        })
      let store = EmojiSearchStore()
      store.prepare(preferred: ["en", "ja"])
      await store.prepareResults(for: "猫", includeSensitive: false)
      for prefilled in [false, true] {
        #expect(services.models(settings: settings, prefilled: prefilled).isEmpty)
        #expect(store.results(for: "coffee", includeSensitive: false).matches.first?.emoji == "☕")
        let cats = store.results(for: "猫", includeSensitive: false).matches
        #expect(cats.contains { $0.emoji == "🐈" || $0.emoji == "🐱" })
      }
    }
  }

  @Test(arguments: [true, false])
  func fastProcessingIsOptInForTheApprovedOpenAIKeyOnly(fast: Bool) async throws {
    try await withSettings { settings in
      let openAI = try #require(EmojiSearchConnection(apiKey: "fixture-key", provider: .openAI))
      let anthropic = try #require(
        EmojiSearchConnection(apiKey: "fixture-key", provider: .anthropic))
      settings.enable(openAI)
      settings.enable(anthropic)
      settings.setAPISpeed(fast ? .fast : .standard, for: openAI)
      settings.setAPISpeed(.fast, for: anthropic)
      let services = EmojiSearchServices(
        transport: { request in
          let data = try #require(request.httpBody)
          let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
          if request.url?.host == "api.openai.com" {
            #expect(body["service_tier"] as? String == (fast ? "fast" : nil))
            #expect(body["model"] as? String == "gpt-6-luna")
            return try OnlineHTTPFixture.response(request, OnlineHTTPFixture.openAI(values: ["🍉"]))
          }
          #expect(request.url?.host == "api.anthropic.com")
          #expect(body["service_tier"] == nil)
          #expect(body["speed"] == nil)
          return try OnlineHTTPFixture.response(request, EmojiAnthropicSearchTests.message())
        }, readKey: { _, _ in "fixture-key" }, mapping: { try EmojiCatalogMapping.test })
      let sources = services.models(settings: settings)
      #expect(sources.count == 2)
      for source in sources {
        #expect(source.debounce == .milliseconds(300))
        await source.request(query: "fruit", localeIdentifier: "en")
        #expect(source.issue == nil)
        #expect(!source.matches(for: "fruit", localeIdentifier: "en").isEmpty)
      }
    }
  }

  @Test func credentialReadFailuresRemainDistinctAndNeverDispatch() async throws {
    try await withSettings { settings in
      for unreadable in [false, true] {
        settings.configureTestConnections([.openAI])
        let services = EmojiSearchServices(
          transport: { _ in
            Issue.record("Unexpected credentialless dispatch")
            throw CancellationError()
          },
          readKey: { _, _ in
            if unreadable { throw URLError(.noPermissionsToReadFile) }
            return nil
          }, mapping: { try EmojiCatalogMapping.test })
        let model = try #require(
          services.models(settings: settings).first { $0.provider == .openAI })
        await model.request(query: "cat", localeIdentifier: "en")
        #expect(model.issue?.kind == (unreadable ? .unreadableCredential : nil))
        #expect(settings.onlineProviders.contains(.openAI) == unreadable)
        #expect(model.invalidated == !unreadable)
      }
    }
  }

  @Test(arguments: [EmojiSearchProvider.openAI, .anthropic])
  func replacedMissingOrMalformedKeyInvalidatesOnlyTheAffectedConnection(
    provider: EmojiSearchProvider
  )
    async throws
  {
    try await withSettings { settings in
      let other: EmojiSearchProvider = provider == .openAI ? .anthropic : .openAI
      let approved = try #require(EmojiSearchConnection(apiKey: "approved-key", provider: provider))
      let unrelated = try #require(EmojiSearchConnection(apiKey: "unrelated-key", provider: other))
      settings.enable(unrelated)
      for key in ["replacement-key", nil, "invalid header"] {
        settings.enable(approved)
        let services = EmojiSearchServices(
          transport: { _ in
            Issue.record("An unverified key received selected text")
            throw CancellationError()
          },
          readKey: { _, source in
            #expect(source == provider)
            return key
          }, mapping: { try EmojiCatalogMapping.test })
        let models = services.models(settings: settings, prefilled: true)
        let model = try #require(models.first { $0.provider == provider })
        let unaffected = try #require(models.first { $0.provider == other })
        await model.request(query: "fixture selection", localeIdentifier: "en")
        #expect(model.invalidated)
        #expect(!unaffected.invalidated)
        #expect(!settings.sharesPrefill(with: provider))
        #expect(settings.verifyPrefill(for: other, connection: unrelated))
        #expect(settings.onlineProviders == (key == nil ? [other] : [provider, other]))
        model.clear()
        await model.request(query: "fixture edit", localeIdentifier: "en")
        await model.request(query: "fixture selection", localeIdentifier: "en")
        #expect(!settings.searchProviders(prefilled: true).contains(provider))
      }
    }
  }

  @Test func temporaryKeychainFailureRequiresTheOriginalKeyBeforeResuming() async throws {
    try await withSettings { settings in
      let connection = try #require(EmojiSearchConnection(apiKey: "saved-key", provider: .openAI))
      settings.enable(connection)
      let calls = RequestLog()
      let readable = Mutex(false)
      let services = EmojiSearchServices(
        transport: { request in
          await calls.record(request.value(forHTTPHeaderField: "Authorization") ?? "")
          return try OnlineHTTPFixture.response(request, OnlineHTTPFixture.openAI(values: ["🐱"]))
        },
        readKey: { _, _ in
          guard readable.withLock({ $0 }) else { throw URLError(.noPermissionsToReadFile) }
          return "saved-key"
        }, mapping: { try EmojiCatalogMapping.test })
      func openPicker() throws -> EmojiAsyncSearchModel {
        try #require(
          services.models(settings: settings, prefilled: true).first { $0.provider == .openAI }
        )
      }
      let locked = try openPicker()
      await locked.request(query: "fixture selection", localeIdentifier: "en")
      #expect(locked.issue?.kind == .unreadableCredential)
      #expect(await calls.requests.isEmpty)
      #expect(settings.verifyPrefill(for: .openAI, connection: connection))
      readable.withLock { $0 = true }
      let unlocked = try openPicker()
      await unlocked.request(query: "fixture edit", localeIdentifier: "en")
      #expect(await calls.requests == ["Bearer saved-key"])
      #expect(unlocked.matches(for: "fixture edit", localeIdentifier: "en").first?.value == "🐱")
    }
  }

  @Test func cancelledKeyReadCannotRevokeANewerBinding() async throws {
    try await withSettings { settings in
      let old = try #require(EmojiSearchConnection(apiKey: "old-key", provider: .openAI))
      let new = try #require(EmojiSearchConnection(apiKey: "new-key", provider: .openAI))
      settings.enable(old)
      let services = EmojiSearchServices(
        transport: { _ in
          Issue.record("Cancelled search reached transport")
          throw CancellationError()
        },
        readKey: { _, _ in
          settings.credentialsWillChange(for: .openAI)
          settings.enable(new)
          throw URLError(.noPermissionsToReadFile)
        }, mapping: { try EmojiCatalogMapping.test })
      let model = try #require(
        services.models(settings: settings, prefilled: true).first { $0.provider == .openAI }
      )
      await model.request(query: "fixture selection", localeIdentifier: "en")
      #expect(model.invalidated)
      #expect(settings.verifyPrefill(for: .openAI, connection: new))
    }
  }

  @Test(arguments: [401, 403])
  func rejectedCredentialBlocksOtherPickersUntilActualKeyChange(status: Int) async throws {
    try await withSettings { settings in
      let credential = OpenAICredentialFixture()
      settings.enable(
        try #require(EmojiSearchConnection(apiKey: credential.key, provider: .openAI)))
      let requests = RequestLog()
      let services = EmojiSearchServices(
        transport: { request in
          await requests.record(request.value(forHTTPHeaderField: "Authorization") ?? "")
          let url = try #require(request.url)
          let response = try #require(
            HTTPURLResponse(
              url: url, statusCode: status, httpVersion: nil, headerFields: nil))
          return (Data("private server message".utf8), response)
        },
        readKey: { _, _ in credential.key },
        openAIGate: EmojiOnlineDispatchGate(minimumSpacing: 0),
        mapping: { try EmojiCatalogMapping.test })
      for query in ["cat", "dog", "bird"] {
        let model = try #require(
          services.models(settings: settings).first { $0.provider == .openAI })
        await model.request(query: query, localeIdentifier: "en")
        #expect(
          model.issue?.kind == (status == 401 ? .rejectedCredential : .insufficientPermission))
      }
      #expect(await requests.requests.count == 1)
      await services.apiGate(for: .openAI).credentialsDidChange()
      let resetModel = try #require(
        services.models(settings: settings).first { $0.provider == .openAI })
      await resetModel.request(query: "after explicit save", localeIdentifier: "en")
      #expect(await requests.requests.count == 2)
      credential.key = "synthetic-changed-key"
      settings.enable(
        try #require(EmojiSearchConnection(apiKey: credential.key, provider: .openAI)))
      let model = try #require(
        services.models(settings: settings).first { $0.provider == .openAI })
      await model.request(query: "fish", localeIdentifier: "en")
      #expect(await requests.requests.count == 3)
      #expect(await requests.requests.last == "Bearer synthetic-changed-key")
    }
  }

  @Test func serviceRateLimitBlocksNewPickerAndPreservesRetryDate() async throws {
    try await withSettings { settings in
      settings.enable(
        try #require(EmojiSearchConnection(apiKey: "synthetic-test-key", provider: .openAI)))
      let requests = RequestLog()
      let instant = Date(timeIntervalSince1970: 1000)
      let services = EmojiSearchServices(
        transport: { request in
          await requests.record("dispatch")
          let url = try #require(request.url)
          let response = try #require(
            HTTPURLResponse(
              url: url, statusCode: 429, httpVersion: nil,
              headerFields: ["Retry-After": "3600"]))
          return (Data(), response)
        },
        readKey: { _, _ in "synthetic-test-key" },
        openAIGate: EmojiOnlineDispatchGate(now: { instant }), now: { instant },
        mapping: { try EmojiCatalogMapping.test })
      for query in ["cat", "dog"] {
        if query == "dog" { await services.apiGate(for: .openAI).credentialsDidChange() }
        let model = try #require(
          services.models(settings: settings).first { $0.provider == .openAI })
        await model.request(query: query, localeIdentifier: "en")
        #expect(
          model.issue == EmojiSearchIssue(.rateLimited, retryAt: instant.addingTimeInterval(3600)))
      }
      #expect(await requests.requests.count == 1)
    }
  }

  private final class OpenAICredentialFixture {
    var key = "synthetic-initial-key"
  }

  private actor RequestLog {
    private(set) var requests: [String] = []

    func record(_ value: String) { requests.append(value) }
  }

  private func withSettings(_ operation: (AppSettings) async throws -> Void) async throws {
    let suite = "MojiMoji.CloudServices.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try await operation(AppSettings(defaults: defaults, prefix: "settings"))
  }
}
