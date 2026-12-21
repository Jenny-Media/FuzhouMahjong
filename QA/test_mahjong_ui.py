"""Run with python3 -B -m unittest QA.test_mahjong_ui from the repository root."""

from pathlib import Path
import tempfile
import unittest

from QA.check_mahjong_ui import changed_app_inputs


class MahjongInputTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.before = Path(scratch.name) / "before"
        self.after = Path(scratch.name) / "after"

    def write(self, root, name, data=b"same"):
        file = root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(data)

    def test_case_only_renames(self):
        names = [
            ("App/Assets.xcassets/WalnutTable.imageset/art.jpg",
             "App/Assets.xcassets/Walnuttable.imageset/art.jpg"),
            ("App/Sounds/kong.wav", "App/Sounds/Kong.wav"),
            ("AppInfo.plist", "Appinfo.plist"),
        ]
        for old, new in names:
            self.write(self.before, old)
            self.write(self.after, new)
        self.assertEqual(changed_app_inputs(self.before, self.after),
                         {Path(name) for pair in names for name in pair})

    def test_matching_names_still_compare_content_and_mode(self):
        for root in (self.before, self.after):
            self.write(root, "App/Theme.swift")
            self.write(root, "AppInfo.plist")
        self.write(self.after, "App/.DS_Store")
        self.assertEqual(changed_app_inputs(self.before, self.after), set())
        self.write(self.after, "App/Theme.swift", b"edit")
        (self.after / "AppInfo.plist").chmod(0o755)
        self.assertEqual(changed_app_inputs(self.before, self.after),
                         {Path("App/Theme.swift"), Path("AppInfo.plist")})
