import DesignSystem
import SwiftUI

@Observable
final class PickerGuide {
  static let pulseDuration: TimeInterval = 0.8

  enum Topic {
    case search, online, genmoji, pick

    static func available(online: Bool, genmoji: Bool) -> [Self] {
      var topics: [Self] = [.search]
      if online { topics.append(.online) }
      if genmoji { topics.append(.genmoji) }
      topics.append(.pick)
      return topics
    }

    var title: String {
      switch self {
      case .search: localized("Search")
      case .online: localized("GIFs and stickers")
      case .genmoji: localized("Genmoji")
      case .pick: localized("Search")
      }
    }

    var instruction: String {
      switch self {
      case .search: localized("Type a word or phrase.")
      case .online: localized("Use the same search for both.")
      case .genmoji: localized("Describe an emoji to create it.")
      case .pick: localized("Type a word to find an emoji.")
      }
    }

    var keycaps: [String] {
      switch self {
      case .search: ["⌘F"]
      case .online: [PickerDestination.gifs.shortcut, PickerDestination.onlineStickers.shortcut]
      case .genmoji: ["⌘G"]
      case .pick: []
      }
    }
  }

  enum Practice: Equatable {
    case empty, searching, noResults, unavailable
    case match(String)

    var hasMatches: Bool {
      if case .match = self { return true }
      return false
    }
  }

  let topics: [Topic]
  private(set) var position = 0
  var practice: Practice = .empty

  init(online: Bool, genmoji: Bool) {
    topics = Topic.available(online: online, genmoji: genmoji)
  }

  var selected: Topic { topics[position] }
  var isPracticing: Bool { selected == .pick }
  var lastTip: Bool { position == topics.count - 2 }

  func shows(_ topic: Topic) -> Bool {
    !isPracticing && topics.contains(topic)
  }

  func advance() {
    guard !isPracticing else { return }
    position += 1
  }

  func goBack() -> Bool {
    guard position > 0 else { return false }
    practice = .empty
    position -= 1
    return true
  }

  func feedback(
    query: String, content: MojiMojiContent, selection: EmojiSelection?, dictionaryFailed: Bool
  ) -> Practice {
    guard isPracticing else { return .empty }
    if dictionaryFailed { return .unavailable }
    guard EmojiSearchQuery.normalized(query)?.isEmpty == false else { return .empty }
    if content.isPreparing { return .searching }
    guard let first = content.navigationLayout.firstItem else { return .noResults }
    return .match(selection?.value ?? first.selection.value)
  }

  func accepts(_ selection: EmojiSelection, query: String, content: MojiMojiContent) -> Bool {
    guard isPracticing, EmojiSearchQuery.normalized(query)?.isEmpty == false,
      !content.isPreparing, selection.asset == nil, !selection.isSymbol, !selection.isKaomoji
    else { return false }
    return content.sections.contains { section in
      section.id == "search" && section.items.contains { $0.selection == selection }
    }
  }
}

extension EnvironmentValues {
  @Entry var pickerGuide: PickerGuide?
  @Entry var pulsePracticeSelection = false
}

private struct HighlightBounds: PreferenceKey {
  static let defaultValue: Anchor<CGRect>? = nil

  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = nextValue() ?? value
  }
}

