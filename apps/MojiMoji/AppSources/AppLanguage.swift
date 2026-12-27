import Foundation
import SwiftUI
import Synchronization

@Observable
nonisolated final class AppLanguage: Sendable {
  static let shared = AppLanguage()

  @MainActor static let choices = SearchLanguages.available
    .flatMap { language in
      language == "zh" ? ["zh-Hans", "zh-Hant"] : [language]
    }
    .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }

  static func name(_ identifier: String) -> String {
    if identifier == "id" { return "Bahasa Indonesia" }
    let locale = Locale(identifier: identifier)
    let name = locale.localizedString(forIdentifier: identifier) ?? identifier
    return name.prefix(1).uppercased(with: locale) + name.dropFirst()
  }

  @MainActor static func resolve(
    _ choice: String?, system: [String] = Locale.preferredLanguages
  ) -> Locale {
    let preferred = SearchLanguages.resolve(system)
    guard let choice, choices.contains(choice) else {
      return Locale(identifier: preferred.first ?? "en")
    }
    let target = Locale.Language(identifier: choice)
    let regional = preferred.first {
      let language = Locale.Language(identifier: $0)
      return language.languageCode == target.languageCode && language.script == target.script
    }
    return Locale(identifier: regional ?? choice)
  }

  private let storage = Mutex(Locale(identifier: "en"))

  var locale: Locale {
    access(keyPath: \.locale)
    return storage.withLock { $0 }
  }

  @MainActor func select(_ choice: String?) {
    let next = Self.resolve(choice)
    guard next != locale else { return }
    withMutation(keyPath: \.locale) {
      storage.withLock { $0 = next }
    }
  }
}

struct LanguagePicker: View {
  @Bindable var settings: AppSettings

  var body: some View {
    Picker(localized("Language"), selection: $settings.language) {
      Text(localized("System Default"))
        .help(localized("Use the same language as macOS."))
        .tag(nil as String?)
      Divider()
      ForEach(AppLanguage.choices, id: \.self) { identifier in
        Text(verbatim: AppLanguage.name(identifier)).tag(identifier)
      }
    }
  }
}

nonisolated func localized(
  _ resource: LocalizedStringResource, locale: Locale = AppLanguage.shared.locale
) -> String {
  var text = resource
  text.locale = locale
  return String(localized: text)
}

extension View {
  func appLanguage() -> some View {
    modifier(AppLanguageModifier())
  }
}

private struct AppLanguageModifier: ViewModifier {
  func body(content: Content) -> some View {
    let locale = AppLanguage.shared.locale
    content
      .environment(\.locale, locale)
      .environment(
        \.layoutDirection,
        locale.language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight)
  }
}
