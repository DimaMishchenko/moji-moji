# Release Moji Moji

1. Open [Release Moji Moji](https://github.com/DimaMishchenko/moji-moji/actions/workflows/release.yml) and select **Run workflow** on `main`.
2. Choose **minor** (`0.1.0` → `0.2.0`) or **major** (`0.1.0` → `1.0.0`). Write **What's new** for GitHub and the app. Starting the run authorizes the [debug symbol upload](#optional-diagnostics) if configured.
3. Once checks pass, confirm the commit and version, then approve `release`. GitHub signs and notarizes the installer, creates the tag and publishes the release.
4. Verify the [DMG](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg) and [update feed](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/appcast.xml) while signed out.

If `main` changes during the run, start again. Only app changes advance the build number.

New tags match the app version exactly, for example `0.2.0`. Keep `v0.1.0` in place because
its signed update feed links to the installer under that tag. Installed apps always check
the latest release’s `appcast.xml`.

## Optional diagnostics

Set both GitHub Actions secrets to offer crash and freeze reports and usage statistics in signed releases. Each requires a separate user choice. Leave both secrets unset to ship without reporting. A partial configuration stops signing.

- Set `SENTRY_AUTH_TOKEN` as a repository secret. Use a dedicated Sentry organization token with only `org:ci` for `dimasike`. Only the symbol upload step in a manual release on `main` receives the token.
- Set `SENTRY_DSN` in the protected `release` environment to the public EU client DSN of the `moji-moji` project. This ingestion key is readable in the signed app. Never use an authentication token here.

After installer verification, the archive runner checks that the commit is still current on `main`. It matches the app and AccessibilitySupport dSYMs against their binaries, checks the token’s organization and requires Sentry to confirm each file. This happens before signing approval so the symbols stay off public GitHub artifacts. Declining signing leaves the symbols in Sentry. Source bundles are excluded.

The signing job checks the SHA-256 digest of the DSN host and project path against the Moji Moji EU destination. Rotating the client key within that project needs no code change. The job adds the DSN to the app copy immediately before signing. Development builds and rehearsals omit it.
