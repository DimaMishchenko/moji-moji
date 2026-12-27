# Mac releases

The [CI workflow](../../../.github/workflows/ci.yml) tests pushes and pull requests on fresh Macs.
It runs `scripts/check`, both Xcode test schemes and an Apple silicon Release build.
Packaging verifies that every executable is arm64 and the appcast requires arm64.
It signs a test update with a disposable key and verifies both the disk image and the Sparkle feed.
It has read-only repository access and receives no release secrets.

## Check the installer

Open `build/distribution/rehearsal/MojiMoji.dmg` after a [local rehearsal](#local-verification-and-recovery-builds).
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

## Ship a stable version

1. Add `releases/<version>.md` with user-facing notes, for example [0.1.0](../../../releases/0.1.0.md).
   Merge the notes and code into `main`. Start with `0.1.0` and increment the patch number on a new commit
   for each update, such as `0.1.1` and `0.1.2`. Publish these as stable releases so GitHub updates the latest link.
2. Open [Prepare release](https://github.com/DimaMishchenko/moji-moji/actions/workflows/release.yml).
   Run it from `main` and enter the version without a leading `v`. The workflow runs the tests
   and archives the app without distribution keys.
3. Review the commit, workflow and build logs before approving the `release` environment.
   Approval allows a separate Mac to sign the app and its helpers, submit the DMG to Apple for
   notarization, staple the ticket and sign the feed. A separate job creates a **draft** for that commit.
   The build archive and signed assets are [Actions artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)
   for one day. Anyone signed into GitHub with repository read access can download them before publication.
4. Open the [draft](https://github.com/DimaMishchenko/moji-moji/releases), check the notes,
   version, target and both attachments. Test the DMG on a clean Mac with Apple silicon. Drag Moji Moji into Applications,
   launch it and verify setup, the shortcut, insertion and the update controls. On an upgrade,
   check saved items, login, provider access and Accessibility permission.
5. Publish the draft as **latest**. Keep non-app releases such as model downloads out of latest.
   Confirm that the [download](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg)
   and [feed](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/appcast.xml)
   work without signing in. Check for Updates from the previous release, then check again after relaunch.
   The first release has no earlier shipping build to update.

The [website](../../../website/index.html) enables its download when the latest public release contains
`MojiMoji.dmg`. The appcast embeds the notes and points to a specific tag, such as
`v0.1.0/MojiMoji.dmg`. Keep the published assets intact. Changing even the XML formatting invalidates
the signature. Fix a bad release by publishing a higher version from a newer commit. The build number
comes from the first-parent commit count, so keep published history intact.

## Signing and recovery

Keep the [release environment](https://github.com/DimaMishchenko/moji-moji/settings/environments)
restricted to the `main` branch with owner approval and administrator bypass disabled. The solo owner
can approve their own run. Review changes to the workflows and signing scripts before granting access.
Use full action commit hashes and verify downloaded tools against pinned checksums.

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

## Local verification and recovery builds

Run `scripts/release --rehearse` on a Mac with the development tools, Python 3.11+ and pip.
Packaging installs [hash-pinned wheels](../../../scripts/dmg/requirements.txt) into a temporary virtual
environment. In release CI this happens before the signing step receives its secrets. The rehearsal uses
a separate bundle ID and an invalid feed host. It writes to `build/distribution/rehearsal` and
cannot publish a release. Signed builds go to `build/distribution/assets`.

For a local draft, use a clean, full checkout of the current `main` and authenticate `gh` with
release access. Install the Developer ID Application identity in your login keychain, store the
notary credentials under `moji-moji` with `xcrun notarytool store-credentials`, and restore the
existing Sparkle key under account `com.dimasike.mojimoji`. Run both Xcode test schemes first,
then run `scripts/release 0.1.0` with the intended version. The script runs the package
checks, builds, signs, notarizes, verifies and creates a draft. Review and publish it as above.
