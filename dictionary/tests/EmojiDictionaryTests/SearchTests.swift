import EmojiDictionary
import EmojiDictionaryDescriptions
import Foundation
import Testing

@Test func nativeResources() throws {
  struct Release: Decodable {
    let emoji: String
    let entries: Int
    let bases: Int
  }
  let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  let manifest = source.appendingPathComponent("../../data/releases.json")
  let release = try JSONDecoder().decode(Release.self, from: Data(contentsOf: manifest))
  let languages = [
    "ar", "bn", "cs", "de", "en", "es", "fil", "fr", "hi", "id", "it",
    "ja", "ko", "nl", "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh"
  ]
  #expect(EmojiDictionary.availableLanguages == languages)
  for tag in languages {
    let dictionary = try EmojiDictionary(locale: tag)
    #expect(dictionary.count == release.entries)
    let entries = dictionary.entries
    #expect(entries.count == dictionary.count)
    #expect(entries.first?.emoji == "😀")
    #expect(entries.filter { $0.emoji == $0.base }.count == release.bases)
    #expect(entries.allSatisfy { dictionary.lookup($0.emoji) == $0 })
    #expect(dictionary.unicodeVersion == release.emoji)
    #expect(dictionary.locale == tag)
    let otter = try #require(dictionary.lookup("🦦"))
    #expect(dictionary.search(otter.name).first?.emoji == "🦦")
    #expect(dictionary.search(":folded_hands").first?.emoji == "🙏")
    let descriptions = try dictionary.loadDescriptions()
    let record = try #require(try descriptions.describe("👋🏾"))
    #expect(record.entry.base == "👋")
    #expect(record.entry.emoji == "👋🏾")
    #expect(record.terms["name"]?.first == dictionary.lookup("👋")?.name)
    #expect(record.note?.isEmpty == false)
    #expect(try descriptions.describe("ab") == nil)
  }
}

@Test func requestedVariantsBelongToTheirCatalogFamily() throws {
  let dictionary = try EmojiDictionary()
  #expect(dictionary.variant("👋", tone: "🏾") == dictionary.lookup("👋🏾"))
  #expect(dictionary.variant("👍🏿", tone: "🏻")?.emoji == "👍🏻")
  #expect(dictionary.variant("🤝", tone: "🏻🏿")?.emoji == "🫱🏻‍🫲🏿")
  #expect(dictionary.variant("🤝", tone: "🏽🏽")?.emoji == "🤝🏽")
  #expect(dictionary.variant("☕", tone: "🏿") == nil)
  #expect(dictionary.variant("👍", tone: "🏿🏾") == nil)
  #expect(dictionary.variant("👋", tone: "abc") == nil)
  #expect(dictionary.variant("👋", tone: "") == nil)
}

@Test func autocomplete() throws {
  let dictionary = try EmojiDictionary()
  let results: [EmojiSearchResult] = dictionary.search("hear")
  #expect(results.first?.emoji == "👂")
  #expect(results.contains { $0.emoji == "❤️" && $0.via == "prefix" })
  for word in ["he", "hea", "hear", "heart"] {
    #expect(dictionary.search(word).contains { $0.emoji == "❤️" })
  }
  let exact = EmojiSearchOptions(prefix: false, fuzzy: false)
  #expect(!dictionary.search("hear", options: exact).contains { $0.emoji == "❤️" })
  #expect(dictionary.search("cof").first?.emoji == "☕")
  #expect(dictionary.search("cool").first?.emoji == "😎")
  #expect(dictionary.search("COOL").first?.emoji == "🆒")
  #expect(dictionary.search("good work").contains { $0.emoji == "👏" })
  #expect(dictionary.search("no signal").contains { $0.emoji == "📵" })
  #expect(dictionary.search("cofee").first?.via == "correction")
  #expect(!dictionary.search("cofee", options: exact).contains { $0.via == "correction" })
  #expect(dictionary.search("hand covering mouth").map(\.emoji).prefix(2) == ["🤭", "🫢"])
}

@Test func standaloneWordForms() throws {
  let exact = EmojiSearchOptions(prefix: false, fuzzy: false)
  for (locale, term, expected) in [
    ("ru", "свечи", "🕯️"), ("uk", "олівці", "✏️"), ("ar", "طبول", "🥁"),
    ("de", "zwinkert", "😉"), ("fr", "sourit", "😊"), ("pl", "świeczki", "🕯️")
  ] {
    let dictionary = try EmojiDictionary(locale: locale)
    #expect(dictionary.search(term, options: exact).contains { $0.emoji == expected })
  }
  let french = try EmojiDictionary(locale: "fr")
  #expect(!french.search("je vais au marché aux poissons").contains { $0.emoji == "🍐" })
}

