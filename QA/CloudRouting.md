# Xcode Cloud routing preflight

Run `QA/check_cloud_routes.py --self-test` with Python 3. The script predicts
which workflows should run. It makes no network requests, builds or uploads.
The six-workflow matrix is a proposal. The `mahjong_main_trigger` flag
independently models the saved Mahjong filter, including unknown inputs.

## Saved Mahjong configuration on December 20, 2026

Changed only the file condition for the existing **Main - TestFlight**
push to `main`. After saving, reopened the workflow and checked all 17 rules.
Apple skips the push only if **every** change matches the list.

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

**Integration warning.** [Draft PR 73](https://github.com/Jenny-Media/FuzhouMahjong/pull/73)
includes shared changes. Its merge would still trigger the existing release
workflow. Agree on the Mahjong release plan before merging. Apple has closed
1.6.0 to new uploads.

### Mahjong integration check

On December 20 we added a separate **Mahjong - CI** workflow. Its only
start condition is a manual branch start on `codex/play-together`. It uses
the root `FuzhouMahjong.xcodeproj`, with one required iOS Test action using
`FuzhouMahjongCI`, no Archive and no post-actions. The two distribution
workflows keep their existing manual triggers and tester groups.

[Cloud run 85](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/b044aea4-4670-416f-b972-81691677ee07/builds/90772477-c771-4dc2-995f-61ca83febaaa/summary)
at [c663808](https://github.com/Jenny-Media/FuzhouMahjong/commit/c6638088c3672cc2b7c6d528fc34c143ef50fdb3)
succeeded. Apple's 34 suite totals matched the 301 individual passed tests.
The two warnings concerned an actor-isolated geometry method in
`App/DiscardFlight.swift:71` and a captured variable in
`Tests/FuzhouNearbyTests/NearbyLoopbackTests.swift:942`. Both source locations
and the trial-expiry test body matched `2c20e23`. No UI files changed.

Afterward the [Mahjong upload history](https://appstoreconnect.apple.com/apps/6836200456/testflight)
still ended with failed upload 84 and completed upload 82. Run 85 consumed
a Cloud number only. The main push condition still needs observation on a
future authorized change consisting entirely of excluded paths.

## Board Games on December 20, 2026

Xcode linked `BoardGames` to the existing `media.jenny.BoardGames`
App Store Connect record in `PlayTogether.xcworkspace`. The checked-in
Board Games Cloud manifest is independent of the root Mahjong manifest.
XcodeGen preserved it in a clean regeneration. Set the next Cloud number
to 2 because build 1 was already uploaded from a locally signed archive.

| Workflow | Trigger | Actions | Distribution |
| --- | --- | --- | --- |
| BoardGames - CI | Manual branch | Build `BoardGames` for iOS and run required `BoardGamesCI` tests | None |
| BoardGames - TestFlight | Manual on `codex/play-together` | Required `BoardGamesCI` tests and `BoardGames` archive prepared for App Store Connect | Internal Testers only |

[Build 2](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/6f4cf594-4aff-4a55-8b35-9fec7bc9b0f1/builds/5693b1c5-bbb8-4629-9a32-cce0b077ba92/summary)
passed both actions at `f77ec69`.
[Build 3](https://appstoreconnect.apple.com/teams/69a6de81-5b05-47e3-e053-5b8c7c11a4d1/xcode-cloud/products/6f4cf594-4aff-4a55-8b35-9fec7bc9b0f1/builds/82de3d16-e918-46cf-81fa-bd6cb1691962/action/d7533a14-dbe3-4cef-a342-cb1967187a7b)
passed at `25ca06f` with the checked-in Cloud manifest. Both runs passed
182/182 tests. The TestFlight workflow has not been run. Its post-action
can distribute a new build. Keep external testing manual. Revisit the
release branch and PR triggers when the workspace is integrated into main.

## Existing service on December 20, 2026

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
| 82 | [60ae034](https://github.com/Jenny-Media/FuzhouMahjong/commit/60ae034b1a56514067a35a7b0666792eb46e5892) · manual | Archive and both tester actions succeeded. TestFlight showed Complete and Testing for 1.6.0 (82) with both groups. |
| 83 | [60ae034..4512e4d](https://github.com/Jenny-Media/FuzhouMahjong/pull/50) · push | All 174 changed paths were under `website/`. The upload failed and both tester actions were skipped. |
| 84 | [4512e4d..2c20e23](https://github.com/Jenny-Media/FuzhouMahjong/pull/51) · push | Only one website file changed. The archive command and export succeeded. Final preparation failed and neither tester action ran. |

The [TestFlight uploads](https://appstoreconnect.apple.com/apps/6836200456/testflight)
reported errors 90186 and 90062 for both 83 and 84. Apple had closed
version 1.6.0 to new submissions. A future Mahjong upload needs an approved
higher marketing version. Increasing the build counter alone would fail.
The local predictor selected no products for either website push. These
two actual runs motivated the new exclusions.

**Before merging**, agree on the new distribution policy with the owner.
Preserve the existing product, build history, tester memberships and manual
recovery workflow. Avoid overlapping main triggers. Stage PR checks and
file filters first, and validate them on the intended branch. The proposed
automatic distribution is internal only. Moving external distribution to
a separate manual action needs explicit approval. Keep the current release
version until a new Mahjong version has been chosen.

## Expected workflows

For each affected product, a PR **targeting main** should build and test with
no distribution. A **push to main** should test and, on success, archive and
upload that product to TestFlight. Other branches select neither workflow.
These are proposed Cloud names. The last column names the local Xcode schemes.

| Product | PR | Push | Test / archive schemes |
| --- | --- | --- | --- |
| Mahjong | Mahjong - PR | Mahjong - TestFlight | `FuzhouMahjongCI` / `FuzhouMahjong` |
| BoardGames | BoardGames - PR | BoardGames - TestFlight | `BoardGamesCI` / `BoardGames` |
| CardGames | CardGames - PR | CardGames - TestFlight | `CardGamesCI` / `CardGames` |

Use the union of consumers for additions, edits, deletions and both sides of
moves. Each product runs once per event.

| Inputs | Affected products |
| --- | --- |
| Root `App/`, `Sources/`, `Tests/`, `PurchaseTests/`, `UITests/`, `Purchases.xctestplan`, `AppInfo.plist`, `Package.swift`, `Package.resolved`, `project.yml`, `FuzhouMahjong.xcodeproj/` | Mahjong |
| `Apps/BoardGames/`, `Games/Board/`, `Packages/BoardKit/` | BoardGames |
| `Apps/CardGames/`, `Games/Card/`, `Packages/CardKit/` | CardGames |
| `Packages/PlayTogetherUI/` | BoardGames, CardGames |
| `Packages/PlayTogetherKit/`, `Packages/PlayTogetherAccess/`, `PlayTogether.xcworkspace/`, shared `ci_scripts/` and `scripts/` | All three |
| `website/`, `Sites/BoardGames/`, Markdown, docs, artwork sources, store and TestFlight notes, local QA | None |

Directory rules include manifests, test plans, projects, shared schemes,
resources and tests. The root Swift package is a Mahjong dependency.
Changes to the shared workspace select all three products, even when
adding a single app. Use a separate app-only change to test isolation.
For the [proposed future path overlap](RepositoryLayout.md#check-path-conditions-before-a-move),
opt in to `--mahjong-transition` on the local predictor. Leave the default
matrix in place for today's repository.

For reproducible generation use a clean checkout named `FuzhouMahjong`.
Run `xcodegen generate` in the root, then repeat with
`--spec Apps/BoardGames/project.yml` and `--spec Apps/CardGames/project.yml`.
Compare the generated plists, projects and shared schemes with the tracked
versions. Review the input table when dependencies change or paths move.

## Set up and rehearse each product

1. Before editing, read the existing Mahjong product in App Store Connect.
   Record its repository, project, team, bundle ID, workflow actions, shared
   schemes, start conditions, next build number and tester groups. Preserve
   existing access and build history. The version in Git cannot establish the
   next Cloud build number. Confirm the new product and its own group with the
   owner before creating records or enabling distribution.
2. For each product use the shared workspace and its row above. Set
   [start conditions](https://developer.apple.com/documentation/xcode/configuring-start-conditions/)
   using the input table before enabling automatic runs. Test each scheme
   against the exact revision. For PRs check the package suites and app tests,
   with no distribution post-action. Confirm the merge policy permits
   unrelated checks to be skipped. Verify with a single-app PR.
3. For main, repeat the PR suites and add the extended phone, folded and iPad
   coverage. Use `FuzhouMahjongPurchases` with `Purchases` for Mahjong and
   the `BoardGames` and `CardGames` schemes with their matching plans for
   gameplay. Pair `BoardGamesPurchases` with `BoardPurchases` and
   `CardGamesPurchases` with `CardPurchases` for isolated StoreKit checks.
   Before a Card Games archive verify CardKit, Big Two rules, private hands,
   guest recovery and purchase tests on the same revision. A failed test
   must stop distribution. Use the regular release scheme for the archive
   and select TestFlight and App Store preparation. Keep each distribution
   post-action scoped to the approved internal group for that product.
4. To rehearse an authorized run, open the product's Xcode Cloud workflows,
   choose the named workflow and **Start Build**, pick the source branch,
   and check the resulting revision. Review the
   [workflow actions](https://developer.apple.com/documentation/xcode/xcode-cloud-workflow-reference)
   first. A manual run can distribute a build and does not prove automatic
   filtering. Record its URL, source SHA, test counts and build number.
5. Check the matching app's build in App Store Connect for processing errors,
   then confirm [TestFlight distribution](https://developer.apple.com/documentation/xcode/distributing-your-xcode-cloud-builds-through-testflight)
   and availability to the designated internal group. Verify PR runs have
   no upload. Keep external testing, App Review and release manual.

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

## Verification for three products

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

Rehearse isolated Mahjong, Board Games and Card Games changes, shared
networking, shared UI, mixed changes and website-only changes. For each
PR and main push record the source SHA, expected and observed workflow
names, run links and branch protection results. On main also match the
archive revision, bundle ID, build number and internal tester group for
each upload. For a Card Games-only change check that neither of the other
apps has a new run or build in the observation window. Live evidence for
all six workflows remains pending.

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
All three products are included in `expected`. The `future_additions` field
remains empty for compatibility. Exit 2 means invalid input or an unmapped
path that needs review.

## Record actual results

Keep the event, exact commit range, product, run URLs, test outcomes and
TestFlight build identifiers together. For no-run cases, record the checked
products and observation window. Leave `observed` null until the evidence is
available. To compare a completed event, supply `--observed results.json` with
every started workflow and every uploaded product for that event.
A hypothetical Card Games-only main push would have this file.

```json
{"workflows":["CardGames - TestFlight"],"testflight":["CardGames"]}
```

Use two empty lists for a confirmed no-run case. Exit 1 means the observed
lists differ, including missing, extra or duplicate runs or uploads. Exit 0
without observations is a prediction only. Verify test outcomes, internal
group access and build availability separately.
