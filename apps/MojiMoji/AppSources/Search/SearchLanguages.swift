import Carbon.HIToolbox
import EmojiDictionary
import Foundation

enum SearchLanguages {
  static let available = EmojiDictionary.availableLanguages
  private static let inputLanguages = keyboards()

  static var preferred: [String] {
    resolve(
      [AppLanguage.shared.locale.identifier] + Locale.preferredLanguages + inputLanguages + ["en"])
  }

  static func resolve(_ identifiers: [String]) -> [String] {
    var included = Set<String>()
    return identifiers.compactMap { identifier in
      let locale = Locale.Components(identifier: identifier).languageComponents
      guard let language = locale.languageCode?.identifier else { return nil }
      let code = language == "tl" ? "fil" : language
      guard available.contains(code), included.insert(code).inserted else { return nil }
      var parts = [code]
      if let script = locale.script {
        parts.append(script.identifier)
      } else if code == "zh", let region = locale.region,
        ["HK", "TW", "MO"].contains(region.identifier)
      {
        parts.append("Hant")
      }
      if let region = locale.region { parts.append(region.identifier) }
      return parts.joined(separator: "-")
    }
  }

  private static func keyboards() -> [String] {
    let filter =
      [
        kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
        kTISPropertyInputSourceIsSelectCapable as String: true
      ] as CFDictionary
    guard
      let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue()
        as? [TISInputSource]
    else { return [] }
    return sources.compactMap { source in
      guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages)
      else { return nil }
      let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String]
      return languages?.first
    }
  }
}