@Test func shortReactionAndCompletion() throws {
  let dictionary = try EmojiDictionary(locale: "ru")
  let reaction = dictionary.search("фу").map(\.emoji)
  #expect(reaction.first == "😝")
  #expect(!reaction.contains("⚽") && !reaction.contains("💷"))
  #expect(dictionary.search("фут").first?.emoji == "⚽")
  #expect(dictionary.search("фун").first?.emoji == "💷")
  #expect(dictionary.search("пинг").contains { $0.emoji == "🐧" })
}

@Test func inflectedFallback() throws {
  let english = try EmojiDictionary(fallbacks: ["ru", "es"])
  let literal = EmojiSearchOptions(prefix: false, fuzzy: false)
  for word in ["котом", "котиками", "котё"] {
    let hit = try #require(english.search(word, options: literal).first)
    #expect(hit.emoji == "🐱")
    #expect(hit.matchedLocale == "ru")
    #expect(hit.name == english.lookup(hit.emoji)?.name)
  }
  #expect(english.search("pajaritos").first?.emoji == "🐦")
  let russian = try EmojiDictionary(locale: "ru", fallbacks: ["en"])
  #expect(russian.search("swam").first?.emoji == "🏊")
}

@Test func bilingualSearch() throws {
  let dictionary = try EmojiDictionary(locale: "en-US", fallbacks: ["en", "ru", "ru", "es", "de"])
  #expect(dictionary.languages == ["en", "ru", "es", "de"])
  let penguin = try #require(dictionary.search("пинг").first { $0.emoji == "🐧" })
  #expect(penguin.matchedLocale == "ru")
  #expect(penguin.name == "penguin")
  #expect(dictionary.search("gift").first?.emoji == "🎁")
  #expect(dictionary.search("gift", options: .init(limit: 1)).map(\.emoji) == ["🎁"])
  #expect(dictionary.search("feliz navid").first?.emoji == "🎄")
  #expect(dictionary.search("pulgar hacia arriba: tono de piel oscuro").first?.emoji == "👍🏿")
  let spanish = try EmojiDictionary(locale: "es", fallbacks: ["pt"])
  #expect(spanish.search("no").first?.emoji == "👎")
  let french = try EmojiDictionary(locale: "fr")
  #expect(french.search("je fais la queue").first?.emoji == "🧍")
}

@Test func regionalDescriptions() throws {
  let british = try EmojiDictionary(locale: "en_GB")
  let sweet = try #require(british.lookup("🍬"))
  #expect(sweet.name == "sweet")
  let detail = try #require(try british.loadDescriptions().describe(sweet.emoji))
  #expect(detail.terms["name"] == ["sweet"])
  #expect(detail.terms["regionName"]?.contains("candy") == true)
  let traditional = try EmojiDictionary(locale: "zh-HK")
  #expect(traditional.locale == "zh-Hant-HK")
  #expect(try traditional.loadDescriptions().describe("😀")?.noteLocale == "zh-Hant-HK")
  #expect(traditional.search("點贊").first?.emoji == "👍")
}

@Test func literalCodesAndTones() throws {
  let dictionary = try EmojiDictionary()
  #expect(dictionary.search(":+1").first?.emoji == "👍")
  #expect(dictionary.search(":-1").first?.emoji == "👎")
  #expect(dictionary.search("：ｃａｔ：").first?.emoji == "🐱")
  #expect(dictionary.search(":flag_de").first?.emoji == "🇩🇪")
  #expect(dictionary.search(":o").map(\.emoji) == ["😮", "⭕"])
  #expect(dictionary.search(":o:").map(\.emoji) == ["⭕"])
  #expect(dictionary.search(":thumbsup::skin-tone-4:").first?.emoji == "👍🏽")
  #expect(dictionary.search(":+1", options: .init(tone: "🏿")).first?.emoji == "👍🏿")
  #expect(dictionary.search(":thumbsup:🏾", options: .init(tone: "🏻")).first?.emoji == "👍🏾")
  #expect(dictionary.search(":fly:", options: .init(maxVersion: 11)).isEmpty)
  #expect(dictionary.search(":fly", options: .init(maxVersion: 11)).contains { $0.emoji == "🥏" })
  #expect(dictionary.search(":coff", options: .init(prefix: false)).isEmpty)
  for input in [":+1::skin-tone-7:", ":thumbsup::", ":caat:", "::1", ":cat::skin-tone-2:"] {
    #expect(dictionary.search(input).isEmpty)
  }
  #expect(dictionary.lookup("👍🏿")?.base == "👍")
  #expect(dictionary.variants("👋🏾").count == 6)
  #expect(dictionary.search("U+1f469 U+200D U+1F4BB").first?.emoji == "👩‍💻")
  #expect(dictionary.search("🤝", options: .init(tone: "🏻🏽")).first?.emoji == "🤝")
  #expect(dictionary.search("handshake", options: .init(tone: "🏿🏻")).first?.emoji == "🫱🏿‍🫲🏻")
}

