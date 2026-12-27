# Moji Moji

- Keep app targets and tests in `apps/MojiMoji`. The Swift package lives in `dictionary`.
  Edit Tuist manifests and regenerate for dependency, target or buildable-folder changes.
- Use native SwiftUI controls and local `DesignSystem` tokens. App targets default to MainActor.
- Express behavior in code and focused tests. Keep app tests to logic, storage and transport.
  Check UI changes in the running app with an isolated profile and a disposable recipient.
- Update the [feature map](apps/MojiMoji/Documentation/FeatureMap.md) only when you add, remove
  or rename a feature or change how users reach it. Keep entries short.
- Run `scripts/check` and test the affected [Mac schemes](README.md#check-changes).
  Use `scripts/check --full` for dictionary changes and `scripts/check-emoji-data` for catalog generation changes.
- Use fakes for cloud requests. Keep paid calls and changes to system settings explicit.
  Clean up your temporary files and processes. Report what you verified and any gaps.
