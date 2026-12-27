import DesignSystem
import SwiftUI

struct OnboardingWelcomeView: View {
  let motion: OnboardingMotion.Timeline?
  let isVisible: Bool
  let onSelect: () -> Void
  let onContinue: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var selected = 0
  @State private var paused = false
  @State private var playback = 0
  @State private var results: [String: [String]] = [examples[0].term: [OnboardingHighFive.wave]]

  private static let language = OnboardingLanguage.all.first
  private static let examples = language?.welcome ?? ["hello"]
  private static let rightToLeft =
    Locale.Language(identifier: language?.language.profile ?? "en").characterDirection
    == .rightToLeft
  private var allowsAnimation: Bool { !reduceMotion && !voiceOver && OnboardingMotion.canAnimate }
  private var canRotate: Bool {
    isVisible && motion == nil && allowsAnimation && !paused && !results.isEmpty
  }

  var body: some View {
    let time = motion?.elapsed ?? 3
    OnboardingPage {
      VStack(spacing: 0) {
        HStack(spacing: 6) {
          OnboardingAppIcon(size: 35)
          Text(.appName)
            .font(.system(size: 17, weight: .semibold))
        }
        .greet(at: time, start: 1.77)
        Text("Find the emoji you mean.")
          .font(.system(size: 41, weight: .bold, design: .rounded))
          .tracking(-1)
          .accessibilityAddTraits(.isHeader)
          .padding(.top, .ds.spacing.sm)
          .greet(at: time, start: 1.84)

        Spacer()
        SearchPreview(
          example: Self.examples[selected], results: results, greeting: selected == 0,
          rightToLeft: Self.rightToLeft,
          animated: playback > 0 && isVisible && allowsAnimation, motion: motion
        )
        .id(playback)
        .greet(at: time, start: 1.69)
        .accessibilityHidden(true)
        .padding(.top, 6)
        exampleButtons
          .padding(.top, 41)
        Spacer()

        Button("Continue", action: onContinue)
          .buttonStyle(OnboardingPrimaryButtonStyle())
          .keyboardShortcut(.defaultAction)
          .greet(at: time, start: 2.01)
      }
      .padding(.top, 17)
      .padding(.bottom, .ds.spacing.xl)
    }
    .task {
      guard let language = Self.language else { return }
      let queries = Self.examples.map(\.term) + Self.examples.compactMap(\.opening)
      var loaded = await language.results(for: queries)
      guard !Task.isCancelled, let greeting = queries.first, let wave = loaded[greeting]?.first
      else { return }
      loaded[greeting] = [wave]
      results = loaded
    }
    .task(id: canRotate) {
      guard canRotate else { return }
      while !Task.isCancelled {
        let example = Self.examples[selected]
        let dwell =
          switch selected {
          case 0: 1420
          case 1: 1500
          default: (example.opening == nil ? 0 : 1250) + min(2550, 1670 + example.term.count * 49)
          }
        do { try await Task.sleep(for: .milliseconds(dwell)) } catch { return }
        selected = (selected + 1) % Self.examples.count
        playback += 1
      }
    }
  }

