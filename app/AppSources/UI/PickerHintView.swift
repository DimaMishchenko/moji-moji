import DesignSystem
import SwiftUI

struct PickerHintView: View {
  enum Control { case action, dismiss }

  enum Tone {
    case suggestion, warning, error

    var tint: Color {
      switch self {
      case .suggestion: Color.ds.raw.purple
      case .warning: Color.ds.warning
      case .error: Color.ds.danger
      }
    }

    var ink: Color {
      tint.mix(with: Color.ds.textPrimary, by: 0.53, in: .device)
    }
  }

  @Environment(\.colorScheme) private var appearance
  @Environment(\.colorSchemeContrast) private var contrast

  let text: String
  let symbol: String
  let tone: Tone
  let actionTitle: String
  let action: () -> Void
  let dismiss: (() -> Void)?
  var dismissalHelp = localized("Dismiss")
  var focusedControl: Control?

  private var surface: Color {
    let light = appearance == .light
    let base = light ? Color.ds.raw.white : Color.ds.background
    let amount = contrast == .increased ? 0.04 : 0.095
    return base.mix(with: tone.tint, by: amount, in: .device)
  }

  var body: some View {
    HStack(spacing: 0) {
      Image(systemName: symbol)
        .font(.ds.body.weight(.semibold))
        .foregroundStyle(tone.ink)
        .frame(width: .ds.spacing.lg)
        .accessibilityHidden(true)
      Text(text)
        .font(.ds.callout.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, .ds.spacing.xs)
      Button(action: action) {
        Text(actionTitle)
          .font(.ds.caption.weight(.semibold))
          .foregroundStyle(Color.ds.textPrimary)
          .padding(.horizontal, .ds.spacing.xs)
          .frame(minHeight: 22)
          .background(tone.tint.opacity(contrast == .increased ? 0.08 : 0.15), in: Capsule())
          .contentShape(Capsule())
      }
      .fixedSize()
      .overlay {
        if focusedControl == .action {
          Capsule().strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false)
        }
      }
      .accessibilityLabel(actionTitle + " " + text)
      if let dismiss {
        Button(action: dismiss) {
          Image(systemName: "xmark")
            .font(.ds.caption.weight(.bold))
            .foregroundStyle(Color.ds.textPrimary.opacity(contrast == .increased ? 1 : 0.78))
            .frame(width: EmojiPickerMetrics.actionSize, height: EmojiPickerMetrics.actionSize)
            .contentShape(Rectangle())
        }
        .overlay {
          if focusedControl == .dismiss {
            Circle().strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false)
          }
        }
        .accessibilityLabel("Dismiss \(text)")
        .help(dismissalHelp)
        .accessibilityHint(dismissalHelp)
      }
    }
    .buttonStyle(.plain)
    .foregroundStyle(Color.ds.textPrimary)
    .padding(.leading, .ds.spacing.xs)
    .padding(.trailing, dismiss == nil ? .ds.spacing.xs : 0)
    .padding(.vertical, .ds.spacing.xs)
    .frame(maxWidth: .infinity, minHeight: EmojiPickerMetrics.selectionSize.height)
    .background(surface, in: RoundedRectangle(cornerRadius: .ds.radius.md))
    .overlay {
      RoundedRectangle(cornerRadius: .ds.radius.md)
        .strokeBorder(
          tone.ink.opacity(contrast == .increased ? 0.8 : 0.22), lineWidth: .ds.stroke.hairline
        )
        .allowsHitTesting(false)
    }
    .accessibilityElement(children: .contain)
  }
}
