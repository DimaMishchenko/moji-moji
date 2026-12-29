import EmojiDictionary
import Foundation
import Testing

@Test func aCancelledLoadDoesNotPreventTheNextKaomojiLoad() async throws {
  let cancelled = Task {
    withUnsafeCurrentTask { $0?.cancel() }
    return try KaomojiDictionary()
  }
  await #expect(throws: CancellationError.self) { try await cancelled.value }
  let dictionary = try KaomojiDictionary()
  #expect(!dictionary.search("shrug").entries.isEmpty)
}

@Test func unscopedQueriesDistinguishCatalogNamesFromTextAndEmoticons() throws {
  let dictionary = try KaomojiDictionary()
  for query in [
    "ASCII", "  AsCiI  ", "ＡＳＣＩＩ", "ascii faces", "kaomoji", "text faces", "顔文字",
    "横向きの顔文字", "西式颜文字", "西式顏文字", "ASCİİ", "kaomoji ASCII", "text faces ASCII",
    "ASCII text face", "ASCII ASCII", "ASCII emoji de texto"
  ] {
    #expect(dictionary.unscopedQuery(query).isEmpty, "\(query)")
  }
  for (input, expected) in [
    ("ASCII dog", "dog"), ("smile ASCII", "smile"), ("ASCII :)", ":)"),
    ("XD kaomoji", "XD"), ("ASCII 🐶", "🐶"), ("顔文字😂", "😂"), ("猫颜文字", "猫"),
    ("kaomoji happy tears", "happy tears"), ("ASCII faces ( ͡° ͜ʖ ͡°)", "( ͡° ͜ʖ ͡°)"),
    ("caritas para copiar y pegar perro", "perro"), ("caritas para copiar y pegar 🐶", "🐶"),
    ("カオモジ猫", "猫"), ("猫文字臉", "猫"), ("🐶 emoticono", "🐶"), ("ASCII😂", "😂"),
    ("kaomoji ASCII :)", ":)"), ("ASCII :) kaomoji", ":)"),
    ("ASCII faces (  ͡°   ͜ʖ  ͡°)", "(  ͡°   ͜ʖ  ͡°)")
  ] {
    #expect(dictionary.unscopedQuery(input) == expected, "\(input)")
  }
  for query in [
    "aşçı", "asci", "aşçıları", "ASCIIfoo", ":)", "XD", "happy tears", "🤷", "スマイリー",
    "すまいりー", "émoticône", "emoticono", "表情符号", "klasyczna buźka", "gumawa ng text face"
  ] {
    #expect(dictionary.unscopedQuery(query) == query, "\(query)")
  }
}

@Test func filtersKeepTheMeaningAndCaseOfTheSubject() throws {
  for (locale, filter, phrase) in [
    ("en", "kaomoji", "face in hands"), ("en", "kaomoji", "face down"),
    ("en", "ASCII", "classic smiley"), ("de", "ASCII", "süßer Smiley"),
    ("en", "ASCII", "little halo smiley"), ("en", "ASCII", "screaming emoji"),
    ("en", "ASCII", "grumpy smiley"), ("en", "ASCII", "congratulations emoji"),
    ("en", "ASCII", "crying"), ("en", "ASCII", "sleep"), ("de", "ASCII", "cry"),
    ("en", "ASCII", "sleeping dog"), ("en", "ASCII art", "rose"), ("en", "kaomoji", "umbrella"),
    ("cs", "ASCII", "Smajlík v tmavých brýlích"), ("nl", "ASCII", "Gezicht verbergen"),
    ("pl", "ASCII", "Radosna buźka"), ("vi", "Mặt cười ASCII", "Mèo cười")
  ] {
    let dictionary = try KaomojiDictionary(locale: locale)
    let first = filter + " " + phrase
    let last = phrase + " " + filter
    #expect(dictionary.unscopedQuery(first) == phrase)
    #expect(dictionary.unscopedQuery(last) == phrase)
    let expected = dictionary.search(last, prefix: false).entries
    #expect(!expected.isEmpty)
    #expect(dictionary.search(first, prefix: false).entries == expected)
  }
  let german = try KaomojiDictionary(locale: "de")
  for marker in ["", "kaomoji ", "ASCII "] {
    for word in ["tot", "Tot", "TOT"] {
      let result = german.search(marker + word)
      #expect(result.entries.first?.meaning == "dead")
      #expect(result.isExplicit == !marker.isEmpty)
    }
    #expect(german.search(marker + "ToT").entries.first?.text == "ToT")
  }
}

