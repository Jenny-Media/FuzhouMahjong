#!/usr/bin/env python3
"""Predict Play Together Xcode Cloud workflows locally. No network or build access."""

import argparse
import json
import os
from pathlib import Path
import sys


MAHJONG, BOARD, CARD = "Mahjong", "BoardGames", "CardGames"
SHARED = ("Packages/PlayTogetherKit/", "PlayTogether.xcworkspace/", "ci_scripts/", "scripts/")
ROOT_FILES = {"Package.swift", "Package.resolved", "project.yml", "AppInfo.plist",
              "Purchases.xctestplan"}
CURRENT = {
    MAHJONG: ("App/", "Sources/", "Tests/", "PurchaseTests/", "UITests/",
              "FuzhouMahjong.xcodeproj/") + SHARED,
    BOARD: ("Apps/BoardGames/", "Games/Board/") + SHARED,
}
# Keep proposals out of the expected runs until their dependencies land.
ACCESS = ("Packages/PlayTogetherAccess/",)
UI = ("Packages/PlayTogetherUI/",)
FUTURE = {
    MAHJONG: ACCESS,
    BOARD: ("Packages/BoardKit/",) + ACCESS + UI,
    CARD: ("Apps/CardGames/", "Games/Card/", "Packages/CardKit/") + SHARED + ACCESS + UI,
}
IGNORED = ("website/", "docs/", "Docs/", "AppStore/", "Artwork/", "TestFlight/", "QA/")


def workflows(products, event):
    suffix = "PR" if event == "pr" else "TestFlight"
    return {"workflows": sorted(f"{product} - {suffix}" for product in products),
            "testflight": [] if event == "pr" else sorted(products)}


def predict(paths, event, branch):
    current, future, unmapped = set(), set(), set()
    for path in paths:
        if any(part in ("", ".", "..") for part in path.split("/")):
            raise ValueError(f"Expected repository-relative file path: {path!r}")
        if path.startswith(IGNORED) or path.endswith(".md") or path == ".gitignore":
            continue
        if path in ROOT_FILES:
            current.add(MAHJONG)
            continue
        active = {app for app, roots in CURRENT.items() if path.startswith(roots)}
        planned = {app for app, roots in FUTURE.items() if path.startswith(roots)}
        if not active and not planned:
            unmapped.add(path)
        current.update(active)
        future.update(planned)
    if branch != "main":
        current.clear()
        future.clear()
    return {"event": event, "branch": branch, "expected": workflows(current, event),
            "future_additions": workflows(future - current, event),
            "unmapped": sorted(unmapped), "observed": None}


def compare(report, observed):
    if not isinstance(observed, dict) or observed.keys() != report["expected"].keys():
        raise ValueError("Observation must contain workflows and testflight")
    for key, values in observed.items():
        if not isinstance(values, list) or not all(isinstance(v, str) for v in values):
            raise ValueError(f"{key} must be a list of names")
    report["observed"] = {key: sorted(values) for key, values in observed.items()}
    report["matches"] = report["expected"] == report["observed"]


def self_test():
    import unittest

    class Routes(unittest.TestCase):
        def test_matrix(self):
            both = [BOARD, MAHJONG]
            rows = [
                (["App/Game.swift", "Tests/A.swift", "Sources/B.swift", "PurchaseTests/F.storekit",
                  "UITests/C.swift", "Purchases.xctestplan", "AppInfo.plist", "project.yml",
                  "Package.swift", "Package.resolved", "FuzhouMahjong.xcodeproj/project.pbxproj"],
                 [MAHJONG], []),
                (["Apps/BoardGames/project.yml", "Apps/BoardGames/BoardGames.xctestplan",
                  "Apps/BoardGames/BoardGames.xcodeproj/project.pbxproj",
                  "Games/Board/Gomoku/Package.swift", "Games/Board/Gomoku/Tests/A.swift"],
                 [BOARD], []),
                (["Packages/PlayTogetherKit/Package.swift", "ci_scripts/ci_pre_xcodebuild.sh",
                  "scripts/build.sh", "PlayTogether.xcworkspace/contents.xcworkspacedata"],
                 both, [CARD]),
                (["Apps/CardGames/App/A.swift", "Games/Card/Poker/Package.swift",
                  "Packages/CardKit/Package.swift"], [], [CARD]),
                (["Packages/BoardKit/Package.swift"], [], [BOARD]),
                (["Packages/PlayTogetherUI/Package.swift"], [], [BOARD, CARD]),
                (["Packages/PlayTogetherAccess/Package.swift"], [], [BOARD, CARD, MAHJONG]),
                (["website/package.json", "docs/design.txt", "Games/Board/Gomoku/README.md",
                  "README.md", "TestFlight/WhatToTest.en-US.txt"], [], []),
            ]
            for files, apps, planned in rows:
                for path in files:
                    for event, suffix in (("pr", "PR"), ("push", "TestFlight")):
                        with self.subTest(path=path, event=event):
                            result = predict([path], event, "main")
                            self.assertEqual(result["unmapped"], [])
                            for key, names in (("expected", apps), ("future_additions", planned)):
                                self.assertEqual(result[key]["workflows"], [f"{a} - {suffix}" for a in names])
                                self.assertEqual(result[key]["testflight"], [] if event == "pr" else names)

        def test_move_and_mixed(self):
            paths = ["App/Old.swift", "Apps/BoardGames/New name.swift", "website/index.html",
                     "Apps/BoardGames/project.yml", "Packages/PlayTogetherUI/Package.swift"]
            result = predict(paths, "pr", "main")
            self.assertEqual(result["expected"]["workflows"], ["BoardGames - PR", "Mahjong - PR"])
            self.assertEqual(result["future_additions"]["workflows"], ["CardGames - PR"])
            for event in ("pr", "push"):
                self.assertEqual(predict(paths, event, "release")["expected"]["workflows"], [])
            self.assertEqual(predict(["App2/A.swift"], "pr", "main")["unmapped"], ["App2/A.swift"])

        def test_observation(self):
            report = predict(["App/A.swift"], "pr", "main")
            self.assertIsNone(report["observed"])
            compare(report, {"workflows": ["Mahjong - PR"], "testflight": []})
            self.assertTrue(report["matches"])
            compare(report, {"workflows": ["Mahjong - PR"], "testflight": ["Mahjong"]})
            self.assertFalse(report["matches"])

    return not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(Routes)).wasSuccessful()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--event", choices=("pr", "push"))
    parser.add_argument("--branch", default="main", help="PR base or pushed branch")
    parser.add_argument("--stdin0", action="store_true", help="Read NUL-separated paths from stdin")
    parser.add_argument("--observed", type=Path, help="Compare with local observation JSON")
    parser.add_argument("paths", nargs="*")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.event or args.stdin0 == bool(args.paths):
        parser.error("Supply --event and either file paths or --stdin0")
    paths = args.paths
    if args.stdin0:
        raw = sys.stdin.buffer.read()
        if not raw.endswith(b"\0"):
            parser.error("Expected a nonempty, NUL-terminated file list")
        paths = [os.fsdecode(item) for item in raw[:-1].split(b"\0")]
    try:
        report = predict(paths, args.event, args.branch)
        if args.observed:
            compare(report, json.loads(args.observed.read_text(encoding="utf-8")))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(report, indent=2))
    return 2 if report["unmapped"] else int(report.get("matches") is False)


if __name__ == "__main__":
    sys.exit(main())
