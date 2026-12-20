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
- [ ] Confirm live Mahjong workflows, version and groups. Protect main before
  integrating changes. Limit triggers to app and dependency paths. Retain
  manual recovery, history, tester access and existing distribution policy.
  Former website-only builds 83 and 84 failed on the closed 1.6.0 version.
- [ ] Test Board-only, Mahjong-only, shared, mixed and site-only routing.
  The first integration touches Mahjong dependencies. Use a non-distributing
  validation run for it. Do not publish a Mahjong build or bump its version.
- [ ] Review changes on a branch, run regression and compare Mahjong UI.
  Verify exact source and results before integration. Keep the current
  production branch and unrelated local changes safe.

## 2. Create this app and its purchases

- [ ] Register explicit iOS ID `media.jenny.BoardGames` with In-App Purchase
  and verify automatic signing for Jenny Media LLC, iPhone and iPad.
- [ ] Create the App Store Connect record. Use 同桌棋院, Board Games · Play
  Together, version 1.0.0. Record the Apple ID and verify the selected team.
- [ ] Set the app free, all eligible storefronts except China mainland.
  Confirm paid agreement status, regional price equivalents and territories.
- [ ] Configure two non-consumables, `media.jenny.BoardGames.trial14` for
  a free 14-day trial without renewal, and `media.jenny.BoardGames.lifetime`
  for USD 4.99. Verify localized names, descriptions and review images.
- [ ] Match the local Board Games fixture to USD 4.99. Verify joining,
  rejoining and pass-and-play stay free, two new computer games per day,
  trial or lifetime for hosting and unlimited practice.
- [ ] Configure Board Games CI and release separately. Test with BoardGamesCI,
  archive BoardGames. Keep development overrides, local catalog, QA suffixes
  and probes out of distribution. Verify code signing and build numbers.

## 3. Website and privacy (in parallel with Apple setup)

- [ ] Build landing page, /support/, /privacy/ and /rules/ in Simplified and
  Traditional Chinese, English and Spanish. Include accessible navigation,
  real game visuals, an active contact and the exact purchase terms.
- [ ] Deploy a separate Vercel project at https://board.jenny.media, verify
  DNS, HTTPS, mobile layouts and all links. Keep mj.jenny.media unchanged.
- [ ] Add the product to Games & play on https://jenny.media/en/apps/ and
  localized pages. Use the product page until a public store link exists.
- [ ] Check data flows and required-reason APIs. Add Board Games privacy
  manifest and localized in-app links. Verify them in the release bundle.

## 4. TestFlight milestone

- [ ] Create Internal Testers, then External Testers. Confirm intended members
  before inviting. Enable automatic internal and selected external builds.
- [ ] Prepare beta description, What to Test, feedback contact and review
  details. Review export compliance for local encrypted play.
- [ ] Run automated rules, app, StoreKit, UI and regression checks. Archive,
  validate and upload a signed App Store Connect build eligible for external
  testing. Record the revision and Apple's processing result.
- [ ] Confirm internal availability. Test sandbox trial, lifetime purchase,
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
