import gzip
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import fetch
import import_sources
import update


class ReleaseTests(unittest.TestCase):
    def latest(self, emoji, tag, prerelease=False):
        data = {"tag_name": tag, "draft": False, "prerelease": prerelease}
        with patch("subprocess.check_output", side_effect=[f"# Version: {emoji}\n".encode(), json.dumps(data)]):
            return update.latest()

    def test_numeric_updates_are_independent_and_never_downgrade(self):
        with patch.object(update, "RELEASE", {"emoji": "18.0", "cldr": "49.9.0"}):
            self.assertEqual(self.latest("18.0", "49.9.0"), update.RELEASE)
            self.assertEqual(self.latest("17.0", "49.10.0"), {"emoji": "18.0", "cldr": "49.10.0"})
            self.assertEqual(self.latest("19.0", "48.1.0"), {"emoji": "19.0", "cldr": "49.9.0"})

    def test_unstable_or_malformed_versions_cannot_enter_source_urls(self):
        for emoji, tag, prerelease in [
            ("19.0", "50.0.0", True), ("19.0 beta", "50.0.0", False), ("19.0", "50.0.0-rc", False)
        ]:
            with self.subTest(emoji=emoji, tag=tag), self.assertRaises(ValueError):
                self.latest(emoji, tag, prerelease)

    def test_refresh_rejects_drift_at_unchanged_urls(self):
        with tempfile.TemporaryDirectory() as work, patch.object(fetch, "CACHE", Path(work)):
            url = "https://example.org/source"
            lock = {"source": {"url": url, "sha256": "0" * 64}}
            (Path(work) / "source").write_bytes(b"unexpected change")
            with self.assertRaisesRegex(ValueError, "recorded release"):
                fetch.download(("source", url), lock, refresh=True)

    def test_release_report_and_pins(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            data = root / "data"
            data.mkdir()
            (data / "catalog.tsv").write_text("😀\told face\n😃\tsmile\n")
            (data / "en.tsv.gz").write_bytes(gzip.compress("😀\tface\n😃\tsmile\n".encode()))
            (data / "missing-names.tsv").write_text("en\t😀\tface\n")
            (root / "NOTICE").write_text(update.attribution(update.RELEASE))
            (root / "emoji-test.txt").write_text(
                "# Version: 99.0\n# group: Smileys\n# subgroup: faces\n"
                "1F600 ; fully-qualified # 😀 E1.0 new face\n"
                "1F603 ; fully-qualified # 😃 E1.0 smile\n"
                "1F604 ; fully-qualified # 😄 E99.0 happy\n"
                "# fully-qualified : 3\n"
            )
            titles = {"😀": {"tts": ["face"]}, "😃": {"tts": ["grin"]}}
            with (
                patch.multiple(update, ROOT=root, OUT=data, RELEASES=data / "releases.json", LOCALES=["en"]),
                patch.object(import_sources, "CACHE", root),
                patch.object(update, "annotations", return_value=titles),
                patch.object(update, "fetch", return_value={}),
                patch.object(fetch, "LOCK", data / "sources.json"),
            ):
                update.update({"emoji": "99.0", "cldr": "100.1.0"}, root / "report.md")
            report = (root / "report.md").read_text()
            self.assertIn("😀 old face → new face", report)
            self.assertIn("Changed localized names (1)", report)
            self.assertIn("en 😃 smile → grin", report)
            self.assertIn("😄 happy — en", report)
            self.assertIn("New emoji and variants (1)", report)
            self.assertEqual((data / "missing-names.tsv").read_text(), "")
            self.assertEqual((root / "NOTICE").read_text(), "Unicode Emoji 99.0, Unihan 99.0 and CLDR 100.1")
            self.assertEqual(json.loads((data / "releases.json").read_text()),
                             {"emoji": "99.0", "cldr": "100.1.0", "entries": 3, "bases": 3})
