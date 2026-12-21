#!/usr/bin/env python3
"""Check the Play Together migration against the pre-migration Mahjong UI.

Run QA/check_mahjong_ui.py in a macOS checkout with XcodeGen and the pinned
Git commit available. This compares source inputs. Run the same seeded
TableFlowTests and PurchaseFlowTests on both builds to check rendered output,
interactions and state supplied by the packages.
"""

import filecmp
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
CURRENT = ROOT / "Apps" / "Mahjong"
BASE = "2c20e233fe39a61d298f0d91d5cbaabdb9fca56e"
APP = "FuzhouMahjong"
PROJECT = APP + ".xcodeproj"
SCHEME = f"{PROJECT}/xcshareddata/xcschemes/{APP}.xcscheme"
# Keep release version bumps, test settings and package dependencies independent.
UI_SETTINGS = ("ASSETCATALOG_", "PRODUCT_", "INFOPLIST_", "GENERATE_INFOPLIST_FILE",
               "TARGETED_DEVICE_FAMILY", "VALIDATION_BUNDLE_SUFFIX", "DEVELOPMENT_TEAM",
               "EXCLUDED_SOURCE_FILE_NAMES", "INCLUDED_SOURCE_FILE_NAMES",
               "SWIFT_EMIT_LOC_STRINGS", "SWIFT_ACTIVE_COMPILATION_CONDITIONS")


def git(*args):
    return subprocess.check_output(["git", "--no-optional-locks", *args], cwd=ROOT)


def ui_settings(settings):
    return {k: v for k, v in settings.items() if k.startswith(UI_SETTINGS)}


def spec_settings(owner):
    settings = owner.get("settings", {})
    configs = settings.get("configs", {})
    return (ui_settings(settings.get("base", settings)),
            {name: ui_settings(values) for name, values in configs.items() if ui_settings(values)},
            owner.get("configFiles"))


def spec_ui(path):
    spec = json.loads(subprocess.check_output(
        ["xcodegen", "dump", "--type", "json", "--no-env", "--spec", path,
         "--project-root", CURRENT], cwd=CURRENT))
    target = spec["targets"][APP]
    return (spec["options"]["developmentLanguage"], target["sources"], target["info"],
            spec_settings(spec), spec_settings(target), target.get("scheme", {}).get("run"))


def project_ui(data):
    project = json.loads(subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", "--", "-"], input=data))
    objects = project["objects"]
    root = objects[project["rootObject"]]
    target, = [objects[i] for i in root["targets"] if objects[i]["name"] == APP]

    def configs(owner):
        ids = objects[owner["buildConfigurationList"]]["buildConfigurations"]
        return {objects[i]["name"]: (ui_settings(objects[i]["buildSettings"]),
                                     objects[i].get("baseConfigurationReference")) for i in ids}

    # Follow parent groups so redirecting an existing reference also fails.
    parents = {child: key for key, obj in objects.items() for child in obj.get("children", [])}

    def location(ref):
        parts = [objects[ref]]
        while ref != root["mainGroup"]:
            if len(parts) > len(parents):
                raise ValueError("Cyclic Xcode file group")
            ref = parents[ref]
            parts.append((objects[ref]["sourceTree"], objects[ref].get("path")))
        return parts

    inputs = []
    for phase_id in target["buildPhases"]:
        phase = objects[phase_id].copy()
        if phase["isa"] in ("PBXSourcesBuildPhase", "PBXResourcesBuildPhase"):
            files = []
            for file_id in phase.pop("files"):
                build_file = objects[file_id].copy()
                files.append((location(build_file.pop("fileRef")), build_file))
            # A phase restricted to deployment can silently omit resources in a test build.
            inputs.append((phase, files))
    return (root["developmentRegion"], root["knownRegions"], root.get("projectDirPath"),
            target["productName"], target["productType"], configs(root), configs(target), inputs)


def launch_action(data):
    action = ET.fromstring(data).find("LaunchAction")
    if action is None:
        raise ValueError("Missing Mahjong LaunchAction")
    return ET.tostring(action)


def app_inputs(root):
    # Enumerate actual spellings, including the top-level directory and plist.
    files = set()
    for entry in root.iterdir():
        if entry.name.lower() == "appinfo.plist":
            files.add(entry.relative_to(root))
        elif entry.name.lower() == "app" and not entry.is_symlink():
            files.update(path.relative_to(root) for path in entry.rglob("*")
                         if path.name != ".DS_Store" and (path.is_symlink() or not path.is_dir()))
    return files


def changed_app_inputs(baseline, current):
    # On a case-insensitive volume, reopening either spelling finds the same file.
    original, candidate = app_inputs(baseline), app_inputs(current)
    changed = original ^ candidate
    for name in original & candidate:
        before, after = baseline / name, current / name
        if (after.is_symlink() or not after.is_file() or not before.is_file()
                or (before.stat().st_mode ^ after.stat().st_mode) & 0o111
                or not filecmp.cmp(before, after, shallow=False)):
            changed.add(name)
    return changed


def main():
    with tempfile.TemporaryDirectory() as temp:
        baseline = Path(temp)
        subprocess.run(["tar", "-xf", "-"], cwd=baseline, check=True,
                       input=git("archive", BASE, "App", "AppInfo.plist"))
        errors = [str(name) for name in changed_app_inputs(baseline, CURRENT)]

    # Compare the source spec and the actual Xcode project independently.
    with tempfile.TemporaryDirectory() as temp:
        original = Path(temp) / "project.yml"
        original.write_bytes(git("show", BASE + ":project.yml"))
        if spec_ui(original) != spec_ui(CURRENT / "project.yml"):
            errors.append("project.yml (Mahjong UI settings)")
    for name, extract in [(PROJECT + "/project.pbxproj", project_ui), (SCHEME, launch_action)]:
        if extract(git("show", f"{BASE}:{name}")) != extract((CURRENT / name).read_bytes()):
            errors.append(name)

    if errors:
        print(f"Mahjong UI inputs differ from {BASE}", *sorted(errors), sep="\n  ", file=sys.stderr)
        return 1
    print(f"Mahjong UI inputs match {BASE}. Check rendered UI separately.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, subprocess.CalledProcessError, KeyError, ValueError, ET.ParseError) as error:
        sys.exit(f"Cannot verify Mahjong UI against {BASE} — {error}")
