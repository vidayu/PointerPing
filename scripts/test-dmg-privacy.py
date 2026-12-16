"""Exercise the packaging privacy gate without building or mounting an image."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


CHECK = Path(__file__).with_name("check-dmg-privacy.py")


class PrivacyTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.volume = self.root / "volume"
        self.contents = self.volume / "PointerPing.app" / "Contents"
        self.contents.mkdir(parents=True)

    def check(self, *paths, failure=None):
        result = subprocess.run([sys.executable, CHECK, *paths], capture_output=True, text=True)
        self.assertEqual(result.returncode, 1 if failure else 0, result.stderr)
        if failure:
            self.assertIn(failure, result.stderr)
        self.assertNotIn("private-fixture", result.stdout + result.stderr)
        self.assertNotIn(str(self.root), result.stdout + result.stderr)

    def test_clean_volume_excludes_parent_and_link_destination(self):
        (self.contents / "Assets.car").write_bytes(b"\x00/System/Library/\x00512@2x.png")
        # A macOS signature can name dSYM files in a rule without shipping any.
        (self.contents / "CodeResources").write_bytes(b"<key>.*\\.dSYM($|/)</key>")
        (self.contents / "empty").touch()
        (self.volume / "Applications").symlink_to("/Applications")
        (self.root / "outside").write_bytes(b"/Users/private-fixture/")
        (self.contents / "link").symlink_to("../../../outside")
        self.check(self.volume)

    def test_user_path_inside_binary_and_utf16_resources(self):
        for encoding in ("utf-8", "utf-16-le", "utf-16-be"):
            with self.subTest(encoding=encoding):
                data = "/Users/private-fixture/project".encode(encoding)
                (self.contents / "file").write_bytes(b"\xff\x00\x80" + data + b"\x00")
                self.check(self.volume, failure="user directory")

    def test_build_path_in_second_image(self):
        image = self.root / "compressed.dmg"
        image.write_bytes(b"container")
        expanded = self.root / "expanded.dmg"
        for marker in (b".build/", b"DerivedData/", b"Intermediates.noindex/"):
            with self.subTest(marker=marker):
                expanded.write_bytes(b"\x00/Volumes/Disk/" + marker + b"private-fixture")
                self.check(image, expanded, failure="build directory")

    def test_link_to_local_temporary_path(self):
        (self.contents / "link").symlink_to("/private/var/folders/private-fixture")
        self.check(self.volume, failure="temporary directory")

    def test_debug_and_finder_files(self):
        for name in ("PointerPing.app.dSYM", ".DS_Store", "._PointerPing"):
            with self.subTest(name=name):
                entry = self.volume / name
                entry.touch()
                self.check(self.volume, failure="metadata")
                entry.unlink()

    def test_missing_input_fails_closed(self):
        self.check(self.volume, self.root / "private-fixture", failure="unable to read")


if __name__ == "__main__":
    unittest.main()
