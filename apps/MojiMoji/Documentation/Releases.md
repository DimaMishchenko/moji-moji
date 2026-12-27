# Mac releases

## Ship a stable version

1. Open [Release Moji Moji](https://github.com/DimaMishchenko/moji-moji/actions/workflows/release.yml)
   in Actions, choose **Run workflow** and leave the branch on `main`.
2. Leave **Version bump** on **minor** for `0.1.0`, then `0.2.0`, `0.3.0` and so on.
   Choose **major** to start a new series such as `1.0.0`. The last component stays zero.
3. Enter **What's new** once. These notes appear in GitHub Releases and the in-app Sparkle update
   window. Click **Run workflow** to test and archive the selected commit.
4. Review the commit, version and check results before approving the protected `release` environment.
   A separate Mac signs the app and its helpers, notarizes the disk image, staples the ticket and
   signs the update feed. GitHub then publishes both files together as the latest stable release.

The workflow checks that the selected commit is still the tip of `main` before signing and again before
publishing. If `main` advances, start a new run. A push, merge, tag or pull request can never start a release.
Keep model downloads marked as prereleases so they do not replace the Mac download.

## How builds are numbered

The [CI workflow](../../../.github/workflows/ci.yml) runs `scripts/check` and both Mac test schemes.
After those pass, it archives the Apple silicon app and records the version, build number and most
recent app commit in the run summary. The build number counts first-parent commits that changed
[app inputs](../../../scripts/release), including app resources, the design system and the shipped
search dictionary. A merge counts once. Website, documentation, tests, benchmarks and workflow edits
keep the same build number. No bot commits or intermediate tags are needed.

The public version advances only when you release. A run refuses to ship identical app inputs twice,
even if the site changed or an app change was reverted. Preserve the history and published `vX.Y.Z`
tags so Sparkle can compare build numbers. Fix a shipped problem with a newer version.

CI uses the newest numbered Xcode on the GitHub-hosted `xcode-27` image for the macOS 27.3 SDK.
The same Mac uploads the archive, downloads it by artifact ID, checks the digest and tests the installer
and Sparkle feed with a disposable key. This read-only job receives no signing secrets. Manual releases
run the same checks before a separate protected `macos-latest` job gets access to the distribution keys.
[Actions artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)
are retained for one day. Anyone signed into GitHub with repository read access can download them.
Install the notarized DMG from Releases. The intermediate archive is for the packaging job.

## Check the installer

Open `build/distribution/rehearsal/MojiMoji.dmg` after a [local rehearsal](#local-verification).
Finder should show Moji Moji on the left, ➡️ in the middle and Applications on the right.
The version in the disk name keeps different releases’ backgrounds separate.

The [artwork](../../../scripts/dmg/Background.swift) renders the onboarding sky at 1× and 2×.
The [packager](../../../scripts/dmg/package.py) positions the real Finder icons and checks the compressed
image before signing it. Keep the arrow and icons on the same row when changing the layout.
The 620 × 384 point window includes a 32 point title bar above the artwork.

## Check update behavior

The app checks daily with no switch to turn checks off. Automatic installation starts off.
Open the picker after a scheduled check finds an update. **Update…** opens the standard
update window. The **×** button hides just the picker reminder for 24 hours, including across
restarts. The menu and Settings still let you update during that time.

Enable **Automatically install updates** in Settings → General → Updates to download future
updates in the background. Once a download is ready, the picker says it will install on quit.
Snoozing the reminder leaves the pending installation in place.

## Verify a published release

Check the [download](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg)
and [feed](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/appcast.xml)
without signing in. The [website](../../../website/index.html) enables its download when the latest
release contains `MojiMoji.dmg`. The signed feed embeds the notes and points to a specific tag.
Editing the GitHub description later leaves the signed notes unchanged. Keep both published files intact.

Test on a clean Mac with Apple silicon. Drag Moji Moji into Applications, launch it and verify setup,
the shortcut, insertion and update controls. On subsequent releases, update from the previous version,
check saved items, login, provider access and Accessibility permission, then check again after relaunch.

## Signing and recovery

Keep the [release environment](https://github.com/DimaMishchenko/moji-moji/settings/environments)
restricted to the `main` branch with owner approval and administrator bypass disabled. The solo owner
can approve their own run. Review changes to the workflows and signing scripts before granting access.
Only the final publishing job has repository write access. It receives the signed assets by artifact ID,
checks the artifact digest and publishes without checking out or executing repository code.
Both workflows follow the latest minor and patch releases through each action’s major version tag.
[Dependabot](../../../.github/dependabot.yml) checks daily for new major versions with no cooldown.
Review major upgrades before merging. Separately downloaded tools still use verified checksums.

| Environment secret | Contents |
| --- | --- |
| `DEVELOPER_ID_P12` | Base64 of a password-protected [Developer ID Application](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) identity for the app's team |
| `DEVELOPER_ID_PASSWORD` | Password for that PKCS#12 file |
| `NOTARY_KEY_BASE64` | Base64 of the App Store Connect API private key |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | Key ID and team issuer ID for Apple's notary service |
| `SPARKLE_PRIVATE_KEY` | Sparkle's own exported key text, without a second base64 encoding |

Back up signing material in a separate encrypted store. GitHub secrets cannot be read back.
Renew Developer ID before expiry and replace the certificate and password together. Keep the same
team ID, bundle ID and [Sparkle signing key](https://sparkle-project.org/documentation/).
Plan a key rotation while the old key is still available. Losing it can strand installed clients.
Never put private keys, passwords or a GitHub access token in the app, repository or artifacts.

## Local verification

Run `scripts/release --rehearse` on a Mac with the development tools, Python 3.11+ and pip.
Add `--bump major` to try a major version locally. Packaging installs
[hash-pinned wheels](../../../scripts/dmg/requirements.txt) into a temporary virtual environment.
The rehearsal uses a separate bundle ID and an invalid feed host. It checks the Finder layout,
the arm64 executables and the signed update feed in `build/distribution/rehearsal`.
It cannot publish a release or use the distribution keys.
