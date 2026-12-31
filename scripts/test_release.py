import base64
import hashlib
import json
import os
import plistlib
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


release = runpy.run_path(str(Path(__file__).with_name("release")))
installer = runpy.run_path(str(Path(__file__).with_name("dmg") / "package.py"))
symbols = runpy.run_path(str(Path(__file__).with_name("ci-symbols.py")))


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.window = {
            "WindowBounds": "{{250, 160}, {620, 384}}",
            "ShowToolbar": False, "ShowSidebar": False, "ShowStatusBar": False, "ShowPathbar": False,
        }
        self.view = {
            "iconSize": 114, "arrangeBy": "none", "backgroundType": 2, "backgroundImageAlias": b"alias",
        }
        self.root = {"icvl": (b"type", b"icnv"), "bwsp": self.window, "icvp": self.view}
        self.positions = {
            "Moji Moji.app": (151, 178), "Applications": (469, 178),
            ".background.tiff": (765, 178), ".VolumeIcon.icns": (960, 178),
        }

    def test_arrow_points_from_app_to_applications(self):
        installer["verify_layout"](self.root, self.positions)
        self.positions["Applications"], self.positions["Moji Moji.app"] = (
            self.positions["Moji Moji.app"], self.positions["Applications"]
        )
        with self.assertRaisesRegex(SystemExit, "icon layout"):
            installer["verify_layout"](self.root, self.positions)

    def test_rejects_automatic_sorting(self):
        self.view["arrangeBy"] = "name"
        with self.assertRaisesRegex(SystemExit, "icon layout"):
            installer["verify_layout"](self.root, self.positions)

    def test_hidden_files_must_not_add_a_row_below_the_caption(self):
        self.positions[".background.tiff"] = (151, 420)
        with self.assertRaisesRegex(SystemExit, "icon layout"):
            installer["verify_layout"](self.root, self.positions)

    def test_window_must_leave_room_for_the_caption_below_the_icons(self):
        self.window["WindowBounds"] = "{{250, 160}, {620, 352}}"
        with self.assertRaisesRegex(SystemExit, "window"):
            installer["verify_layout"](self.root, self.positions)

    def test_rejects_a_missing_background(self):
        del self.view["backgroundImageAlias"]
        with self.assertRaisesRegex(SystemExit, "background"):
            installer["verify_layout"](self.root, self.positions)

    def test_mount_point_exists_before_diskutil_attaches_the_image(self):
        def attach(command, *, check):
            target = command[command.index("--mountPoint") + 1]
            self.assertTrue(target.is_dir())
            self.assertEqual(list(target.iterdir()), [])
            raise subprocess.CalledProcessError(1, command)

        with tempfile.TemporaryDirectory() as folder, patch("subprocess.run", side_effect=attach):
            with self.assertRaises(subprocess.CalledProcessError):
                installer["verify_image"](Path(folder) / "MojiMoji.dmg", "Moji Moji", None, None)

    def test_installer_launch_requires_the_rehearsal_identity_and_startup_response(self):
        with tempfile.TemporaryDirectory() as folder, patch("subprocess.check_output") as launch:
            app = Path(folder) / "Moji Moji.app"
            info = app / "Contents/Info.plist"
            info.parent.mkdir(parents=True)
            info.write_bytes(plistlib.dumps({"CFBundleIdentifier": release["BUNDLE"]}))
            with self.assertRaisesRegex(SystemExit, "rehearsal"):
                installer["verify_launch"](app)
            launch.assert_not_called()
            identifier = release["BUNDLE"] + ".rehearsal"
            info.write_bytes(plistlib.dumps({"CFBundleIdentifier": identifier}))
            launch.return_value = ""
            with self.assertRaisesRegex(SystemExit, "startup"):
                installer["verify_launch"](app)
            launch.return_value = identifier + "\n"
            with patch("builtins.print"):
                installer["verify_launch"](app)
            self.assertEqual(launch.call_args.args[0], [app / "Contents/MacOS/MojiMoji", "--verify-launch"])
            self.assertGreater(launch.call_args.kwargs["timeout"], 0)

    def test_finder_files_must_be_readable_outside_the_signing_account(self):
        with tempfile.TemporaryDirectory() as directory:
            disk = Path(directory)
            files = [disk / name for name in (".DS_Store", ".background.tiff", ".VolumeIcon.icns")]
            for file in files:
                file.touch()
                file.chmod(0o644)
            installer["verify_finder_files"](disk)
            for file in files:
                with self.subTest(file=file.name):
                    file.chmod(0o600)
                    with self.assertRaisesRegex(SystemExit, "readable by all users"):
                        installer["verify_finder_files"](disk)
                    file.chmod(0o644)


