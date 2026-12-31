import Carbon.HIToolbox
import Testing

@testable import MojiMoji

struct ShortcutReferenceTests {
  private func reference(
    online: Bool? = true, extraFeatures: Bool = true,
    opening: AppSettings.Shortcut = .defaultOpen
  ) -> ShortcutReference {
    ShortcutReference(
      opening: opening, showKaomoji: extraFeatures, onlineMedia: online,
      genmoji: extraFeatures ? .available : .unavailable, diagnostics: extraFeatures)
  }

  @Test func genmojiShortcutsDescribeWhatCommandGActuallyOpens() {
    let setup = ShortcutReference(
      opening: .defaultOpen, showKaomoji: true, onlineMedia: nil,
      genmoji: .needsAppleIntelligence, diagnostics: false)
    #expect(
      setup.matching("cmd+g").flatMap(\.entries).map(\.title) == [
        localized("Turn On Apple Intelligence…")
      ])
    #expect(reference(extraFeatures: false).matching("cmd+g").isEmpty)
    #expect(
      reference().matching("cmd+g").flatMap(\.entries).map(\.title)
        == Array(repeating: localized(.pickerGenmojiButtonLabel), count: 2))
  }

  @Test func currentOpeningShortcutAndSettingsPagesMatchTheReference() throws {
    let custom = AppSettings.Shortcut(
      keyCode: UInt32(kVK_ANSI_J), carbonModifiers: UInt32(controlKey | optionKey), displayKey: "J")
    let list = reference(opening: custom)
    #expect(list.groups.first?.entries.first?.keys == [custom.label])
    let pages = try #require(list.groups.first { $0.title == localized("Moji Moji Settings") })
    for (index, page) in MojiMojiSettingsView.Page.allCases.enumerated() {
      #expect(pages.entries[index].title == page.title(includesGIFs: true))
      #expect(pages.entries[index].keys == ["⌘\(index + 1)"])
    }
    #expect(list.matching("cmd+,").flatMap(\.entries).map(\.title) == [localized("Open Settings")])
    #expect(
      list.matching("⌘/").flatMap(\.entries).map(\.title) == [localized("Keyboard Shortcuts")])
  }

  @Test func gifSettingsStayDiscoverableWhenThePickerButtonIsHidden() throws {
    let combined = localized("Stickers & GIFs")
    for enabled in [true, false] {
      let pages = reference(online: enabled).matching("GIF")
        .first {
          $0.title == localized("Moji Moji Settings")
        }
      let entry = try #require(pages?.entries.first)
      #expect(entry.title == combined)
      #expect(entry.keys == ["⌘3"])
      #expect(entry.hint == nil)
    }
    let offline = reference(online: nil)
    #expect(offline.matching("GIF").isEmpty)
    #expect(offline.matching("⌘3").flatMap(\.entries).map(\.title) == [localized("Stickers")])
  }

  @Test func everydayShortcutsComeFirstAndOtherCommandsRemainSearchable() throws {
    let list = reference()
    let essentials = try #require(list.groups.first)
    #expect(
      essentials.entries.map(\.keys) == [
        [AppSettings.Shortcut.defaultOpen.label], ["↓", localized("Tab")],
        ["← ↑ ↓ →"], [localized("Return")], [localized("Space")], ["Esc"], ["⌘,"]
      ])
    #expect(list.matching("cmd slash").flatMap(\.entries).map(\.keys) == [["⌘/"]])
    #expect(list.matching("⌘/").first?.title == localized("More picker shortcuts"))
    #expect(list.matching("command comma").flatMap(\.entries).map(\.keys) == [["⌘,"]])
    #expect(list.matching("GIF").flatMap(\.entries).map(\.keys) == [["⌘3"], ["⌘3"]])
  }

  @Test func pickerNumbersStayFixedWhenFeaturesAreHiddenOrUnavailable() throws {
    let order: [PickerDestination] = [
      .emoji, .kaomoji, .gifs, .onlineStickers, .symbols, .yourStickers, .savedGenmoji
    ]
    for (index, destination) in order.enumerated() {
      #expect(PickerDestination(rawValue: String(index + 1)) == destination)
    }
    for online in [true, false, nil] {
      let picker = try #require(
        reference(online: online, extraFeatures: false).groups
          .first {
            $0.title == localized("Browse categories")
          })
      let shown = order.filter { online != nil || ($0 != .gifs && $0 != .onlineStickers) }
      let entries = picker.entries.prefix(shown.count)
      #expect(entries.map(\.keys) == shown.map { [$0.shortcut] })
      for (entry, destination) in zip(entries, shown) {
        #expect(entry.title.hasPrefix(destination.title))
      }
    }
  }

  @Test func keyNamesExplainSymbolsWithoutChangingTheShortcut() {
    typealias Shortcut = AppSettings.Shortcut
    let command = localized("Command")
    #expect(Shortcut.spokenLabel("⌘,") == "\(command), \(localized("Comma"))")
    #expect(Shortcut.spokenLabel("⇧⌘C") == "\(localized("Shift")), \(command), C")
    let arrows = localized("Arrow keys")
    #expect(Shortcut.spokenLabel("⌥← ↑ ↓ →") == "\(localized("Option")), \(arrows)")
    #expect(Shortcut.spokenLabel("⌘↓") == "\(command), \(localized("Down arrow"))")
    #expect(Shortcut.spokenLabel("↖") == "Home")
    #expect(Shortcut.spokenLabel("F10") == "F10")
  }

  @Test(arguments: ["Command Shift C", "shift+cmd+c", "⇧⌘C", "⌘⇧c", "⌘ + ⇧ + C"])
  func modifierOrderAndSpellingDoNotAffectSearch(_ input: String) {
    let rows = reference().matching(input).flatMap(\.entries)
    #expect(rows.map(\.title) == [localized("Copy as Image")])
  }

  @Test func exactKeysStaySeparateFromLongerCombinationsAndRetainTheirContext() {
    let list = reference()
    let copy = list.matching("command c")
    #expect(copy.count == 2)
    #expect(copy.flatMap(\.entries).allSatisfy { $0.keys == ["⌘C"] })
    let matches = list.matching("cmd+2")
    #expect(matches.count == 3)
    #expect(matches.flatMap(\.entries).allSatisfy { $0.keys == ["⌘2"] })
    #expect(list.matching("klipy cmd+3").flatMap(\.entries).map(\.keys) == [["⌘3"]])
    #expect(list.matching("  \n").count == list.groups.count)
    #expect(list.matching("unbound-key-lorem").isEmpty)
  }

  @Test func combinedArrowLegendsAlsoMatchEachIndividualKey() {
    let list = reference()
    for key in ["option right", "⌥→", "alt + up", "⌥↓"] {
      #expect(
        list.matching(key).flatMap(\.entries).map(\.title) == [localized("Move without selecting")])
    }
    #expect(
      list.matching("shift left").flatMap(\.entries).map(\.title) == [localized("Extend selection")]
    )
    #expect(list.matching("command down").flatMap(\.entries).count == 2)
    #expect(list.matching("ctrl enter").flatMap(\.entries).count == 2)
    #expect(list.matching("cmd delete").flatMap(\.entries).count == 2)
    #expect(
      list.usesForAnotherAction(
        .init(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: UInt32(optionKey), displayKey: "←")))
  }

  @Test(arguments: [
    ("home", "↖"), ("end", "↘"), ("left", "←"), ("down", "↓"), ("backspace", "⌫")
  ])
  func unmodifiedKeysMatchByNameAndSymbol(_ name: String, _ symbol: String) {
    let list = reference()
    let named = list.matching(name).flatMap(\.entries).map(\.keys)
    #expect(!named.isEmpty)
    #expect(named == list.matching(symbol).flatMap(\.entries).map(\.keys))
  }

  @Test func hiddenFeaturesKeepSearchableShortcutsWithSettingsHints() {
    let unavailable = reference(online: nil, extraFeatures: false)
    #expect(unavailable.matching("KLIPY").isEmpty)
    #expect(unavailable.matching("⌘G").isEmpty)
    #expect(unavailable.matching("⌘3").count == 1)
    let hidden = reference(online: false, extraFeatures: false)
    let rows = hidden.matching("KLIPY").flatMap(\.entries)
    #expect(rows.flatMap(\.keys) == ["⌘3", "⌘4", "⌘R"])
    let stickers = localized("Stickers & GIFs")
    let general = localized("General")
    #expect(rows.allSatisfy { $0.hint == localized("Turn on in Settings → \(stickers)") })
    #expect(
      hidden.matching("⌘2").flatMap(\.entries).map(\.hint) == [
        localized("Turn on in Settings → \(general)"), nil
      ])
    #expect(
      hidden.matching("⌘6").flatMap(\.entries)
        .contains {
          $0.title == localized("Your stickers") && $0.hint == nil
        })
    #expect(reference().groups.flatMap(\.entries).allSatisfy { $0.hint == nil })
    #expect(
      hidden.usesForAnotherAction(
        .init(keyCode: UInt32(kVK_ANSI_3), carbonModifiers: UInt32(cmdKey), displayKey: "3")))
  }

  @Test func onboardingUsesManualStepsAndReleasesCommandP() throws {
    let list = reference()
    let setup = try #require(list.groups.first { $0.title == localized("Onboarding") })
    #expect(setup.entries.contains { $0.title == localized("Back") && $0.keys == ["⌘[", "Esc"] })
    #expect(
      setup.entries.contains {
        $0.title == localized("Continue") && $0.keys == [localized("Return")]
      })
    #expect(list.matching("cmd p").isEmpty)
    let open = AppSettings.Shortcut(
      keyCode: UInt32(kVK_ANSI_P), carbonModifiers: UInt32(cmdKey), displayKey: "P")
    #expect(!list.usesForAnotherAction(open))
    #expect(
      reference(opening: open).matching("cmd p").flatMap(\.entries).map(\.title) == [
        localized(.menuOpen)
      ])
  }

  @Test func recordingDoesNotTakeOverLocalCommands() {
    let list = reference()
    func used(_ key: Int, _ label: String, extra: Int = 0) -> Bool {
      list.usesForAnotherAction(
        .init(keyCode: UInt32(key), carbonModifiers: UInt32(cmdKey | extra), displayKey: label))
    }
    #expect(used(kVK_ANSI_Comma, ","))
    #expect(used(kVK_ANSI_Slash, "/"))
    #expect(used(kVK_ANSI_Slash, "?", extra: shiftKey))
    #expect(used(kVK_ANSI_Slash, "/", extra: shiftKey))
    #expect(used(kVK_ANSI_3, "3"))
    #expect(used(kVK_ANSI_C, "C", extra: shiftKey))
    #expect(!used(kVK_ANSI_3, "3", extra: optionKey))
    #expect(!list.usesForAnotherAction(.defaultOpen))
  }

  @Test func practiceHighlightsAvailableControlsAndEndsWithAnEmojiChoice() {
    typealias Topic = PickerGuide.Topic
    #expect(Topic.available(online: true, genmoji: true) == [.search, .online, .genmoji, .pick])
    #expect(Topic.available(online: true, genmoji: false) == [.search, .online, .pick])
    #expect(Topic.available(online: false, genmoji: true) == [.search, .genmoji, .pick])
    #expect(Topic.available(online: false, genmoji: false) == [.search, .pick])
    let shortcuts = reference()
    #expect(Topic.online.keycaps == ["⌘3", "⌘4"])
    for key in Topic.available(online: true, genmoji: true).flatMap(\.keycaps) {
      #expect(!shortcuts.matching(key).isEmpty)
    }
  }
}
