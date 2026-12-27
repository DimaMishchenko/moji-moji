import plistlib
import runpy
import tempfile
import unittest
from pathlib import Path


release = runpy.run_path(str(Path(__file__).with_name("release")))
installer = runpy.run_path(str(Path(__file__).with_name("dmg") / "package.py"))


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


class ReleaseTests(unittest.TestCase):
    def test_only_current_stable_series(self):
        for version in ("0.1", "0.1.0-beta", "0.1.01", "../0.1.0", "0.1.2\n", "0.2.0", "1.0.0", "$(id)"):
            with self.subTest(version=version), self.assertRaisesRegex(SystemExit, "0.1.x series"):
                release["validate_release"](version, check_remote=False)

    def test_release_history(self):
        commits = ["new", "old"]
        tags = [("v0.1.9", "old"), ("models-e5-small-614241f-v1", "unrelated")]
        release["check_history"]("0.1.10", commits, tags)
        for version in ("0.1.9", "0.1.8", "0.0.9"):
            with self.subTest(version=version), self.assertRaises(SystemExit):
                release["check_history"](version, commits, tags)

    def test_requires_a_newer_build_on_the_same_main_history(self):
        for previous in ("new", "diverged"):
            with self.subTest(previous=previous), self.assertRaises(SystemExit):
                release["check_history"]("0.1.1", ["new", "old"], [("v0.1.0", previous)])

    def test_missing_release_notes(self):
        with self.assertRaisesRegex(SystemExit, "Add release notes"):
            release["validate_release"]("0.1.99", check_remote=False)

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