struct GuideHighlight: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let ink = scheme == .dark ? Color.cyan : Color.ds.link
    Capsule()
      .stroke(ink, lineWidth: 2)
      .shadow(color: ink.opacity(0.45), radius: 4)
      .padding(-2)
      .anchorPreference(key: HighlightBounds.self, value: .bounds) { $0 }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct PickerTip: View {
  let topic: PickerGuide.Topic
  let target: CGRect
  let size: CGSize
  @Environment(\.colorScheme) private var scheme
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let search = topic == .search || topic == .pick
    let margin = (size.width - EmojiPickerMetrics.contentWidth) / 2
    let x = search ? margin / 2 : size.width - margin / 2
    let top = target.maxY + 19
    ZStack(alignment: .topLeading) {
      arrow(from: CGPoint(x: x, y: top - 13), search: search)
        .stroke(
          scheme == .dark ? Color.cyan : Color.ds.link,
          style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
        )
        .accessibilityHidden(true)
      VStack(spacing: .ds.spacing.xs) {
        Text(topic.title)
          .font(.system(size: 17, weight: .bold, design: .rounded))
        Text(topic.instruction)
          .font(.system(size: 14))
          .foregroundStyle(.primary.opacity(0.82))
          .lineSpacing(1)
        HStack(spacing: .ds.spacing.xs) {
          ForEach(topic.keycaps, id: \.self) { key in
            Text(verbatim: key)
              .environment(\.layoutDirection, .leftToRight)
              .font(.ds.callout.weight(.medium))
              .padding(.horizontal, .ds.spacing.sm)
              .frame(height: 24)
              .onboardingCard(cornerRadius: 7)
          }
        }
        .padding(.top, .ds.spacing.xs)
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(width: margin - 28)
      .offset(x: x - (margin - 28) / 2, y: top)
      .accessibilityElement(children: .combine)
    }
    .allowsHitTesting(false)
  }

  private func arrow(from start: CGPoint, search: Bool) -> Path {
    let leading = direction == .rightToLeft ? size.width - target.maxX : target.minX
    let tip =
      search
      ? CGPoint(x: leading - 10, y: target.midY)
      : CGPoint(x: leading + target.width / 2 + 1, y: target.minY - 9)
    var path = Path()
    path.move(to: start)
    if search {
      path.addCurve(
        to: tip, control1: CGPoint(x: start.x + 7, y: start.y - 36),
        control2: CGPoint(x: tip.x - 26, y: tip.y - 16))
      path.addLine(to: CGPoint(x: tip.x - 6, y: tip.y - 11))
      path.move(to: tip)
      path.addLine(to: CGPoint(x: tip.x - 13, y: tip.y + 2))
    } else {
      path.addCurve(
        to: tip, control1: CGPoint(x: start.x - 9, y: start.y - 54),
        control2: CGPoint(x: tip.x + 30, y: tip.y - 39))
      path.addLine(to: CGPoint(x: tip.x + 2, y: tip.y - 13))
      path.move(to: tip)
      path.addLine(to: CGPoint(x: tip.x + 12, y: tip.y - 4))
    }
    return path
  }
}

struct OnboardingPickerView: View {
  let controller: OnboardingController
  @State private var presentation = MojiMojiPanelPresentation()
  @State private var pulseSelection = false
  @State private var guide: PickerGuide
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

  init(controller: OnboardingController) {
    self.controller = controller
    _guide = State(
      initialValue: PickerGuide(
        online: controller.settings.showOnlineMedia && KlipyClient.configured != nil,
        genmoji: NativeGenmoji.availability == .available))
  }

  private var motion: Bool { !reduceMotion && !voiceOver && OnboardingMotion.canAnimate }
  private var margin: CGFloat { (OnboardingView.size.width - EmojiPickerMetrics.contentWidth) / 2 }

