import Foundation

func numberForms(_ word: String, _ locale: String) -> [String] {
  guard word.utf16.count >= 4 else { return [] }
  switch locale {
  case "en" where word.hasSuffix("s"):
    guard !["ss", "us", "is"].contains(where: word.hasSuffix) else { return [] }
    var forms = [String(word.dropLast())]
    if word.hasSuffix("ies") { forms.append(word.dropLast(3) + "y") }
    if ["ses", "xes", "zes", "ches", "shes"].contains(where: word.hasSuffix) {
      forms.append(String(word.dropLast(2)))
    }
    return forms
  case "es" where word.hasSuffix("s"):
    let stem = String(word.dropLast())
    if word.hasSuffix("ces") { return [word.dropLast(3) + "z", stem] }
    if word.hasSuffix("es") { return [String(word.dropLast(2)), stem] }
    return [stem]
  case "pt" where word.hasSuffix("s"):
    if ["oes", "aes", "aos"].contains(where: word.hasSuffix) { return [word.dropLast(3) + "ao"] }
    if word.hasSuffix("res") || word.hasSuffix("zes") { return [String(word.dropLast(2))] }
    if word.hasSuffix("ais") { return [word.dropLast(3) + "al", String(word.dropLast())] }
    return [String(word.dropLast())]
  case "it" where word.hasSuffix("i") || word.hasSuffix("e"):
    let stem = String(word.dropLast())
    let masculine = word.hasSuffix("i")
    var forms = masculine ? [stem + "o", stem + "e"] : [stem + "a"]
    if stem.hasSuffix("ch") || stem.hasSuffix("gh") {
      forms.append(stem.dropLast() + (masculine ? "o" : "a"))
    }
    if stem.hasSuffix("c") || stem.hasSuffix("g") {
      forms.append(stem + (masculine ? "io" : "ia"))
    }
    return forms
  case "fr" where word.hasSuffix("x") || word.hasSuffix("s"):
    if word.hasSuffix("aux") { return [word.dropLast(3) + "al", String(word.dropLast())] }
    return [String(word.dropLast())]
  default:
    return []
  }
}

private struct Inflection: Sendable {
  let ending: NSRegularExpression
  let replacements: [String]
  let minimum: Int
  let standaloneOnly: Bool

  init(_ pattern: String, _ replacements: String..., minimum: Int = 0, standaloneOnly: Bool = false)
  {
    ending = regex("(?:" + pattern + ")$")
    self.replacements = replacements
    self.minimum = minimum
    self.standaloneOnly = standaloneOnly
  }
}

private let eastSlavicNouns = [
  Inflection("к(?:и|ам|ами|ах|ів|ов)", "ок", standaloneOnly: true),
  Inflection("(?:очк|ечк|оньк|еньк)[ауыеіи]", "ок", "ка", "я", "о"),
  Inflection("(?:ик|ік)(?:а|у|ом|и|ов|ів)?", "", "а")
]

