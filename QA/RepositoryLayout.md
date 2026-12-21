# Repository layout decision (#72)

**PR #73 merged at `f99eb92` and the repository is now
[Jenny-Media/PlayTogether](https://github.com/Jenny-Media/PlayTogether).**
All three apps share one workspace and separate targets. The separate move
puts Mahjong in `Apps/Mahjong/` alongside Board Games and Card Games. Follow the [release checklist](BoardGamesRelease.md#integration-checklist-for-73)
and keep [Cloud starts manual](CloudRouting.md#manual-starts) throughout.

## Repository rename after integration

On December 20, 2026 the repository retained ID `1463210372`, public visibility,
default branch `main` and the crash recovery branch. Existing SSH checkouts
can update their remote with `git remote set-url origin git@github.com:Jenny-Media/PlayTogether.git`.
Keep the old name free for redirects and rollback.

The clean clone and [regenerated projects](CloudRouting.md#regenerate-the-projects)
had the same nine shared app schemes and release identities. The only project
change was the root Swift package folder label and its generated reference ID.
PR #76 merged these reference updates at `9fa3f41`. Both Cloud products
listed the new branch. The app move keeps the local package path at `.`
relative to the project and gives its folder the stable name `Mahjong`.

## Verify Vercel at both steps

| Domain | Project | Root | Deployment check |
| --- | --- | --- | --- |
| [mj.jenny.media](https://mj.jenny.media/) | fuzhou-mahjong | `website/` | Confirm the ignored build step still compares the website tree using GitHub repository ID 1463210372. |
| [board.jenny.media](https://board.jenny.media/) | jenny-board-games | `Sites/BoardGames/` | Check root-directory change detection and the production branch. |

After the rename both projects still linked to GitHub ID `1463210372` on
`main` with their original roots. Vercel still displayed the old repository
name. Both aliases retained their production deployments. The 132 Mahjong
pages at `2c20e23` and 16 Board Games pages at `f99eb92` matched the HTML
from the merged tree over HTTPS.

Vercel received the #76 merge at `9fa3f41` for both projects. The Mahjong
build was canceled and its production alias stayed at `2c20e23`. Board Games
rebuilt at `9fa3f41`. Both domains were verified and all 148 live HTML pages
still matched the local sites byte for byte.

After the app move, check both Git connections,
production aliases, HTTPS and localized support, rules and privacy links.
Keep the website roots, domains and DNS unchanged. Check deployment history
against the exact source revision. An app-only change should leave both sites
unchanged. Verify automatic builds on each site's next approved content change
and confirm the other site stays unchanged. A successful HTTP response alone
does not verify Git delivery. Reconnect only an integration that needs it.

## Mahjong move after the rename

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

`QA/check_cloud_routes.py` recognizes paths on both sides of the move by
default. The optional `--mahjong-transition` label remains available for
older scripts. App Store copy, TestFlight notes and artwork sources stay
outside the build. A shared package nested under the app directory is
unexpected and fails the check.

```sh
QA/check_cloud_routes.py --self-test
QA/check_cloud_routes.py --mahjong-transition --event pr AppInfo.plist Apps/Mahjong/AppInfo.plist
git diff --no-renames --name-only -z "$BEFORE" "$AFTER" | QA/check_cloud_routes.py --mahjong-transition --event push --stdin0
```

At `4882b99` against `9fa3f41`, all 917 tracked files kept their routing individually
and in forward and reverse path pairs for PRs and main pushes. Of 466
moved files, 273 select Mahjong. The other 193 are metadata, artwork and
planning files. The shared workspace edit selects all three apps for
manual checks. Neither the push nor the PR predicts an automatic build
or upload.

## Validation and rollback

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
3. After merge, follow the [per-branch project instructions](CloudRouting.md#manual-starts)
   for the two main workflows. Keep the crash branch on the old path.
   Verify that Cloud retains its history, tester access and numbering.
   Run manual CI and verify no automatic archive or distribution. Check every localized
   website URL on the original domain. Stop on any mismatch. Roll back by
   reverting the single move and restoring the previous workflow paths.
   Keep uploaded builds in the history.
