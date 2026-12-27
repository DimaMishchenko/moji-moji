import runpy
import tempfile
import unittest
from pathlib import Path


release = runpy.run_path(str(Path(__file__).with_name("release")))


class ReleaseTests(unittest.TestCase):
    def test_only_stable_versions(self):
        for version in ("1.0", "1.0.0-beta", "01.0.0", "../1.0.0", "1.2.3\n", "$(id)"):
            with self.subTest(version=version), self.assertRaises(SystemExit):
                release["validate_release"](version, check_remote=False)

    def test_release_history(self):
        commits = ["new", "old"]
        tags = [("v1.9.9", "old"), ("models-e5-small-614241f-v1", "unrelated")]
        release["check_history"]("1.10.0", commits, tags)
        for version in ("1.9.9", "1.9.8", "0.9.0"):
            with self.subTest(version=version), self.assertRaises(SystemExit):
                release["check_history"](version, commits, tags)

    def test_requires_a_newer_build_on_the_same_main_history(self):
        for previous in ("new", "diverged"):
            with self.subTest(previous=previous), self.assertRaises(SystemExit):
                release["check_history"]("1.0.1", ["new", "old"], [("v1.0.0", previous)])

    def test_missing_release_notes(self):
        with self.assertRaisesRegex(SystemExit, "Add release notes"):
            release["validate_release"]("9999.99.99", check_remote=False)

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