private let inflections: [String: [Inflection]] = [
  "en": [
    Inflection("ied", "y"), Inflection("ying", "ie"), Inflection("ier|iest|ily", "y", minimum: 5)
  ],
  "es": [
    Inflection("(?:isit|it|ill|az|isim)[ao]s?", "o", "a", ""),
    Inflection("(?:ec|c)(?:it|ill)[ao]s?", "", "e", "o", "a"),
    Inflection("adas?|ados?", "ado", "ada", "ar"),
    Inflection("idas?|idos?", "ido", "ida", "ir", "er"),
    Inflection("ando", "ar"),
    Inflection("iendo", "er", "ir"),
    Inflection("as?", "o", minimum: 5)
  ],
  "pt": [
    Inflection("(?:zinh|inh|issim)[ao]s?", "", "o", "a"),
    Inflection("ando", "ar"),
    Inflection("endo", "er"),
    Inflection("indo", "ir"),
    Inflection("as?", "o", minimum: 5)
  ],
  "fr": [
    Inflection("euses?", "eux"),
    Inflection("ives?", "if"),
    Inflection("ees?", "e", "er"),
    Inflection("es?", ""),
    Inflection("ant|ent|ez|ons", "er"),
    Inflection("is|it", "ir", "ire", minimum: 5, standaloneOnly: true)
  ],
  "de": [
    Inflection("en|ern|er|es|em", "", "e"),
    Inflection("s|n|e", ""),
    Inflection("chen|lein", "", "e"),
    Inflection("est|st|t", "en"),
    Inflection("(?<=er|el)(?:st|t|te|ten|test|tet)", "n", standaloneOnly: true),
    Inflection("ende[nrsm]?", "en")
  ],
  "it": [
    Inflection("(?:in|ett|issim)[aoie]", "o", "a", "e"),
    Inflection("ando", "are"),
    Inflection("endo", "ere", "ire")
  ],
  "nl": [
    Inflection("en|s", ""),
    Inflection("(?:etje|tje|pje|je|ie)s?", ""),
    Inflection("zen", "s"),
    Inflection("ven", "f")
  ],
  "pl": [
    Inflection("ami|ach|ow|em|ie|om|ej|ym|ych|ego", "", "a", "y", "o"),
    Inflection("[aeiouy]", "", "a", "o", "e", "y"),
    Inflection("ka|ki|ku|kiem", "ek"),
    Inflection("czk(?:a|i|e|ami|ach)", "ca", standaloneOnly: true),
    Inflection("ow(?:a|y|e|ie|om|ami|ach)", "owka"),
    Inflection("cy|ce|ca", "cy", "ca", "ce"),
    Inflection("uje|ujesz|uja", "owac")
  ],
  "tr": [
    Inflection(
      "(?:lar|ler)(?:[iea]|im(?:iz)?(?:i|a|e|de|da|den|dan)?|in(?:iz|i|a|e)?|den|dan|de|da|iyle|iyla|le|la)?",
      ""),
    Inflection(
      "dan|den|tan|ten|yi|yu|ya|ye|im|um|nin|nun|in|un|li|lu|si|su|de|da|te|ta|yle|yla|le|la", ""),
    Inflection("ci(?:k(?:lar|ler)?|g[iuea]|[kgt]en)", "", "k"),
    Inflection("cu(?:k(?:lar|ler)?|g[iuea])", "", "k"),
    Inflection("[iuea]", ""),
    Inflection("g[iuea]", "k"),
    Inflection("b[iuea]", "p"),
    Inflection("d[iuea]", "t")
  ],
  "ko": [
    Inflection(
      "에게서|에게|으로|에서|까지|처럼|하고|이랑|랑|에는|이에요|예요|입니다|이야|이다|들을|들이|들|은|는|이|가|을|를|에|로|만|와|과|도|의|요",
      ""
    ),
    Inflection("하고|해요|했어|했어요|해|하다|한|하는", "하다", ""),
    Inflection("아요|어요|다|네요|지만", "다", "")
  ],
  "fil": [Inflection("han|an|in|hin|ng", "")],
  "ru": [
    Inflection("ами|ями|ах|ях|ов|ей|ом|ем|ой|ою|ью|ам|ям|ев|ею", "", "а", "я", "ь", "о", "е"),
    Inflection("ыми|ими|ого|его|ому|ему|ую|ая|ые|ое|ых|ым|ой", "ый", "ий", "ой"),
    Inflection("ую|яя|ие|ее|их|им", "ий", "ый"),
    Inflection("[уыиаяею]", "", "а", "о", "я", "ь", "й"),
    Inflection("ешь|ете|ем|ют|ет|ла|ли|л", "ть"),
    Inflection("ишь|ите|ит|им|ят|ут", "ить")
  ] + eastSlavicNouns,
  "uk": [
    Inflection("ами|ями|ьми|ах|ях|ів|ій|ом|ем|ою|ею|єю|ам|ям|еві|ові", "", "а", "я", "ь", "о", "е"),
    Inflection("ток|ткам|тками|тки", "тка"),
    Inflection("ь?ц(?:і|ів|ям|ях|ями)", "ець", standaloneOnly: true),
    Inflection("ими|ого|ому|ої|ою|их|им", "ий", "ій"),
    Inflection("[уіиаояею]", "", "а", "о", "я", "ь", "й", "ий"),
    Inflection("єш|єте|ємо|ють|є|ла|ли|в", "ти"),
    Inflection("иш|ите|ить|имо|ять|уть", "ити")
  ] + eastSlavicNouns,
  "cs": [
    Inflection("ama|ema|ami|emi|ach|ech|ich|em|ou|um", "", "a", "e", "o"),
    Inflection("ych|ym|eho|emu|ymi", "y", "a", "e"),
    Inflection("[uyiao]", "", "a", "e", "o", "y"),
    Inflection("ky|ku|ka|kem|ci", "ek"),
    Inflection("es|ete|im|is|ite", "it", "et")
  ],
  "id": [Inflection("nya|ku|mu|lah|kah|kan|an", "")],
  "hi": [
    Inflection("ियाँ|ियां|ियों|िया", "ी"),
    Inflection("ों|ें|ओं|एँ|एं|ाँ|ां", "", "ा"),
    Inflection("े", "ा"),
    Inflection("ते|ती|ता|ना|ने", "ना", "ता", "ती", ""),
    Inflection("वाला|वाली|वाले", "")
  ],
  "bn": [
    Inflection(
      "গুলোকে|গুলোর|গুলো|গুলি|গুলিকে|গুলির|দেরকে|দের|টার|টা|টির|টি|খানা|খানি|খান|খানার|খানির|গুলিতে|গুলোতে|টাকে|টিকে|টাই|টাও|টিতে|টায়|টায়|কে|এর|ের|রা|সহ|তে",
      ""),
    Inflection("র|ে|টা|টি", "", minimum: 5)
  ],
  "ja": [
    Inflection("かった|くて|すぎる|そう", "い"),
    Inflection("しました|している|してる|して|したい|した|します", "する", ""),
    Inflection("ってる|っている|った|いたい", "う", "る"),
    Inflection("たい|ています|ている|てる|ました|ます", "る", ""),
    Inflection("さん|ちゃん|くん|君|たち", "")
  ]
]

