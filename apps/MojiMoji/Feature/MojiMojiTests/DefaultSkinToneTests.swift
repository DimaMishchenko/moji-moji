import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

struct DefaultSkinToneTests {
  private static let english = Result { try EmojiDictionary() }

  @Test func persistsEveryToneAndFallsBackForInvalidPreference() throws {
    try withToneStore { defaults, _, _ in
      let settings = AppSettings(defaults: defaults, prefix: "settings")
      #expect(settings.defaultSkinTone == .yellow)
      #expect(DefaultSkinTone.allCases.map(\.hand) == ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"])
      for tone in DefaultSkinTone.allCases {
        settings.defaultSkinTone = tone
        #expect(AppSettings(defaults: defaults, prefix: "settings").defaultSkinTone == tone)
      }
      defaults.set("invalid", forKey: "settings.defaultSkinTone")
      #expect(AppSettings(defaults: defaults, prefix: "settings").defaultSkinTone == .yellow)
    }
  }

  @Test func defaultsUseSupportedSuppliedVariantsAndPreserveStructure() throws {
    let dictionary = try Self.english.get()
    let catalog = EmojiBrowserCatalog(dictionary: dictionary)
    let bases = ["👍", "🤝", "👫", "👭", "🧑‍🤝‍🧑", "👩‍❤️‍👨", "🧑‍⚕️"]
    for value in bases {
      let base = EmojiSelection(emoji: value)
      #expect(catalog.defaultVariant(for: base, tone: .yellow) == nil)
      for tone in DefaultSkinTone.allCases where tone != .yellow {
        let variant = try #require(catalog.defaultVariant(for: base, tone: tone))
        #expect(dictionary.lookup(variant.value)?.base == value)
        #expect(EmojiBrowserCatalog.supports(variant.value))
        #expect(catalog.variants(for: base).contains(variant))
        let modifiers = variant.value.unicodeScalars.filter {
          (0x1F3FB...0x1F3FF).contains($0.value)
        }
        #expect(!modifiers.isEmpty)
        #expect(modifiers.allSatisfy { $0 == tone.modifier })
      }
    }
    let face = EmojiSelection(emoji: "😀")
    #expect(catalog.defaultVariant(for: face, tone: .dark) == nil)
  }

  @Test func unrelatedOrMissingPreferencesCannotReplaceACoupleWithAnotherFamily() throws {
    try withToneStore { _, _, store in
      let catalog = try EmojiBrowserCatalog(dictionary: Self.english.get())
      let item = try #require(catalog.items.first { $0.selection.value == "💑" })
      let base = try #require(item.familyBase)
      for value in ["👩🏿‍❤️‍👨🏿", "💑🏿\u{10FFFF}"] {
        #expect(store.setPreferredSelection(EmojiSelection(emoji: value), for: base))
        let preferred = catalog.preferredItem(item, usageStore: store, defaultSkinTone: .dark)
        #expect(preferred.selection.value == "💑🏿")
      }
    }
  }

  @Test func explicitYellowAndMixedTonesOverrideDefaultAndSurviveReload() throws {
    try withToneStore { defaults, directory, store in
      let catalog = try EmojiBrowserCatalog(dictionary: Self.english.get())
      let item = try #require(catalog.items.first { $0.selection.value == "🤝" })
      let base = try #require(item.familyBase)
      #expect(store.explicitPreferredSelection(for: base) == nil)
      #expect(
        catalog.preferredItem(item, usageStore: store, defaultSkinTone: .dark).selection.value
          == "🤝🏿")
      #expect(store.setPreferredSelection(base, for: base))
      let restored = EmojiUsageStore(defaults: defaults, libraryDirectory: directory)
      #expect(restored.explicitPreferredSelection(for: base) == base)
      #expect(
        catalog.preferredItem(item, usageStore: restored, defaultSkinTone: .dark).selection == base)
      let mixed = try #require(catalog.variants(for: base).first { $0.value == "🫱🏻‍🫲🏿" })
      #expect(restored.setPreferredSelection(mixed, for: base))
      let reloaded = EmojiUsageStore(defaults: defaults, libraryDirectory: directory)
      for tone in DefaultSkinTone.allCases {
        #expect(
          catalog.preferredItem(item, usageStore: reloaded, defaultSkinTone: tone).selection
            == mixed)
      }
    }
  }

  @Test func browseAndSearchApplyDefaultWhileFavoritesAndRecentsStayExact() throws {
    try withToneStore { _, _, store in
      let base = EmojiSelection(id: "1F44D", value: "👍")
      store.toggleFavorite(base)
      store.record(base)
      let searchStore = try EmojiSearchStore(
        dictionary: Self.english.get(), catalog: EmojiBrowserCatalog())
      let catalog = searchStore.catalog
      let item = try #require(catalog.items.first { $0.selection.id == base.id })
      let browse = MojiMojiContent(
        query: "", searchStore: searchStore, usageStore: store, defaultSkinTone: .medium)
      #expect(browse.navigationLayout.items.first { $0.id == item.id }?.selection.value == "👍🏽")
      for sectionID in ["favorites", "recent"] {
        #expect(browse.sections.first { $0.id == sectionID }?.items.first?.selection == base)
      }
      let search = MojiMojiContent(
        query: "thumbs up", searchStore: searchStore, usageStore: store, defaultSkinTone: .medium)
      #expect(
        search.navigationLayout.items.contains {
          $0.familyBase == base && $0.selection.value == "👍🏽"
        })
      for category in search.categories {
        if let target = category.firstItemID {
          #expect(browse.navigationLayout.items.contains { $0.id == target })
        }
      }
    }
  }
}

private func withToneStore(
  _ operation: (UserDefaults, URL, EmojiUsageStore) throws -> Void
) throws {
  let suite = "DefaultSkinToneTests.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
  defer {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
  }
  try operation(
    defaults, directory, EmojiUsageStore(defaults: defaults, libraryDirectory: directory))
}
