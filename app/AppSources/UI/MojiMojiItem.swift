import AppKit
import CoreText
import EmojiDictionary
import Foundation
import Observation

nonisolated struct MojiMojiItem: Identifiable, Equatable, Sendable {
  let id: String
  let selection: EmojiSelection
  let accessibilityLabel: String
  let familyBase: EmojiSelection?
  let kaomojiWidth: CGFloat

  init(
    id: String, selection: EmojiSelection, accessibilityLabel: String,
    familyBase: EmojiSelection? = nil
  ) {
    self.id = id
    self.selection = selection
    self.accessibilityLabel = accessibilityLabel
    self.familyBase = familyBase
    kaomojiWidth = selection.isKaomoji ? KaomojiGlyph(selection.value).bounds.width : 0
  }
}

nonisolated final class KaomojiCatalog: Sendable {
  let dictionary: KaomojiDictionary
  let sections: [MojiMojiContent.Section]
  private let items: [String: MojiMojiItem]

  @concurrent static func load(_ locale: String) async throws -> KaomojiCatalog {
    try KaomojiCatalog(locale: locale)
  }

  init(locale: String) throws {
    let dictionary = try KaomojiDictionary(locale: locale)
    var items = [String: MojiMojiItem](minimumCapacity: dictionary.entries.count)
    self.dictionary = dictionary
    sections = try dictionary.sections.map { section in
      try Task.checkCancellation()
      let id = section.id == "all" ? "kaomoji" : "kaomoji:\(section.id)"
      return MojiMojiContent.Section(
        id: id, title: section.title,
        items: section.entries.map { face in
          let selection = EmojiSelection(kaomoji: face.text)
          let item = MojiMojiItem(
            id: selection.id, selection: selection, accessibilityLabel: "\(face.name) \(face.text)")
          items[face.text] = item
          return item
        })
    }
    self.items = items
  }

  func item(for text: String) -> MojiMojiItem? {
    items[text]
  }
}

struct EmojiBrowserSection: Identifiable, Sendable {
  let id: String
  let title: LocalizedStringResource
  let symbolName: String
  let items: [MojiMojiItem]
}

@Observable
final class EmojiBrowserCatalog {
  static let shared = EmojiBrowserCatalog()

  private(set) var sections: [EmojiBrowserSection] = []
  private(set) var symbolSections: [EmojiBrowserSection] = []
  private(set) var categoryImages: [String: NSImage] = [:]
  private(set) var dictionary: EmojiDictionary?
  @ObservationIgnored private var paletteSymbols: [String: EmojiSelection] = [:]
  @ObservationIgnored private var paletteLanguage: Locale.Language?
  private static var symbolSupport: [String: Bool] = [:]
  private static var renderSupport: [String: Bool] = [:]
  private static let emojiFont = CTFontCreateWithName("AppleColorEmoji" as CFString, 30, nil)

  private let nativeLoader: @MainActor () throws -> [NativeEmojiCategory]
  private let symbolLoader: @MainActor () throws -> [NativeSymbolCategory]
  @ObservationIgnored private lazy var native = (try? nativeLoader()) ?? []

  var items: [MojiMojiItem] {
    sections.flatMap(\.items)
  }

  init(
    dictionary: EmojiDictionary? = nil,
    loadNativeCategories: @escaping @MainActor () throws -> [NativeEmojiCategory] = {
      try NativeSymbolCatalog.loadEmojiCategories()
    },
    loadSymbols: @escaping @MainActor () throws -> [NativeSymbolCategory] = {
      try NativeSymbolCatalog.load()
    }
  ) {
    nativeLoader = loadNativeCategories
    symbolLoader = loadSymbols
    if let dictionary { install(dictionary) }
  }

  func install(_ dictionary: EmojiDictionary) {
    let language = AppLanguage.shared.locale.language
    let updatePalette = paletteLanguage != language || self.dictionary?.locale != dictionary.locale
    self.dictionary = dictionary
    if updatePalette {
      loadPalette()
      paletteLanguage = language
    }
    sections = native.isEmpty ? Self.fallbackSections(dictionary) : nativeSections(dictionary)
  }

  func symbolItem(_ value: String) -> MojiMojiItem {
    let selection = paletteSymbols[value] ?? EmojiSelection(symbol: value)
    return MojiMojiItem(
      id: "search:\(selection.id)", selection: selection, accessibilityLabel: name(for: selection))
  }

