<img src="website/assets/moji-moji.png" width="104" height="104" alt="">

# Moji Moji

Press **Control-Command-Space**, type what you mean and press **Return** to insert an emoji on Mac.
Moji Moji and offline keyword search support 22 languages, including both Simplified and Traditional Chinese.
The app follows your Mac’s preferred languages. Use the globe on the welcome screen or Settings → General → Language
to choose a different language. Search still works in all 22.
Optionally connect ChatGPT, OpenAI or Anthropic for additional suggestions.

On first launch, grant full Accessibility access and choose whether to launch at login.
Resume [setup](apps/MojiMoji/Documentation/Onboarding.md) from the menu bar at any time before you finish.
To replay it later, open Settings → General and click Replay next to Onboarding.

[Feature map](apps/MojiMoji/Documentation/FeatureMap.md)

## Develop

Use macOS 26+, Xcode with Swift 6.3+, Tuist and Python 3.10+. From the repository root, run

```sh
tuist install
tuist generate --no-open
open moji-moji.xcworkspace
```

Build the `MojiMoji` scheme. The project selects a local development certificate for stable
Accessibility permissions. For a build without that identity, override `CODE_SIGN_IDENTITY=-`.

## Check changes

- `scripts/check` runs strict Swift lint, both packages’ tests and offline cloud benchmark replay.
- `scripts/check --full` adds dictionary builds, pack validation and Swift/JavaScript parity (Node 20.6+).
- `scripts/check-emoji-data` verifies the imported data against pinned Unicode and CLDR sources.
- Test the `MojiMoji` and `AccessibilitySupport` schemes separately in Xcode. The hosted app uses a temporary profile.

For an isolated Debug launch, pass `--verification-directory` with a fresh path from
`mktemp -d /tmp/moji-moji-XXXXXX`. Other prefixes can open your regular profile.
Use `--verification-query green` for a synthetic search or `--verification-open-settings`.
Repeat with `--verification-no-native` to check the CharacterPicker fallback.
Isolated launches skip shortcut registration and login setup. The clipboard and system permissions remain shared.

For insertion changes, inspect the actual text or glyph in a disposable document. Repeat after a focus
change or a new copy. Check for duplicate pastes and verify that the latest clipboard contents survive.
On macOS 27.2.1, rich TextEdit accepted Genmoji while plain TextEdit did not. An enabled Paste command
alone cannot confirm delivery.

[Dictionary maintenance](dictionary/AGENTS.md) · [Cloud benchmarks](benchmark/README.md) · [Website](website/index.html)

The [ChatGPT mark](https://github.com/openai/sign-in-with-chatgpt-devkit/blob/main/assets/brand/chatgpt-button-black-21.svg)
follows OpenAI’s [UI guidelines](https://developers.openai.com/siwc/ui-ux-guidelines)
and [sign-in terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).
