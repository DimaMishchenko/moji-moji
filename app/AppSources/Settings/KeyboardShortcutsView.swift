import DesignSystem
import SwiftUI

struct ShortcutReference {
  struct Entry {
    let title: String
    let keys: [String]
    let hint: String?

    init(_ title: String, _ keys: String..., hint: String? = nil) {
      self.title = title
      self.keys = keys
      self.hint = hint
    }

    var combinations: [String] {
      keys.flatMap { key -> [String] in
        guard key.hasSuffix(ShortcutReference.arrows) else { return [key] }
        let modifiers = key.dropLast(ShortcutReference.arrows.count)
        return ShortcutReference.arrows.split(separator: " ").map { String(modifiers + $0) }
      }
    }
  }

  struct Group: Identifiable {
    let title: String
    let entries: [Entry]
    var id: String { title }
  }

  private static let arrows = "← ↑ ↓ →"
  let groups: [Group]

  init(settings: AppSettings) {
    self.init(
      opening: settings.openShortcut, showKaomoji: settings.showKaomoji,
      onlineMedia: KlipyClient.configured == nil ? nil : settings.showOnlineMedia,
      genmoji: NativeGenmoji.availability,
      diagnostics: Diagnostics.isAvailable)
  }

  init(
    opening: AppSettings.Shortcut, showKaomoji: Bool, onlineMedia: Bool?,
    genmoji: NativeGenmoji.Availability, diagnostics: Bool
  ) {
    let tab = localized("Tab")
    let space = localized("Space")
    let enter = localized("Return")
    let arrows = Self.arrows
    typealias Page = MojiMojiSettingsView.Page
    func pageTitle(_ page: Page) -> String {
      page.title(includesGIFs: onlineMedia != nil)
    }
    let mediaHint =
      onlineMedia == false ? localized("Turn on in Settings → \(pageTitle(.stickers))") : nil
    var modes = PickerDestination.allCases.compactMap { destination -> Entry? in
      switch destination {
      case .gifs, .onlineStickers:
        guard onlineMedia != nil else { return nil }
        return Entry(destination.title + " · KLIPY", destination.shortcut, hint: mediaHint)
      case .kaomoji where !showKaomoji:
        return Entry(
          destination.title, destination.shortcut,
          hint: localized("Turn on in Settings → \(pageTitle(.general))"))
      default:
        return Entry(destination.title, destination.shortcut)
      }
    }
    modes.append(Entry(localized("Next or previous category"), "⌘]", "⌘["))
    switch genmoji {
    case .available: modes.append(Entry(localized(.pickerGenmojiButtonLabel), "⌘G"))
    case .needsAppleIntelligence:
      modes.append(Entry(localized("Turn On Apple Intelligence…"), "⌘G"))
    case .unavailable: break
    }
    let essentials = [
      Entry(localized(.menuOpen), opening.label),
      Entry(localized("Go to results"), "↓", tab),
      Entry(localized("Move between results"), arrows),
      Entry(localized("Insert selection"), enter),
      Entry(localized("Show emoji variants"), space),
      Entry(localized("Clear search or go back"), "Esc"),
      Entry(localized("Open Settings"), "⌘" + PickerWindowCommand.settings.rawValue)
    ]
    var actions = [
      Entry(localized("Focus search"), "⌘F"),
      Entry(localized("First or last result"), "⌘↑", "⌘↓"),
      Entry(localized("Show actions"), "⌃" + enter, "⇧F10"),
      Entry(localized("Add or remove a favorite"), "⌘D"),
      Entry(localized("Copy"), "⌘C"),
      Entry(localized("Copy as Image"), "⇧⌘C"),
      Entry(localized("Keyboard Shortcuts"), "⌘" + PickerWindowCommand.shortcuts.rawValue),
      Entry(localized("Close the picker"), "⌘W")
    ]
    if onlineMedia != nil {
      actions.append(Entry(localized("Retry") + " · KLIPY", "⌘R", hint: mediaHint))
    }
    var library = [
      Entry(localized("Search saved items"), "⌘F"),
      Entry(localized("Go to results"), "↓", enter),
      Entry(localized("Move between results"), arrows),
      Entry(localized("First or last result"), "⌘↑", "⌘↓", "↖", "↘"),
      Entry(localized("Extend selection"), "⇧" + arrows),
      Entry(localized("Move without selecting"), "⌥" + arrows),
      Entry(localized("Select or deselect"), space),
      Entry(localized("Select all"), "⌘A"),
      Entry(localized("Show actions"), "⌃" + enter, "⇧F10"),
      Entry(localized("Rename"), enter),
      Entry(localized("Add or remove a favorite"), "⌘D"),
      Entry(localized("Copy"), "⌘C"),
      Entry(localized("Delete…"), "⌫", "⌘⌫"),
      Entry(localized("Confirm deletion"), "⌘⌫"),
      Entry(localized("Add Images"), "⌘O"),
      Entry(localized("Import from Clipboard"), "⇧⌘V", "⌘V"),
      Entry(localized("Return to search"), "Esc")
    ]
    if genmoji == .available { library.append(Entry(localized(.pickerGenmojiButtonLabel), "⌘G")) }
    var setup = [
      Entry(localized("Back"), "⌘[", "Esc"),
      Entry(localized("Continue"), enter),
      Entry(localized("Language"), "←", "→"),
      Entry(localized("Keep it local"), "⌘L"),
      Entry(localized("Move between controls"), tab, "⇧" + tab),
      Entry(localized("Pick an emoji."), enter)
    ]
    if diagnostics {
      setup.append(contentsOf: [
        Entry(localized("Share crash and freeze reports"), "⌘1"),
        Entry(localized("Share usage statistics"), "⌘2"),
        Entry(localized("Share and continue"), "⌘" + enter)
      ])
    }
    let settings =
      Page.allCases.enumerated().map { Entry(pageTitle($1), "⌘\($0 + 1)") }
      + [
        Entry(localized("Search shortcuts"), "⌘F"),
        Entry(localized("Move between controls"), tab, "⇧" + tab),
        Entry(localized("Activate a control"), space),
        Entry(localized("Moji Moji Help"), "⌘?"),
        Entry(localized("Close window"), "⌘W"),
        Entry(localized(.menuQuit), "⌘Q")
      ]
    groups = [
      Group(title: localized("Picker"), entries: essentials),
      Group(title: localized("Browse categories"), entries: modes),
      Group(title: localized("More picker shortcuts"), entries: actions),
      Group(title: localized("Saved items"), entries: library),
      Group(title: localized("Moji Moji Settings"), entries: settings),
      Group(title: localized("Onboarding"), entries: setup)
    ]
  }