@Test func exactSensitiveVocabulary() throws {
  let english = try EmojiDictionary(fallbacks: ["ru", "es"])
  let disabled = EmojiSearchOptions(includeSensitive: false)
  #expect(english.search("horny").contains { $0.emoji == "🥵" && $0.kind == "sensitive" })
  #expect(english.search("horny", options: disabled).isEmpty)
  #expect(english.search("секстинг").contains { $0.emoji == "💬" })
  #expect(english.search("sexo casual").first?.kind == "sensitive")
  #expect(english.search("член команды").first?.emoji == "👥")
  #expect(english.search("член", options: disabled).isEmpty)
  #expect(english.search("cock", options: disabled).first?.emoji == "🐓")
  #expect(english.search("eggplant", options: disabled).first?.emoji == "🍆")
  for query in ["horn", "hornny", "sexti", "s e x", "hookup!", "чле", "секстин"] {
    #expect(!english.search(query).contains { $0.kind == "sensitive" })
  }
  let indonesian = try EmojiDictionary(locale: "id", fallbacks: ["en"])
  for input in ["cu", "cum", "cumi"] {
    #expect(indonesian.search(input).first?.emoji == "🦑")
  }
}

@Test func inputValidation() throws {
  for tag in ["", "eng-US", "../en", "en/ru", "en--UK", "xx"] {
    #expect(throws: EmojiDictionaryError.unsupportedLocale(tag)) {
      try EmojiDictionary(locale: tag)
    }
  }
  let dictionary = try EmojiDictionary(fallbacks: ["fr"])
  #expect(dictionary.search(String(repeating: "a", count: 513)).isEmpty)
  #expect(dictionary.search("   ").isEmpty)
  #expect(dictionary.search("👍", options: .init(limit: 0)).isEmpty)
  #expect(dictionary.search("bright", options: .init(maxVersion: .nan)).isEmpty)
  #expect(dictionary.search("🫌", options: .init(maxVersion: 17)).isEmpty)
  #expect(dictionary.search("thumb", options: .init(tone: "brown")).isEmpty)
}

@Test func concurrentSearchKeepsMatchingEvidenceStable() async throws {
  let dictionary = try EmojiDictionary(locale: "zh")
  let query = "向右的男性轮椅使用"
  let expected = dictionary.search(query)
  #expect(expected.contains { $0.emoji == "👨‍🦽‍➡️" })
  #expect(!expected.contains { $0.match.contains("女性") })
  await withTaskGroup(of: [EmojiSearchResult].self) { group in
    for _ in 0..<32 { group.addTask { dictionary.search(query) } }
    for await results in group { #expect(results == expected) }
  }
}

@Test func automaticLanguageSelection() throws {
  let index = try EmojiLanguageIndex(preferred: ["xx", "en-GB", "en-US", "ru"])
  #expect(index.languages.count == EmojiDictionary.availableLanguages.count)
  #expect(index.languages.prefix(2) == ["en-GB", "ru"])
  #expect(index.candidates(for: "chat") == ["en-GB", "fr"])
  #expect(index.candidates(for: "серд").first == "ru")
  #expect(index.candidates(for: "бджола").first == "uk")
  #expect(index.candidates(for: "강아지") == ["ko"])
  #expect(index.candidates(for: "おにぎり") == ["ja"])
  #expect(index.candidates(for: "Glück").first == "de")
  #expect(index.candidates(for: "клубинка").first == "ru")
  #expect(index.candidates(for: ":flag_jp:").isEmpty)
  #expect(index.candidates(for: "🤦🏻‍♀️").isEmpty)
  #expect(index.candidates(for: String(repeating: "a", count: 513)).isEmpty)
  #expect(index.candidates(for: "kura-kura").first == "id")
  #expect(index.candidates(for: "hors-bord").first == "fr")
  #expect(index.candidates(for: "che caldo").first == "it")
  #expect(index.candidates(for: "držím palce").first == "cs")
  #expect(index.candidates(for: "bom dia").first == "pt")
  #expect(index.candidates(for: "salamat").first == "fil")
  #expect(index.candidates(for: "fuj").contains("cs"))
  let cyrillic = try EmojiLanguageIndex(preferred: ["ru-RU"])
  #expect(cyrillic.candidates(for: "кофе").first == "ru-RU")
  for query in ["red", "coff", "cofee", "hea", "heart"] {
    #expect(cyrillic.candidates(for: query).first == "en", "\(query)")
  }
  let french = try EmojiLanguageIndex(preferred: ["fr-CA"])
  #expect(french.candidates(for: "chat").first == "fr-CA")
  #expect(french.candidates(for: "coff") == ["fr-CA", "en"])
  #expect(french.candidates(for: "cofee").first == "en")
  #expect(french.candidates(for: "coffee").first == "en")
}
