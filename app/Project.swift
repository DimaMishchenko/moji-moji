import ProjectDescription

let appBundleID = "com.dimasike.mojimoji"
let baseSettings: SettingsDictionary = [
  "ARCHS": "arm64",
  "CODE_SIGN_IDENTITY": "Apple Development: Dmytro Mishchenko (K2R6A39AKU)",
  "CODE_SIGN_STYLE": "Manual",
  "SWIFT_APPROACHABLE_CONCURRENCY": "YES",
  "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
  "STRING_CATALOG_GENERATE_SYMBOLS": "YES"
]

let project = Project(
  name: "MojiMoji",
  organizationName: "dimasike",
  packages: [
    .package(path: "../dictionary"),
    .remote(url: "https://github.com/getsentry/sentry-cocoa", requirement: .exact("9.38.0")),
    .remote(url: "https://github.com/sparkle-project/Sparkle", requirement: .exact("2.11.1"))
  ],
  targets: [
    .target(
      name: "AccessibilitySupport",
      destinations: [.mac],
      product: .framework,
      bundleId: "\(appBundleID).AccessibilitySupport",
      deploymentTargets: .macOS("26.0"),
      buildableFolders: [
        "Feature/AccessibilitySupport/Sources"
      ],
      settings: .settings(base: baseSettings)
    ),
    .target(
      name: "DesignSystem",
      destinations: [.mac],
      product: .staticFramework,
      bundleId: "\(appBundleID).DesignSystem",
      deploymentTargets: .macOS("26.0"),
      buildableFolders: [
        "Feature/DesignSystem/Sources"
      ],
      settings: .settings(base: baseSettings)
    ),
    .target(
      name: "MojiMoji",
      destinations: [.mac],
      product: .app,
      bundleId: appBundleID,
      deploymentTargets: .macOS("26.0"),
      infoPlist: .extendingDefault(
        with: [
          "CFBundleDisplayName": .string("$(PRODUCT_NAME)"),
          "CFBundleShortVersionString": .string("$(MARKETING_VERSION)"),
          "CFBundleVersion": .string("$(CURRENT_PROJECT_VERSION)"),
          "NSHumanReadableCopyright": .string("Copyright © 2026 Dimasike"),
          "LSUIElement": .boolean(true),
          "LSApplicationCategoryType": .string("public.app-category.utilities"),
          "SUFeedURL": .string("$(MOJI_UPDATE_FEED)"),
          "SUPublicEDKey": .string("dP0rVI+yotaCvX79My9Wzhu3pEvK5njlhErUr23XQUE="),
          "SUEnableAutomaticChecks": .boolean(true),
          "SUAutomaticallyUpdate": .boolean(false),
          "SUVerifyUpdateBeforeExtraction": .boolean(true),
          "SURequireSignedFeed": .boolean(true),
          "SURequireFeedBundleIdentifier": .boolean(true),
          "SUAllowsPackageUpdates": .boolean(false)
        ]
      ),
      buildableFolders: [
        "AppSources",
        "Resources"
      ],
      dependencies: [
        .package(product: "EmojiDictionarySearch"),
        .package(product: "SentrySPM"),
        .package(product: "Sparkle"),
        .target(name: "AccessibilitySupport"),
        .target(name: "DesignSystem")
      ],
      settings: .settings(
        base: baseSettings.merging([
          "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "",
          "MARKETING_VERSION": "0.1.0",
          "CURRENT_PROJECT_VERSION": "1",
          "MOJI_UPDATE_FEED": "",
          "SWIFT_EMIT_LOC_STRINGS": "YES",
          "PRODUCT_NAME": "Moji Moji",
          "PRODUCT_MODULE_NAME": "$(TARGET_NAME)",
          "EXECUTABLE_NAME": "$(TARGET_NAME)"
        ]),
        configurations: [
          .debug(name: "Debug"),
          .release(name: "Release", settings: ["ENABLE_HARDENED_RUNTIME": "YES"])
        ]
      )
    ),
    .target(
      name: "MojiMojiTests",
      destinations: [.mac],
      product: .unitTests,
      bundleId: "\(appBundleID).Tests",
      deploymentTargets: .macOS("26.0"),
      buildableFolders: [
        "Feature/MojiMojiTests"
      ],
      dependencies: [
        .target(name: "MojiMoji")
      ],
      settings: .settings(base: baseSettings)
    ),
    .target(
      name: "AccessibilitySupportTests",
      destinations: [.mac],
      product: .unitTests,
      bundleId: "\(appBundleID).AccessibilitySupportTests",
      deploymentTargets: .macOS("26.0"),
      buildableFolders: [
        "Feature/AccessibilitySupport/Tests"
      ],
      dependencies: [
        .target(name: "AccessibilitySupport")
      ],
      settings: .settings(base: baseSettings)
    ),
    .target(
      name: "DesignSystemTests",
      destinations: [.mac],
      product: .unitTests,
      bundleId: "\(appBundleID).DesignSystemTests",
      deploymentTargets: .macOS("26.0"),
      buildableFolders: [
        "Feature/DesignSystem/Tests"
      ],
      dependencies: [
        .target(name: "DesignSystem")
      ],
      settings: .settings(base: baseSettings)
    )
  ],
  schemes: [
    Scheme.scheme(
      name: "MojiMoji",
      buildAction: .buildAction(
        targets: [
          .target("MojiMoji")
        ]
      ),
      testAction: .targets(
        [
          .testableTarget(target: .target("MojiMojiTests"))
        ]
      )
    ),
    Scheme.scheme(
      name: "AccessibilitySupport",
      buildAction: .buildAction(
        targets: [
          .target("AccessibilitySupport"),
          .target("AccessibilitySupportTests")
        ]
      ),
      testAction: .targets(
        [
          .testableTarget(target: .target("AccessibilitySupportTests"))
        ]
      )
    ),
    Scheme.scheme(
      name: "DesignSystem",
      buildAction: .buildAction(
        targets: [
          .target("DesignSystem"),
          .target("DesignSystemTests")
        ]
      ),
      testAction: .targets(
        [
          .testableTarget(target: .target("DesignSystemTests"))
        ]
      )
    )
  ],
  resourceSynthesizers: []
)