  func usesForAnotherAction(_ shortcut: AppSettings.Shortcut) -> Bool {
    let label = ["⇧⌘?", "⇧⌘/"].contains(shortcut.label) ? "⌘?" : shortcut.label
    return groups.flatMap(\.entries).dropFirst().contains { $0.combinations.contains(label) }
  }

  func matching(_ text: String) -> [Group] {
    let words = tokens(text)
    guard !words.isEmpty else { return groups }
    return groups.compactMap { group in
      let entries = group.entries.filter { entry in
        let label = group.title + " " + entry.title
        let keys = entry.combinations.map {
          $0.replacingOccurrences(of: " ", with: "").localizedLowercase
        }
        return words.allSatisfy { word in
          if let first = word.first, "⌃⌥⇧⌘".contains(first),
            word.contains(where: { !"⌃⌥⇧⌘".contains($0) })
          {
            return keys.contains(word)
          }
          return label.localizedStandardContains(word) || keys.contains { $0.contains(word) }
        }
      }
      return entries.isEmpty ? nil : Group(title: group.title, entries: entries)
    }
  }

  private func tokens(_ text: String) -> [String] {
    let aliases = [
      "⌘": ["command", "cmd", localized("Command")],
      "⌃": ["control", "ctrl", localized("Control")],
      "⌥": ["option", "alt", localized("Option")],
      "⇧": ["shift", localized("Shift")]
    ]
    let names = [
      "up": "↑", "down": "↓", "left": "←", "right": "→", "home": "↖", "end": "↘",
      "enter": localized("Return"), "return": localized("Return"), "space": localized("Space"),
      "tab": localized("Tab"), "backspace": "⌫", "delete": "⌫", "escape": "Esc",
      "comma": ",", "slash": "/"
    ]
    let words = text.localizedLowercase.split { $0.isWhitespace || $0 == "+" }
    func normalized(_ key: String) -> String {
      let flags = "⌃⌥⇧⌘"
      return String(flags.filter { key.contains($0) }) + key.filter { !flags.contains($0) }
    }
    var result: [String] = []
    var modifiers = ""
    for word in words {
      if let symbol = aliases.first(where: {
        $0.key == word || $0.value.map(\.localizedLowercase).contains(String(word))
      })?
      .key {
        modifiers += symbol
      } else if let key = names[String(word)] {
        result.append(
          normalized(modifiers + key.replacingOccurrences(of: " ", with: "").localizedLowercase))
        modifiers = ""
      } else {
        result.append(normalized(modifiers + word))
        modifiers = ""
      }
    }
    if !modifiers.isEmpty { result.append(normalized(modifiers)) }
    return result
  }
}

