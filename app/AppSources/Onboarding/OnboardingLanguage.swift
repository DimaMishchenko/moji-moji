import EmojiDictionary
import Foundation

nonisolated struct OnboardingSearchExample: ExpressibleByStringLiteral, Equatable {
  let term: String
  let opening: String?

  var remainder: String {
    guard let opening else { return term }
    if term.hasSuffix(opening) { return String(term.dropLast(opening.count)) }
    return String(term.unicodeScalars.dropFirst(opening.unicodeScalars.count))
  }

  init(stringLiteral term: String) {
    self.term = term
    opening = nil
  }

  init(_ term: String, from opening: String) {
    self.term = term
    self.opening = opening
  }
}

struct OnboardingLanguage: Identifiable, Equatable {
  let id: String
  let profile: String
  let name: String
  let flag: String

  static var all: [Self] { makeCatalog(SearchLanguages.preferred) }

  static func makeCatalog(_ preferences: [String]) -> [Self] {
    var seen = Set<String>()
    let locales = SearchLanguages.resolve(preferences + labels.map(\.id))
    return locales.compactMap { identifier in
      let locale = Locale.Components(identifier: identifier).languageComponents
      guard let id = locale.languageCode?.identifier,
        let base = labels.first(where: { $0.id == id })
      else { return nil }
      let traditional = id == "zh" && locale.script?.identifier == "Hant"
      let baseProfile = traditional ? "zh-Hant" : id
      let territory = baseProfile + "-" + (locale.region?.identifier ?? "")
      let profile = exampleProfile(territory, base: baseProfile)
      let local = regionalFlags[territory] ?? regionalFlags[profile] ?? base.flag
      let conflicts = seen.contains(local) || labels.contains { $0.id != id && $0.flag == local }
      let flag = conflicts ? base.flag : local
      seen.insert(flag)
      return Self(id: id, profile: profile, name: traditional ? "繁體中文" : base.name, flag: flag)
    }
  }

  private static func exampleProfile(_ territory: String, base: String) -> String {
    switch territory {
    case "en-GB", "en-IN", "en-AU", "de-CH", "es-MX", "fr-CA", "pt-PT", "zh-Hant-HK":
      territory
    case "es-419", "es-AR", "es-BO", "es-CL", "es-CO", "es-CR", "es-CU", "es-DO", "es-EC",
      "es-GT", "es-HN", "es-NI", "es-PA", "es-PE", "es-PR", "es-PY", "es-SV", "es-UY", "es-VE":
      "es-419"
    default:
      base
    }
  }

  private static let labels: [(id: String, name: String, flag: String)] = [
    ("en", "English", "🇺🇸"),
    ("es", "Español", "🇪🇸"),
    ("ja", "日本語", "🇯🇵"),
    ("fr", "Français", "🇫🇷"),
    ("de", "Deutsch", "🇩🇪"),
    ("pt", "Português", "🇧🇷"),
    ("zh", "中文", "🇨🇳"),
    ("it", "Italiano", "🇮🇹"),
    ("ko", "한국어", "🇰🇷"),
    ("hi", "हिन्दी", "🇮🇳"),
    ("uk", "Українська", "🇺🇦"),
    ("pl", "Polski", "🇵🇱"),
    ("ru", "Русский", "🇷🇺"),
    ("tr", "Türkçe", "🇹🇷"),
    ("ar", "العربية", "🇪🇬"),
    ("nl", "Nederlands", "🇳🇱"),
    ("id", "Bahasa Indonesia", "🇮🇩"),
    ("cs", "Čeština", "🇨🇿"),
    ("fil", "Filipino", "🇵🇭"),
    ("th", "ไทย", "🇹🇭"),
    ("bn", "বাংলা", "🇧🇩"),
    ("vi", "Tiếng Việt", "🇻🇳")
  ]

  private static let regionalFlags = [
    "en-GB": "🇬🇧",
    "en-AU": "🇦🇺",
    "en-CA": "🇨🇦",
    "en-NZ": "🇳🇿",
    "en-IE": "🇮🇪",
    "es-MX": "🇲🇽",
    "es-AR": "🇦🇷",
    "es-CO": "🇨🇴",
    "es-CL": "🇨🇱",
    "es-PE": "🇵🇪",
    "fr-CA": "🇨🇦",
    "de-CH": "🇨🇭",
    "de-AT": "🇦🇹",
    "pt-PT": "🇵🇹",
    "zh-Hant": "🇹🇼",
    "zh-Hant-HK": "🇭🇰",
    "zh-Hant-MO": "🇲🇴",
    "ar-SA": "🇸🇦",
    "ar-AE": "🇦🇪",
    "ar-LB": "🇱🇧",
    "nl-BE": "🇧🇪"
  ]

