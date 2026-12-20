#!/usr/bin/env python3
"""Predict Play Together Xcode Cloud workflows locally. No network or build access."""

import argparse
import json
import os
from pathlib import Path
import sys


MAHJONG, BOARD, CARD = "Mahjong", "BoardGames", "CardGames"
SHARED = ("Packages/PlayTogetherKit/", "Packages/PlayTogetherAccess/",
          "PlayTogether.xcworkspace/", "ci_scripts/", "scripts/")
ROOT_FILES = {"Package.swift", "Package.resolved", "project.yml", "AppInfo.plist",
              "Purchases.xctestplan"}
UI = ("Packages/PlayTogetherUI/",)
MAHJONG_INPUTS = ("App/", "Sources/", "Tests/", "PurchaseTests/", "UITests/",
                  "FuzhouMahjong.xcodeproj/")
CURRENT = {
    MAHJONG: MAHJONG_INPUTS + SHARED,
    BOARD: ("Apps/BoardGames/", "Games/Board/", "Packages/BoardKit/") + SHARED + UI,
    CARD: ("Apps/CardGames/", "Games/Card/", "Packages/CardKit/") + SHARED + UI,
}
IGNORED = ("website/", "Sites/BoardGames/", "docs/", "Docs/", "AppStore/", "Artwork/", "TestFlight/", "QA/")
# Snapshot of the 15 directory exclusions saved in Main - TestFlight.
# Keep this separate from the proposed routing matrix, including for unknown paths.
LIVE_MAHJONG_EXCLUSIONS = (
    "website/", "Sites/BoardGames/", "Apps/BoardGames/", "Games/Board/",
    "Packages/BoardKit/", "Packages/PlayTogetherUI/", "Apps/CardGames/",
    "Games/Card/", "Packages/CardKit/", "QA/", "Artwork/", "AppStore/",
    "TestFlight/", "docs/", "Docs/",
)


def ignored_name(path):
    return path.endswith(".md") or path.rsplit("/", 1)[-1] == ".gitignore"


def workflows(products, event):
    suffix = "PR" if event == "pr" else "TestFlight"
    return {"workflows": sorted(f"{product} - {suffix}" for product in products),
            "testflight": [] if event == "pr" else sorted(products)}


