# Contributing to Moji Moji

For bugs, include the app and macOS versions, steps to reproduce and what you expected.
For search issues, include the language, an example query and the emoji, symbol or kaomoji you wanted.
Use made-up text and remove private information, clipboard contents and credentials from examples and screenshots.

## Send a change

1. Fork the repository and create a branch from `main`. For larger changes, open an issue first to discuss the approach.
2. Follow the [development setup](#develop). App targets live in `app`.
   Edit the Tuist manifest for target changes and regenerate the workspace.
3. Run [the relevant checks](#check-changes) and test the affected Mac schemes.
   For UI changes, try the flow with an isolated profile and a disposable document.
   Use fakes for cloud requests.
4. Open a focused pull request against `main`. Describe the change, how you verified it and any gaps.
   Include a screenshot for visible changes.

For dictionary changes, follow the [dictionary guide](dictionary/AGENTS.md), include regenerated resources
and run `scripts/check --full`. Run `scripts/check-emoji-data` if you change catalog generation.

Contributor pull requests need one approval, resolved conversations and passing CI.
CI tests the app and dictionary, builds the archive and verifies the installer with a disposable key.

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
Use `--verification-open-shortcuts` to check the shortcut list. Use General → Onboarding → Replay to repeat setup and the guided picker practice.
For the [optional KLIPY integration](app/Documentation/Releases.md#optional-gifs-and-online-stickers),
use your own test key in the Debug launch environment. Automated tests use fixtures.
Repeat with `--verification-no-native` to check the CharacterPicker fallback.
Isolated launches skip login setup and shortcut registration by default. Pass `--verification-shortcut`
to test insertion with the real shortcut. The clipboard and system permissions remain shared.

For insertion changes, inspect the actual text or glyph in a disposable document. Repeat after a focus
change or a new copy. Check for duplicate pastes and verify that the latest clipboard contents survive.
On macOS 27.2.1, rich TextEdit accepted Genmoji while plain TextEdit did not. An enabled Paste command
alone cannot confirm delivery.

[Dictionary maintenance](dictionary/AGENTS.md) · [Cloud benchmarks](benchmark/README.md) · [Release guide](app/Documentation/Releases.md)

The [ChatGPT mark](https://github.com/openai/sign-in-with-chatgpt-devkit/blob/main/assets/brand/chatgpt-button-black-21.svg)
follows OpenAI’s [UI guidelines](https://developers.openai.com/siwc/ui-ux-guidelines)
and [sign-in terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).
