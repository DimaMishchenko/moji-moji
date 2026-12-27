# Release Moji Moji

1. Open [Release Moji Moji](https://github.com/DimaMishchenko/moji-moji/actions/workflows/release.yml) and select **Run workflow** on `main`.
2. Choose **minor** (`0.1.0` → `0.2.0`) or **major** (`0.1.0` → `1.0.0`). Write **What's new** for GitHub and the app, then start the run.
3. Once checks pass, confirm the commit and version, then approve `release`. GitHub signs and notarizes the installer, creates the tag and publishes the release.
4. Verify the [DMG](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/MojiMoji.dmg) and [update feed](https://github.com/DimaMishchenko/moji-moji/releases/latest/download/appcast.xml) while signed out.

If `main` changes during the run, start again. Only app changes advance the build number.