def predict(paths, event, branch, *, mahjong_transition=False):
    current, unmapped = set(), set()
    live_mahjong_input = False
    for path in paths:
        if any(part in ("", ".", "..") for part in path.split("/")):
            raise ValueError(f"Expected repository-relative file path: {path!r}")
        if ignored_name(path):
            continue
        if not path.startswith(LIVE_MAHJONG_EXCLUSIONS):
            live_mahjong_input = True
        if path.startswith(IGNORED):
            continue
        if mahjong_transition and path.startswith("Apps/Mahjong/"):
            relative = path[len("Apps/Mahjong/"):]
            if relative.startswith(("AppStore/", "Artwork/", "TestFlight/")):
                continue
            if relative in ROOT_FILES or relative.startswith(MAHJONG_INPUTS):
                current.add(MAHJONG)
            else:
                unmapped.add(path)
            continue
        if path in ROOT_FILES:
            current.add(MAHJONG)
            continue
        active = {app for app, roots in CURRENT.items() if path.startswith(roots)}
        if not active:
            unmapped.add(path)
        current.update(active)
    if branch != "main":
        current.clear()
    report = {"event": event, "branch": branch, "expected": workflows(current, event),
              "mahjong_main_trigger": event == "push" and branch == "main" and live_mahjong_input,
              "future_additions": workflows([], event),  # Retain the two-product report format.
              "unmapped": sorted(unmapped), "observed": None}
    if mahjong_transition:
        report["layout"] = "mahjong-transition"
    return report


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
        def check_routes(self, paths, products, branch="main"):
            for event, suffix in (("pr", "PR"), ("push", "TestFlight")):
                with self.subTest(paths=paths, event=event, branch=branch):
                    report = predict(paths, event, branch)
                    self.assertEqual(report["unmapped"], [])
                    self.assertEqual(report["expected"], {
                        "workflows": [f"{p} - {suffix}" for p in sorted(products)],
                        "testflight": sorted(products) if event == "push" else [],
                    })
                    self.assertEqual(report["future_additions"], {"workflows": [], "testflight": []})

        def test_matrix(self):
            all_apps = [MAHJONG, BOARD, CARD]
            rows = [
                (["App/Game.swift", "Tests/A.swift", "Sources/B.swift", "PurchaseTests/F.storekit",
                  "UITests/C.swift", "Purchases.xctestplan", "AppInfo.plist", "project.yml",
                  "Package.swift", "Package.resolved", "FuzhouMahjong.xcodeproj/project.pbxproj",
                  "FuzhouMahjong.xcodeproj/xcshareddata/xcschemes/FuzhouMahjongCI.xcscheme"], [MAHJONG]),
                (["Apps/BoardGames/project.yml", "Apps/BoardGames/BoardGames.xctestplan",
                  "Apps/BoardGames/BoardPurchases.xctestplan", "Apps/BoardGames/AppInfo.plist",
                  "Apps/BoardGames/BoardGames.xcodeproj/project.pbxproj",
                  "Games/Board/Gomoku/Package.swift", "Games/Board/Chess/Tests/A.swift",
                  "Packages/BoardKit/Package.swift"], [BOARD]),
                (["Apps/CardGames/project.yml", "Apps/CardGames/AppInfo.plist",
                  "Apps/CardGames/CardGames.xctestplan", "Apps/CardGames/CardPurchases.xctestplan",
                  "Apps/CardGames/App/CardRoom.swift", "Apps/CardGames/Resources/Localizable.xcstrings",
                  "Apps/CardGames/PurchaseTests/CardGames.storekit",
                  "Apps/CardGames/CardGames.xcodeproj/project.pbxproj",
                  "Apps/CardGames/CardGames.xcodeproj/xcshareddata/xcschemes/CardGamesCI.xcscheme",
                  "Games/Card/BigTwo/Package.swift", "Games/Card/BigTwo/Tests/A.swift",
                  "Packages/CardKit/Package.swift", "Packages/CardKit/Sources/CardKit/CardDeck.swift"], [CARD]),
                (["Packages/PlayTogetherKit/Package.swift", "Packages/PlayTogetherAccess/Package.swift",
                  "ci_scripts/ci_pre_xcodebuild.sh", "scripts/build.sh",
                  "PlayTogether.xcworkspace/contents.xcworkspacedata"], all_apps),
                (["Packages/PlayTogetherUI/Package.swift",
                  "Packages/PlayTogetherUI/Sources/PlayTogetherUI/NearbyLobby.swift"], [BOARD, CARD]),
            ]
            for paths, apps in rows:
                for path in paths:
                    self.check_routes([path], apps)

        def test_deleted_and_moved_paths(self):
            # --no-renames reports deleted paths even though they no longer exist.
            self.check_routes(["Games/Card/BigTwo/Removed.swift"], [CARD])
            self.check_routes(["Apps/CardGames/Old name.swift", "Apps/BoardGames/New name.swift"],
                              [CARD, BOARD])
            self.check_routes(["App/Old.swift", "Apps/CardGames/New.swift"], [MAHJONG, CARD])
            self.check_routes(["Apps/CardGames/Old.swift", "docs/archived.txt"], [CARD])

        def test_proposed_mahjong_paths_are_opt_in(self):
            target = "Apps/Mahjong/"
            for event in ("pr", "push"):
                for old in [root + "A.swift" for root in MAHJONG_INPUTS] + sorted(ROOT_FILES):
                    new = target + old
                    self.assertEqual(predict([new], event, "main")["unmapped"], [new])
                    for change in ([new], [old, new], [new, old]):
                        report = predict(change, event, "main", mahjong_transition=True)
                        self.assertEqual(report["unmapped"], [])
                        self.assertEqual(report["expected"], workflows([MAHJONG], event))
                docs = ["AppStore/metadata.json", "TestFlight/Notes.txt", "Artwork/draft.png"]
                report = predict([target + p for p in docs], event, "main", mahjong_transition=True)
                self.assertEqual(report["unmapped"], [])
                self.assertEqual(report["expected"], workflows([], event))
                unknown = target + "Packages/PlayTogetherKit/Package.swift"
                report = predict([unknown], event, "main", mahjong_transition=True)
                self.assertEqual(report["unmapped"], [unknown])
                mixed = [target + "AppInfo.plist", "Apps/CardGames/project.yml"]
                report = predict(mixed, event, "main", mahjong_transition=True)
                self.assertEqual(report["expected"], workflows([MAHJONG, CARD], event))

        def test_mixed_and_branch(self):
            paths = ["App/Game.swift", "Apps/BoardGames/project.yml", "website/index.html",
                     "Apps/CardGames/project.yml", "Packages/PlayTogetherUI/Package.swift"]
            self.check_routes(paths, [BOARD, CARD, MAHJONG])
            self.check_routes(paths, [], branch="release")

        def test_board_site_is_independent(self):
            site = ["Sites/BoardGames/build.mjs", "Sites/BoardGames/vercel.json",
                    "Sites/BoardGames/assets/icon.png"]
            self.check_routes(site, [])
            self.check_routes(site + ["Apps/BoardGames/App/BoardHome.swift"], [BOARD])
            self.check_routes(site + ["App/ContentView.swift"], [MAHJONG])

        def test_mahjong_main_exclusions(self):
            self.assertEqual(len(set(LIVE_MAHJONG_EXCLUSIONS)), 15)
            excluded = [root + "Change.swift" for root in LIVE_MAHJONG_EXCLUSIONS]
            excluded += ["App/notes.md", "folder/.gitignore", ".gitignore"]
            self.assertFalse(predict(excluded, "push", "main")["mahjong_main_trigger"])
            for path in ["App/File.swift", "Packages/PlayTogetherKit/Package.swift",
                         "Packages/PlayTogetherAccess/Package.swift", "Apps/BoardGamesOther/B.swift",
                         "NewInput/file", "folder/.gitignore.local"]:
                mixed = excluded + [path]
                self.assertTrue(predict(mixed, "push", "main")["mahjong_main_trigger"])
                self.assertFalse(predict(mixed, "pr", "main")["mahjong_main_trigger"])
                self.assertFalse(predict(mixed, "push", "codex/play-together")["mahjong_main_trigger"])

        def test_docs_only(self):
            self.check_routes(["website/package.json", "docs/design.txt", "Games/Board/Gomoku/README.md",
                               "Apps/CardGames/README.md", "README.md", "TestFlight/WhatToTest.en-US.txt",
                               "AppStore/metadata.json", "QA/check_cloud_routes.py"], [])

        def test_unmapped_and_invalid(self):
            for path in ("App2/A.swift", "Apps/CardGamesOld/File.swift", "Packages/CardKit2/Package.swift"):
                self.assertEqual(predict([path], "pr", "main")["unmapped"], [path])
            with self.assertRaises(ValueError):
                predict(["Apps/CardGames/../BoardGames/File.swift"], "push", "main")

        def test_observation(self):
            report = predict(["Apps/CardGames/App/CardRoom.swift"], "pr", "main")
            self.assertIsNone(report["observed"])
            compare(report, {"workflows": ["CardGames - PR"], "testflight": []})
            self.assertTrue(report["matches"])
            compare(report, {"workflows": ["CardGames - PR"], "testflight": ["CardGames"]})
            self.assertFalse(report["matches"])
            report = predict(["Packages/CardKit/Package.swift"], "push", "main")
            for products in ([], [MAHJONG], [CARD, CARD], [BOARD, CARD]):
                compare(report, {"workflows": ["CardGames - TestFlight"], "testflight": products})
                self.assertFalse(report["matches"])
            compare(report, {"workflows": ["CardGames - TestFlight"], "testflight": [CARD]})
            self.assertTrue(report["matches"])

    return not unittest.TextTestRunner().run(unittest.defaultTestLoader.loadTestsFromTestCase(Routes)).wasSuccessful()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--mahjong-transition", action="store_true",
                        help="Rehearse both the current and proposed Apps/Mahjong paths locally")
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
        report = predict(paths, args.event, args.branch, mahjong_transition=args.mahjong_transition)
        if args.observed:
            compare(report, json.loads(args.observed.read_text(encoding="utf-8")))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(report, indent=2))
    return 2 if report["unmapped"] else int(report.get("matches") is False)


if __name__ == "__main__":
    sys.exit(main())
