# Xcode Cloud routing preflight

Run `QA/check_cloud_routes.py --self-test` with Python 3. The script predicts
which workflows should run. It makes no network requests, builds or uploads.
Live configuration, starts, distribution and tester availability are unverified.

## Expected workflows

For each affected product, a PR **targeting main** should build and test with
no distribution. A **push to main** should test and, on success, archive and
upload that product to TestFlight. Other branches select neither workflow.
These are proposed Cloud names. The last column names the local Xcode schemes.

| Product | PR | Push | Test / archive schemes |
| --- | --- | --- | --- |
| Mahjong | Mahjong - PR | Mahjong - TestFlight | `FuzhouMahjongCI` / `FuzhouMahjong` |
| BoardGames | BoardGames - PR | BoardGames - TestFlight | `BoardGamesCI` / `BoardGames` |
| CardGames (future) | CardGames - PR | CardGames - TestFlight | Pending |

Use the union of consumers for additions, edits, deletions and both sides of
moves. Each product runs once per event.

| Inputs | Current products | Future additions |
| --- | --- | --- |
| Root `App/`, `Sources/`, `Tests/`, `PurchaseTests/`, `UITests/`, `Purchases.xctestplan`, `AppInfo.plist`, `Package.swift`, `Package.resolved`, `project.yml`, `FuzhouMahjong.xcodeproj/` | Mahjong | — |
| `Apps/BoardGames/`, `Games/Board/` | BoardGames | — |
| `Packages/PlayTogetherKit/`, `PlayTogether.xcworkspace/`, shared `ci_scripts/` and `scripts/` | Mahjong, BoardGames | CardGames |
| `Packages/PlayTogetherAccess/` | Mahjong, BoardGames | CardGames |
| `Packages/PlayTogetherUI/` | BoardGames | CardGames |
| `Packages/BoardKit/` | BoardGames | — |
| `Apps/CardGames/`, `Games/Card/`, `Packages/CardKit/` | — | CardGames |
| Website, Markdown, docs, artwork sources, store and TestFlight notes, local QA | — | — |

Directory rules include manifests, test plans, projects, shared schemes,
resources and tests. The root Swift package is a Mahjong dependency.
Update the consumer lists and tests as dependencies land. Put app-specific
build scripts under their owning app and review new paths before rollout.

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
   `BoardGames` with its matching plan for gameplay. Use
   `BoardGamesPurchases` with `BoardPurchases` for its own StoreKit checks.
   A failed test must stop distribution. Use the regular
   release scheme for the archive and select TestFlight and App Store
   preparation. Keep each internal distribution post-action scoped to the
   approved group for that product.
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

## Local routing evidence

Each row used the Git changes between two local commits. The earlier commit
is an ancestor of the later one, so the PR and push comparisons include the
same paths. Both events were modeled with the script below. Every PR selected
zero uploads. Each main push selected one upload per affected product.

| Input | Revision range | Changed paths | PR workflows | Main workflows | Live evidence |
| --- | --- | ---: | --- | --- | --- |
| Mahjong | `2c20e23..da51277` | 8 | Mahjong - PR | Mahjong - TestFlight | Pending |
| Board Games | `74f49a9..24aef60` | 22 | BoardGames - PR | BoardGames - TestFlight | Pending |
| PlayTogetherKit | `13144ac..dea477d` | 4 | Both PRs | Both TestFlight workflows | Pending |
| Mixed | `2c20e23..f86e6e6` | 118 | Both PRs | Both TestFlight workflows | Pending |
| Website | `4512e4d..138c177` | 1 | None | None | Pending |

For the live matrix, record the actual event SHAs, run links, branch
protection results and tester groups for each case. A local prediction
cannot establish which Cloud workflows started or who received a build.

## Check one change

From the repository root, use exact file names or pipe a NUL-delimited diff.
Disable Git rename detection to keep both the removed and added paths. For a
PR use the merge base with its target. For a push use the previous and new
branch tips, including every commit in that push.

```sh
QA/check_cloud_routes.py --event pr Apps/BoardGames/project.yml Games/Board/Gomoku/Package.swift
git diff --no-renames --name-only -z origin/main...HEAD | QA/check_cloud_routes.py --event pr --stdin0
git diff --no-renames --name-only -z "$BEFORE" "$AFTER" | QA/check_cloud_routes.py --event push --stdin0
```

`--branch` defaults to `main` and names the PR base or pushed branch.
`future_additions` lists only additional workflows after planned dependencies
land. Only `expected` is compared with observations. Exit 2 means invalid
input or an unmapped path that needs review.

## Record actual results

Keep the event, exact commit range, product, run URLs, test outcomes and
TestFlight build identifiers together. For no-run cases, record the checked
products and observation window. Leave `observed` null until the evidence is
available. To compare a completed event, supply `--observed results.json` with
every started workflow and every uploaded product for that event. For example,
a hypothetical Board Games PR with no upload would have this file.

```json
{"workflows":["BoardGames - PR"],"testflight":[]}
```

Use two empty lists for a confirmed no-run case. Exit 1 means the observed
lists differ, including missing, extra or duplicate runs or uploads. Exit 0
without observations is a prediction only. Verify test outcomes, internal
group access and build availability separately.
