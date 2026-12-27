import Foundation

nonisolated struct OnboardingProgress: Codable, Equatable {
  enum Step: String, Codable {
    case welcome, languages, mac, cloud, practice, finished

    var isIntroduction: Bool { self == .welcome || self == .languages }
  }

  var step: Step = .welcome
  var cloud: OnboardingCloudCheckpoint = .intro

  static func load(_ data: Data?) -> Self {
    guard let data else { return Self() }
    return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
  }

  var isFinished: Bool { step == .finished }

  mutating func continueAfterMac(hasCloud: Bool) {
    step = hasCloud ? .practice : .cloud
  }

  mutating func startPractice() {
    cloud = .intro
    step = .practice
  }

  mutating func finish() {
    self = Self(step: .finished)
  }
}