class AppVersionTests(unittest.TestCase):
    app = "app/AppSources/UI/Picker.swift"

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(directory.name)
        self.git("init", "--initial-branch=main")
        self.git("config", "user.name", "Release Tests")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        self.first = self.change(self.app)

    def git(self, *args):
        return subprocess.check_output(["git", *args], text=True, stderr=subprocess.PIPE).strip()

    def change(self, *files):
        for name in files:
            path = Path(name)
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("a") as source:
                source.write("change\n")
        self.git("add", ".")
        self.git("commit", "-m", "change")
        return self.git("rev-parse", "HEAD")

    def plan(self, bump="minor", publishing=True):
        return release["app_version"](bump, publishing=publishing)

    def test_first_version_ignores_model_and_unrelated_tags(self):
        for tag in ("models-e5-small-614241f-v1", "v2", "v1.0.0-rc", "v01.1.0", "2", "1.0.0-rc", "01.1.0", "vv1.0.0"):
            self.git("tag", tag)
        self.assertEqual(self.plan(), ("0.1.0", "1", self.first))
        self.assertEqual(self.plan("major"), ("1.0.0", "1", self.first))

    def test_only_shipped_changes_count_and_each_commit_counts_once(self):
        self.change("website/index.html", "README.md", ".github/workflows/ci.yml",
                    "app/Documentation/FeatureMap.md", "app/Feature/MojiMojiTests/A.swift",
                    "app/Feature/AccessibilitySupport/Tests/A.swift",
                    "app/Feature/DesignSystem/Tests/A.swift",
                    "dictionary/Sources/EmojiDictionaryDescriptions/Resources/en.bin", "scripts/release")
        self.assertEqual(self.plan(), ("0.1.0", "1", self.first))
        self.change("app/Project.swift", ".package.resolved")
        self.change("app/Resources/en.lproj/Symbols.strings")
        self.change("app/Feature/AccessibilitySupport/Sources/Public/Access.swift")
        self.change("app/Feature/DesignSystem/Sources/Public/Colors.swift")
        self.change("dictionary/Sources/EmojiDictionary/Resources/en.edp")
        latest = self.change("dictionary/Sources/EmojiDictionary/Search.swift", "dictionary/Package.swift")
        self.change("website/download.js")
        self.assertEqual(self.plan(), ("0.1.0", "7", latest))

    def test_build_numbers_retain_previous_app_and_package_history(self):
        self.change("Package.swift")
        self.change("Sources/DesignSystem/Public/Colors.swift")
        self.change("apps/MojiMoji/AppSources/UI/Picker.swift")
        self.change("apps/MojiMoji/Feature/DesignSystem/Sources/Public/Colors.swift")
        self.change("apps/MojiMoji/Feature/DesignSystem/Tests/A.swift")
        current = self.change("app/Feature/DesignSystem/Sources/Public/Colors.swift")
        self.assertEqual(self.plan(), ("0.1.0", "6", current))

    def test_first_numeric_tag_succeeds_the_original_release(self):
        self.git("tag", "v0.1.0")
        self.assertEqual(self.plan(publishing=False), ("0.1.0", "1", self.first))
        current = self.change(self.app)
        self.assertEqual(self.plan(), ("0.2.0", "2", current))
        self.git("tag", "0.2.0")
        self.assertEqual(self.plan(publishing=False), ("0.2.0", "2", current))
        with self.assertRaisesRegex(SystemExit, "No app changes since 0.2.0"):
            self.plan()
        next_change = self.change(self.app)
        self.assertEqual(self.plan(), ("0.3.0", "3", next_change))

    def test_numeric_tag_takes_precedence_over_a_prefixed_tag_for_the_same_version(self):
        self.git("tag", "v0.1.0")
        current = self.change(self.app)
        self.git("tag", "0.1.0")
        self.assertEqual(self.plan(publishing=False), ("0.1.0", "2", current))
        with self.assertRaisesRegex(SystemExit, "No app changes since 0.1.0"):
            self.plan()

    def test_annotated_tags_and_numeric_minor_or_major_bump(self):
        self.git("tag", "0.9.0")
        self.change(self.app)
        self.git("tag", "-a", "0.10.0", "-m", "previous")
        current = self.change(self.app)
        self.assertEqual(self.plan(), ("0.11.0", "3", current))
        self.assertEqual(self.plan("major"), ("1.0.0", "3", current))
        self.git("tag", "1.0.0")
        self.change(self.app)
        self.assertEqual(self.plan()[0], "1.1.0")
        self.assertEqual(self.plan("major")[0], "2.0.0")

    def test_a_merge_is_one_main_build_even_with_multiple_feature_commits(self):
        self.git("tag", "0.1.0")
        self.git("switch", "-c", "feature")
        self.change(self.app)
        self.change(self.app)
        self.git("switch", "main")
        self.change("website/index.html")
        self.git("merge", "--no-ff", "feature", "-m", "merge")
        self.assertEqual(self.plan(), ("0.2.0", "2", self.git("rev-parse", "HEAD")))

    def test_duplicate_website_and_reverted_changes_cannot_ship(self):
        self.git("tag", "0.1.0")
        with self.assertRaisesRegex(SystemExit, "No app changes"):
            self.plan()
        self.change("website/index.html")
        self.assertEqual(self.plan(publishing=False), ("0.1.0", "1", self.first))
        with self.assertRaisesRegex(SystemExit, "No app changes"):
            self.plan("major")
        self.change(self.app)
        self.git("revert", "--no-edit", "HEAD")
        with self.assertRaisesRegex(SystemExit, "No app changes"):
            self.plan()

    def test_release_from_another_history_cannot_be_superseded(self):
        self.git("switch", "-c", "other")
        self.change(self.app)
        self.git("tag", "0.3.0")
        self.git("switch", "main")
        with self.assertRaisesRegex(SystemExit, "outside the main history"):
            self.plan()

    def test_removing_an_app_source_counts(self):
        self.git("tag", "0.1.0")
        self.git("rm", self.app)
        self.git("commit", "-m", "delete")
        self.assertEqual(self.plan(), ("0.2.0", "2", self.git("rev-parse", "HEAD")))