@Test func languageAliasesUseTheCanonicalKaomojiCatalog() throws {
  for (tag, language) in [("tl-PH", "fil"), ("in-ID", "id"), ("zh_TW", "zh-Hant")] {
    let dictionary = try KaomojiDictionary(locale: tag)
    #expect(dictionary.locale == language)
  }
}

@Test func catalogFiltersPreserveRecognizedPhrasesAndComposeInBothOrders() throws {
  let dictionary = try KaomojiDictionary()
  for subject in [
    "smiley face", "face palm", "face in clouds", "face without mouth", "face with hearts"
  ] {
    for query in ["ASCII " + subject, subject + " ASCII", "kaomoji " + subject + " ASCII"] {
      #expect(dictionary.unscopedQuery(query) == subject, "\(query)")
      #expect(
        dictionary.search(query).entries == dictionary.search(subject + " ASCII").entries,
        "\(query)")
    }
  }
  for query in ["text smiley face", "Japanese smiley face"] {
    #expect(dictionary.unscopedQuery(query) == "smiley face", "\(query)")
  }
  for query in [
    "kaomoji ASCII dog", "dog ASCII kaomoji", "ASCII dog kaomoji", "ASCİİ dog", "ASCII\u{85}dog",
    "ASCII\u{FEFF}dog", "ASCII\u{200B}dog", "ASCII\u{202F}dog"
  ] {
    #expect(dictionary.unscopedQuery(query) == "dog", "\(query)")
    #expect(dictionary.search(query).entries == dictionary.search("ASCII dog").entries, "\(query)")
  }
  for query in [
    "kaomoji ASCII", "ASCII text face", "text faces ASCII", "ASCII ASCII", "ASCII emoji de texto"
  ] {
    let result = dictionary.search(query)
    #expect(result.isExplicit && !result.isCatalog)
    #expect(result.entries == dictionary.sections.last?.entries, "\(query)")
  }
}

@Test func embeddedCatalogWordsPreserveLiteralFacesAndExactLocalizedEmoji() throws {
  let dictionary = try KaomojiDictionary()
  for (input, expected) in [
    ("kaomoji-ASCII", ""), ("ASCII-dog", "dog"), ("dog–ASCII", "dog"),
    ("kaomoji ?", "?"), ("ASCII !", "!"), ("! ASCII", "!"), ("kaomoji /", "/"),
    ("kaomoji: 3", "3"), ("3 :kaomoji", "3"), ("kaomoji:3", ":3"), ("kaomoji :3", ":3"),
    ("kaomoji : 3", "3"), ("3 : kaomoji", "3"), ("kaomoji : ?", "?"), ("ASCII : !", "!"),
    ("ASCII-face palm", "face palm"), ("kaomoji: dog", "dog"), ("顔文字： 猫", "猫"),
    ("kaomoji: :dog:", ":dog:"), ("kaomoji :dog:", ":dog:"), ("kaomoji:D", ":D"),
    ("kaomoji: face palm", "face palm"), ("kaomoji: 😔", "😔"), ("kaomoji: ASCII", ""),
    ("kaomoji:dog", "dog"), ("顔文字：猫", "猫"), ("kaomoji.dog", "dog"), ("dog (ASCII)", "dog"),
    ("kaomoji:🐶", "🐶"), ("ASCII-🐶", "🐶"), ("kaomoji:dog:", ":dog:"), ("kaomoji::dog:", ":dog:"),
    ("世界表情符号日", "世界表情符号日"), ("kaomoji: 世界表情符號日", "世界表情符號日"),
    ("ASCII :-)", ":-)"), ("kaomoji -ㅅ-", "-ㅅ-"), ("表情符號", "表情符號"),
    ("ASCII emoticones y emociones", "emoticones y emociones"),
    ("gumawa ng text face kaomoji", "gumawa ng text face"), ("sad ASCII cat", "sad cat"),
    ("happy ascii dog", "happy dog"), ("bear emoticon face", "bear face")
  ] {
    #expect(dictionary.unscopedQuery(input) == expected, "\(input)")
    #expect(dictionary.search(input).isExplicit, "\(input)")
  }
  #expect(dictionary.search("happy ascii dog").entries.first?.text == "U^.^U")
  #expect(dictionary.search("hug with ascii heart").entries.first?.text == "(っ^_^)っ <3")
  #expect(dictionary.search("ASCII-dog").entries == dictionary.search("ASCII dog").entries)
  #expect(dictionary.search("kaomoji:🐶").entries == dictionary.search("kaomoji 🐶").entries)
  for entry in dictionary.entries {
    let query = "kaomoji:" + entry.text
    #expect(dictionary.unscopedQuery(query) == entry.text, "\(query)")
    #expect(dictionary.search(query).entries.first == entry, "\(query)")
  }
  for query in ["ASCIIfoo🙂", "kaomojiword🙂", "ASCIIfoo猫"] {
    #expect(dictionary.unscopedQuery(query) == query)
    #expect(!dictionary.search(query).isExplicit)
  }
}