  func supportsSymbol(_ value: String) -> Bool {
    if paletteSymbols[value] != nil { return true }
    if let supported = Self.symbolSupport[value] { return supported }
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: value,
        attributes: [.font: NSFont.systemFont(ofSize: EmojiPickerMetrics.emojiFontSize)]))
    guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return false }
    let supported =
      !runs.isEmpty
      && runs.allSatisfy { run in
        guard CTRunGetGlyphCount(run) > 0, let font = Self.fontName(for: run) else { return false }
        return !font.contains("LastResort")
      }
    Self.symbolSupport[value] = supported
    return supported
  }

  private func loadPalette() {
    let symbols = (try? symbolLoader()) ?? []
    paletteSymbols = [:]
    symbolSections = symbols.map { category in
      EmojiBrowserSection(
        id: category.id, title: category.title,
        symbolName: "character",
        items: category.entries.map { selection in
          let glyph = dictionary?.lookupSymbol(selection.value)?.emoji ?? selection.value
          paletteSymbols[glyph] = selection
          return MojiMojiItem(
            id: "catalog:\(category.id):\(selection.id)", selection: selection,
            accessibilityLabel: name(for: selection))
        })
    }
    categoryImages = [:]
    for category in native { categoryImages[category.id] = category.image }
    for category in symbols { categoryImages[category.id] = category.image }
    if let images = try? NativeSymbolCatalog.loadStickerCategoryImages() {
      categoryImages["imported"] = images.first
      if images.count == 2 { categoryImages["genmoji"] = images[1] }
    }
  }

  private func entry(for selection: EmojiSelection) -> EmojiEntry? {
    guard selection.asset == nil, !selection.isSymbol, !selection.isKaomoji,
      let entry = dictionary?.lookup(selection.value), !entry.isSymbol, entry.group != "Component"
    else { return nil }
    return entry
  }

  func name(for selection: EmojiSelection) -> String {
    if selection.isSymbol {
      return dictionary?.lookupSymbol(selection.value)?.name
        ?? selection.value.unicodeScalars.first?.properties.name ?? selection.value
    }
    return entry(for: selection)?.name ?? selection.value
  }

  func base(for selection: EmojiSelection) -> EmojiSelection? {
    guard let entry = entry(for: selection) else { return nil }
    return EmojiSelection(emoji: entry.base)
  }

  private func family(for selection: EmojiSelection) -> [EmojiEntry] {
    guard let base = entry(for: selection)?.base else { return [] }
    return dictionary?.variants(base) ?? []
  }

  func hasVariants(for selection: EmojiSelection) -> Bool {
    family(for: selection).dropFirst().contains { Self.supports($0.emoji) }
  }

  func variants(for selection: EmojiSelection) -> [EmojiSelection] {
    family(for: selection)
      .compactMap { entry in
        Self.supports(entry.emoji) ? EmojiSelection(emoji: entry.emoji) : nil
      }
  }

  func label(for variant: EmojiSelection) -> String {
    guard let entry = entry(for: variant) else { return variant.value }
    if entry.emoji == entry.base {
      return "\(entry.name), \(localized("Default")) \(variant.value)"
    }
    return "\(entry.name) \(variant.value)"
  }

  func preferredItem(
    _ item: MojiMojiItem, usageStore: EmojiUsageStore, defaultSkinTone: DefaultSkinTone = .yellow
  ) -> MojiMojiItem {
    guard let base = item.familyBase else { return item }
    let preferred: EmojiSelection?
    if let explicit = usageStore.explicitPreferredSelection(for: base),
      let choice = variants(for: base).first(where: { $0 == explicit })
    {
      preferred = choice
    } else {
      preferred = defaultVariant(for: base, tone: defaultSkinTone)
    }
    guard let preferred else { return item }
    return MojiMojiItem(
      id: item.id, selection: preferred,
      accessibilityLabel: label(for: preferred), familyBase: base
    )
  }

  func defaultVariant(for base: EmojiSelection, tone: DefaultSkinTone) -> EmojiSelection? {
    guard let modifier = tone.modifier, base.asset == nil, !base.isSymbol, !base.isKaomoji,
      let choice = dictionary?.variant(base.value, tone: String(modifier)),
      Self.supports(choice.emoji)
    else { return nil }
    return EmojiSelection(emoji: choice.emoji)
  }

  private static func fontName(for run: CTRun) -> String? {
    let attributes = CTRunGetAttributes(run) as NSDictionary
    guard let font = attributes[kCTFontAttributeName] else { return nil }
    return CTFontCopyPostScriptName(unsafeDowncast(font as AnyObject, to: CTFont.self)) as String
  }

  static func supports(_ value: String) -> Bool {
    if let cached = renderSupport[value] { return cached }
    let font = emojiFont
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: value, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
    )
    guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return false }
    let supported =
      value.count == 1 && !runs.isEmpty
      && runs.allSatisfy { run in
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { return false }
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        guard glyphs.allSatisfy({ $0 != 0 }),
          positions.allSatisfy({ abs($0.x) < 0.1 && abs($0.y) < 0.1 })
        else { return false }
        return fontName(for: run)?.contains("AppleColorEmoji") == true
      }
    renderSupport[value] = supported
    return supported
  }
}