private let repetition = regex(#"(.)\1{2,}"#)
private let doubleEnding = regex(#"(.)\1$"#)
private let umlaut = regex("([auo])e")
private let dutchDouble = regex(#"([bcdfgklmnprst])\1en$"#)
private let arabicArticle = regex("^(?:وال|بال|كال|فال|لل|ال)")
private let arabicSuffix = regex("(?:ون|ين|ات|ان|نا|ها|هم|كم|ي|ك)$")
private let arabicFuul = regex("^[ء-ي]{2}و[ء-ي]$")
private let arabicMafail = regex("^م[ء-ي]ا[ء-ي]{2}$")
private let filipinoPrefix = regex("^(?:nag|mag|pag|mga|ma|na|ipa|pang|pinag)")
private let indonesianPrefix = regex("^(?:meng|meny|men|mem|ber|per|ter|di|me)")

private func arabicForms(_ word: String, standalone: Bool) -> [String] {
  var forms: [String] = []
  let stem = arabicArticle.replacing(word, with: "")
  if stem.utf16.count >= 2 && stem != word { forms.append(stem) }
  if stem.hasSuffix("ه") { forms.append(stem.dropLast() + "ة") }
  if stem.hasSuffix("ة") { forms.append(stem.dropLast() + "ه") }
  if stem.utf16.count >= 4 {
    if standalone, arabicFuul.matches(stem) || arabicMafail.matches(stem) {
      let noun = String(stem.prefix(2) + stem.dropFirst(3))
      forms.append(noun)
      if stem.utf16.count == 5 { forms.append(noun + "ة") }
    }
    let root = arabicSuffix.replacing(stem, with: "")
    if root != word { forms.append(root) }
    if stem.hasSuffix("ات") { forms.append(stem.dropLast(2) + "ة") }
    if stem.utf16.count >= 5, stem.hasSuffix("تين") || stem.hasSuffix("تان") {
      forms.append(stem.dropLast(3) + "ة")
      forms.append(String(stem.dropLast(3)))
    }
  }
  return forms
}

func variations(
  _ word: String, _ locale: String, standalone: Bool = false, includeRepetitions: Bool = true
) -> [String] {
  var forms = numberForms(word, locale)
  let length = word.utf16.count
  if includeRepetitions && length >= 3 && repetition.matches(word) {
    forms.append(repetition.replacing(word, with: "$1$1"))
    forms.append(repetition.replacing(word, with: "$1"))
  }
  let minimum: Int =
    switch locale {
    case "ko": 1
    case "ja", "bn", "hi", "ar": 2
    default: 3
    }
  guard length >= minimum else { return forms }
  switch locale {
  case "de" where umlaut.matches(word):
    forms.append(umlaut.replacing(word, with: "$1"))
  case "fil" where length >= 5:
    let stem = filipinoPrefix.replacing(word, with: "")
    if word != stem { forms.append(stem) }
  case "ar":
    forms += arabicForms(word, standalone: standalone)
  default: break
  }
  for rule in inflections[locale] ?? []
  where length >= rule.minimum && (standalone || !rule.standaloneOnly) {
    guard let match = rule.ending.firstMatch(in: word, range: word.fullRange) else { continue }
    let stem = (word as NSString).substring(to: match.range.location)
    for ending in rule.replacements {
      let term = stem + ending
      if term.utf16.count >= minimum && term != word { forms.append(term) }
    }
  }
  switch locale {
  case "en" where length > 4 && (word.hasSuffix("ing") || word.hasSuffix("ed")):
    let progressive = word.hasSuffix("ing")
    let stem = String(word.dropLast(progressive ? 3 : 2))
    if stem.utf16.count >= 3 {
      forms.append(stem)
      forms.append(stem + "e")
      forms.append(stem + (progressive ? "ed" : "ing"))
      forms.append(doubleEnding.replacing(stem, with: "$1"))
    }
  case "nl" where dutchDouble.matches(word):
    forms.append(String(word.dropLast(3)))
  case "id" where length > 5:
    let stem = indonesianPrefix.replacing(word, with: "")
    if stem != word && stem.utf16.count >= 3 { forms.append(stem) }
  default: break
  }
  return unique(forms)
}