@Test func kaomojiBrowseAndSearchPreserveTheExactText() throws {
  let dictionary = try KaomojiDictionary()
  let entries = dictionary.sections.flatMap(\.entries)
  #expect(entries.count >= 4000)
  #expect(entries.count == dictionary.entries.count)
  #expect(Set(entries.map(\.text)).count == entries.count)
  #expect(dictionary.sections.allSatisfy { !$0.title.isEmpty && !$0.entries.isEmpty })
  #expect(dictionary.sections.first?.entries.last?.isWide == true)
  let classics = [#"¯\_(ツ)_/¯"#, "ಠ_ಠ", "(⌐■_■)", "( ͡° ͜ʖ ͡°)", "(╯°□°）╯︵ ┻━┻"]
  #expect(dictionary.sections.first?.entries.map(\.text) == classics)
  #expect(dictionary.search("text faces").entries == entries)
  #expect(dictionary.search("kaomoji").isCatalog)
  #expect(dictionary.search("kaom").isCatalog)
  #expect(dictionary.search("kaomiji").isCatalog)
  #expect(dictionary.search("asci").entries == dictionary.sections.last?.entries)
  #expect(dictionary.search("ASCII").entries == dictionary.sections.last?.entries)
  #expect(dictionary.search("ascii smile").entries.first?.text == ":)")
  for face in entries {
    let literal = dictionary.search(face.text)
    #expect(literal.isExplicit)
    #expect(dictionary.lookup(face.text) == face)
    #expect(literal.entries.first?.text.utf8.elementsEqual(face.text.utf8) == true)
  }
  #expect(dictionary.lookup("not a face") == nil)
  for query in [
    "(╯°□°)╯︵ ┻━┻", "┻━", "table flip", "tabel flip", "table filp", "tabke flip", "ragequit"
  ] {
    #expect(dictionary.search(query).entries.first?.text == classics.last)
  }
}

@Test func kaomojiCapturesExpressionsWithoutChangingTheEmojiDictionary() throws {
  let faces = try KaomojiDictionary()
  let emoji = try EmojiDictionary()
  for (query, expected) in [
    ("idk", "shrug"), ("shurg", "shrug"), ("I DON'T KNOW", "shrug"),
    ("lenny face", "lenny"), ("look of disapproval", "judge"), ("deal with it", "cool"),
    ("happy tears", "moved"), ("smiling through tears", "bittersweet"),
    ("tears of rage", "angry-cry"), ("tears of laughter", "tears-of-laughter"),
    ("nervous laugh", "nervous-laugh"), ("pleading", "pleading"), ("grinning", "grin"),
    ("happy cat", "cat-happy"), ("sad cat", "cat-sad"), ("heart eyes cat", "cat-love"),
    ("shy fingers touching", "bashful"), ("sending you love", "sending-love"),
    ("too much going on", "overwhelmed"), ("smiling through the pain", "bittersweet"),
    ("have tears in my eyes", "teary"), ("let's goooo", "cheer"), ("lil penguin", "penguin"),
    ("sleepy cat", "cat-sleep"), ("眠そうな猫", "cat-sleep"), ("졸린 고양이", "cat-sleep"),
    ("put the table back", "restore"), ("顔文字 くま", "bear"), ("ちゃぶ台返し", "flip")
  ] {
    #expect(faces.search(query).entries.first?.meaning == expected, "\(query)")
  }
  for expression in [":D", "( ͡° ͜ʖ ͡°)", "(╯°□°）╯︵ ┻━┻"] {
    #expect(faces.search("text faces " + expression).entries.first?.text == expression)
    #expect(faces.search(expression + " kaomoji").entries.first?.text == expression)
  }
  #expect(faces.search("kaomoji 😂").entries == faces.search("😂").entries)
  #expect(faces.search("ASCII :(").entries.first?.text == ":(")
  #expect(faces.search("(つ\u{3099}").entries == faces.search("(づ").entries)
  #expect(faces.search("pissed off", includeSensitive: false).entries.isEmpty)
  #expect(emoji.search(":)").first?.emoji == "🙂")
  #expect(faces.search(":)").entries.first?.text == ":)")
  #expect(faces.search("shru", prefix: false).entries.isEmpty)
  #expect(faces.search("shru").entries.first?.meaning == "shrug")
  #expect(!faces.search("stfu").entries.isEmpty)
  #expect(faces.search("stfu", includeSensitive: false).entries.isEmpty)
  for query in [
    "", "\n", "👍🏾", "U+1F600", "☕☕", "green apple", "kitchen table", "tennis racket", "new york",
    "stf", "please stfu", "stfu!", "xqzzyy", "cactus", "cooking", "trash can",
    String(repeating: "a", count: 513)
  ] {
    #expect(faces.search(query).entries.isEmpty, "\(query)")
  }
}

@Test func kaomojiFiltersApplyToBothDirectAndRelatedMatches() throws {
  let dictionary = try KaomojiDictionary()
  let dogs = dictionary.search("ASCII dog").entries
  for marker in [
    "(ASCII)", "[ASCII]", "“ASCII”", "ASCII!", "ASCII art", "ASCII style faces",
    "Japanese ASCII art"
  ] {
    #expect(dictionary.search(marker).entries == dictionary.sections.last?.entries, "\(marker)")
    for query in [marker + " dog", "dog " + marker] {
      #expect(dictionary.unscopedQuery(query) == "dog", "\(query)")
      #expect(dictionary.search(query).entries == dogs, "\(query)")
    }
  }
  for query in ["ASCII smiley face", "text smiley face", "Japanese smiley face"] {
    #expect(dictionary.search(query).entries.first?.meaning == "smile")
  }
  for query in ["ASCII bear", "ʕ•ᴥ•ʔ ASCII", "ASCII dog", "ASCII table flip", "ASCII 😂"] {
    let result = dictionary.search(query)
    #expect(result.isExplicit && !result.entries.isEmpty)
    #expect(result.entries.allSatisfy { $0.text.utf8.allSatisfy { $0 < 128 } })
  }
  for query in ["ASCII ಠ_ಠ", "ASCII ┻━", "flipping someone off!", "[flipping someone off]"] {
    #expect(dictionary.search(query).entries.isEmpty)
  }
  #expect(!dictionary.search("flipping someone off").entries.isEmpty)
  #expect(
    dictionary.search("flipping someone off", prefix: false, includeSensitive: false).entries
      .isEmpty)
  #expect(!dictionary.search("old school bus").isExplicit)
}

