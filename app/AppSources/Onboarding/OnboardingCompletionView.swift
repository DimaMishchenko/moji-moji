import DesignSystem
import SwiftUI

struct OnboardingCompletionView: View {
  let selection: EmojiSelection
  let shortcut: AppSettings.Shortcut
  let departing: Bool
  let onDone: (OnboardingPick?) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var choiceFrame = CGRect.zero
  @State private var appeared = false

  private var still: Bool { reduceMotion || voiceOver || !OnboardingMotion.canAnimate }

  var body: some View {
    OnboardingPage {
      VStack(spacing: 0) {
        VStack(spacing: 0) {
          chosenGlyph
          Text("You’re all set.")
            .font(.system(size: 38, weight: .bold, design: .rounded))
            .tracking(-1)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, .ds.spacing.xl)
          shortcutHint
            .padding(.top, 22)
        }
        .opacity(departing ? 0 : 1)
        .animation(.easeOut(duration: 0.18), value: departing)
        .padding(.top, 53)
        Spacer(minLength: 0)
        Button("Done", action: finish)
          .buttonStyle(OnboardingPrimaryButtonStyle())
          .keyboardShortcut(.defaultAction)
      }
      .padding(.bottom, 19)
    }
    .onAppear {
      if !still { withAnimation(.spring(duration: 0.7, bounce: 0.22)) { appeared = true } }
    }
  }

  private func finish() {
    guard !departing else { return }
    guard !still, !choiceFrame.isEmpty else { onDone(nil); return }
    onDone(OnboardingPick(selection: selection, choice: choiceFrame))
  }

  private var chosenGlyph: some View {
    OnboardingChoiceGlyph(selection: selection)
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: {
        choiceFrame = $0
      }
      .shadow(.ds.floating)
      .background(alignment: .bottom) {
        Ellipse()
          .fill(.black.opacity(0.13))
          .frame(width: 96, height: 13)
          .blur(radius: 8)
      }
      .scaleEffect(appeared || still ? 1 : 0.45)
      .opacity(appeared || still ? 1 : 0.1)
      .offset(y: appeared || still ? 0 : .ds.spacing.md)
      .frame(height: 130)
      .opacity(departing ? 0 : 1)
      .animation(.linear(duration: 0.024).delay(0.036), value: departing)
      .accessibilityLabel("You picked \(selection.value).")
  }

  private var shortcutHint: some View {
    let spoken = AppSettings.Shortcut.spokenLabel(shortcut.label)
    let sentence: LocalizedStringResource = "Use \(spoken) wherever you type."
    return shortcutSentence(sentence) {
      HStack(spacing: .ds.spacing.xxs) {
        ForEach(shortcut.keycaps.indices, id: \.self) { index in
          Text(verbatim: shortcut.keycaps[index])
            .foregroundStyle(Color.ds.textPrimary)
            .padding(.horizontal, 7)
            .frame(minWidth: 27, minHeight: 24)
            .onboardingCard(cornerRadius: 6)
        }
      }
      .environment(\.layoutDirection, .leftToRight)
      .font(.system(size: 15, weight: .medium))
      .fixedSize()
      .layoutPriority(1)
      .padding(.horizontal, 3)
    }
    .font(.system(size: 17, weight: .medium))
    .foregroundStyle(.secondary)
    .lineLimit(2)
    .minimumScaleFactor(0.8)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(localized(sentence))
  }

}

private func shortcutSentence<Content: View>(
  _ sentence: LocalizedStringResource, @ViewBuilder replacement: @escaping () -> Content
) -> some View {
  var message = sentence
  message.locale = AppLanguage.shared.locale
  var options = AttributedString.LocalizationOptions()
  options.applyReplacementIndexAttribute = true
  let text = AttributedString(localized: message, options: options)
  return HStack(spacing: 0) {
    ForEach(Array(text.runs.enumerated()), id: \.offset) { _, run in
      if run.replacementIndex != nil {
        replacement()
      } else {
        Text(verbatim: String(text[run.range].characters))
      }
    }
  }
}
