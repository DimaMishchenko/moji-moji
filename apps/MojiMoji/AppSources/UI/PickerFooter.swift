import DesignSystem
import SwiftUI

enum PickerHint: Hashable {
  case update(AppUpdate)
  case recommendation
  case repair(PickerRepair)
  case reviewConnections([PickerRepair])
  case genmoji
  case retryDeletion
  case reload

  static func connectionHints(_ repairs: [PickerRepair]) -> [Self] {
    if repairs.count > 2 { return [.reviewConnections(repairs)] }
    return repairs.map(Self.repair)
  }

  var dismissalHelp: String? {
    switch self {
    case .reload: nil
    case .recommendation: localized("Hide this suggestion for 30 days")
    case .update, .repair, .reviewConnections: localized("Hide for 24 hours")
    case .genmoji, .retryDeletion: localized("Dismiss")
    }
  }

  fileprivate var content: (text: String, symbol: String, tone: PickerHintView.Tone, action: String)
  {
    switch self {
    case .update(let update):
      let text =
        update.installsOnQuit
        ? localized("\(update.version) installs on quit")
        : localized("Version \(update.version) available")
      return (text, "arrow.down.circle", .suggestion, localized("Update…"))
    case .recommendation:
      return (
        localized("Try ChatGPT, OpenAI or Anthropic for more matches."), "sparkles", .suggestion,
        localized("Set Up…")
      )
    case .reviewConnections(let repairs):
      return (
        localized("\(repairs.count) cloud connections paused"), "pause.circle",
        .warning, localized("Review…")
      )
    case .genmoji:
      return (
        localized("Turn on Apple Intelligence to create Genmoji."), "apple.intelligence",
        .suggestion,
        localized("Settings…")
      )
    case .retryDeletion:
      return (localized("Couldn’t remove item"), "trash", .error, localized("Retry"))
    case .reload:
      return (
        localized("Couldn’t load emoji"), "exclamationmark.triangle", .error, localized("Retry")
      )
    case .repair(let repair):
      let name = repair.provider == .chatGPT ? "ChatGPT" : repair.provider.sourceName
      switch repair.action {
      case .signIn:
        return (
          localized("ChatGPT disconnected"), "person.crop.circle.badge.exclamationmark", .warning,
          repair.action.title
        )
      case .updateKey:
        return (localized("\(name) key rejected"), "key.fill", .warning, repair.action.title)
      case .keyAccess:
        return (localized("\(name) access denied"), "key.fill", .warning, repair.action.title)
      case .allowPlan:
        return (
          localized("Allow ChatGPT plan access"), "person.badge.key.fill", .warning,
          repair.action.title
        )
      case .quota:
        return (localized("\(name) limit reached"), "creditcard", .warning, repair.action.title)
      case .billing:
        return (localized("Check Anthropic billing"), "creditcard", .warning, repair.action.title)
      case .usage:
        return (localized("ChatGPT search paused"), "pause.circle", .warning, repair.action.title)
      case .retry:
        return (
          localized("\(name) timed out"), "clock.arrow.circlepath", .warning, repair.action.title
        )
      }
    }
  }
}

struct PickerFooter: View {
  let hints: [PickerHint]
  let onAction: (PickerHint) -> Void
  let onDismiss: (PickerHint) -> Void

  var body: some View {
    if !hints.isEmpty {
      VStack(spacing: .ds.spacing.xxs) {
        ForEach(hints, id: \.self) { hint in
          let content = hint.content
          let help = hint.dismissalHelp
          PickerHintView(
            text: content.text, symbol: content.symbol, tone: content.tone,
            actionTitle: content.action, action: { onAction(hint) },
            dismiss: help == nil ? nil : { onDismiss(hint) },
            dismissalHelp: help ?? localized("Dismiss"))
        }
      }
      .padding(.horizontal, EmojiPickerMetrics.searchHorizontalInset)
      .padding(.top, .ds.spacing.xs)
      .padding(.bottom, .ds.spacing.xxs)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}
