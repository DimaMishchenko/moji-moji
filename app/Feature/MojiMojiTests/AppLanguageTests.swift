import EmojiDictionary
import Foundation
import Testing

@testable import MojiMoji

struct AppLanguageTests {
  @Test func followsTheFirstSupportedSystemLanguage() {
    #expect(AppLanguage.resolve(nil, system: ["sv-SE", "fr-CA", "en"]).identifier == "fr-CA")
    #expect(AppLanguage.resolve(nil, system: ["tl_PH"]).identifier == "fil-PH")
    #expect(AppLanguage.resolve(nil, system: ["zh-HK"]).identifier == "zh-Hant-HK")
    #expect(AppLanguage.resolve(nil, system: ["sv-SE"]).identifier == "en")
    #expect(AppLanguage.resolve(nil, system: []).identifier == "en")
  }

  @Test func overrideRespectsMatchingRegionsAndExplicitScripts() {
    let system = ["ja-JP", "pt-PT", "zh-TW"]
    #expect(AppLanguage.resolve("pt", system: system).identifier == "pt-PT")
    #expect(AppLanguage.resolve("zh-Hans", system: system).identifier == "zh-Hans")
    #expect(AppLanguage.resolve("zh-Hant", system: system).identifier == "zh-Hant-TW")
    #expect(AppLanguage.resolve("ar", system: system).language.characterDirection == .rightToLeft)
    #expect(AppLanguage.resolve("unknown", system: system).identifier == "ja-JP")
  }

  @Test func regionalPreferencesSelectTheSameLanguageForLabelsAndSymbols() throws {
    for (region, code, king) in [
      ("tl-PH", "fil", "Puting hari sa ahedres"), ("fr-CA", "fr", "Roi blanc aux échecs"),
      ("ar-EG", "ar", "ملك الشطرنج الأبيض"), ("zh-TW", "zh-Hant", "西洋棋白王"),
      ("zh-CN", "zh-Hans", "国际象棋白王"), ("in-ID", "id", "Raja catur putih")
    ] {
      let locale = AppLanguage.resolve(nil, system: [region])
      let labels = try strings(for: code)
      let dictionary = try EmojiDictionary(locale: locale.identifier)
      #expect(localized("Language", locale: locale) == labels["Language"])
      #expect(dictionary.lookupSymbol("♔")?.name == king)
    }
  }

  @Test func everySearchLanguageHasACompleteAppLocalization() throws {
    let choices = AppLanguage.choices
    #expect(
      Set(SearchLanguages.resolve(choices).map { String($0.prefix(while: { $0 != "-" })) })
        == Set(SearchLanguages.available))
    #expect(Set(choices.map(AppLanguage.name)).count == choices.count)
    #expect(Set(Bundle.main.localizations) == Set(choices))
    let source = try strings(for: "en")
    let keys = Set(source.keys)
    for code in choices {
      let strings = try strings(for: code)
      #expect(Set(strings.keys) == keys, "Missing or unexpected keys for \(code)")
      let locale = Locale(identifier: code)
      #expect(localized("Language", locale: locale) == strings["Language"])
      #expect(localized(.menuOpen, locale: locale) == strings["menuOpen"])
      #expect(
        localized(.pickerSearchPlaceholder, locale: locale) == strings["pickerSearchPlaceholder"])
      for (key, value) in strings {
        let original = try #require(source[key])
        #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(code): \(key)")
        #expect(arguments(value) == arguments(original), "\(code): \(key)")
      }
    }
  }

  @Test func localizedInstructionsRenderEmphasisWithoutVisibleMarkers() throws {
    let instructions = try strings(for: "en").filter { $0.value.contains("**") }
    #expect(!instructions.isEmpty)
    for code in AppLanguage.choices {
      let values = try strings(for: code)
      for (key, original) in instructions {
        let value = try #require(values[key])
        let text = value.replacingOccurrences(of: "%@", with: "Moji Moji")
        let rendered = try AttributedString(
          markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        let bold = rendered.runs.filter {
          $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
        }
        #expect(bold.count == original.matches(of: /\*\*.+?\*\*/).count, "\(code): \(key)")
        #expect(
          String(rendered.characters) == text.replacingOccurrences(of: "**", with: ""),
          "\(code): \(key)")
      }
    }
  }

  @Test func savedSymbolsKeepLocalizedNamesAcrossLanguageChanges() throws {
    let symbols = Set(try EmojiDictionary().textSymbols.map(\.emoji))
    #expect(symbols.contains("ヽ"))
    let catalog = EmojiBrowserCatalog(loadNativeCategories: { [] }, loadSymbols: { [] })
    for code in AppLanguage.choices {
      let dictionary = try EmojiDictionary(locale: code)
      catalog.install(dictionary)
      #expect(
        Set(dictionary.textSymbols.map(\.emoji)) == symbols,
        "Unexpected symbol inventory for \(code)")
      for entry in dictionary.textSymbols {
        #expect(!entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(
          catalog.name(for: .init(symbol: entry.emoji)) == entry.name, "\(code): \(entry.emoji)")
      }
      #expect(catalog.name(for: .init(symbol: "☀︎")) == dictionary.lookupSymbol("☀")?.name)
    }
    #expect(catalog.name(for: .init(symbol: "A")) == "LATIN CAPITAL LETTER A")
    #expect(catalog.name(for: .init(symbol: "")) == "")
  }

  private func strings(for code: String) throws -> [String: String] {
    let resources = try #require(Bundle.main.resourceURL)
    let data = try Data(contentsOf: resources.appending(path: "\(code).lproj/Localizable.strings"))
    let contents = try PropertyListSerialization.propertyList(from: data, format: nil)
    return try #require(contents as? [String: String])
  }

  private func arguments(_ value: String) -> [String] {
    value.matches(of: /%(?:\d+\$)?(?:@|lld)/).map { String($0.output) }
  }
}
