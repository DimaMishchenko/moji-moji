import DesignSystem
import SwiftUI

struct OnboardingLanguagesView: View {
  let onBack: () -> Void
  let onContinue: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.layoutDirection) private var layoutDirection
  @Namespace private var flags
  @State private var gallery = OnboardingLanguageGallery()
  @State private var answers: [String: [String: [String]]] = [:]
  @State private var hovered: String?
  @State private var entered = false

  var body: some View {
    OnboardingPage(onBack: onBack) {
      VStack(spacing: 0) {
        Text("\(gallery.languages.count) languages. All offline.")
          .font(.system(size: 39, weight: .bold, design: .rounded))
          .tracking(-1)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .accessibilityAddTraits(.isHeader)
          .frame(height: 48)
        cards
        flagRows
        Spacer(minLength: .ds.spacing.sm)
        Button("Continue", action: onContinue)
          .buttonStyle(OnboardingPrimaryButtonStyle())
          .keyboardShortcut(.defaultAction)
      }
      .padding(.bottom, .ds.spacing.xl)
    }
    .onAppear {
      withAnimation(reduceMotion ? nil : .spring(duration: 0.62, bounce: 0.14)) {
        entered = true
      }
    }
  }

  private var cards: some View {
    HStack(spacing: 13) {
      ForEach(gallery.featured, id: \.self) { position in
        let language = gallery.languages[position]
        let example = gallery.example(at: position)
        let centered = position == 1
        let isLeft = (position == 0) == (layoutDirection == .leftToRight)
        let side = CGFloat(position - 1) * (layoutDirection == .leftToRight ? 1 : -1)
        let results = answers[language.id]?[example] ?? []
        Button {
          choose(position)
        } label: {
          VStack(spacing: 0) {
            Text(verbatim: language.name)
              .font(.system(size: centered ? 14 : 13, weight: .medium))
              .foregroundStyle(.secondary)
            Text(verbatim: example)
              .font(.system(size: centered ? 25 : 23, weight: .bold, design: .rounded))
              .tracking(-0.65)
              .lineLimit(1)
              .minimumScaleFactor(0.55)
              .frame(height: 52)
            HStack(spacing: .ds.spacing.sm) {
              ForEach(results, id: \.self) { glyph in
                Text(verbatim: glyph)
                  .font(.system(size: centered ? 34 : 31))
                  .shadow(color: .black.opacity(0.13), radius: 3, y: 3)
                  .transition(.scale(scale: 0.8).combined(with: .opacity))
              }
            }
            .frame(height: 42)
          }
          .id(example)
          .padding(.top, 21)
          .padding(.horizontal, 12)
          .frame(width: centered ? 196 : 178, height: centered ? 174 : 160)
          .onboardingCard(cornerRadius: 28)
          .overlay(alignment: .top) {
            flag(language, size: centered ? 46 : 42)
              .offset(y: -24)
          }
          .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(
          centered ? nil : KeyboardShortcut(isLeft ? .leftArrow : .rightArrow, modifiers: [])
        )
        .keyboardActivatable { choose(position) }
        .accessibilityLabel(Text(verbatim: language.name))
        .accessibilityValue(Text(verbatim: ([example] + results).joined(separator: " ")))
        .accessibilityHint(
          centered ? localized("Show another example") : localized("Bring to center")
        )
        .scaleEffect(hovered == language.id && !reduceMotion ? 1.035 : 1)
        .rotationEffect(.degrees(entered ? side * 7.5 : 0))
        .offset(x: entered ? 0 : -side * 180, y: centered ? 11 : 33)
        .opacity(entered || centered ? 1 : 0)
        .zIndex(centered ? 1 : 0)
        .onHover { hover(language, $0) }
        .task(id: language.id) {
          guard answers[language.id] == nil else { return }
          let results = await OnboardingLanguage.results(for: language.cards, using: .shared)
          guard !Task.isCancelled else { return }
          withAnimation(reduceMotion ? nil : .easeOut(duration: .ds.motion.quick)) {
            answers[language.id] = results
          }
        }
      }
    }
    .frame(height: 235)
    .simultaneousGesture(
      DragGesture(minimumDistance: 28)
        .onEnded { value in
          let distance = value.translation
          guard abs(distance.width) > abs(distance.height) else { return }
          choose((distance.width > 0) == (layoutDirection == .leftToRight) ? 0 : 2)
        })
  }

  private var flagRows: some View {
    VStack(spacing: 2) {
      ForEach(gallery.rows, id: \.lowerBound) { row in
        HStack(spacing: 2) {
          ForEach(row, id: \.self) { position in
            let language = gallery.languages[position]
            let distance = CGFloat(position - row.lowerBound) - CGFloat(row.count - 1) / 2
            let active = hovered == language.id
            Button {
              choose(position)
            } label: {
              flag(language, size: 26)
                .rotationEffect(.degrees(distance * 1.2))
                .scaleEffect(active && !reduceMotion ? 1.2 : 1)
                .frame(width: 44, height: 40)
                .background(active ? Color.primary.opacity(0.08) : Color.clear, in: .circle)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardActivatable { choose(position) }
            .offset(y: 8 - 0.34 * distance * distance)
            .accessibilityLabel(Text(verbatim: language.name))
            .accessibilityHint("Show examples")
            .help(language.name)
            .onHover { hover(language, $0) }
          }
        }
      }
    }
    .frame(height: 94)
    .opacity(entered ? 1 : 0)
    .offset(y: entered ? 0 : 12)
  }

  private func flag(_ language: OnboardingLanguage, size: CGFloat) -> some View {
    Text(verbatim: language.flag)
      .font(.system(size: size))
      .fixedSize()
      .shadow(color: .black.opacity(0.15), radius: 3, y: 4)
      .matchedGeometryEffect(id: language.id, in: flags, properties: .position)
      .id(language.id)
  }

  private func hover(_ language: OnboardingLanguage, _ active: Bool) {
    guard active || hovered == language.id else { return }
    withAnimation(reduceMotion ? nil : .easeOut(duration: .ds.motion.quick)) {
      hovered = active ? language.id : nil
    }
  }

  private func choose(_ position: Int) {
    hovered = nil
    withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.12)) {
      gallery.select(position)
    }
  }
}
