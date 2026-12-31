import AVFoundation
import DesignSystem
import SwiftUI

struct OnboardingAccessPreview: View {
  let isVisible: Bool

  @Environment(\.locale) private var locale
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var playbackChoice: Bool?

  private var autoplay: Bool { !reduceMotion && !voiceOver && OnboardingMotion.canAnimate }
  private var playing: Bool { playbackChoice ?? autoplay }

  var body: some View {
    let appearance = scheme == .dark ? "Dark" : "Light"
    Group {
      if locale.language.languageCode == .english,
        let url = Bundle.main.url(
          forResource: "PermissionWalkthrough-\(appearance)", withExtension: "mp4")
      {
        PermissionMovie(url: url, playing: playing && isVisible)
          .id(url)
      } else {
        AccessStepsPreview(playing: playing && isVisible)
      }
    }
    .allowsHitTesting(false)
    .frame(width: 560, height: locale.language.languageCode == .english ? 224 : 188)
    .clipShape(.rect(cornerRadius: .ds.radius.lg))
    .shadow(.ds.raised)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(
      "Preview. Click plus, choose Moji Moji under Recently Requested, then click Override System Protections. Review all five warnings as you scroll down. Click OK for each, then click Allow."
    )
    .overlay(alignment: .topTrailing) {
      Button {
        playbackChoice = !playing
      } label: {
        Image(systemName: playing ? "pause.fill" : "play.fill")
          .font(.system(size: 12, weight: .semibold))
          .frame(width: 30, height: 30)
          .background(.regularMaterial, in: .circle)
          .contentShape(.circle)
      }
      .buttonStyle(.plain)
      .keyboardActivatable { playbackChoice = !playing }
      .accessibilityLabel(playing ? localized("Pause preview") : localized("Play preview"))
      .help(localized(playing ? "Pause preview" : "Play preview"))
      .padding(.ds.spacing.xs)
    }
    .onChange(of: autoplay) { playbackChoice = nil }

  }
}

private struct AccessStepsPreview: View {
  let playing: Bool
  @State private var step = 1

  var body: some View {
    VStack(spacing: .ds.spacing.md) {
      FullAccessSteps(previewStep: step)
        .frame(width: 434, height: 150)
        .id(step)
        .transition(.opacity)
      HStack(spacing: .ds.spacing.xs) {
        ForEach(1...3, id: \.self) { index in
          Capsule()
            .fill(index == step ? Color.ds.link : .secondary.opacity(0.25))
            .frame(width: index == step ? 20 : 6, height: 6)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.regularMaterial)
    .task(id: playing) {
      while playing {
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
        withAnimation(.easeInOut(duration: .ds.motion.standard)) { step = step % 3 + 1 }
      }
    }
  }
}

private struct PermissionMovie: NSViewRepresentable {
  let url: URL
  let playing: Bool

  final class Coordinator {
    let player = AVQueuePlayer()
    let looper: AVPlayerLooper

    init(url: URL) {
      player.isMuted = true
      player.allowsExternalPlayback = false
      looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(url: url) }

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    view.layer = AVPlayerLayer(player: context.coordinator.player)
    view.wantsLayer = true
    return view
  }

  func updateNSView(_ view: NSView, context: Context) {
    let player = context.coordinator.player
    if playing { player.play() } else { player.pause() }
  }

  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    coordinator.player.pause()
    coordinator.looper.disableLooping()
  }
}
