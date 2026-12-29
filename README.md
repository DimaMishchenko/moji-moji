<img src="website/assets/moji-moji.png" width="104" height="104" alt="">

# Moji Moji

Press **Control-Command-Space**, type what you mean and press **Return** to insert an emoji or text symbol on Mac.
Search for “cmd” to find ⌘ or “bullet point” to find •. Emoji appear first when both match.
Moji Moji and offline keyword search support 22 languages, including both Simplified and Traditional Chinese.
The app follows your Mac’s preferred languages. Use the globe on the welcome screen or Settings → General → Language
to choose a different language. Search still works in all 22.
Optionally connect ChatGPT, OpenAI or Anthropic for additional suggestions.

On first launch, grant full Accessibility access and choose whether to launch at login.
Resume setup from the menu bar at any time before you finish.
To replay it later, open Settings → General and click Replay next to Onboarding.

[Feature map](app/Documentation/FeatureMap.md) ·
[Help](app/Resources/Help.md) ·
[Privacy Policy](app/Resources/PrivacyPolicy.md) ·
[Terms of Use](app/Resources/TermsOfUse.md) ·
[Release guide](app/Documentation/Releases.md) ·
[Contributing](CONTRIBUTING.md)

## Install and update

Download `MojiMoji.dmg` from the [latest Mac release](https://github.com/DimaMishchenko/moji-moji/releases)
when available. Drag Moji Moji into Applications and open it there.
Requires a Mac with Apple silicon running macOS 26 or later.
Moji Moji checks for updates daily. In the picker, choose **Update…** to review a new version
or click **×** to hide the reminder for 24 hours.
You can always choose **Check for Updates…** from the Moji Moji menu, its menu bar icon or
**Settings → General → Updates**. Automatic installation is off by default. Turn it on in
Updates to download new versions in the background and install them when you quit.

## Develop

Use Xcode 27.3 or later for the macOS 27.3 SDK, Tuist and Python 3.10+. From the repository root, run

```sh
tuist generate --no-open
open moji-moji.xcworkspace
```

Build the `MojiMoji` scheme. The project selects a local development certificate for stable
Accessibility permissions. For Debug builds without that identity, override `CODE_SIGN_IDENTITY=-`.
Ordinary development builds have no update feed and hide update controls.

Run `scripts/release --rehearse` to test the installer locally. It verifies startup from the
mounted DMG with a separate bundle identifier and checks the update feed with a disposable key.
Only distribute the signed, notarized build from the [release workflow](app/Documentation/Releases.md).

## Check changes

- `scripts/check` runs strict Swift lint, dictionary tests, offline cloud benchmark replay
  and release validation tests.
- `scripts/check --full` adds dictionary builds, pack validation and Swift/JavaScript parity (Node 20.6+).
- `scripts/check-emoji-data` verifies the imported data against pinned Unicode and CLDR sources.
- Test the `MojiMoji`, `AccessibilitySupport` and `DesignSystem` schemes in Xcode. The hosted app uses a temporary profile.

[Update Unicode emoji data](.github/workflows/unicode.yml) checks stable Emoji and CLDR JSON
releases each Monday at 06:17 UTC or on manual dispatch from `main`. It refreshes one PR on
`automation/unicode` and leaves manual commits alone. Ubuntu builds and validates the data
and Swift resources. If that fails, the workflow leaves a draft with a link to the run.
Mac CI on the PR compares Swift and JavaScript searches. GitHub may ask a maintainer to
approve that run. Review translations, editorial coverage, licenses and checks before merging.

For an isolated Debug launch, pass `--verification-directory` with a fresh path from
`mktemp -d /tmp/moji-moji-XXXXXX`. Invalid verification paths stop the Debug launch.
Use `--verification-query green` for a synthetic search or `--verification-open-settings`.
Repeat with `--verification-no-native` to check the CharacterPicker fallback.
Isolated launches skip login setup and shortcut registration by default. Pass `--verification-shortcut`
to test insertion with the real shortcut. The clipboard and system permissions remain shared.

For insertion changes, inspect the actual text or glyph in a disposable document. Repeat after a focus
change or a new copy. Check for duplicate pastes and verify that the latest clipboard contents survive.
On macOS 27.2.1, rich TextEdit accepted Genmoji while plain TextEdit did not. An enabled Paste command
alone cannot confirm delivery.

[Dictionary maintenance](dictionary/AGENTS.md) · [Cloud benchmarks](benchmark/README.md) · [Website](https://mojimoji.dimasike.com/)

The [ChatGPT mark](https://github.com/openai/sign-in-with-chatgpt-devkit/blob/main/assets/brand/chatgpt-button-black-21.svg)
follows OpenAI’s [UI guidelines](https://developers.openai.com/siwc/ui-ux-guidelines)
and [sign-in terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).
