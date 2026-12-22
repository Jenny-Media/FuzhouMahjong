# Xcode Cloud routing preflight

## Board Games automation

Both workflows keep their manual branch starts. App Store Connect also
applies the following automatic conditions. Both require `BoardGamesCI`.

| Event with a matching change | Workflow | Result after success |
| --- | --- | --- |
| PR opened or updated against `main` | BoardGames - CI | Test and build only |
| Push to `main`, including a merge | BoardGames - TestFlight | Archive BoardGames and distribute to Internal Testers |

Check the PR revision before merging. Wait for the automatic archive after
merge to avoid duplicate uploads. Verify the processed build in TestFlight.
Promote that same build to the external group separately after device testing.
Mahjong remains manual. Card Games has no Cloud workflow.

Both workflows use the same 15 positive file rules, verified after saving.
One match is sufficient, including in a mixed change.

| Repository folders | Matching files |
| --- | --- |
| `Apps/BoardGames/Resources/`, `Apps/BoardGames/BoardGames.xcodeproj/`, `Apps/BoardGames/PurchaseTests/` | All |
| `PlayTogether.xcworkspace/`, `ci_scripts/`, `scripts/` | All |
| `Apps/BoardGames/` | swift, xctestplan, plist or yml extension |
| `Games/Board/`, `Packages/BoardKit/`, `Packages/PlayTogetherAccess/`, `Packages/PlayTogetherUI/`, `Packages/PlayTogetherKit/` | swift extension |

