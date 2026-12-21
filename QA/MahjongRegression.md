# Mahjong regression checks

## Frozen inputs

The reference is `2c20e233fe39a61d298f0d91d5cbaabdb9fca56e` on `main`, version 1.6.0 (76).
The reference project is at the repository root. The current project is
`Apps/Mahjong/FuzhouMahjong.xcodeproj`. The release scheme is
`FuzhouMahjong`, with bundle ID `media.jenny.FuzhouMahjong` and team `5736QK4NZX`.
Use the existing container, seat archive and saved games. Both `.trial14` and
`.lifetime` are product suffixes of that bundle ID. Keep Bonjour `_fuzhou._tcp`,
the first four characters of the room UUID and both invitation URLs
(`fuzhou-mahjong://join/<UUID>` and `fuzhou-mahjong://join-regional/<UUID>`).

The [saved workflows](CloudRouting.md#manual-starts) were inspected on
December 20, 2026. Main - TestFlight now starts manually and still targets
both tester groups. Branch Changes and its 17 exclusions were removed. The next Cloud number
was 85. [Manual validation 85](CloudRouting.md#mahjong-integration-check)
subsequently passed all 301 tests without distribution. Build 76 above comes
from the source tree. Recheck the Cloud counter before any release.

## Repeat locally

Use XcodeGen and an Xcode version with the required runtimes. Keep each device
reserved for its run. Use the same idle QA simulator UUID for each pair of captures,
one destination at a time. Give each side a distinct QA bundle suffix and build
directory. Set `SIM`, `SUFFIX` (including a leading dot) and `OUTPUT` first.

```sh
python3 -B -m unittest QA.test_mahjong_ui
QA/check_mahjong_ui.py
swift test --package-path Apps/Mahjong
xcodebuild -project Apps/Mahjong/FuzhouMahjong.xcodeproj -scheme FuzhouMahjongCI \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$OUTPUT/build" \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  VALIDATION_BUNDLE_SUFFIX="$SUFFIX" -resultBundlePath "$OUTPUT/ci.xcresult" test
```

The guard checks exact path spelling, including capitalization, before comparing
app source, assets, localizations, plist, build inputs and launch settings with
the pinned Git object. Fetch the reference in a shallow
checkout. Run the package tests separately for each local dependency.

The original Swift package passed 285 tests (226 rules, 11 access, 48 nearby).
After adding the cases below, SwiftPM and the new simulator CI scheme each passed
287 tests (226, 11, 50). A temporary `XCTFail` in an isolated copy of
`FuzhouAccessTests` produced one assertion failure and xcodebuild exit 65 through
this scheme. The failing probe is absent from the working tree.

| Scenario | XCTest method |
| --- | --- |
| Upgrade a v1 archive and reopen both hands with the original rack order, allowance, clock and trial history | `testShippingV1ArchiveSurvivesUpgradeAndRelaunch` |
| Resume a saved hand with the original settlement rule | `testCustomDiscardSettlementCanChargeAllThreeOpponents` |
| Three seats, rejected invitation and seat recovery | `testSanmaGuestKeepsTheLastSeatAfterDecliningAnotherTableAndReconnecting` |
| Four peers over encrypted sockets | `testFourClientsPlayAndReconnectAcrossRealEncryptedSockets` |
| Recover a reserved seat and then leave | `testFreshGuestReturnsToTheSameSeatAndForgetsItOnDeparture` |
| Interrupted simultaneous decisions | `testLostReceiptKeepsACommittedMissingSuitPrivateUntilEveryoneChooses` |
| Timeout and stale submissions | `testTimedOutGuestWaitsForFreshTableBeforeSubmittingAgain` |

## UI and local purchases

Use `FuzhouMahjongPurchases` with the `Purchases` test plan. It alone attaches
`PurchaseTests/FuzhouMahjong.storekit`. Exercise the `FuzhouPurchasesTests` target
separately. For focused captures add one `-only-testing:FuzhouPurchaseFlowTests/Class/method`
argument for each method on the selected device.

| Device (iOS/iPadOS 27.3) | Class | Methods |
| --- | --- | --- |
| iPhone 17e | PurchaseFlowTests | `testGuestsSeeJoiningFirstAndHostingHasItsOwnSetup`, `testHomeSetupSettingsAndPurchaseUseSelectedAppLanguage` |
| iPhone 17e | TableFlowTests | `testThreeBambooChowChoicesShowSelectedRunAndClaimIt`, `testSpanishThreeBambooChowChoicesWithNumbersAndSymbolsOnBlackLacquer`, `testScorecardAddressesThePlayerWhoPaysForTheirDiscard` |
| iPhone Duo | TableFlowTests | `testFoldedDuoKeepsChowPickerInHandPaneAcrossRotation`, `testFoldedDuoKeepsOneBambooKongInHandPane` |
| iPad Pro 13-inch (M5) | TableFlowTests | `testLandscapeIPadShowsScoresAndRecentDiscardsBesideTheLiveTable` |

The original phone tests assumed a missing destination could be joined and
sampled the previous StoreKit state. The existing app keeps the switch disabled
until rules can be previewed. Test staying, explicit departure and cancellation
from the lobby. Copy the current `Apps/Mahjong/UITests/PurchaseFlowTests.swift`
to `UITests/` in an isolated control checkout. Use the root project path for
the control and the command below for the candidate. Leave the reference app
and its packages unchanged. Keep test order, language, appearance, device posture,
entitlements and fixture data consistent.

```sh
xcodebuild -project Apps/Mahjong/FuzhouMahjong.xcodeproj -scheme FuzhouMahjongPurchases \
  -testPlan Purchases -destination "platform=iOS Simulator,id=$SIM" \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -derivedDataPath "$OUTPUT/build" VALIDATION_BUNDLE_SUFFIX="$SUFFIX" \
  -resultBundlePath "$OUTPUT/ui.xcresult" "$@" test
xcrun xcresulttool export attachments --path "$OUTPUT/ui.xcresult" \
  --output-path "$OUTPUT/screens"
# For one device choose --phone, --duo or --pad.
swift QA/CompareMahjongCaptures.swift --phone "$REFERENCE/screens" -- "$OUTPUT/screens"
```

For a full comparison, pass all export directories together. You can supply
multiple directories per device when a run is split across test bundles.

```sh
swift QA/CompareMahjongCaptures.swift "$REFERENCE"/{phone,duo,pad} -- "$OUTPUT"/{phone,duo,pad}
```

The default comparison requires the same 15 phone, 8 Duo and 2 iPad scenes on
both sides. It rejects missing, renamed or duplicate frames even if both runs
skipped the same test. Each device suite must come from one distinct simulator
and match the other run by UUID, test and scene. Check the test results too.
The tool compares decoded sRGB pixels including system chrome and fails on
any difference. Inspect each flagged pair. For the pinned 17e, Duo and
iPad screenshots, the diagnostic fields count pixels outside the known
regions for the clock, system indicators and home bar and give the largest
channel difference there on a 0–255 scale. These bounds are specific to
the stored orientation and pixel dimensions. They never change the exit
code. Include the system regions when reviewing the full images. On the
2064 × 2752 iPad exports the centered home indicator can fade out. Its
11-pixel thickness lies at y 2726–2736 in portrait and x 15–25 in the
stored, rotated landscape frame.
Record system time, transient indicators or other fixture differences separately.
Repeat with matched state for any ambiguous result. Stop on a change to an app
control, label, layout, asset, navigation path, action or accessibility behavior.
Check an actual hand, invitations and reconnection on physical devices before release.

To inspect all matched pairs side by side or with a movable divider, run the
following with exported attachment directories from the same QA devices.
Keep both sets next to the HTML file. The gallery uses the original images,
checks the pairing by device, test and capture name, and refuses to overwrite
an existing report.

```sh
python3 QA/mahjong_gallery.py --baseline "$REFERENCE"/{phone,duo,pad} \
  --candidate "$OUTPUT"/{phone,duo,pad} --revisions 2c20e23 "$(git rev-parse --short HEAD)" \
  --output "$OUTPUT/Mahjong.html"
```

## Compatibility across the package change

Run `QA/check_mahjong_compatibility.py` on macOS with a writable temporary
directory. It builds two independent packages, one from the Git reference and
one from the current files. Both host and guest pairings must deal, disconnect,
reopen a saved seat in a fresh session, see exactly the original hand and confirm
departure. The fixture transfers Bonjour metadata through files and uses real TCP
loopback for game traffic. Verify physical Bonjour discovery separately.

The first extraction passed 290 root tests (226 rules, 11 access and 53 nearby),
seven transport tests and both mixed-version pairings. Preserve the Mahjong URL
parser in the app for backwards compatibility. Other apps use their own service,
scheme and version settings.
