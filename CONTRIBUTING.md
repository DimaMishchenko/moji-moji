# Contributing to Moji Moji

For bugs, include the app and macOS versions, steps to reproduce and what you expected.
For search issues, include the language, an example query and the emoji you wanted.
Use made-up text and remove private information, clipboard contents and credentials from examples and screenshots.

## Send a change

1. Fork the repository and create a branch from `main`. For larger changes, open an issue first to discuss the approach.
2. Follow the [development setup](README.md#develop). App targets live in `apps/MojiMoji`.
   Edit the Tuist manifest for target changes and regenerate the workspace.
3. Run [the relevant checks](README.md#check-changes) and test the affected Mac schemes.
   For UI changes, try the flow with an isolated profile and a disposable document.
   Use fakes for cloud requests.
4. Open a focused pull request against `main`. Describe the change, how you verified it and any gaps.
   Include a screenshot for visible changes.

For dictionary changes, follow the [dictionary guide](dictionary/AGENTS.md), include regenerated resources
and run `scripts/check --full`. Run `scripts/check-emoji-data` if you change catalog generation.

Contributor pull requests need one approval, resolved conversations and passing CI.
CI tests the app and dictionary, builds the archive and verifies the installer with a disposable key.