  static func results(
    for queries: [String], using store: EmojiSearchStore
  ) async -> [String: [String]] {
    var results: [String: [String]] = [:]
    for query in queries {
      await store.prepareResults(for: query, includeSensitive: false)
      guard !Task.isCancelled else { return [:] }
      let matches = store.results(for: query, includeSensitive: false).matches
      results[query] = matches.lazy.filter { !$0.isSymbol }.prefix(3).map(\.emoji)
    }
    return results
  }

  var welcome: [OnboardingSearchExample] {
    switch profile {
    case "ru":
      [
        "привет", "кот", "пальчики оближешь", .init("морские животные", from: "животные"),
        "я в домике"
      ]
    case "uk":
      ["привіт", "кіт", "пальчики оближеш", .init("летючі комахи", from: "комахи"), "я не вивожу"]
    case "es":
      [
        "hola", "gatito", .init("llueve a cántaros", from: "llueve"), "cosas que vuelan",
        "tierra trágame"
      ]
    case "ja":
      ["こんにちは", "猫", "頑張って", .init("飛ぶもの", from: "飛ぶ"), "詰んだ"]
    case "fr", "fr-CA":
      [
        "bonjour", "chaton", .init("coup de foudre", from: "foudre"), "choses qui volent",
        "la flemme"
      ]
    case "de":
      [
        "hallo", "Katze", .init("Glück gehabt", from: "Glück"), "Dinge, die fliegen",
        .init("peinliche Stille", from: "Stille")
      ]
    case "ar":
      ["مرحبا", "قطة", "بالتوفيق", .init("فواكه حمراء", from: "فواكه"), "مت من الضحك"]
    case "bn":
      ["হ্যালো", "বিড়াল", "শুভ জন্মদিন", .init("শীতের পোশাক", from: "শীত"), "হেসে শেষ"]
    case "cs":
      ["ahoj", "kočka", "hodně štěstí", .init("létající hmyz", from: "hmyz"), "to je trapas"]
    case "nl":
      ["hoi", "kat", "gefeliciteerd", .init("winterkleding", from: "winter"), "ik ga stuk"]
    case "zh":
      ["你好", "猫", "生日快乐", .init("会飞的动物", from: "动物"), .init("吃瓜", from: "瓜")]
    case "fil":
      ["kumusta", "pusa", "mahal kita", .init("hayop sa dagat", from: "hayop"), "charot"]
    case "hi":
      ["हैलो", "बिल्ली", "शाबाश", .init("सर्दियों के कपड़े", from: "सर्दियों"), "अरे यार"]
    case "ko":
      ["안녕", "고양이", .init("축하해", from: "축하"), "날아다니는 동물", "이불킥"]
    case "pt":
      ["olá", "gatos", .init("meus parabéns", from: "parabéns"), "coisas que voam", "que mico"]
    case "it":
      ["ciao", "gatto", .init("in bocca al lupo", from: "lupo"), "cose che volano", "mamma mia"]
    case "id":
      ["halo", "kucing", "selamat malam", .init("buah merah", from: "buah"), "wkwk"]
    case "pl":
      ["cześć", "kotek", "trzymam kciuki", .init("czerwone owoce", from: "czerwone"), "ale wstyd"]
    case "th":
      ["สวัสดี", "แมว", "คิดถึง", .init("ผลไม้สีแดง", from: "ผลไม้"), "555"]
    case "tr":
      ["merhaba", "kedi", "tebrikler", .init("kırmızı meyveler", from: "kırmızı"), "koptum"]
    case "vi":
      ["xin chào", "mèo", "cảm ơn", .init("trái cây màu đỏ", from: "trái cây"), "hóng drama"]
    case "de-CH":
      [
        "hallo", "Katze", .init("Glück gehabt", from: "Glück"), "Dinge, die fliegen",
        "peinliche Stille"
      ]
    case "es-MX":
      ["hola", "gatito", "mil gracias", "cosas que vuelan", .init("qué oso", from: "oso")]
    case "es-419":
      [
        "hola", "gatito", .init("mil gracias", from: "gracias"), "cosas que vuelan",
        "me dejó en visto"
      ]
    case "pt-PT":
      ["olá", "gatos", .init("meus parabéns", from: "parabéns"), "coisas que voam", "morri de rir"]
    case "zh-Hant", "zh-Hant-HK":
      ["您好", "貓", "生日快樂", .init("會飛的動物", from: "動物"), .init("吃瓜", from: "瓜")]
    default:
      [
        "hello", "cat", .init("chef’s kiss", from: "chef"), "things that fly",
        .init("wrong group chat", from: "group chat")
      ]
    }
  }