struct KeyboardShortcutsView: View {
  let settings: AppSettings
  @State private var query = ""
  @State private var searchSelection: TextSelection?
  @State private var selection: String?
  @State private var expanded: [String: Bool] = [:]
  @FocusState private var searching: Bool

  var body: some View {
    let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let sections = ShortcutReference(settings: settings).matching(filter)
    VStack(spacing: .zero) {
      searchField(sections)
        .padding(.horizontal, .ds.spacing.lg)
        .padding(.vertical, .ds.spacing.md)
      Divider()
      if sections.isEmpty {
        ContentUnavailableView.search(text: query)
      } else {
        List(selection: $selection) {
          ForEach(sections) { section in
            if !filter.isEmpty {
              Section(section.title) { rows(section) }
            } else if section.id == sections.first?.id {
              rows(section)
            } else {
              disclosure(section)
            }
          }
        }
        .listStyle(.inset)
        .onKeyPress(keys: [.return, .space], phases: .down) { press in
          guard filter.isEmpty, press.modifiers.isEmpty, let selection,
            sections.dropFirst().contains(where: { $0.id == selection })
          else { return .ignored }
          expanded[selection, default: false].toggle()
          return .handled
        }
        .id(query)
      }
    }
    .background {
      Button(localized("Search shortcuts")) {
        searching = true
        searchSelection = TextSelection(range: query.startIndex..<query.endIndex)
      }
      .keyboardShortcut("f")
      .hidden()
    }
    .onExitCommand {
      if !query.isEmpty || !searching {
        query = ""
        searching = true
      } else {
        NSApp.keyWindow?.performClose(nil)
      }
    }
    .onChange(of: query) { selection = nil }
    .defaultFocus($searching, true)
    .task {
      await Task.yield()
      searching = true
    }
  }

  private func searchField(_ sections: [ShortcutReference.Group]) -> some View {
    HStack(spacing: .ds.spacing.sm) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("Search shortcuts", text: $query, selection: $searchSelection)
        .textFieldStyle(.plain)
        .accessibilityLabel("Search shortcuts")
        .focused($searching)
        .onKeyPress(keys: [.downArrow, .return], phases: .down) { _ in browse(sections) }
      if !query.isEmpty {
        Button {
          query = ""
          searching = true
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, .ds.spacing.sm)
    .frame(height: 30)
    .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: .ds.radius.sm))
    .overlay {
      if searching {
        RoundedRectangle(cornerRadius: .ds.radius.sm)
          .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 2)
      }
    }
  }

  private func browse(_ sections: [ShortcutReference.Group]) -> KeyPress.Result {
    guard let first = sections.first, let entry = first.entries.first,
      let window = NSApp.keyWindow, let field = window.firstResponder as? NSTextView,
      !field.hasMarkedText()
    else { return .ignored }
    selection = first.title + "/" + entry.title
    window.selectKeyView(following: field.delegate as? NSView ?? field)
    return .handled
  }

  private func rows(_ group: ShortcutReference.Group) -> some View {
    ForEach(group.entries, id: \.title) { entry in
      row(entry)
        .tag(group.id + "/" + entry.title)
    }
  }

  private func disclosure(_ group: ShortcutReference.Group) -> some View {
    let isExpanded = Binding(
      get: { expanded[group.id] ?? false },
      set: { expanded[group.id] = $0 })
    return DisclosureGroup(isExpanded: isExpanded) {
      rows(group)
    } label: {
      Text(group.title)
        .font(.ds.body.weight(.semibold))
        .padding(.leading, .ds.spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isExpanded.wrappedValue.toggle() }
    }
    .tag(group.id)
    .listRowSeparator(.hidden)
  }

  private func row(_ entry: ShortcutReference.Entry) -> some View {
    HStack(spacing: .ds.spacing.sm) {
      VStack(alignment: .leading, spacing: .ds.spacing.xxs) {
        Text(entry.title)
        if let hint = entry.hint {
          Text(hint).font(.ds.caption).foregroundStyle(.secondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: .ds.spacing.sm)
      HStack(spacing: .ds.spacing.xs) {
        ForEach(entry.keys, id: \.self) { key in
          let spoken = AppSettings.Shortcut.spokenLabel(key)
          Text(verbatim: "\u{200E}" + key)
            .font(.ds.body.weight(.medium))
            .accessibilityLabel(Text(verbatim: spoken))
            .help(spoken)
            .padding(.horizontal, .ds.spacing.xs)
            .frame(minWidth: 24, minHeight: 22)
            .background(.quaternary.opacity(0.52), in: .rect(cornerRadius: 6))
            .overlay {
              RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1))
            }
        }
      }
      .environment(\.layoutDirection, .leftToRight)
      .fixedSize()
    }
    .frame(minHeight: 28)
    .accessibilityElement(children: .combine)
  }
}