Changes confined to the other apps, websites, QA or existing READMEs skip
both workflows. Shared package changes can trigger Board Games alone.
When adding inputs such as package resources, update both Cloud filters and
`QA/check_cloud_routes.py` together. Run its `--self-test` and
[check the diff](#check-one-change). The script predicts routing locally.
Always check Cloud and TestFlight separately for actual outcomes.

## Manual starts

These are the historical integration settings before Board Games automation.

On 2026-12-20 we checked all five workflows in App Store Connect. Removed
only Branch Changes from Mahjong's [Main - TestFlight](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/b044aea4-4670-416f-b972-81691677ee07/workflows/397B55B3-0420-4906-9878-379D7C3D016C).
After saving and reloading, the workflow was active with only a manual start
on main. Its archive and both tester actions matched the previous settings.
The other four workflows already had only manual starts. No builds were
started for this configuration change.

After #76 merged, we switched **Mahjong - CI** and **BoardGames - TestFlight**
from `codex/play-together` to `main`. Reopening both workflows confirmed
the manual branch, test and archive actions and tester settings. The branch
pickers had listed the post-rename #76 branch even though the repository
label still showed the old name.

| Product | Workflow | Start | Distribution when started |
| --- | --- | --- | --- |
| Mahjong | Main - TestFlight | Manual on main | Internal and external groups |
| Mahjong | Crash Fix - Internal TestFlight | Manual on codex/mahjong-testflight-crash | Internal group |
| Mahjong | Mahjong - CI | Manual on main | None |
| Board Games | BoardGames - CI | Manual branch | None |
| Board Games | BoardGames - TestFlight | Manual on main | Internal group |

**Mahjong project path at merge.** Keep the root project selected while
`main` still contains it. Once the move lands, point **Mahjong - CI** and
**Main - TestFlight** at `Apps/Mahjong/FuzhouMahjong.xcodeproj` before
starting either workflow. Retain the product, history, schemes, build
counter and tester groups. Leave the crash workflow on the root project
in its own branch and both Board Games workflows on `PlayTogether.xcworkspace`.
Verify the new revision with manual CI only. TestFlight requires an
explicit release decision.

Keep Card Games manual when configured. For #73 we ran BoardGames - CI on the
final revision and tested Card Games locally. Mahjong run 85 covered the
same Mahjong build and test inputs at `c663808`. A release workflow can distribute even
when started manually. Keep Mahjong at 1.6.0. After integration verify that
neither pushes nor PRs started a build. Check TestFlight separately. Vercel
continues to use its own automatic Git deployments.

## Previous Mahjong push filter on December 20, 2026

Changed only the file condition for the existing **Main - TestFlight**
push to `main`. After saving, reopened the workflow and checked all 17 rules.
The previous rule would skip a push only when **every** change matched the list.

- Excluded root directories are `website/`, `Sites/BoardGames/`,
  `Apps/BoardGames/`, `Games/Board/`, `Packages/BoardKit/`,
  `Packages/PlayTogetherUI/`, `Apps/CardGames/`, `Games/Card/`,
  `Packages/CardKit/`, `QA/`, `Artwork/`, `AppStore/`, `TestFlight/`,
  `docs/` and `Docs/`.
- Excluded names anywhere are files with extension `md` and filename
  `.gitignore`. A mixed push with a Mahjong dependency still starts a build.
- Manual starts, automatic cancellation, project, scheme, archive and both
  distribution actions are unchanged. Crash recovery remains independent.
  No push to main was made to exercise the exclusions.

The mixed changes in [PR 73](https://github.com/Jenny-Media/PlayTogether/pull/73)
would have passed this former filter and triggered an archive. Removing the
push condition superseded the filter before integration.

### Mahjong integration check

On December 20 we added a separate **Mahjong - CI** workflow. Its only
start condition at integration was a manual start on `codex/play-together`.
It used the root `FuzhouMahjong.xcodeproj`, with one required iOS Test action using
`FuzhouMahjongCI`, no Archive and no post-actions. The two distribution
workflows keep their existing manual triggers and tester groups.

[Cloud run 85](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/b044aea4-4670-416f-b972-81691677ee07/builds/90772477-c771-4dc2-995f-61ca83febaaa/summary)
at [c663808](https://github.com/Jenny-Media/PlayTogether/commit/c6638088c3672cc2b7c6d528fc34c143ef50fdb3)
succeeded. Apple's 34 suite totals matched the 301 individual passed tests.
The two warnings concerned an actor-isolated geometry method in
`App/DiscardFlight.swift:71` and a captured variable in
`Tests/FuzhouNearbyTests/NearbyLoopbackTests.swift:942`. Both source locations
and the trial-expiry test body matched `2c20e23`. No UI files changed.

Afterward the [Mahjong upload history](https://appstoreconnect.apple.com/apps/6836200456/testflight)
still ended with failed upload 84 and completed upload 82. Run 85 consumed
a Cloud number only.

## Board Games on December 20, 2026

Xcode linked `BoardGames` to the existing `media.jenny.BoardGames`
App Store Connect record in `PlayTogether.xcworkspace`. The checked-in
Board Games Cloud manifest is independent of the Mahjong manifest.
XcodeGen preserved it in a clean regeneration. Set the next Cloud number
to 2 because build 1 was already uploaded from a locally signed archive.

| Workflow | Trigger | Actions | Distribution |
| --- | --- | --- | --- |
| BoardGames - CI | Manual branch | Build `BoardGames` for iOS and run required `BoardGamesCI` tests | None |
| BoardGames - TestFlight | Manual on `main` | Required `BoardGamesCI` tests and `BoardGames` archive prepared for App Store Connect | Internal Testers only |

[Build 2](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/6f4cf594-4aff-4a55-8b35-9fec7bc9b0f1/builds/5693b1c5-bbb8-4629-9a32-cce0b077ba92/summary)
passed both actions at `f77ec69`.
[Build 3](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/6f4cf594-4aff-4a55-8b35-9fec7bc9b0f1/builds/82de3d16-e918-46cf-81fa-bd6cb1691962/action/d7533a14-dbe3-4cef-a342-cb1967187a7b)
passed at `25ca06f` with the checked-in Cloud manifest. Both runs passed
182/182 tests.
[Build 4](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/6f4cf594-4aff-4a55-8b35-9fec7bc9b0f1/builds/55fbbe47-7064-44e8-b026-54458778208a/summary)
passed both iOS actions at `851c4fc` before the merge and repository rename.
The TestFlight workflow has not been run. Its post-action
can distribute a new build. Keep external testing manual. Review the
default manual branch before the next run.

## Original service on December 20, 2026

Before the filter change, inspection of [Mahjong](https://appstoreconnect.apple.com/apps/6836200456/distribution/info)
confirmed `media.jenny.FuzhouMahjong`, version 1.6.0 ready for distribution.
At that point the Cloud product had two enabled workflows. Both used Jenny-Media/FuzhouMahjong,
the root `FuzhouMahjong.xcodeproj` and the `FuzhouMahjong` scheme. Latest Release
showed Xcode 27.3 (27C47) with clean builds. The next Cloud build number was
**85** at inspection. The committed build number 76 is independent of that
counter. Recheck before any authorized configuration or build.

| Workflow | Starts | Actions | TestFlight post-actions |
| --- | --- | --- | --- |
| Main - TestFlight | Manual on `main` and every change to `main`, auto-cancel enabled, any file | iOS archive for App Store Connect, no test action | Internal Testers and External Testers |
| Crash Fix - Internal TestFlight | Manual on `codex/mahjong-testflight-crash` | iOS archive prepared for internal testing only, no test action | Internal Testers |

Neither workflow had PR or tag triggers. The internal group's Build Distribution
setting was “Manual for Xcode Builds”. The visible Cloud products included
FuzhouMahjong and had no Board Games or Card Games entry. Group identifiers,
membership and authenticated run links are kept in the private QA record.
These observations describe the baseline before configuration.

### Actual runs before migration

| Cloud build | Source and start | Observation |
| --- | --- | --- |
| 82 | [60ae034](https://github.com/Jenny-Media/PlayTogether/commit/60ae034b1a56514067a35a7b0666792eb46e5892) · manual | Archive and both tester actions succeeded. TestFlight showed Complete and Testing for 1.6.0 (82) with both groups. |
| 83 | [60ae034..4512e4d](https://github.com/Jenny-Media/PlayTogether/pull/50) · push | All 174 changed paths were under `website/`. The upload failed and both tester actions were skipped. |
| 84 | [4512e4d..2c20e23](https://github.com/Jenny-Media/PlayTogether/pull/51) · push | Only one website file changed. The archive command and export succeeded. Final preparation failed and neither tester action ran. |

The [TestFlight uploads](https://appstoreconnect.apple.com/apps/6836200456/testflight)
reported errors 90186 and 90062 for both 83 and 84. Apple had closed
version 1.6.0 to new submissions. A future Mahjong upload needs an approved
higher marketing version. Increasing the build counter alone would fail.
The local predictor selected no products for either website push. These
two actual runs motivated the new exclusions.

## Historical automation proposal

The following hypothetical PR and push workflows apply only in the
`--simulate-automation` rehearsal. See [current triggers](#board-games-automation).
The last column lists local test and archive schemes.

| Product | PR | Push | Test / archive schemes |
| --- | --- | --- | --- |
| Mahjong | Mahjong - PR | Mahjong - TestFlight | `FuzhouMahjongCI` / `FuzhouMahjong` |
| BoardGames | BoardGames - PR | BoardGames - TestFlight | `BoardGamesCI` / `BoardGames` |
| CardGames | CardGames - PR | CardGames - TestFlight | `CardGamesCI` / `CardGames` |

Use the union of consumers for additions, edits, deletions and both sides of
moves. Each affected product appears once per event.

| Inputs | Affected products |
| --- | --- |
| Under `Apps/Mahjong/` (also at root on older branches) — `App/`, `Sources/`, `Tests/`, `PurchaseTests/`, `UITests/`, `Purchases.xctestplan`, `AppInfo.plist`, `Package.swift`, `Package.resolved`, `project.yml`, `FuzhouMahjong.xcodeproj/` | Mahjong |
| `Apps/BoardGames/`, `Games/Board/`, `Packages/BoardKit/` | BoardGames |
| `Apps/CardGames/`, `Games/Card/`, `Packages/CardKit/` | CardGames |
| `Packages/PlayTogetherUI/` | BoardGames, CardGames |
| `Packages/PlayTogetherKit/`, `Packages/PlayTogetherAccess/`, `PlayTogether.xcworkspace/`, shared `ci_scripts/` and `scripts/` | All three |
| `website/`, `Sites/BoardGames/`, Markdown, docs, artwork sources, store and TestFlight notes, local QA | None |

Directory rules include manifests, test plans, projects, shared schemes,
resources and tests. The package in `Apps/Mahjong/` belongs to Mahjong.
Changes to the shared workspace select all three products, even when
adding a single app. Use a separate app-only change to test isolation.
The predictor covers [both Mahjong layouts](RepositoryLayout.md#check-path-conditions-before-a-move)
by default so that old paths in a deletion or rollback still select Mahjong.

## Regenerate the projects

From the repository root, run the following commands. The package reference
uses the app directory name, so the checkout directory can have any name.

```sh
xcodegen generate --spec Apps/Mahjong/project.yml
xcodegen generate --spec Apps/BoardGames/project.yml
xcodegen generate --spec Apps/CardGames/project.yml
```

Compare the generated plists, projects and shared schemes with the tracked
versions. Review the input table when dependencies change or paths move.

## Validate a revision manually

1. Check the product, connected repository, project or workspace, scheme and
   source branch. Use the [workflow actions](https://developer.apple.com/documentation/xcode/xcode-cloud-workflow-reference)
   to confirm the CI workflow has no archive or distribution. Start CI,
   check the exact revision and record the run URL, build number and results.
2. Run the relevant local phone, folded and iPad checks. Pair
   `FuzhouMahjongPurchases` with `Purchases`, `BoardGamesPurchases` with
   `BoardPurchases` and `CardGamesPurchases` with `CardPurchases` for StoreKit.
   Verify private hands, guest recovery and scores before a Card Games beta.
3. For a separately approved release, verify the intended product, version,
   revision and tester groups before starting its release workflow. Check
   processing, [TestFlight distribution](https://developer.apple.com/documentation/xcode/distributing-your-xcode-cloud-builds-through-testflight)
   and actual group access independently.

## Historical predictions for Mahjong and Board Games

These results predate the Card Games dependency. “Both” refers only to
Mahjong and Board Games. The current matrix also selects Card Games for
the shared package and mixed ranges below.

Each row used the Git changes between two local commits. The earlier commit
is an ancestor of the later one, so the PR and push comparisons include the
same paths. Both events were modeled with the two-product script. Every PR
selected zero uploads. Each main push selected one upload per affected product.

| Input | Revision range | Changed paths | PR workflows | Main workflows | Live evidence |
| --- | --- | ---: | --- | --- | --- |
| Mahjong | `2c20e23..da51277` | 8 | Mahjong - PR | Mahjong - TestFlight | Pending |
| Board Games | `74f49a9..24aef60` | 22 | BoardGames - PR | BoardGames - TestFlight | Pending |
| PlayTogetherKit | `13144ac..dea477d` | 4 | Both PRs | Both TestFlight workflows | Pending |
| Mixed | `2c20e23..f86e6e6` | 118 | Both PRs | Both TestFlight workflows | Pending |
| Website | `4512e4d..138c177` | 1 | None | None | Pending |

## Historical simulation for three products

All nine local routing tests passed. In the following 14 predictions the PR
case selected the named products' PR workflows and zero uploads. The main
case selected each listed product's TestFlight workflow and one upload
per selected product. The shared UI row isolates just that directory from
the commit. All other rows use the entire diff without rename detection.

| Input | Local range | Files | Predicted products for both events |
| --- | --- | ---: | --- |
| Mahjong | `2c20e23..da51277` | 8 | Mahjong |
| Board Games | `49bc717..7c12831` | 6 | Board Games |
| Card Games | `7c12831..473dbae` | 49 | Card Games |
| Shared networking | `13144ac..dea477d` | 4 | All three |
| Shared UI | `61863ed^..61863ed -- Packages/PlayTogetherUI` | 5 | Board Games and Card Games |
| Mixed | `2c20e23..473dbae` | 218 | All three |
| Website | `4512e4d..138c177` | 1 | None |

These historical predictions describe the former proposal. For a live PR
or push, record the time window and check for unintended starts across the
configured products. Record any deliberate manual runs separately.

## Check one change

From the repository root, use exact file names or pipe a NUL-delimited diff.
Disable Git rename detection to keep both the removed and added paths. For a
PR use the merge base with its target. For a push use the previous and new
branch tips, including every commit in that push.

```sh
QA/check_cloud_routes.py --event pr Apps/CardGames/project.yml Games/Card/BigTwo/Package.swift
QA/check_cloud_routes.py --event push Packages/PlayTogetherKit/Package.swift
git diff --no-renames --name-only -z origin/main...HEAD | QA/check_cloud_routes.py --event pr --stdin0
git diff --no-renames --name-only -z "$BEFORE" "$AFTER" | QA/check_cloud_routes.py --event push --stdin0
```

`--branch` defaults to `main` and names the PR base or pushed branch.
Use `affected_products` to select manual tests. `expected` lists automatic
starts and uploads on success. `mahjong_main_trigger` stays false under the
current `board-internal` policy.
Exit 2 means invalid input or an unmapped path that needs review.

## Record actual results

Keep the event, exact commit range, product, run URLs, test outcomes and
TestFlight build identifiers together. For no-run cases, record the checked
products and observation window. Leave `observed` null until the evidence is
available. To compare a completed event, supply `--observed results.json` with
every started workflow and every uploaded product for that event.
A verified push with no automatic runs would have this file.

```json
{"workflows":[],"testflight":[]}
```

Exit 1 means the observed
lists differ, including missing, extra or duplicate runs or uploads. Exit 0
without observations is a prediction only. Verify test outcomes, internal
group access and build availability separately.