private extension EmojiBrowserCatalog {
  static func item(
    _ entry: EmojiEntry, category: String, displayedAs value: String? = nil
  )
    -> MojiMojiItem
  {
    let selection = EmojiSelection(emoji: entry.emoji, displayedAs: value)
    let base = entry.base == selection.value ? selection : EmojiSelection(emoji: entry.base)
    return MojiMojiItem(
      id: "catalog:\(category):\(selection.id)", selection: selection,
      accessibilityLabel: entry.name, familyBase: base)
  }

  func nativeSections(_ dictionary: EmojiDictionary) -> [EmojiBrowserSection] {
    native.map { category in
      let group = Group.all.first { $0.nativeID == category.id }
      return EmojiBrowserSection(
        id: category.id,
        title: group?.title ?? LocalizedStringResource(stringLiteral: category.title),
        symbolName: group?.symbolName ?? "face.smiling",
        items: category.values.compactMap { value in
          guard let entry = dictionary.lookup(value), !entry.isSymbol, entry.group != "Component"
          else {
            return nil
          }
          return Self.item(entry, category: category.id, displayedAs: value)
        })
    }
  }

  static func fallbackSections(_ dictionary: EmojiDictionary) -> [EmojiBrowserSection] {
    let bases = dictionary.entries.filter {
      $0.emoji == $0.base && $0.group != "Component" && supports($0.emoji)
    }
    let lookup = Dictionary(grouping: bases, by: \.group)
    return Group.all.compactMap { group in
      let emojis = group.names.flatMap { lookup[$0] ?? [] }
      guard !emojis.isEmpty else { return nil }
      return EmojiBrowserSection(
        id: group.id, title: group.title, symbolName: group.symbolName,
        items: emojis.map { item($0, category: group.id) })
    }
  }
}

private struct Group {
  let nativeID: String
  let names: [String]
  let title: LocalizedStringResource
  let symbolName: String

  var id: String { names[0] }

  static let all = [
    Self(
      nativeID: "EmojiCategoryPeople", names: ["Smileys & Emotion", "People & Body"],
      title: .emojiCategorySmileys,
      symbolName: "face.smiling"),
    Self(
      nativeID: "EmojiCategoryNature", names: ["Animals & Nature"], title: .emojiCategoryNature,
      symbolName: "dog"),
    Self(
      nativeID: "EmojiCategoryFoodAndDrink", names: ["Food & Drink"], title: .emojiCategoryFood,
      symbolName: "fork.knife"),
    Self(
      nativeID: "EmojiCategoryActivity", names: ["Activities"], title: .emojiCategoryActivities,
      symbolName: "soccerball"),
    Self(
      nativeID: "EmojiCategoryTravelAndPlaces", names: ["Travel & Places"],
      title: .emojiCategoryTravel, symbolName: "car"),
    Self(
      nativeID: "EmojiCategoryObjects", names: ["Objects"], title: .emojiCategoryObjects,
      symbolName: "lightbulb"),
    Self(
      nativeID: "EmojiCategorySymbols", names: ["Symbols"], title: .emojiCategorySymbols,
      symbolName: "heart"),
    Self(
      nativeID: "EmojiCategoryFlags", names: ["Flags"], title: .emojiCategoryFlags,
      symbolName: "flag")
  ]
}
