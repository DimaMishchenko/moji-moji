import Foundation
import Testing

@testable import MojiMoji

final class EmojiSearchCredentialTests {
  private let suite: String
  private let defaults: UserDefaults
  private let settings: AppSettings

  init() throws {
    let suite = "MojiMoji.Credentials.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    self.suite = suite
    self.defaults = defaults
    settings = AppSettings(defaults: defaults)
  }

  isolated deinit { defaults.removePersistentDomain(forName: suite) }

  @Test(arguments: [EmojiSearchProvider.openAI, .anthropic])
  func sharingIdentityRequiresASuccessfullySavedOrReadKey(
    provider: EmojiSearchProvider
  )
    async throws
  {
    let fixture = CredentialsFixture()
    let model = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    #expect(model.connection == nil)
    #expect(await model.save("  fixture-key\n", provider: provider, settings: settings))
    let saved = try #require(model.connection)
    #expect(saved.provider == provider)
    #expect(saved == EmojiSearchConnection(apiKey: "fixture-key", provider: provider))
    #expect(saved.identifier != "fixture-key")
    let reopened = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    await reopened.refresh(provider: provider)
    #expect(reopened.connection == saved)
    fixture.values[provider] = "replacement-key"
    await reopened.refresh(provider: provider)
    #expect(reopened.connection != saved)
    #expect(
      reopened.connection == EmojiSearchConnection(apiKey: "replacement-key", provider: provider))
    fixture.values[provider] = "invalid header"
    await reopened.refresh(provider: provider)
    #expect(reopened.hasSavedKey)
    #expect(reopened.connection == nil)
    #expect(await reopened.remove(provider: provider, settings: settings))
    #expect(reopened.connection == nil)
  }

  @Test(arguments: [
    EmojiSearchIssue.Kind.rejectedCredential, .insufficientPermission, .quotaExceeded,
    .billingProblem
  ])
  func settingsReadsTheSavedKeysBlockAndOnlyResumesBilling(
    _ issue: EmojiSearchIssue.Kind
  ) async throws {
    let store = CredentialsFixture()
    store.values[.anthropic] = "saved-fixture"
    let gate = EmojiOnlineDispatchGate(minimumSpacing: 0)
    let admission = try await gate.waitToDispatch(credential: "saved-fixture")
    await gate.record(EmojiSearchIssue(issue), admission: admission)
    let model = EmojiSearchCredentialModel(credentials: store.store, gate: gate) { _, _, _ in
      .verified
    }
    await model.refresh(provider: .anthropic)
    let previous = try #require(model.connection)
    #expect(model.blocked == issue)
    #expect(model.requiresNewKey == (issue == .rejectedCredential))
    await model.resumeSearch()
    let remaining = issue.requiresBillingReview ? nil : issue
    #expect(model.blocked == remaining)
    #expect(await gate.block(for: previous) == remaining)
    await gate.modelChanged(for: previous)
    let afterChange = remaining == .insufficientPermission ? nil : remaining
    #expect(await gate.block(for: previous) == afterChange)
    #expect(store.writeCount == 0)
    #expect(await model.save("new-fixture", provider: .anthropic, settings: settings))
    #expect(model.blocked == nil)
    #expect(await gate.block(for: previous) == nil)
    #expect(!model.requiresNewKey)
  }

  @Test func aFailedReadOrWriteCannotReuseThePreviousSharingIdentity() async {
    let fixture = CredentialsFixture()
    fixture.values[.openAI] = "fixture-key"
    var store = fixture.store
    store.read = { provider in
      guard let key = fixture.values[provider] else { throw CredentialFixtureError.privateDetail }
      return key
    }
    store.write = { _, _ in throw CredentialFixtureError.privateDetail }
    let model = EmojiSearchCredentialModel(credentials: store, validate: { _, _, _ in .verified })
    await model.refresh(provider: .openAI)
    #expect(model.connection != nil)
    #expect(!(await model.save("replacement-key", provider: .openAI, settings: settings)))
    #expect(model.connection == nil)
    await model.refresh(provider: .openAI)
    #expect(model.connection != nil)
    fixture.values.removeAll()
    await model.refresh(provider: .openAI)
    #expect(model.message != nil)
    #expect(model.connection == nil)
  }

  @Test func onlyAPIKeySourcesAcceptCredentials() async {
    let fixture = CredentialsFixture()
    let model = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    #expect(!(await model.save(" \n", provider: .openAI, settings: settings)))
    #expect(!(await model.save("mock", provider: .chatGPT, settings: settings)))
    #expect(fixture.values.isEmpty)
    #expect(await model.save(" mock-luna \n", provider: .openAI, settings: settings))
    #expect(fixture.values[.openAI] == "mock-luna")
    #expect(await model.save("mock-anthropic", provider: .anthropic, settings: settings))
    await model.remove(provider: .openAI, settings: settings)
    #expect(fixture.values == [.anthropic: "mock-anthropic"])
    await model.remove(provider: .anthropic, settings: settings)
    #expect(fixture.values.isEmpty)
  }

  @Test func chatGPTPlanNeverAccessesAPIKeyStore() async {
    let fixture = CredentialsFixture()
    let model = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    #expect(await model.save("mock-luna", provider: .openAI, settings: settings))
    fixture.readCount = 0
    fixture.writeCount = 0
    await model.refresh(provider: .chatGPT)
    #expect(!model.hasSavedKey)
    #expect(model.message == nil)
    #expect(!(await model.save("mock", provider: .chatGPT, settings: settings)))
    await model.remove(provider: .chatGPT, settings: settings)
    #expect(fixture.readCount == 0)
    #expect(fixture.writeCount == 0)
    #expect(fixture.values[.openAI] == "mock-luna")
  }

  @Test func recognizableKeysInTheWrongFieldNeverReachStorageOrTransport() async throws {
    let fixture = CredentialsFixture()
    let model = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    for (provider, key) in [
      (EmojiSearchProvider.openAI, "sk-ant-fixture"), (.anthropic, "sk-proj-fixture")
    ] {
      #expect(!(await model.save(key, provider: provider, settings: settings)))
      #expect(model.message != nil)
      #expect(model.message?.contains(key) == false)
      let api = EmojiAPIKeySearchProvider(
        api: provider == .openAI ? .openAI : .anthropic, apiKey: key,
        mapper: try EmojiCatalogMapping.test,
        transport: { _ in
          Issue.record("Misdirected key left the device")
          throw CancellationError()
        })
      await #expect(throws: EmojiSearchIssue(.rejectedCredential)) {
        try await api.matches(for: "cat", localeIdentifier: "en")
      }
    }
    #expect(fixture.writeCount == 0)
  }

  @Test(arguments: [
    EmojiSearchIssue.Kind.rejectedCredential, .insufficientPermission,
    .quotaExceeded, .billingProblem, .offline, .rateLimited, .timedOut
  ])
  func failedValidationCannotReplaceASavedConnection(issue: EmojiSearchIssue.Kind) async throws {
    let fixture = CredentialsFixture()
    fixture.values[.openAI] = "working-fixture"
    let model = EmojiSearchCredentialModel(credentials: fixture.store) { key, provider, _ in
      #expect(key == "unverified-fixture")
      #expect(provider == .openAI)
      throw EmojiSearchIssue(issue)
    }
    await model.refresh(provider: .openAI)
    let original = try #require(model.connection)
    #expect(!(await model.save("  unverified-fixture  ", provider: .openAI, settings: settings)))
    #expect(fixture.values[.openAI] == "working-fixture")
    #expect(model.connection == original)
    #expect(model.validationIssue == issue)
    #expect(model.message?.contains("unverified-fixture") == false)
    #expect(fixture.writeCount == 0)
    #expect(!model.isValidating && !model.isBusy)
  }

  @Test func cancellingAKeyCheckCannotCommitItsLaterReply() async throws {
    let fixture = CredentialsFixture()
    var waiting: CheckedContinuation<Void, Never>?
    let model = EmojiSearchCredentialModel(credentials: fixture.store) { _, _, _ in
      await withCheckedContinuation { waiting = $0 }
      return .verified
    }
    let task = Task { await model.save("fixture", provider: .openAI, settings: settings) }
    let deadline = ContinuousClock.now + .seconds(2)
    while waiting == nil && .now < deadline { await Task.yield() }
    task.cancel()
    let continuation = try #require(waiting)
    continuation.resume()
    #expect(!(await task.value))
    #expect(fixture.writeCount == 0)
    #expect(model.connection == nil)
    #expect(!model.hasSavedKey)
  }

  @Test(arguments: [EmojiSearchProvider.openAI, .anthropic], [true, false])
  func cancelledKeychainWriteCannotReportSuccessForActivation(
    provider: EmojiSearchProvider, replacing: Bool
  ) async throws {
    let other: EmojiSearchProvider = provider == .openAI ? .anthropic : .openAI
    let previous = try #require(EmojiSearchConnection(apiKey: "previous", provider: provider))
    settings.enable(try #require(EmojiSearchConnection(apiKey: "unrelated", provider: other)))
    if replacing { settings.enable(previous) }
    let services = EmojiSearchServices()
    let searches = services.models(settings: settings)
    let gate = services.apiGate(for: provider)
    let admission = try await gate.waitToDispatch(credential: "previous")
    let fixture = CredentialsFixture()
    if replacing { fixture.values[provider] = "previous" }
    var store = fixture.store
    store.write = { source, key in
      fixture.values[source] = key
      withUnsafeCurrentTask { $0?.cancel() }
    }
    let model = EmojiSearchCredentialModel(credentials: store, gate: gate) { _, _, _ in .verified }
    await model.refreshConnection(provider, settings: settings)
    let saving = Task { await model.save("fixture", provider: provider, settings: settings) }
    #expect(!(await saving.value))
    #expect(!model.isBusy && !model.isValidating)
    #expect(fixture.values[provider] == "fixture")
    await gate.record(EmojiSearchIssue(.rejectedCredential), admission: admission)
    #expect(await gate.block(for: previous) == nil)
    #expect(searches.filter { !$0.invalidated }.map(\.provider) == [other])
    let reopened = AppSettings(defaults: defaults)
    #expect(reopened.searchProviders(prefilled: false) == [other])
    #expect(reopened.searchProviders(prefilled: true) == [other])
    #expect(!(await model.refreshConnection(provider, settings: reopened)))
    #expect(model.connection == EmojiSearchConnection(apiKey: "fixture", provider: provider))
  }

  @Test(arguments: [EmojiSearchProvider.openAI, .anthropic], [true, false])
  func removingAKeyStopsOnlyItsSearchBeforeKeychainCanFail(
    provider: EmojiSearchProvider, enabled: Bool
  ) async throws {
    let other: EmojiSearchProvider = provider == .openAI ? .anthropic : .openAI
    settings.configureTestConnections(enabled ? [provider, other] : [other])
    let searches = EmojiSearchServices().models(settings: settings)
    let credentials = EmojiSearchCredentials(
      read: { _ in "fixture-key" },
      write: { [settings] source, key in
        #expect(source == provider)
        #expect(key == nil)
        #expect(settings.onlineProviders == [other])
        #expect(searches.filter { !$0.invalidated }.map(\.provider) == [other])
        throw CredentialFixtureError.privateDetail
      })
    let model = EmojiSearchCredentialModel(credentials: credentials) { _, _, _ in .verified }
    await model.refreshConnection(provider, settings: settings)
    #expect(!(await model.remove(provider: provider, settings: settings)))
    #expect(model.message != nil)
    #expect(model.hasSavedKey)
    let reopened = AppSettings(defaults: defaults)
    #expect(reopened.searchProviders(prefilled: false) == [other])
    #expect(reopened.searchProviders(prefilled: true) == [other])
    #expect(!(await model.refreshConnection(provider, settings: reopened)))
  }

  @Test func emptySavePreservesExistingKey() async {
    let fixture = CredentialsFixture()
    let model = EmojiSearchCredentialModel(
      credentials: fixture.store, validate: { _, _, _ in .verified })
    #expect(await model.save("mock-luna", provider: .openAI, settings: settings))
    #expect(!(await model.save(" \n", provider: .openAI, settings: settings)))
    #expect(fixture.values[.openAI] == "mock-luna")
    #expect(model.hasSavedKey)
    await model.refresh(provider: .openAI)
    #expect(model.hasSavedKey)
    await model.remove(provider: .openAI, settings: settings)
    #expect(!model.hasSavedKey)
  }

  @Test func failuresNeverSurfaceCredentialOrBackendErrorDetails() async {
    let model = EmojiSearchCredentialModel(
      credentials: EmojiSearchCredentials(
        read: { _ in throw CredentialFixtureError.privateDetail },
        write: { _, _ in throw CredentialFixtureError.privateDetail }),
      validate: { _, _, _ in .verified })
    await model.refresh(provider: .openAI)
    #expect(!model.hasSavedKey)
    #expect(model.readFailed)
    #expect(!(await model.save("private-key", provider: .openAI, settings: settings)))
    #expect(!model.hasSavedKey)
    #expect(model.readFailed)
    #expect(model.message?.contains("private") == false)
    await model.remove(provider: .openAI, settings: settings)
    #expect(model.message == "Couldn’t remove the saved key from Keychain.")
  }
}

private final class CredentialsFixture {
  var values: [EmojiSearchProvider: String] = [:]
  var readCount = 0
  var writeCount = 0
  var store: EmojiSearchCredentials {
    EmojiSearchCredentials(
      read: {
        self.readCount += 1
        return self.values[$0]
      },
      write: {
        self.writeCount += 1
        self.values[$0] = $1
      })
  }
}

private enum CredentialFixtureError: Error {
  case privateDetail
}
