# 同桌棋院 1.0.0 release checklist

**The last tester baseline is 1.0.0 (19). This update is pending review.**
The notes below distinguish tester reports from checks on the proposed build.
Keep App Review on hold until explicitly authorized.

Record build numbers, source revisions and the result of each check. Keep contact details,
invitation links and signing material out of this file. Earlier entries are
historical and may describe an older build or a different tester policy.

See the [App Store Connect draft](https://appstoreconnect.apple.com/apps/6849987616/distribution/ios/version/inflight),
[store copy](BoardGamesStoreDraft.md), [device checks](PhysicalAcceptance.md#board-games-room-first)
and [routing](CloudRouting.md).

## Room-first update after build 19

- [x] Build 19 tester feedback covers the existing free limit, reconnect,
  changing players, switching games and rematches. The owner tried purchases
  and Go. Failure handling, scoring and spectator privacy need separate evidence.
- [x] The last screenshot upload replaced Home in 20 galleries. The five
  listings kept the same order for positions 2–9. No new uploads in this PR.
- [x] Prepare five daily computer starts across six games. A practice resume,
  same-device game, guest join, reconnect or spectator never spends a start.
  Keep the 14-day trial and US $4.99 lifetime purchase.
- [x] Prepare updated support, localized website images, listing text and
  review instructions. Keep one recoverable hosted room.
- [ ] Review this PR and check Board Games CI on the final commit.
- [ ] After merge, verify production pages, internal TestFlight processing
  and external distribution to the existing group. Record build and commit.
- [ ] Repeat the device checks below on that build. Include an interrupted
  game with a saved room and a third device watching hidden Junqi.
- [ ] Verify five listing descriptions and reviewer instructions in App Store
  Connect against the approved copy. Review the [nine screenshot placements](BoardGamesStoreDraft.md#screenshot-verification)
  before replacing assets. Verify both purchases and the selected build.
- [ ] Recheck privacy, rating, compliance, availability (exclude mainland China
  and Vietnam), Mac opt-out and release settings. Obtain separate authorization
  before submitting.

## Historical release candidate · December 21, 2026

### 1. Identify the build

- [x] [PR 81](https://github.com/Jenny-Media/PlayTogether/pull/81) merged at
  `16034d3bf46dc4d68cba700658da8e2f7a760fd3`. Its tree matches `3778d86`.
  Version 1.0.0 (7) is selectable in App Store Connect and testing with
  Internal Testers and External Testers. Keep the existing external link.
- [x] Check that the store draft is set to manual release. Leave the build
  unattached until the candidate is accepted. Other apps ship independently.

### 2. Configure the app and purchases

- [x] Set Games → Board, no third-party content and the calculated 9+ rating
  with regional variations. Occasional weapon references cover abstract
  Junqi and Xiangqi pieces. No Kids category or age override.
- [x] Publish Data Not Collected and check all five privacy URLs. Device
  storage, traffic between nearby players and Apple-managed purchases do
  not give the developer access to gameplay data. Recheck if services change.
- [x] Verify the free app, $0 US 14-day trial and $4.99 US lifetime unlock.
  Restrict the app and both purchases to 173 of 175 storefronts. Exclude
  China mainland and [Vietnam](https://developer.apple.com/news/?id=06h4gf33).
  Free and Paid Apps agreements and EU trader registration are active.
- [x] Confirm both purchase review screenshots are present. Save separate
  review instructions using Settings → Full access. Both products remain drafts.

### 3. Match the listing to the app

- [x] Save and reload the name, subtitle, promotional copy, description,
  keywords, support and marketing URLs in Simplified Chinese (primary),
  Traditional Chinese, US English, Mexican Spanish and Spanish for Spain.
- [x] Set the copyright and App Review contact, clear Sign-in required and
  include steps for single-device play, practice, purchases, nearby rooms
  and Go scoring. Apple masks the saved phone and email.
- [x] Update four localized home images, support steps, rules and privacy
  pages for room changes, nicknames and the finished Gomoku replay.
  The static build checks 16 pages and 536 references.
- [ ] Verify the release on board.jenny.media. Check the current captures,
  all support and privacy URLs, language switching and FAQ behavior.

### 4. Review and playtest

- [x] Three independent source reviews of build 7 against build 5
  (`713e0fc`) covered the full change, multiplayer and recovery, and access
  and persistence. A macOS loopback exercise covered 22 round starts
  across all six titles. Fourteen older checkpoint fixtures restored.
  Separate simulated transaction checks passed for daily limits, free
  resume, trial expiry, lifetime access and revocation.
- [x] Correct the stale instructions and explain public finished Gomoku
  replays to waiting players, including people joining after the result.
  No live board or private Junqi ranks were seen by a waiting player.
- [x] Address the five findings below in the Board Games app and add
  regression coverage in `UnifiedRoomTests`.
- [ ] Repeat the five scenarios on the replacement beta. Check the offline
  warning, locked place count and release after End Round, resume after
  trial expiry, and the name in the return preview. Use disposable test
  storage for replacement failures. Keep existing player saves intact.
- [ ] Record [physical results for build 7](PhysicalAcceptance.md#board-games-testflight-100-7).
  Neither earlier beta feedback nor the macOS exercises establish these results.

| Priority | Trigger and effect on build 7 | Evidence and next check |
| --- | --- | --- |
| P2 | Disconnect during a game, then choose Leave Room before reconnecting. The device exits but the host can keep waiting for that player. The same guest can return to the original seat. | Reproduced with hidden Junqi on loopback. Compare connected departure. Require host confirmation or explain that offline exit can preserve the reservation. |
| P3 | In a full room an active guest leaves. The room can show five members but refuse new waiters until End round. | Reproduced in the room model. Explain the held place without exposing the abandoned board. |
| P3 | Discard and Create New Room deletes the old save before creating the new one. If storage fails, neither room can be resumed. | Reproduced with injected write failure after explicit discard. Test rollback using disposable storage only. |
| P3 | After trial expiry, Create Room opens the paywall before offering a saved active game or result. Join Room still offers recovery. | Source analysis. Check for existing saves before gating a new room. |
| P3 | Disconnect, change nickname and rejoin. The old name stays on the roster but the request sends the current name to the host. | Source analysis. Match the name sent to the reservation preview. |

### 5–10. After candidate testing

- [ ] Decide which app issues to fix, retest any changed build and verify
  the accepted TestFlight number and source. Recheck export compliance.
- [ ] Capture and review the [seven scenes planned for build 7](https://github.com/Jenny-Media/PlayTogether/blob/3ef007d8d170d31d65c209a0da31013235003458/QA/BoardGamesStoreDraft.md#screenshot-plan--captures-pending)
  in four languages on iPhone and iPad. Reuse Spanish images for both
  Spanish listings. Upload to the required device slots.
- [ ] Select the accepted build and include both first purchases with
  1.0.0. Audit the assembled submission and keep manual release selected.
- [ ] Obtain separate approval before submitting for App Review. After
  approval, confirm publication separately and verify public links and prices.

## Historical preparation

<details>
<summary>Earlier milestones and decisions through build 1</summary>

### Earlier checkpoint · 2026-12-21

[PR 78](https://github.com/Jenny-Media/PlayTogether/pull/78) merged at
`ffa2a8d`. The local [six-game candidate](PlayTogetherMilestone.md#board-games--six-game-candidate)
includes Go and three practice levels for every game. See the current candidate checklist for device coverage. Build 1 predates these changes.

### Earlier checkpoint · 2026-12-20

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
   - [x] Build 7 is available to both groups. See the current release candidate
     checklist for physical play and listing requirements.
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
  included the Xcode Cloud manifest. [Board Games automation](CloudRouting.md#board-games-automation)
  now runs CI on relevant PRs and distributes successful main builds to
  Internal Testers. External distribution remains manual.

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
- [x] External testing is available for build 7 and the existing public link
  remains enabled by owner choice. The public app remains unsubmitted.

</details>
