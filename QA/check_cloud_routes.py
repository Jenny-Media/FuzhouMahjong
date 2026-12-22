#!/usr/bin/env python3
"""Predict Board Games Xcode Cloud starts and identify affected products. No network or build access."""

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

# Mirror the Files and Folders rules on both Board Games workflows. Product
# impact is broader than these rules, e.g. a new package resource may need CI.
BOARD_FOLDERS = ("Apps/BoardGames/Resources/", "Apps/BoardGames/BoardGames.xcodeproj/",
                 "Apps/BoardGames/PurchaseTests/", "PlayTogether.xcworkspace/",
                 "ci_scripts/", "scripts/")
BOARD_SWIFT = ("Apps/BoardGames/", "Games/Board/", "Packages/BoardKit/",
               "Packages/PlayTogetherKit/", "Packages/PlayTogetherAccess/") + UI


def board_trigger(path):
    return (path.startswith(BOARD_FOLDERS)
            or (path.startswith(BOARD_SWIFT) and path.endswith(".swift"))
            or (path.startswith("Apps/BoardGames/") and path.endswith((".xctestplan", ".plist", ".yml"))))


def ignored_name(path):
    return path.endswith(".md") or path.rsplit("/", 1)[-1] == ".gitignore"


def proposed_workflows(products, event):
    suffix = "PR" if event == "pr" else "TestFlight"
    return {"workflows": sorted(f"{product} - {suffix}" for product in products),
            "testflight": [] if event == "pr" else sorted(products)}


