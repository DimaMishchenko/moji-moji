// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "EmojiDictionary",
  platforms: [
    .macOS(.v13), .iOS(.v16), .tvOS(.v16), .watchOS(.v9), .visionOS(.v1)
  ],
  products: [
    .library(name: "EmojiDictionary", targets: ["EmojiDictionary", "EmojiDictionaryDescriptions"]),
    .library(name: "EmojiDictionarySearch", targets: ["EmojiDictionary"])
  ],
  targets: [
    .target(name: "EmojiDictionary", resources: [.process("Resources")]),
    .target(
      name: "EmojiDictionaryDescriptions", dependencies: ["EmojiDictionary"],
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "EmojiDictionaryTests",
      dependencies: ["EmojiDictionary", "EmojiDictionaryDescriptions"],
      path: "tests/EmojiDictionaryTests"
    )
  ]
)
