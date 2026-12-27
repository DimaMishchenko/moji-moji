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
    let regions = [
      "tl-PH": "fil", "fr-CA": "fr", "ar-EG": "ar", "zh-TW": "zh-Hant", "zh-CN": "zh-Hans"
    ]
    for (region, code) in regions {
      let locale = AppLanguage.resolve(nil, system: [region])
      let labels = try strings(for: code)
      let names = try strings(for: code, table: "Symbols")
      #expect(localized("Language", locale: locale) == labels["Language"])
      #expect(SymbolNames(locale: locale)["♔"] == names["♔"])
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
    let symbols = Set(try strings(for: "en", table: "Symbols").keys)
    #expect(symbols.contains("ヽ"))
    for code in AppLanguage.choices {
      let names = try strings(for: code, table: "Symbols")
      #expect(Set(names.keys) == symbols, "Unexpected symbol inventory for \(code)")
      let localizedNames = SymbolNames(locale: Locale(identifier: code))
      for (symbol, name) in names {
        #expect(!name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(localizedNames[symbol] == name, "\(code): \(symbol)")
      }
      #expect(localizedNames["☀︎"] == names["☀"])
    }
    #expect(SymbolNames()["A"] == "LATIN CAPITAL LETTER A")
    #expect(SymbolNames()[""] == "")
  }

  private func strings(for code: String, table: String = "Localizable") throws -> [String: String] {
    let resources = try #require(Bundle.main.resourceURL)
    let data = try Data(contentsOf: resources.appending(path: "\(code).lproj/\(table).strings"))
    let contents = try PropertyListSerialization.propertyList(from: data, format: nil)
    return try #require(contents as? [String: String])
  }

  private func arguments(_ value: String) -> [String] {
    value.matches(of: /%(?:\d+\$)?(?:@|lld)/).map { String($0.output) }
  }
}