def predict(paths, event, branch, *, mahjong_transition=False, simulate_automation=False):
    current, unmapped = set(), set()
    start_board = False
    for path in paths:
        if any(part in ("", ".", "..") for part in path.split("/")):
            raise ValueError(f"Expected repository-relative file path: {path!r}")
        start_board |= board_trigger(path)
        if ignored_name(path):
            continue
        if path.startswith(IGNORED):
            continue
        # Diffs across the move can include deletions at the old root as well.
        if path.startswith("Apps/Mahjong/"):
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
    # Manual starts are independent of a push or PR. Keep the historical
    # multi-product proposal separate from the active Board Games triggers.
    expected = {"workflows": [], "testflight": []}
    if branch == "main":
        if simulate_automation:
            expected = proposed_workflows(current, event)
        elif start_board:
            if event == "pr":
                expected["workflows"] = ["BoardGames - CI"]
            else:
                expected = {"workflows": ["BoardGames - TestFlight"], "testflight": [BOARD]}
    report = {"event": event, "branch": branch, "expected": expected,
              "policy": "simulated-automation" if simulate_automation else "board-internal",
              "affected_products": sorted(current),
              "mahjong_main_trigger": MAHJONG in expected["testflight"],
              "future_additions": {"workflows": [], "testflight": []},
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
        def check_routes(self, paths, products, branch="main", *, triggers_board=None):
            if triggers_board is None:
                triggers_board = BOARD in products
            for event, suffix in (("pr", "PR"), ("push", "TestFlight")):
                with self.subTest(paths=paths, event=event, branch=branch):
                    report = predict(paths, event, branch)
                    self.assertEqual(report["unmapped"], [])
                    starts = triggers_board and branch == "main"
                    workflow = "BoardGames - CI" if event == "pr" else "BoardGames - TestFlight"
                    self.assertEqual(report["expected"], {
                        "workflows": [workflow] if starts else [],
                        "testflight": [BOARD] if starts and event == "push" else [],
                    })
                    self.assertFalse(report["mahjong_main_trigger"])
                    self.assertEqual(report["affected_products"], sorted(products))
                    simulated = predict(paths, event, branch, simulate_automation=True)
                    selected = products if branch == "main" else []
                    self.assertEqual(simulated["expected"], {
                        "workflows": [f"{p} - {suffix}" for p in sorted(selected)],
                        "testflight": sorted(selected) if event == "push" else [],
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

        def test_mahjong_paths_before_and_after_move(self):
            target = "Apps/Mahjong/"
            for old in [root + "A.swift" for root in MAHJONG_INPUTS] + sorted(ROOT_FILES):
                new = target + old
                for change in ([new], [old, new], [new, old]):
                    self.check_routes(change, [MAHJONG])
            docs = ["AppStore/metadata.json", "TestFlight/Notes.txt", "Artwork/draft.png"]
            self.check_routes([target + p for p in docs], [])
            mixed = [target + "AppInfo.plist", "Apps/CardGames/project.yml"]
            self.check_routes(mixed, [MAHJONG, CARD])
            unknown = target + "Packages/PlayTogetherKit/Package.swift"
            for event in ("pr", "push"):
                self.assertEqual(predict([unknown], event, "main")["unmapped"], [unknown])
                report = predict(mixed, event, "main", mahjong_transition=True)
                self.assertEqual(report.pop("layout"), "mahjong-transition")
                self.assertEqual(report, predict(mixed, event, "main"))

        def test_mixed_and_branch(self):
            paths = ["App/Game.swift", "Apps/BoardGames/project.yml", "website/index.html",
                     "Apps/CardGames/project.yml", "Packages/PlayTogetherUI/Package.swift"]
            self.check_routes(paths, [BOARD, CARD, MAHJONG])
            self.check_routes(paths, [BOARD, CARD, MAHJONG], branch="release")

        def test_board_site_is_independent(self):
            site = ["Sites/BoardGames/build.mjs", "Sites/BoardGames/vercel.json",
                    "Sites/BoardGames/assets/icon.png"]
            self.check_routes(site, [])
            self.check_routes(site + ["Apps/BoardGames/App/BoardHome.swift"], [BOARD])
            self.check_routes(site + ["App/ContentView.swift"], [MAHJONG])

        def test_board_file_conditions(self):
            for path in ("Resources/PrivacyInfo.xcprivacy", "Resources/Localizable.xcstrings",
                         "PurchaseTests/BoardGames.storekit", "Tests/A.swift", "UITests/B.swift"):
                self.check_routes(["Apps/BoardGames/" + path], [BOARD])
            self.check_routes(["Apps/BoardGames/README.md", "Packages/BoardKit/README.md"], [])
            self.check_routes(["Packages/BoardKit/NewResource.json"], [BOARD], triggers_board=False)
            self.check_routes(["Apps/CardGames/App/A.swift", "Apps/Mahjong/App/B.swift"], [CARD, MAHJONG])

        def test_unknown_input_does_not_start_or_suppress_a_build(self):
            paths = ["website/index.html", "App/Game.swift", "NewInput/file"]
            for event in ("pr", "push"):
                report = predict(paths, event, "main")
                self.assertEqual(report["unmapped"], ["NewInput/file"])
                self.assertEqual(report["policy"], "board-internal")
                self.assertEqual(report["expected"], {"workflows": [], "testflight": []})
                self.assertFalse(report["mahjong_main_trigger"])
                mixed = predict(paths + ["Packages/PlayTogetherKit/Package.swift"], event, "main")
                self.assertEqual(mixed["unmapped"], ["NewInput/file"])
                self.assertEqual(len(mixed["expected"]["workflows"]), 1)
                self.assertEqual(mixed["expected"]["testflight"], [BOARD] if event == "push" else [])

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
            compare(report, {"workflows": [], "testflight": []})
            self.assertTrue(report["matches"])
            compare(report, {"workflows": ["CardGames - PR"], "testflight": ["CardGames"]})
            self.assertFalse(report["matches"])
            report = predict(["Packages/CardKit/Package.swift"], "push", "main")
            compare(report, {"workflows": ["CardGames - TestFlight"], "testflight": [CARD]})
            self.assertFalse(report["matches"])
            report = predict(["Packages/CardKit/Package.swift"], "push", "main", simulate_automation=True)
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
                        help="Label a transition report (both layouts are always recognized)")
    parser.add_argument("--simulate-automation", action="store_true",
                        help="Model the former PR and main automation proposal locally")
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
        report = predict(paths, args.event, args.branch, mahjong_transition=args.mahjong_transition,
                         simulate_automation=args.simulate_automation)
        if args.observed:
            compare(report, json.loads(args.observed.read_text(encoding="utf-8")))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(report, indent=2))
    return 2 if report["unmapped"] else int(report.get("matches") is False)


if __name__ == "__main__":
    sys.exit(main())