  var body: some View {
    VStack(spacing: 0) {
      header
      MojiMojiView(
        contentWidth: EmojiPickerMetrics.contentWidth, settings: controller.settings,
        searchStore: controller.searchStore, usageStore: controller.usageStore,
        onSelectEmoji: { selection, _ in controller.finishPractice(selection) },
        onCreateGenmoji: { _ in }, onClose: back,
        allowsRichContent: false, defaultSkinTone: controller.settings.defaultSkinTone,
        onOpenSettings: nil
      )
      .environment(\.mojiMojiPresentation, presentation)
      .environment(\.pickerGuide, guide)
      .environment(\.pulsePracticeSelection, pulseSelection)
      .allowsHitTesting(guide.isPracticing)
      .accessibilityHidden(true, isEnabled: !guide.isPracticing)
      .clipShape(RoundedRectangle(cornerRadius: 20))
      .onboardingCard(cornerRadius: 20)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .overlayPreferenceValue(HighlightBounds.self) { bounds in
      if let bounds {
        GeometryReader { proxy in
          PickerTip(topic: guide.selected, target: proxy[bounds], size: proxy.size)
            .id(guide.selected)
            .transition(.opacity)
        }
        .allowsHitTesting(false)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if !guide.isPracticing {
        Button(action: guide.advance) {
          HStack(spacing: .ds.spacing.xs) {
            Text(guide.lastTip ? localized("Try it") : localized("Next"))
              .lineLimit(1)
              .minimumScaleFactor(0.75)
            Image(systemName: "arrow.forward").font(.ds.callout.weight(.bold))
          }
        }
        .buttonStyle(OnboardingPrimaryButtonStyle())
        .keyboardActivatable(guide.advance)
        .keyboardShortcut(.defaultAction)
        .frame(width: margin - 24)
        .padding(.horizontal, 12)
        .padding(.bottom, 28)
      }
    }
    .overlay(alignment: .leading) {
      if case .match(let emoji) = guide.practice {
        VStack(spacing: .ds.spacing.sm) {
          Text(verbatim: emoji)
            .font(.system(size: 64))
            .id(emoji)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
            .accessibilityHidden(true)
          Text("Pick an emoji or press Return.")
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: margin - 28)
        .padding(.horizontal, 14)
        .allowsHitTesting(false)
      }
    }
    .animation(motion ? .easeInOut(duration: 0.2) : nil, value: guide.position)
    .animation(motion ? .easeOut(duration: 0.16) : nil, value: guide.practice)
    .task(id: guide.practice) {
      guard motion, guide.practice.hasMatches else { return }
      do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
      guard motion, guide.practice.hasMatches else { return }
      pulseSelection = true
      try? await Task.sleep(for: .seconds(PickerGuide.pulseDuration))
      pulseSelection = false
    }
    .onChange(of: announcement, initial: true) {
      if voiceOver { AccessibilityNotification.Announcement(announcement).post() }
    }
  }

  private var announcement: String {
    if guide.isPracticing {
      switch guide.practice {
      case .empty: return localized("Type a word to find an emoji.")
      case .searching: return localized("Searching…")
      case .noResults: return localized("Try another word or phrase.")
      case .unavailable: return localized("Couldn’t load emoji") + ". " + localized("Retry")
      case .match: return localized("Pick an emoji or press Return.")
      }
    }
    return guide.selected.title + ". " + guide.selected.instruction
  }

  private func back() {
    if !guide.goBack() { controller.closePracticePicker() }
  }

  private var header: some View {
    VStack(spacing: .ds.spacing.xs) {
      Text(guide.isPracticing ? localized("Your turn!") : localized("Meet your picker."))
        .font(.system(size: 18, weight: .bold, design: .rounded))
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 5) {
        ForEach(guide.topics.indices, id: \.self) { index in
          Capsule()
            .fill(.primary.opacity(index == guide.position ? 0.85 : 0.22))
            .frame(width: index == guide.position ? 16 : 5, height: 5)
        }
      }
      .accessibilityHidden(true)
    }
    .multilineTextAlignment(.center)
    .minimumScaleFactor(0.8)
    .lineLimit(2)
    .padding(.horizontal, 112)
    .frame(maxWidth: .infinity)
    .frame(height: 56)
    .overlay(alignment: .topLeading) {
      Button(action: back) {
        Image(systemName: "chevron.backward")
          .font(.system(size: 14, weight: .semibold))
          .frame(width: 28, height: 28)
          .onboardingCard(cornerRadius: 14)
          .contentShape(.circle)
      }
      .buttonStyle(.plain)
      .keyboardActivatable(back)
      .accessibilityLabel("Back")
      .help(localized("Back") + "  Esc")
      .padding(.top, 3)
      .padding(.leading, 82)
      .onboardingToolbarInset()
    }
  }
}