  var cards: [String] {
    switch profile {
    case "ru": ["ни пуха ни пера", "чай с лимоном", "зажигаем"]
    case "uk": ["смачного", "бажаю удачі", "на добраніч"]
    case "es": ["qué calor", "buenos días", "tengo sueño"]
    case "ja": ["夏祭り", "初日の出", "お花見"]
    case "fr": ["à table", "félicitations", "j’ai froid"]
    case "de": ["Fernweh", "Guten Morgen", "gute Nacht"]
    case "ar": ["صباح الخير", "شكرا", "أحلام سعيدة"]
    case "bn": ["ভালোবাসা", "শুভ রাত্রি", "শুভ সকাল"]
    case "cs": ["hodně štěstí", "jaro", "dobrou noc"]
    case "nl": ["fijne vakantie", "goedemorgen", "welterusten"]
    case "zh": ["好饿", "太热了", "晚安"]
    case "fil": ["kilig", "magandang gabi", "maraming salamat"]
    case "hi": ["चाय", "बहुत गर्मी है", "बारिश"]
    case "ko": ["화이팅", "잘 자", "여름 휴가"]
    case "pt": ["saudades", "obrigado", "bom dia"]
    case "it": ["grazie mille", "estate", "buonanotte"]
    case "id": ["semangat", "terima kasih", "lapar"]
    case "pl": ["dobranoc", "powodzenia", "tęcza"]
    case "th": ["สู้ๆ", "ฝันดี", "เที่ยวทะเล"]
    case "tr": ["kolay gelsin", "tebrikler", "özledim"]
    case "vi": ["cố lên", "ngủ ngon", "nóng quá"]
    case "de-CH": ["Znüni", "Schoggi", "Wandern"]
    case "en-GB": ["fancy a cuppa", "bank holiday", "fingers crossed"]
    case "en-IN": ["chai time", "diwali", "wish me luck"]
    case "en-AU": ["brekkie", "sunnies", "beach day"]
    case "es-MX": ["qué chido", "órale", "qué calor"]
    case "es-419": ["chévere", "feliz cumple", "qué calor"]
    case "fr-CA": ["bonne fête", "poutine", "à table"]
    case "pt-PT": ["pequeno-almoço", "autocarro", "férias"]
    case "zh-Hant": ["好餓", "恭喜", "晚安"]
    case "zh-Hant-HK": ["飲茶", "好味", "晚安"]
    default: ["movie night", "wish me luck", "mind blown"]
    }
  }
}

struct OnboardingLanguageGallery {
  private(set) var languages: [OnboardingLanguage]
  private var indices: [String: Int] = [:]

  init(_ languages: [OnboardingLanguage] = OnboardingLanguage.all) {
    self.languages = languages
    if languages.count > 1, languages[0].id != "en" {
      self.languages.swapAt(0, 1)
    }
  }

  var featured: Range<Int> { languages.indices.prefix(3) }

  var rows: [Range<Int>] {
    let remaining = languages.indices.dropFirst(3)
    let split = (remaining.count + 1) / 2
    return [remaining.prefix(split), remaining.dropFirst(split)].filter { !$0.isEmpty }
  }

  func example(at position: Int) -> String {
    let language = languages[position]
    return language.cards[indices[language.id, default: 0]]
  }

  mutating func select(_ position: Int) {
    guard languages.count > 1, languages.indices.contains(position) else { return }
    if position == 1 {
      let language = languages[position]
      indices[language.id] = (indices[language.id, default: 0] + 1) % language.cards.count
    } else {
      languages.swapAt(1, position)
    }
  }
}
