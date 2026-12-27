import Carbon.HIToolbox
import EmojiDictionary
import Foundation

enum SearchLanguages {
  static let available = EmojiDictionary.availableLanguages
  static let preferred = resolve(Locale.preferredLanguages + keyboards() + ["en"])

  static func resolve(_ identifiers: [String]) -> [String] {
    var included = Set<String>()
    return identifiers.compactMap { identifier in
      let locale = Locale(identifier: identifier)
      guard let code = locale.language.languageCode?.identifier, available.contains(code),
        included.insert(code).inserted
      else { return nil }
      var parts = [code]
      if code == "zh", locale.language.script?.identifier == "Hant" { parts.append("Hant") }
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