@Test func conversationalSearchPreservesTheClosestExpression() throws {
  let dictionary = try KaomojiDictionary()
  #expect(dictionary.search("I am so sorry").entries.first?.meaning == "sorry")
  #expect(dictionary.search("I am so grateful").entries.first?.meaning == "thanks")
  #expect(dictionary.search("I am all peopled out").entries.first?.meaning == "exhausted")
  #expect(dictionary.search("I cannot argue without crying").entries.first?.meaning == "angry-cry")
  #expect(dictionary.search("I am not happy").entries.first?.meaning == "sad")
  #expect(dictionary.search("My face when I’m so scared").entries.first?.meaning == "scared")
  let chinese = try KaomojiDictionary(locale: "zh")
  #expect(chinese.search("我真的好想你").entries.first?.meaning == "miss-you")
}

@Test func everyKaomojiLabelFindsItsOwnLocalizedMeaning() throws {
  let english = try KaomojiDictionary()
  for tag in EmojiDictionary.availableLanguages + ["zh-Hant"] {
    let dictionary = try KaomojiDictionary(locale: tag)
    #expect(dictionary.locale == tag)
    #expect(dictionary.sections.map(\.id) == english.sections.map(\.id))
    #expect(dictionary.entries.map(\.text) == english.entries.map(\.text))
    var seen = Set<String>()
    for entry in dictionary.entries where seen.insert(entry.meaning).inserted {
      let found = dictionary.search(entry.name).entries.first
      #expect(found?.meaning == entry.meaning, "\(tag) \(entry.name)")
    }
    #expect(seen.count > 200)
    let all = try #require(dictionary.sections.first)
    let ascii = try #require(dictionary.sections.last)
    #expect(dictionary.search(all.title).isCatalog)
    #expect(dictionary.search(ascii.title).entries == ascii.entries)
  }
  #expect(try KaomojiDictionary(locale: "zh_TW").locale == "zh-Hant")
  #expect(try KaomojiDictionary(locale: "nl").search("beer").entries.first?.meaning == "bear")
  #expect(try KaomojiDictionary(locale: "tr").search("posta kodu").entries.isEmpty)
  #expect(english.search("beer").entries.allSatisfy { $0.meaning != "bear" })
  #expect(throws: EmojiDictionaryError.self) { try KaomojiDictionary(locale: "zz") }
}