class DiagnosticReleaseTests(unittest.TestCase):
    dsn = "https://" + "a" * 32 + "@o1.ingest.de.sentry.io/2"
    uuid = "11111111-1111-1111-1111-111111111111"

    def setUp(self):
        destination = hashlib.sha256(self.dsn.split("@")[1].encode()).hexdigest()
        self.enterContext(patch.dict(release["configure_diagnostics"].__globals__, SENTRY_DESTINATION_SHA256=destination))

    def test_only_a_complete_configuration_enables_diagnostics(self):
        configure = release["configure_diagnostics"]
        info = {}
        configure(info, "", False)
        self.assertEqual(info, {})
        for dsn, uploaded in ((self.dsn, False), ("", True)):
            with self.assertRaisesRegex(SystemExit, "both Sentry secrets"):
                configure(info, dsn, uploaded)
        configure(info, self.dsn, True)
        self.assertEqual(info, {"MojiSentryDSN": self.dsn})
        with self.assertRaisesRegex(SystemExit, "unsigned app"):
            configure(info, "", False)

    def test_invalid_dsns_fail_without_echoing_credentials(self):
        for value in ("private-token", self.dsn.replace(".de.", "."), self.dsn.replace("@", ":secret@"),
                      self.dsn.replace("@o1", "@o3"), self.dsn.replace("/2", "/4"),
                      self.dsn.replace("https:", "http:"), self.dsn + "?secret=value", self.dsn + "\n"):
            with self.assertRaises(SystemExit) as error:
                release["configure_diagnostics"]({}, value, True)
            self.assertNotIn(value, str(error.exception))

    def test_only_the_expected_organization_can_receive_symbols(self):
        def token(org, url="https://sentry.io"):
            payload = json.dumps({"org": org, "url": url}).encode()
            return "sntrys_" + base64.b64encode(payload).decode() + "_fixture"

        symbols["validate_token"](token("dimasike"))
        symbols["validate_token"](token("dimasike", "https://de.sentry.io/"))
        for value in ("private-token", "sntrys_bad_fixture", token("unrelated"),
                      token("dimasike", "https://unrelated.invalid")):
            with self.assertRaises(SystemExit) as error:
                symbols["validate_token"](value)
            self.assertNotIn(value, str(error.exception))

    def test_upload_requires_a_trusted_dispatch(self):
        origin = {"GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": release["REPO"],
                  "GITHUB_REF": "refs/heads/main", "RUNNER_ENVIRONMENT": "github-hosted"}
        with patch.dict(os.environ, {}, clear=True):
            symbols["main"]()
        for key, value in (("GITHUB_EVENT_NAME", "push"), ("GITHUB_EVENT_NAME", "pull_request"),
                           ("GITHUB_REPOSITORY", "fork/repo"), ("GITHUB_REF", "refs/heads/topic"),
                           ("RUNNER_ENVIRONMENT", "self-hosted")):
            with patch.dict(os.environ, origin | {key: value, "SENTRY_AUTH_TOKEN": "fake"}, clear=True), \
                    self.assertRaisesRegex(SystemExit, "manual release"):
                symbols["main"]()

    def test_only_matching_first_party_symbols_reach_the_uploader(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            app = root / "dSYMs/Moji Moji.app.dSYM/Contents/Resources/DWARF/MojiMoji"
            framework = root / "dSYMs/AccessibilitySupport.framework.dSYM/Contents/Resources/DWARF/AccessibilitySupport"
            for path in (app, framework, root / "dSYMs/other.dSYM"):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            first = "UUID: 11111111-1111-1111-1111-111111111111 (arm64) app\n"
            second = first.replace("1", "2")
            with patch("subprocess.check_output", side_effect=[first, first, second, second]):
                self.assertEqual(symbols["symbols"](root), [app, framework])
            with patch("subprocess.check_output", side_effect=[first, first, second, first]), \
                    self.assertRaisesRegex(SystemExit, "AccessibilitySupport"):
                symbols["symbols"](root)
            app.unlink()
            with self.assertRaisesRegex(SystemExit, "Moji Moji"):
                symbols["symbols"](root)

    def cli_release(self, data):
        return json.dumps({"assets": [{
            "name": "sentry-cli-Darwin-arm64",
            "browser_download_url": "https://example.org/sentry-cli",
            "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
        }]})

    def test_cli_is_hash_checked_before_it_runs(self):
        def fake_run(command, **kwargs):
            if command[0] == "curl":
                Path(command[-1]).write_bytes(b"fixture")

        upload = symbols["upload"]
        files = [Path("/fixture/MojiMoji"), Path("/fixture/AccessibilitySupport")]
        with patch("subprocess.check_output", return_value=self.cli_release(b"different")), \
                patch("subprocess.run", side_effect=fake_run) as invoke, \
                self.assertRaisesRegex(SystemExit, "checksum"):
            upload(files, "fake")
        self.assertEqual(invoke.call_count, 1)

    def run_upload(self, responses):
        files = [Path("/fixture/MojiMoji"), Path("/fixture/AccessibilitySupport")]
        results = iter(responses)

        def fake_run(command, **kwargs):
            if command[0] == "curl":
                Path(command[-1]).write_bytes(b"fixture")
                return
            code, stdout = next(results)
            return subprocess.CompletedProcess(command, code, stdout, "sensitive")

        upload = symbols["upload"]
        with patch("subprocess.check_output", return_value=self.cli_release(b"fixture")), \
                patch.dict(upload.__globals__, binary_uuid=lambda file: self.uuid if file == files[0] else self.uuid.replace("1", "2")), \
                patch("subprocess.run", side_effect=fake_run) as invoke:
            upload(files, "fake")
        self.assertEqual(invoke.call_count, 3)
        for index, file in enumerate(files):
            call = invoke.call_args_list[index + 1]
            self.assertEqual(call.args[0][1:], ["debug-files", "upload", "--org", "dimasike", "--project", "moji-moji",
                                                 "--type", "dsym", "--id", self.uuid.replace("1", str(index + 1)),
                                                 "--no-sources", "--wait", file])
            environment = call.kwargs["env"]
            self.assertEqual(set(environment), {"HOME", "PATH", "SENTRY_AUTH_TOKEN", "SENTRY_DISABLE_UPDATE_CHECK"})
            self.assertEqual(environment["SENTRY_AUTH_TOKEN"], "fake")

    def test_each_symbol_must_be_confirmed_or_already_stored(self):
        found = "> Found 1 debug information file\n"
        accepted = found + f"       OK {self.uuid} (MojiMoji; arm64)\n"
        existing = "> Nothing to upload, all files are on the server\n"
        self.run_upload([(0, accepted), (0, found + existing)])
        for result in ((0, ""), (0, existing), (0, found), (0, accepted), (1, found + existing)):
            with self.subTest(result=result), self.assertRaisesRegex(SystemExit, "AccessibilitySupport") as error:
                self.run_upload([(0, accepted), result])
            self.assertNotIn("sensitive", str(error.exception))


class ReleaseTests(unittest.TestCase):
    def test_klipy_key_is_optional_and_cannot_come_from_the_archive(self):
        configure = release["configure_klipy"]
        info = {}
        configure(info, "")
        self.assertEqual(info, {})
        configure(info, "fixture-key")
        self.assertEqual(info, {"MojiKlipyAPIKey": "fixture-key"})
        with self.assertRaisesRegex(SystemExit, "unsigned app"):
            configure(info, "")

    def test_invalid_klipy_keys_fail_without_echoing_credentials(self):
        for value in ("fixture key", "fixture-key\n", "fixture\x01key", "clé", ".", ".."):
            with self.assertRaises(SystemExit) as error:
                release["configure_klipy"]({}, value)
            self.assertEqual(str(error.exception), "Expected a KLIPY app key.")

    def test_klipy_key_reaches_only_the_signing_step(self):
        packages = []

        def archive(version, build):
            self.assertNotIn("KLIPY_API_KEY", os.environ)

        def package(version, build, notes, *, rehearsal, dsn, klipy_api_key):
            self.assertNotIn("KLIPY_API_KEY", os.environ)
            packages.append((rehearsal, klipy_api_key))

        main = release["main"]
        sign = {"GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": release["REPO"],
                "GITHUB_REF": "refs/heads/main", "GITHUB_SHA": "head", "RUNNER_ENVIRONMENT": "github-hosted",
                "RELEASE_NOTES": "Notes", "NOTARY_KEYCHAIN": "fixture", "SPARKLE_KEY_FILE": "fixture",
                "INSTALLER_PYTHON": "fixture", "SPARKLE_TOOLS": "fixture"}
        self.enterContext(patch.dict(main.__globals__, archive=archive, package=package,
                                     output=lambda *args: "head" if "rev-parse" in args else "",
                                     app_version=lambda *args, **kwargs: ("0.1.0", "1", "head")))
        for mode in ("--archive-only", "--verify-archive", "--rehearse", "--sign-only"):
            env = sign if mode == "--sign-only" else {}
            with self.subTest(mode=mode), patch.dict(os.environ, env | {"KLIPY_API_KEY": "fixture-key"}, clear=True), \
                    patch("sys.argv", ["release", mode]), patch("os.chdir"), patch("builtins.print"):
                main()
        self.assertEqual(packages, [(True, ""), (True, ""), (False, "fixture-key")])

    def test_only_the_disposable_bundle_can_use_ad_hoc_signing(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / "Moji Moji.app"
            plist = app / "Contents/Info.plist"
            plist.parent.mkdir(parents=True)
            plist.write_bytes(plistlib.dumps({"CFBundleIdentifier": release["BUNDLE"]}))
            with patch("subprocess.run") as run, self.assertRaisesRegex(SystemExit, "rehearsal"):
                release["sign_app"](app, "-")
            run.assert_not_called()
            plist.write_bytes(plistlib.dumps({"CFBundleIdentifier": release["BUNDLE"] + ".rehearsal"}))
            with patch("subprocess.run") as run:
                release["sign_app"](app, "-")
            commands = [call.args[0] for call in run.call_args_list if "--force" in call.args[0]]
            self.assertEqual(len(commands), 7)
            for command in commands:
                self.assertIn("--timestamp=none", command)
                self.assertNotIn("runtime", command)

    def test_distribution_requires_timestamp_and_hardened_runtime_on_every_component(self):
        description = f"TeamIdentifier={release['TEAM']}\nAuthority=Developer ID Application: Example\nTimestamp=now\nruntime"
        with patch("subprocess.run") as run, patch("subprocess.check_output", return_value=description):
            release["sign_app"](Path("Example.app"), "example-identity")
        codesign = [call.args[0] for call in run.call_args_list if "--force" in call.args[0]]
        self.assertEqual(len(codesign), 7)
        for command in codesign:
            self.assertEqual(command[command.index("--options") + 1], "runtime")
            self.assertIn("--timestamp", command)
            self.assertEqual(command[command.index("-s") + 1], "example-identity")

    def test_updates_keep_the_latest_feed_and_download_from_the_numeric_tag(self):
        releases = "https://github.com/DimaMishchenko/moji-moji/releases"
        self.assertEqual(release["FEED"], f"{releases}/latest/download/appcast.xml")
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            dmg = folder / "MojiMoji.dmg"
            dmg.write_bytes(b"fixture")
            dmg.with_suffix(".md").write_text("Notes")
            (folder / "appcast.xml").write_text(
                '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
                '<channel><sparkle:bundleIdentifier>example</sparkle:bundleIdentifier><item>'
                '<sparkle:version>25</sparkle:version><sparkle:shortVersionString>0.2.0</sparkle:shortVersionString>'
                '<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements><description>Notes</description>'
                f'<enclosure url="{releases}/download/0.2.0/MojiMoji.dmg" length="7" sparkle:edSignature="fixture"/>'
                '</item></channel></rss>'
            )
            with patch("subprocess.run") as run:
                release["make_feed"]("0.2.0", "25", "example", release["RELEASES"], folder / "key", dmg)
            command = run.call_args_list[0].args[0]
            self.assertEqual(command[command.index("--download-url-prefix") + 1], f"{releases}/download/0.2.0/")

    def test_a_signed_feed_still_needs_a_disk_signature(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / "appcast.xml").write_text(
                '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
                '<channel><sparkle:bundleIdentifier>example</sparkle:bundleIdentifier>'
                '<item><enclosure url="https://example.invalid/MojiMoji.dmg"/></item></channel></rss>'
            )
            with patch("subprocess.run"), self.assertRaisesRegex(SystemExit, "Missing DMG signature"):
                release["make_feed"]("0.1.0", "1", "example", "https://example.invalid", folder / "key",
                                     folder / "MojiMoji.dmg")

    def test_notes_are_data_for_both_sparkle_and_github(self):
        with patch.dict(os.environ, RELEASE_NOTES="  Faster search & better results.\n\n- Fixed `$HOME`  "):
            self.assertEqual(release["release_notes"](), "Faster search & better results.\n\n- Fixed `$HOME`\n")
        for value in ("  ", "Bad ]]> notes", "An \u2014 in text", "Invalid\x01"):
            with self.subTest(value=value), patch.dict(os.environ, RELEASE_NOTES=value), self.assertRaises(SystemExit):
                release["release_notes"]()

    def test_signing_requires_a_manual_run_on_the_exact_main_commit(self):
        origin = {"GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": release["REPO"],
                  "GITHUB_REF": "refs/heads/main", "GITHUB_SHA": release["output"]("git", "rev-parse", "HEAD")}
        for key, value in (("GITHUB_EVENT_NAME", "push"), ("GITHUB_EVENT_NAME", "pull_request"),
                           ("GITHUB_REPOSITORY", "fork/repo"), ("GITHUB_REF", "refs/heads/topic"),
                           ("GITHUB_SHA", "stale")):
            with self.subTest(key=key), patch.dict(os.environ, origin | {key: value}), \
                    patch("sys.argv", ["release", "--sign-only"]), self.assertRaisesRegex(SystemExit, "main|manually"):
                release["main"]()

    def test_update_prompt_retains_localization_keys_and_version_placeholders(self):
        with tempfile.TemporaryDirectory() as directory:
            table = Path(directory) / "Base.lproj/Sparkle.strings"
            table.parent.mkdir()
            key = "%@ %@ is now available\u2014you have %@."
            text = "%1$@ %2$@ is now available\u2014you have %3$@."
            table.write_bytes(plistlib.dumps({key: text, "Cancel": "Cancel"}))
            release["format_update_prompts"](Path(directory))
            self.assertEqual(plistlib.loads(table.read_bytes()), {
                key: "%1$@ %2$@ is now available. You have %3$@.", "Cancel": "Cancel"
            })

    def test_only_internal_framework_links_can_be_signed(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / "Moji Moji.app"
            (app / "Versions/A").mkdir(parents=True)
            (app / "Versions/Current").symlink_to("A")
            validate = release["validate_bundle_paths"]
            validate(app)
            for target in ("..", app / "Versions/A"):
                link = app / "invalid"
                link.symlink_to(target)
                with self.assertRaisesRegex(SystemExit, "Unexpected application symlink"):
                    validate(app)
                link.unlink()
