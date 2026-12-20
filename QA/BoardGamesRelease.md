# 同桌棋院 1.0.0 release checklist

The first milestone is a signed build available to both TestFlight groups with
working sandbox purchases. Keep evidence with each item, including build
number and Git revision. Keep personal addresses, invite links and signing
material out of this file. Check a box only after verifying the outcome.
See [project milestone](PlayTogetherMilestone.md), [routing](CloudRouting.md),
[store copy](BoardGamesStoreDraft.md) and [device checks](PhysicalAcceptance.md).

## 1. Keep the three products independent

- [x] Confirm one repository. On 2026-12-20 GitHub main was 2c20e23. Local
  codex/play-together at c7b88fc included 40 commits, including shared
  libraries and Mahjong project changes. Leave Mahjong at the root and
  defer the repository rename, move and Card Games distribution.
- [x] On 2026-12-20 confirmed the existing Mahjong main workflow watches
  every file and distributes to both groups. The crash recovery workflow
  remains separate. Current release is 1.6.0. No Mahjong build was started.
- [ ] Protect main before
  integrating changes. Limit triggers to app and dependency paths. Retain
  manual recovery, history, tester access and existing distribution policy.
  Former website-only builds 83 and 84 failed on the closed 1.6.0 version.
- [x] Eight local routing tests passed, including single-app, shared, mixed
  and website-only paths. The Mahjong UI guard matched the main baseline.
  A second reviewer checked 25 retained screenshot pairs and found no
  visible Mahjong UI differences. Shared moves and recovery need playtesting.
- [ ] Verify routing on Xcode Cloud.
  The first integration touches Mahjong dependencies. Use a non-distributing
  validation run for it. Do not publish a Mahjong build or bump its version.
- [ ] Review changes on a branch, run regression and compare Mahjong UI.
  Verify exact source and results before integration. Keep the current
  production branch and unrelated local changes safe.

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
- [ ] Confirm paid agreement status and add product review images.
- [x] Matched the US fixture to USD 4.99. On 2026-12-20 iPhone 17e
  boardplay-phone-boards-betaCI01 passed 182 tests. The separate
  boards-betaPay01 passed all four local StoreKit tests including exact price,
  restoring an expired trial, refund handling and free guest reconnection.
- [ ] Verify in the Apple sandbox that joining,
  rejoining and pass-and-play stay free, two new computer games per day,
  trial or lifetime for hosting and unlimited practice.
- [ ] Configure Board Games CI and release separately. Test with BoardGamesCI,
  archive BoardGames. Keep development overrides, local catalog, QA suffixes
  and probes out of distribution. Verify code signing and build numbers.

## 3. Website and privacy (in parallel with Apple setup)

- [x] Built 16 pages with localized iPhone captures and five illustrated
  guides in Simplified and Traditional Chinese, English and Spanish.
  Owner confirmed board@jenny.media for support and TestFlight.
- [ ] Deploy a separate Vercel project at https://board.jenny.media, verify
  DNS, HTTPS, mobile layouts and all links. Keep mj.jenny.media unchanged.
- [ ] Add the product to Games & play on https://jenny.media/en/apps/ and
  localized pages. Use the product page until a public store link exists.
- [x] Added the app-only UserDefaults declaration (CA92.1) and localized
  help and privacy links. Eight URL variations covered in the app tests.
- [ ] Check data flows and verify declarations and links in the release bundle.

## 4. TestFlight milestone

- [x] Created both groups. Matched the existing Mahjong rosters (one
  tester each). Internal Xcode builds distribute automatically. Cloud builds
  need the internal group post-action. No public invitation link.
- [ ] Prepare beta description, What to Test, feedback contact and review
  details. Review export compliance for local encrypted play.
- [x] Build 1 at f97856b was archived with Xcode 27.2 (27B52) and processed
  on 2026-12-20. The release includes PrivacyInfo.xcprivacy and the production
  URL scheme, with no local StoreKit catalog or QA suffix. The betaUI01 runs
  passed 20 iPhone 17e cases, one iPad Pro 13-inch and one iPhone Duo case.
- [x] Answered export compliance for build 1. The app uses Apple CryptoKit
  and Security only. Verified the internal group lists build 1 and one invite.
- [ ] Test sandbox trial, lifetime purchase,
  cancellation, restore and offline access on an iPhone. Local Xcode
  StoreKit product lookup is separate evidence.
- [ ] Add a stable build to External Testers, submit for TestFlight App Review,
  track approval and verify tester access. Record invitation and installation
  evidence separately. Beta review does not submit the app for public sale.

## 5. Playtest and prepare the listing

- [ ] Run [physical checks](PhysicalAcceptance.md) on at least two devices.
  Complete all five games, check offline discovery, QR and code, permissions,
  disconnects, recovery, rematch, undo timing, hidden Junqi ranks and
  four- and six-player Chinese Checkers. Check drag input, difficulty,
  sound, accessibility, languages and iPad. Triage feedback and retest fixes.
- [ ] Capture and inspect 48 images (6 scenes × 4 languages × iPhone/iPad).
  Use the same Spanish images for Spain and Mexico. Confirm the final order
  covers game selection, Gomoku, Xiangqi, Chinese Checkers, Junqi and Chess.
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
