import EmojiDictionary
import Foundation

nonisolated struct EmojiSearchLanguage: Hashable, Identifiable {
  let id: String
  let profile: String
  let region: String?

  static let supported = Set(EmojiDictionary.availableLanguages)
  static let preferred = resolve(Locale.preferredLanguages)
  static let fallback = [
    "en", "es", "ja", "fr", "de", "pt", "zh", "it", "ko", "hi", "uk", "pl", "ru", "tr", "ar", "nl",
    "id", "cs", "fil", "th", "bn", "vi"
  ]

  static func resolve(_ preferences: [String]) -> [Self] {
    var seen = Set<String>()
    return (preferences + fallback)
      .compactMap { identifier in
        guard let language = Self(identifier), seen.insert(language.id).inserted else { return nil }
        return language
      }
  }

  init?(_ identifier: String) {
    let parts = Locale.Components(identifier: identifier)
    guard let language = parts.languageComponents.languageCode?.identifier else { return nil }
    let code = language == "tl" ? "fil" : language
    guard Self.supported.contains(code) else { return nil }
    id = code
    let territory = parts.languageComponents.region?.identifier
    region = territory
    let tag = code + "-" + (territory ?? "")
    let script = parts.languageComponents.script?.identifier
    if code == "zh",
      script == "Hant" || (script == nil && ["HK", "TW", "MO"].contains(territory ?? ""))
    {
      profile = territory == "HK" ? "zh-Hant-HK" : "zh-Hant"
    } else if ["en-GB", "en-IN", "en-AU", "de-CH", "es-MX", "fr-CA", "pt-PT"].contains(tag) {
      profile = tag
    } else if code == "es", let territory,
      [
        "419", "AR", "BO", "CL", "CO", "CR", "CU", "DO", "EC", "GT", "HN", "NI", "PA", "PE",
        "PR", "PY", "SV", "UY", "VE"
      ]
      .contains(territory)
    {
      profile = "es-419"
    } else {
      profile = code
    }
  }
}
