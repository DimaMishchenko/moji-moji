import Foundation

nonisolated struct OnboardingProgress: Codable, Equatable {
  enum Step: String, Codable {
    case welcome, languages, mac, cloud, diagnostics, practice, finished

    var isIntroduction: Bool { self == .welcome || self == .languages }
  }

  var step: Step = .welcome
  var cloud: OnboardingCloudCheckpoint = .intro

  static func load(_ data: Data?, diagnosticsAvailable: Bool) -> Self {
    guard let data, let progress = try? JSONDecoder().decode(Self.self, from: data) else {
      return Self()
    }
    if progress.step == .diagnostics && !diagnosticsAvailable { return Self(step: .practice) }
    return progress
  }

  var isFinished: Bool { step == .finished }

  mutating func continueAfterMac(hasCloud: Bool, diagnosticsAvailable: Bool) {
    if hasCloud {
      continueAfterCloud(diagnosticsAvailable: diagnosticsAvailable)
    } else {
      step = .cloud
    }
  }

  mutating func continueAfterCloud(diagnosticsAvailable: Bool) {
    self = Self(step: diagnosticsAvailable ? .diagnostics : .practice)
  }

  mutating func finish() {
    self = Self(step: .finished)
  }
}