  private var exampleButtons: some View {
    let indices = Self.examples.indices
    return ViewThatFits(in: .horizontal) {
      row(indices, compact: false).fixedSize()
      row(indices, compact: true).fixedSize()
      VStack(spacing: .ds.spacing.xs) {
        row(indices.prefix(3), compact: true)
        row(indices.dropFirst(3), compact: true)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Search examples")
  }

  private func row(_ indices: Range<Int>, compact: Bool) -> some View {
    HStack(spacing: .ds.spacing.sm) {
      ForEach(indices, id: \.self) { position in
        let example = Self.examples[position]
        let active = position == selected
        Button {
          onSelect()
          paused = true
          selected = position
          playback += 1
        } label: {
          Text(verbatim: example.term)
            .font(.system(size: compact ? 14 : 16, weight: .medium))
            .foregroundStyle(active ? Color.ds.link : Color.ds.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 10 : 13)
            .frame(minWidth: 56, minHeight: 40)
            .background(active ? Color.blue.opacity(0.13) : Color.clear, in: Capsule())
            .onboardingCard(cornerRadius: 20)
            .overlay {
              if active {
                Capsule().strokeBorder(Color.blue.opacity(0.65), lineWidth: .ds.stroke.regular)
              }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .greet(at: motion?.elapsed ?? 3, start: 1.89 + 0.027 * Double(position))
        .accessibilityValue(
          Text(verbatim: results[example.term, default: []].joined(separator: " "))
        )
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
  }
}

private extension View {
  func greet(at time: TimeInterval, start: TimeInterval) -> some View {
    opacity(MotionCurve.smooth(time, start, start + 0.25))
      .offset(y: 15 * (1 - MotionCurve.smooth(time, start, start + 0.32)))
      .allowsHitTesting(time >= start)
  }
}

private struct SearchPreview: View {
  let example: OnboardingSearchExample
  let results: [String: [String]]
  let greeting: Bool
  let rightToLeft: Bool
  let animated: Bool
  let motion: OnboardingMotion.Timeline?
  @State private var typed = ""
  @State private var resultTerm: String?

  private var query: String {
    if let motion {
      let count = Int(MotionCurve.progress(motion.elapsed, 1.76, 2.12) * Double(example.term.count))
      return String(example.term.prefix(count))
    }
    return animated ? typed : example.term
  }

  private var glyphs: [String] {
    guard let term = animated ? resultTerm : example.term else { return [] }
    return results[term, default: []]
  }

  private var resultWidth: CGFloat {
    let count = results[example.term]?.count ?? 0
    return CGFloat(count * 43 + max(0, count - 1) * 10)
  }

  var body: some View {
    HStack(spacing: .ds.spacing.md) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 24, weight: .semibold))
        .foregroundStyle(.secondary)
      searchText
        .font(.system(size: 34, weight: .medium))
        .tracking(-0.9)
        .lineLimit(1)
        .minimumScaleFactor(0.48)
        .overlay(alignment: rightToLeft ? .leading : .trailing) {
          Capsule()
            .fill(.blue)
            .frame(width: 2, height: 34)
            .offset(x: rightToLeft ? -5 : 5)
            .opacity(query == example.term ? 0 : 1)
        }
        .frame(maxWidth: .infinity, alignment: rightToLeft ? .trailing : .leading)
      HStack(spacing: 10) {
        ForEach(glyphs, id: \.self) { glyph in
          Text(verbatim: glyph)
            .font(.system(size: greeting ? 70 : 43))
            .fixedSize()
            .shadow(color: .black.opacity(0.12), radius: 8, y: 7)
            .onGeometryChange(for: CGPoint.self) { proxy in
              let frame = proxy.frame(in: .global)
              return CGPoint(x: frame.midX, y: frame.midY)
            } action: {
              if greeting { motion?.handTarget = $0 }
            }
            .opacity(motion == nil && (!greeting || query == example.term) ? 1 : 0)
            .transition(.scale(scale: 0.72).combined(with: .opacity))
        }
      }
      .frame(minWidth: greeting ? 70 : resultWidth, alignment: .trailing)
      .layoutPriority(1)
    }
    .padding(.leading, 28)
    .padding(.trailing, .ds.spacing.xl)
    .frame(width: 494, height: 90)
    .onboardingCard(cornerRadius: 45)
    .task(id: animated) {
      guard animated else { return }
      do { try await play() } catch { return }
    }
  }

  @ViewBuilder private var searchText: some View {
    if let opening = example.opening, example.term.hasSuffix(opening) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 0) {
          if query == example.term {
            let addition = example.remainder
            Text(verbatim: addition.trimmingCharacters(in: .whitespaces))
              .padding(.trailing, addition.last?.isWhitespace == true ? 8 : 0)
              .transition(.opacity.combined(with: .offset(x: -8)))
          }
          Text(verbatim: query == example.term ? opening : query)
        }
        .fixedSize()
        Text(verbatim: query)
          .contentTransition(.interpolate)
      }
    } else {
      Text(verbatim: query)
    }
  }

  private func play() async throws {
    typed = ""
    resultTerm = nil
    if let opening = example.opening {
      try await type(opening, duration: max(145, opening.count * 39))
      reveal(opening)
      try await Task.sleep(for: .milliseconds(970))
      if example.term.hasSuffix(opening) {
        withAnimation(.spring(duration: 0.4, bounce: 0.08)) { typed = example.term }
        try await Task.sleep(for: .milliseconds(310))
        reveal(example.term)
        return
      }
    }
    let rest = example.remainder
    try await type(rest, duration: min(415, max(180, rest.count * 44)))
    reveal(example.term)
  }

  private func type(_ text: String, duration: Int) async throws {
    for character in text {
      try await Task.sleep(for: .milliseconds(duration / text.count))
      typed.append(character)
    }
  }

  private func reveal(_ term: String) {
    withAnimation(.spring(duration: 0.45, bounce: 0.19)) { resultTerm = term }
  }
}
