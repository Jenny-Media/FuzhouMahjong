#!/usr/bin/env python3
"""Run old and current Mahjong sessions against each other on macOS loopback."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
APP = Path("Apps/Mahjong")
BASE = "2c20e233fe39a61d298f0d91d5cbaabdb9fca56e"
FIXTURE = ROOT / "QA" / "MahjongCompatibilityTests.swift"


def build_clients(work):
    old, current = work / "baseline", work / "current" / APP
    old.mkdir()
    archive = subprocess.check_output(
        ["git", "archive", BASE, "Package.swift", "Sources", "Tests"], cwd=ROOT)
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=old, check=True)
    current.mkdir(parents=True)
    shutil.copy(ROOT / APP / "Package.swift", current)
    for folder in (APP / "Sources", APP / "Tests", "Packages"):
        shutil.copytree(ROOT / folder, work / "current" / folder,
                        ignore=shutil.ignore_patterns(".build", ".swiftpm", ".git"))

    # Preserve both manifests, including each version's own FuzhouCore.
    for peer in (old, current):
        shutil.copy(FIXTURE, peer / "Tests" / "FuzhouNearbyTests")
        subprocess.run(["swift", "build", "--build-tests"], cwd=peer, check=True)
    return old, current


def check_pair(host, guest):
    print(f"Mahjong {host.name} host and {guest.name} guest", flush=True)
    exchange = host / "exchange"
    exchange.mkdir()
    command = ["swift", "test", "--skip-build", "--filter", "MahjongCompatibilityTests"]
    env = dict(os.environ, MAHJONG_EXCHANGE=str(exchange))
    with subprocess.Popen(command, cwd=host, env=dict(env, MAHJONG_ROLE="host")) as server:
        result = subprocess.run(command, cwd=guest, env=dict(env, MAHJONG_ROLE="guest"))
        if server.wait() or result.returncode or not (exchange / "released").exists():
            raise SystemExit(f"Failed with {host.name} host and {guest.name} guest")


if __name__ == "__main__":
    print(f"Baseline {BASE}", flush=True)
    with tempfile.TemporaryDirectory(prefix="mahjong-compat-") as temp:
        baseline, current = build_clients(Path(temp))
        check_pair(baseline, current)
        check_pair(current, baseline)
    print("Both directions passed join, deal, disconnect and same-hand seat recovery.")
