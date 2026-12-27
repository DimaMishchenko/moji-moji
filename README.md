<img src="website/assets/moji-moji.png" width="104" height="104" alt="">

# Moji Moji

Press **Control-Command-Space**, type what you mean and press **Return** to insert an emoji on Mac.
Keyword search works offline in 22 languages. The first two screens show examples in your Mac’s preferred languages.
Optionally connect ChatGPT, OpenAI or Anthropic for additional suggestions.

On first launch, grant full Accessibility access and choose whether to launch at login.
Resume [setup](apps/MojiMoji/Documentation/Onboarding.md) from the menu bar at any time before you finish.
To replay it later, open Settings → General and click Replay next to Onboarding.

[Feature map](apps/MojiMoji/Documentation/FeatureMap.md) · [Release guide](apps/MojiMoji/Documentation/Releases.md)

## Install and update

Download `MojiMoji.dmg` from the [latest Mac release](https://github.com/DimaMishchenko/moji-moji/releases)
when available. Drag Moji Moji into Applications and open it there.
Requires a Mac with Apple silicon running macOS 26 or later.
The app checks for updates automatically and installs downloaded updates when you quit.
Choose **Check for Updates…** in the menu bar to install and relaunch right away.
Change either preference in **Settings → General → Updates**.

## Develop

Use Xcode 27.3 or later for the macOS 27.3 SDK, Tuist and Python 3.10+. From the repository root, run

```sh
tuist install
tuist generate --no-open
open moji-moji.xcworkspace
```

Build the `MojiMoji` scheme. The project selects a local development certificate for stable
Accessibility permissions. For a build without that identity, override `CODE_SIGN_IDENTITY=-`.
Ordinary development builds have no update feed and hide update controls.

## Check changes

- `scripts/check` runs strict Swift lint, both Swift packages’ tests, the language index check,
  offline benchmark replay and release validation tests.
- [`scripts/check-emoji-data`](scripts/check-emoji-data) fetches pinned Unicode and CLDR sources
  and compares a temporary build with the [bundled catalog](Sources/Emojis/Resources).
- Test the `MojiMoji` and `AccessibilitySupport` schemes separately in Xcode. The first
  starts the app host, which can read the normal profile and register shortcuts. Use a disposable
  macOS account for hosted tests.

For an isolated Debug launch, pass `--verification-directory` with a fresh path from
`mktemp -d /tmp/moji-moji-XXXXXX`. Other prefixes can open your regular profile.
Use `--verification-query green` for a synthetic search or `--verification-open-settings`.
Repeat with `--verification-no-native` to check the CharacterPicker fallback.
The clipboard, shortcuts and system permissions remain shared.

For insertion changes, inspect the actual text or glyph in a disposable document. Repeat after a focus
change or a new copy. Check for duplicate pastes and verify that the latest clipboard contents survive.
On macOS 27.2.1, rich TextEdit accepted Genmoji while plain TextEdit did not. An enabled Paste command
alone cannot confirm delivery.

## Maintenance

To preview an upgrade with `swift run emoji fetch latest --dry-run`, pass the
[catalog locales](Sources/Emojis/Resources/metadata.json) with `--locales`. The default is English only.
Edit [product synonyms](apps/MojiMoji/Resources/emoji-search-aliases.json) separately.
Keep the [Unicode notice](Sources/Emojis/Resources/Unicode-LICENSE.txt) with the catalog.

The picker and onboarding use the same [offline dictionary](dictionary/README.md).
The app loads the Mac’s preferred language first and looks up other languages as needed.
After replacing the Swift distribution in `dictionary/`, run `scripts/index-search-languages`
to rebuild the language lookup table. Keep the matching packs and notices together.

[Benchmark](benchmark/README.md) · [Website](website/index.html)

The [ChatGPT mark](https://github.com/openai/sign-in-with-chatgpt-devkit/blob/main/assets/brand/chatgpt-button-black-21.svg)
follows OpenAI’s [UI guidelines](https://developers.openai.com/siwc/ui-ux-guidelines)
and [sign-in terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).
