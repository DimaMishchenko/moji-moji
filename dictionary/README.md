# EmojiDictionary for Swift

The `EmojiDictionary` Swift package performs offline search, completion, spelling recovery, multilingual ranking and entry lookup in native Swift. It uses Foundation and Apple Compression. The package has no external dependencies, JavaScript runtime, remote assets, network calls or model setup.

## Add the package

Open the folder containing `Package.swift` as a local package in Xcode and add the `EmojiDictionary` product to your target. In a SwiftPM project, place the folder next to the consuming package and use these entries in the manifest.

```swift
.package(name: "EmojiDictionary", path: "../EmojiDictionary")
```

```swift
.product(name: "EmojiDictionary", package: "EmojiDictionary")
```

The first line goes in the package dependencies and the second in the target dependencies. The folder name is local to your checkout. The library uses Swift tools 6.0 and supports macOS 13, iOS 16, tvOS 16, watchOS 9 and visionOS 1 or later. SwiftPM owns the resource bundle. Keep the product linked so that its resources and notices ship with the application.

## Load once and reuse

```swift
import EmojiDictionary

let dictionary = try await Task.detached(priority: .userInitiated) {
  try EmojiDictionary(locale: "en", fallbacks: ["ru"])
}.value

let cup = dictionary.search("cof")
let drink = dictionary.search("коф")
let thumbs = dictionary.search(":+1", options: .init(tone: "🏽"))
let handshakes = dictionary.variants("🤝")
let otter = dictionary.lookup("🦦")
```

Both coffee queries put ☕ first. The second reports `matchedLocale == "ru"` and has an English display name. The third returns 👍🏽. A search result contains the exact `emoji`, localized `name`, `base`, `group`, `subgroup`, Emoji `version`, `kind`, `match`, `via`, `score` and `matchedLocale`. Use the glyph as the item identity. Ranking scores compare candidates within a query.

Initialization is synchronous. Keep the loaded value for the lifetime of a language selection. The dictionary, options and results are `Sendable` and can be shared across concurrent tasks. Search does no file I/O. If your app runs searches on background tasks, discard a stale result when the input or language list has changed.

`EmojiDictionary.availableLanguages` enumerates bundled base packs. `locale` and `languages` show the resolved primary and active profiles. Repeated profiles are ignored. Supported regional vocabulary includes `de-CH`, `en-AU`, `en-GB`, `en-IN`, `es-419`, `es-MX`, `fr-CA`, `pt-PT`, `zh-Hant` and `zh-Hant-HK`. A well-formed tag can inherit the base language. Unsupported languages throw `EmojiDictionaryError.unsupportedLocale`. Resource failures can throw `invalidData`.

## Search controls

| Option | Default | Effect |
| --- | --- | --- |
| `limit` | `6` | Maximum results, with no results for nonpositive values |
| `prefix` | `true` | Complete names, search terms and open shortcodes |
| `fuzzy` | `true` | Permit approximate spelling matches |
| `maxVersion` | `.infinity` | Cap the Emoji version returned by search |
| `tone` | `""` | Prefer a supported skin tone or a pair of modifiers |
| `includeSensitive` | `true` | Permit direct adult and coarse slang readings for intentionally typed terms |

Keep `prefix` enabled while the user types. A complete word can be the beginning of another word. For example, `hear` can return both 👂 and ❤️. For a submitted query, `dictionary.search("hear", options: .init(prefix: false))` drops completions and keeps spelling recovery. This reduces unrelated suggestions at the cost of some recall.

Choose a version cap that matches the target font. The package does not detect glyph support. `lookup` and `variants` expose the full catalog, so check the version there too. An explicit skin tone typed by the user takes priority over a preference. `prefix: false` and `fuzzy: false` still allow grammatical forms and synonyms. Use `lookup` for a single glyph.

`includeSensitive: false` disables the separate direct-input associations. It does not remove emoji from Unicode, censor literal names or remove those strings from the bundled data. Do not offer the sensitive input as suggested text or log searches by default.

## Details on demand

```swift
let descriptions = try await Task.detached {
  try dictionary.loadDescriptions()
}.value
let entry = try descriptions.describe("🦦")
let note = entry?.note
let references = entry?.references
```

Loading descriptions is optional. Reuse them across detail views. They describe the primary language and include a note, its `noteLocale`, editorial terms, regional wording, sources and references. Unrecognized glyphs return `nil`. Tone variants share the base's editorial material and retain their own glyph metadata.

## Distribution and checks

The package includes the catalog, all 22 base languages, 10 regional profiles and the entry notes. Only the selected languages are loaded. Each `.edp` file has a versioned binary layout and Brotli compression. Distribute resources from the same release as the Swift source. Keep `NOTICES.txt` accessible with the app's acknowledgments.

Run `swift test -c release` from this directory. The native tests exercise the complete distribution. Each language file must match the bundled catalog’s identifier.
