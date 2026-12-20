# Repository layout decision (#72)

**Keep the project at the root. Defer a repository rename.** All three
apps already share one workspace and separate targets. Changing the root
would affect the existing Mahjong release pipeline. First collect the
[live routing evidence](CloudRouting.md) and [device results](PhysicalAcceptance.md).
This is a migration plan. No files have moved.

## Proposed first change

Use `M/` below as shorthand for `Apps/Mahjong/`. Keep the original app,
product, package and scheme names. Regenerate projects from their specs.

| Current path | Proposed path | Updates and checks |
| --- | --- | --- |
| `FuzhouMahjong.xcodeproj/`, `project.yml`, `AppInfo.plist` | Same names under `M/` | Update workspace FileRef, Cloud project selection, package refs and all three shared schemes. Compare team, entitlements, signing, deployment, version, generated plist and icon. |
| `App/` including art, sounds and strings | `M/App/` | Preserve file contents, resource membership and folder references. Compare renders with the original control. |
| `Package.swift`, `Sources/`, `Tests/` | Same names under `M/` | Keep FuzhouCore, FuzhouAccess and FuzhouNearby products. Change both shared package paths to `../../Packages/…`. Update the access path in the spec too. Run SwiftPM from the new package directory. |
| `UITests/`, `PurchaseTests/`, `Purchases.xctestplan` | Same names under `M/` | Verify plan target IDs, test host, Debug catalog reference, fixtures and scheme test selections. |
| `AppStore/`, `TestFlight/`, `Artwork/`, `StoreKitProducts.md`, `TableArtwork.md`, `GameTableFlowPlan.md` | Same names under `M/` | Update paths in release checklists, localized copy, artwork references and upload tooling. Retain historical build evidence. |
| `PlayTogether.xcworkspace/`, `Packages/`, `Games/`, `Apps/BoardGames/`, `Apps/CardGames/` | Unchanged | Keep one shared package graph. Remove duplicate local references if checkout names change. |
| `QA/`, `README.md` | Unchanged | Update relative links, app paths, archive/copy paths in the compatibility runner and current-project selection in the source guard. Keep baseline reads at their original paths. |
| `ci_scripts/`, `scripts/`, `.github/workflows/` | No tracked files here today | Inspect external jobs and runner working directories. Keep future shared scripts at root, and resolve app-specific inputs explicitly. Review actual Cloud conditions and required checks. |
| `website/` including `vercel.json` | Unchanged | Check deploy project, root and aliases, localized rules, support and privacy URLs, QR and store links, and website-only routing. |

## Check path conditions before a move

`QA/check_cloud_routes.py` uses the current paths by default. Add
`--mahjong-transition` to predict a temporary overlap. Both old and
proposed build inputs then select Mahjong. App Store copy, TestFlight
notes and artwork sources stay outside the build. A shared package nested
under the proposed app directory is unexpected and fails the check.

```sh
QA/check_cloud_routes.py --self-test
QA/check_cloud_routes.py --mahjong-transition --event pr AppInfo.plist Apps/Mahjong/AppInfo.plist
git diff --no-renames --name-only -z "$BEFORE" "$AFTER" | QA/check_cloud_routes.py --mahjong-transition --event push --stdin0
```

At `ec03828`, a local comparison across all 889 tracked files checked
each path alone and in the forward and reverse path pairs for both PRs
and main pushes. The mapping above relocates 466 files. All 273 Mahjong
build inputs retained their product, and all 193 metadata, artwork and
planning files stayed outside the build. The other 423 paths kept their
existing routes. A workspace edit as part of a real move selects all three
apps. The predictions do not change any live Cloud condition.

## Isolated rehearsal after #71

1. Pin the previous revision, deployment and workflow settings, current
   tester groups and next build numbers. Use an isolated checkout with no
   automatic publishing. Verify old and new file conditions in both directions
   including deleted paths. Repeat the transition check on the actual diff.
   Keep old paths until all branches and release jobs have switched.
2. Run clean generation, package tests, all three CI schemes, StoreKit plans
   and unsigned Release builds. Compare the built Mahjong ID
   `media.jenny.FuzhouMahjong`, Keychain service, trial and lifetime IDs,
   save keys, `_fuzhou._tcp` and `fuzhou-mahjong`. Check existing saves,
   purchases and invitations on an authorized upgrade pair. Repeat the UI
   comparison and two-way old/current room tests.
3. With approval, verify the same Cloud product retains its history, tester
   access and numbering. Compare actual PR and main runs, archive hashes and
   distribution groups against the routing table. Check every localized
   website URL on the original domain. Stop on any mismatch. Roll back by
   reverting the single move and restoring the previous workflow paths.
   Keep uploaded builds in the history.

## Separate decision on the repository name

Consider `Jenny-Media/PlayTogether` only after the layout has shipped
successfully. Rehearse XcodeGen in a checkout of that name. Inventory local
remotes and worktrees, open PRs, issue and milestone links, branch rules,
webhooks, deploy keys, CI provider authorizations, Vercel project links,
external automations and badges. Record owners and expected destinations.
A repo rename has no reason to change app IDs, product IDs or public URLs.

If approved, reserve the original name for rollback. Change the origin,
update integrations and references, and test both old and new clone URLs,
issue links, PR checks, Cloud history and website previews before resuming
automation. If a required integration fails, restore the original name and
the captured remote and provider settings, then repeat the same checks.
