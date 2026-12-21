# 同桌棋院 1.0.0 release checklist

The first milestone is a signed build available to both TestFlight groups with
working sandbox purchases. Keep evidence with each item, including build
number and Git revision. Keep personal addresses, invite links and signing
material out of this file. Check a box only after verifying the outcome.
See [project milestone](PlayTogetherMilestone.md), [routing](CloudRouting.md),
[store copy](BoardGamesStoreDraft.md) and [device checks](PhysicalAcceptance.md).

## Current checkpoint · 2026-12-21

[PR 78](https://github.com/Jenny-Media/PlayTogether/pull/78) merged at
`ffa2a8d`. The local [six-game candidate](PlayTogetherMilestone.md#board-games--six-game-candidate)
includes Go and three practice levels for every game. Its checks and remaining
device work are listed below. Build 1 predates these changes.

## Earlier checkpoint · 2026-12-20

[PR 73](https://github.com/Jenny-Media/PlayTogether/pull/73) merged at
`f99eb92` before the repository rename. All five Xcode Cloud workflows
were set to manual starts before integration. Keep Mahjong
at 1.6.0, which Apple has closed to uploads. No Mahjong or Card Games
distribution is part of this release. Follow [TestFlight](https://appstoreconnect.apple.com/apps/6849987616/testflight)
for 1.0.0 (1). The internal tester installed the build and confirmed
the trial, lifetime purchase, restore and offline hosting on iPhone.
The last recorded external beta status was Waiting for Review.

## Integration checklist for #73

1. **Prepare the draft**
   - [x] Verify [manual starts](CloudRouting.md#manual-starts) on all five
     workflows. Keep Mahjong 1.6.0, the existing tester groups and the crash
     recovery branch. Leave website deployments automatic.
   - [x] Fix completed Board Games names in f2d1cd8. Both local BoardGamesCI
     runs passed 184/184 tests on iOS 27.3 (iPhone 17e and iPad Pro 13-inch).
     The new GroupSetupTests cover all five titles, guest departure, recovered
     results, duplicate names, rotated seats and the next opponent. The Duo
     launcher detected an active app and left it alone.
   - [x] Board Games and Card Games now check for a seat matching both the room
     and host key before allowing a switch to a returning-only table. Neither
     previewing nor trying to join that table creates a seat. Missing or unreadable
     history keeps the current game open. The host can still reject a stale seat.
2. **Validate and integrate**
   - [x] BoardGamesCI passed 185/185 tests and CardGamesCI passed 80/80 on
     each of iPhone 17e and iPad Pro 13-inch (iOS 27.3). The Big Two loopback
     test covered a rejected stale token and recovery of the same seat and hand.
   - [x] The Mahjong UI input check and mixed-version join, deal, disconnect
     and recovery passed in both host directions against 2c20e23. Reuse
     [Cloud run 85](CloudRouting.md#mahjong-integration-check) while Mahjong
     build and test inputs match c663808.
   - [x] [Board Games CI 4](CloudRouting.md#board-games-on-december-20-2026)
     passed both actions at `851c4fc`. The merge tree matches the tested tree.
     GitHub reported both Vercel checks and no Apple checks on the merge.
   - [x] After the rename, Cloud history still ended at Mahjong 85 and
     Board Games 4. No new TestFlight uploads appeared. After #76 merged,
     Mahjong - CI and BoardGames - TestFlight were saved and verified as
     manual on main. The recovery branch and tester groups stayed in place.
3. **Rename, then move** (see [migration checks](RepositoryLayout.md))
   - [x] Rename to Jenny-Media/PlayTogether. Verify the new origin, clean
     generation, nine shared schemes, both Vercel connections and live sites.
   - [x] Both Xcode Cloud products listed the new #76 branch after the rename.
     Vercel processed the merge for both websites. See [routing](RepositoryLayout.md#verify-vercel-at-both-steps).
   - [x] Prepare the separate move to `Apps/Mahjong/` with both website roots intact.
   - [ ] After merging the move, update the two [main-branch project paths](CloudRouting.md#manual-starts).
     Verify manual CI, tester access, both websites and a real-device upgrade.
     Confirm each site's automatic publishing on its next approved content change.
4. **Resume Board Games beta work**
   - [ ] Prepare a new Board Games build after the fixes. Check both private
     groups, physical play and listing requirements in sections 4 and 5.
     Public submission requires a separate decision.

**Separate Mahjong follow-ups.** Track [invitation switching in #74](https://github.com/Jenny-Media/PlayTogether/issues/74)
and [settlement names in #75](https://github.com/Jenny-Media/PlayTogether/issues/75).
Local probes against both main 2c20e23 and
PR f4f8b5a reproduced two existing behaviors. In a loopback test a host
confirmed a switch to another started table, closed the first game and
received roomFullOrStarted. Mahjong's invitation metadata lacks seat
availability. Check admission before closing the old game. In a settlement
test, explicitly releasing a guest removed their name when 结算后公开手牌
was off. The scorecard then falls back to a computer label. When enabled,
the name survived. Preserve settlement names independently of hand disclosure
in a future Mahjong fix. No Mahjong app changes in this step.

**Chinese Checkers.** The [move and draw rules](../Games/Board/Star/README.md#changing-a-move)
cover undo by mode and automatic draws. Nearby Chinese Checkers has no
takeback or draw requests.

**Deferred.** Add the Card Games privacy manifest before distributing that app.

## 1. Keep the three products independent

- [x] Confirm one repository. On 2026-12-20 GitHub main was 2c20e23. Local
  codex/play-together at c7b88fc included 40 commits, including shared
  libraries and Mahjong project changes. Mahjong was then at the root.
  Its folder move and Card Games distribution are separate tasks.
- [x] On 2026-12-20 confirmed the original Mahjong main workflow watched
  every file and distributed to both groups. The crash recovery workflow
  remains separate. Current release is 1.6.0. No Mahjong archive or
  distribution workflow was started for this milestone.
- [x] Saved and reloaded 17 file exclusions on the existing Mahjong main
  workflow. Preserved manual recovery, history, tester access and distribution.
  Former website-only builds 83 and 84 failed on the closed 1.6.0 version.
- [x] Nine local routing tests passed, including single-app, shared, mixed
  and website-only paths. The Mahjong UI guard matched the main baseline.
  A second reviewer checked 25 retained screenshot pairs and found no
  visible Mahjong UI differences. Shared moves and recovery need playtesting.
- [x] Validated the full integration on [Mahjong CI 85](CloudRouting.md#mahjong-integration-check).
  The manual run at c663808 passed 301 tests across 34 suites. It had
  only a test action. After completion, the newest Mahjong upload was
  still 84 and the latest successful upload was 82.
- [x] Superseded the earlier 17 exclusions by removing Branch Changes.
  Reloaded Main - TestFlight and verified only Manual Start on main remains.
- [x] Pushed the full Play Together branch and opened draft PR 73.
- [x] Reviewed and merged PR 73 after the [integration checks](#integration-checklist-for-73).
  Confirmed that the tree on main matched the tested revision.

## 2. Create this app and its purchases

- [x] Registered the explicit ID `media.jenny.BoardGames` with In-App Purchase
  for Jenny Media LLC on 2026-12-20. Verified the Apple Developer entry.
- [x] Verified a signed iPhone/iPad archive. App Store export uses the explicit
  Board Games distribution profile and disables debugging.
- [x] Created [同桌棋院 6849987616](https://appstoreconnect.apple.com/apps/6849987616/distribution/ios/version/inflight),
  Simplified Chinese primary, limited access, SKU matching the bundle ID.
  Saved 1.0.0 and verified manual release. Localize as Board Games · Play Together.
- [x] Set the app free. App and both purchases cover 174 of 175 current
  storefronts excluding China mainland. Recheck when new storefronts open.
- [x] Saved two non-consumables with US base prices and Apple equivalents,
  each with five localizations and status Prepare for Submission.
  [14-day Trial](https://appstoreconnect.apple.com/apps/6849987616/distribution/iaps/6849988656)
  (`media.jenny.BoardGames.trial14`) is free with no renewal.
  [Lifetime](https://appstoreconnect.apple.com/apps/6849987616/distribution/iaps/6849988146)
  (`media.jenny.BoardGames.lifetime`) is USD 4.99.
- [x] Apple showed both Free Apps and Paid Apps agreements active for
  Jenny Media LLC through January 24, 2027. Recheck before public submission.
- [x] Saved a private review screenshot and separate review notes for each
  purchase. After reloading both drafts, verified the screenshot and text.
  The unedited iPhone 17e simulator capture from betaUI01 shows the trial
  and lifetime offers together. Both products remain in Prepare for Submission.
- [x] Matched the US fixture to USD 4.99. On 2026-12-20 iPhone 17e
  boardplay-phone-boards-betaCI01 passed 182 tests. The separate
  boards-betaPay01 passed all four local StoreKit tests including exact price,
  restoring an expired trial, refund handling and free guest reconnection.
- [ ] Verify in the Apple sandbox that joining,
  rejoining and pass-and-play stay free, two new computer games per day,
  trial or lifetime for hosting and unlimited practice.
- [x] Configured [independent workflows](CloudRouting.md#board-games-on-december-20-2026).
  Cloud builds 2 at f77ec69 and 3 at 25ca06f each passed the device build
  and 182/182 BoardGamesCI tests without distribution. The second run
  included the Xcode Cloud manifest. BoardGames - TestFlight is a manual archive
  for the internal group only. Verify its first run at the next approved beta.

## 3. Website and privacy (in parallel with Apple setup)

- [x] Built 16 pages with localized iPhone captures and five illustrated
  guides in Simplified and Traditional Chinese, English and Spanish.
  Owner confirmed board@jenny.media for support and TestFlight.
- [x] Deployed a separate Vercel project from 65b7763 at
  [board.jenny.media](https://board.jenny.media/). Verified DNS and HTTPS.
  All 16 pages and 13 assets matched the local build, with 516 local
  link and asset checks. The Mahjong site is unchanged.
- [x] Checked the production site at phone, tablet and desktop widths
  across all four languages. Verified language switching, restore FAQ,
  rules and support contact. No horizontal overflow after loading.
- [x] Opened a separate draft PR for the Games & play entry with translated images,
  product and rules links. 408 site tests and both Chromium and WebKit
  browser checks passed. The directory change remains unmerged.
  Revisit publication and the App Store link at launch.
- [x] Added the app-only UserDefaults declaration (CA92.1) and localized
  help and privacy links. Eight URL variations covered in the app tests.
- [x] Checked local preferences, practice history, Keychain, nearby room
  traffic, seat records, camera scanning and StoreKit against the policy.
  Verified release manifest and localized links. Recheck public App Privacy
  answers against the final build.

## 4. TestFlight milestone

- [x] Created both groups. Matched the existing Mahjong rosters (one
  tester each). Internal Xcode builds distribute automatically. Configured
  the Cloud archive's internal group post-action. No public invitation link.
- [x] Saved beta information and What to Test in five locales. Supplied
  feedback, marketing and privacy URLs and the private review contact.
- [x] Build 1 at f97856b was archived with Xcode 27.2 (27B52) and processed
  on 2026-12-20. The release includes PrivacyInfo.xcprivacy and the production
  URL scheme, with no local StoreKit catalog or QA suffix. The betaUI01 runs
  passed 20 iPhone 17e cases, one iPad Pro 13-inch and one iPhone Duo case.
- [x] Answered export compliance for build 1. The app uses Apple CryptoKit
  and Security only. The internal tester installed 1.0.0 (1).
- [x] On December 20 the owner confirmed that the free trial, lifetime unlock,
  restore and offline hosting worked on iPhone in TestFlight 1.0.0 (1).
  This is device feedback, separate from the four local StoreKit tests.
- [ ] Finish the remaining [sandbox checks](PhysicalAcceptance.md#board-games-testflight-100-1)
  including cancellation, guest access, allowance and expiry.
- [x] Added build 1 to External Testers and submitted for TestFlight Beta
  App Review with automatic notification. Observed Waiting for Review.
- [ ] Check approval and external tester access. Record the private invitation
  and installation separately. The public app remains unsubmitted.

## 5. Playtest and prepare the listing

### Six-game build

- [ ] Refresh all five App Store localizations and screenshot sets for the six-board home screen. Include Go scoring and practice difficulty.
- [ ] Verify Easy, Medium and Hard separately in all six games. Check a saved practice game, a level change during play and a host-controlled computer seat in Chinese Checkers.
- [ ] On two devices, try 9×9, 13×13 and 19×19 Go. Capture, undo by agreement, reconnect during scoring, edit a proposal, resume, accept and swap colors. Test switching with a guest on the previous build.
- [ ] Check the 19×19 magnifier, VoiceOver and score controls on a small iPhone and an iPad. Confirm fast practice replies on older devices and check the shared two-game allowance.
- [ ] Run the new build through internal and external TestFlight. The earlier purchase and offline hosting results apply to build 1 only.

### Release acceptance

- [ ] Run [physical checks](PhysicalAcceptance.md) on at least two devices.
  Complete all six games, check offline discovery, QR and code, permissions,
  disconnects, recovery, rematch, undo timing, hidden Junqi ranks and
  four- and six-player Chinese Checkers. Check drag input, difficulty,
  sound, accessibility, languages and iPad. Triage feedback and retest fixes.
- [ ] Capture and inspect 56 images (7 scenes × 4 languages × iPhone/iPad).
  Use the same Spanish images for Spain and Mexico. Confirm the final order
  covers game selection, Gomoku, Go, Xiangqi, Chinese Checkers, Junqi and Chess.
- [ ] Finish en-US, zh-Hans, zh-Hant, es-ES and es-MX listings, keywords,
  category, URLs, age rating, app privacy, export answers, rights and review
  instructions. Check regional eligibility and product availability again.

## 6. Public release, after beta acceptance

- [ ] Independently review the release candidate, fix blockers, verify the
  exact tested build and all five localizations. Attach both first purchases
  to the same version submission. Set manual release.
- [ ] Obtain the owner's go-ahead for public App Review, then track the review.
  Obtain final publication confirmation before releasing and verify public
  product links, availability and price.
