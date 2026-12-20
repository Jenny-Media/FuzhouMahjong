# Play Together milestone evidence

[Milestone 1](https://github.com/Jenny-Media/FuzhouMahjong/milestone/1) covers
issues #52–72. This log records local checkpoints. An automated pass covers
only the cases listed. Keep real-device acceptance, Cloud results and internal
distribution separate.

## Shared workspace and nearby play

| Issue | Automated evidence | Remaining checks |
| --- | --- | --- |
| #52 | [Baseline and reproducible tests](MahjongRegression.md) at `2c20e23`. Original 285 SwiftPM tests. At `da51277` both SwiftPM and Xcode ran 287. An isolated deliberate failure produced exit 65. | Read live Cloud and tester settings before editing. |
| #53 | `a18f6e0` clean generation and generic simulator builds for both apps. Both suffixed apps installed on one iPhone 17e simulator. Opening each invitation foregrounded its own app and reached the room code or search. | Recheck release identities on signed builds. |
| #54 | `13144ac` old-host/new-guest and new-host/old-guest over encrypted loopback via `QA/check_mahjong_compatibility.py`. Both dealt, disconnected and recovered the same hand. The fixture supplies endpoint metadata. App service and invite parser tests cover cross-app isolation. | Confirm Bonjour discovery and QR isolation over real Wi-Fi. |
| #55 | `74f49a9` passed 21 shared tests. Seat counts 2, 3, 4, 6 and 8 use game fixtures. Socket tests cover private views, reconnection, replacement, missing acknowledgements and rematches. | Repeat interrupted play on devices. |
| #56 | `24aef60` passed 11 rules tests. Board Games ran 8 app tests and 2 UI tests on each of iPhone 17e and iPad Pro 13-inch (M5), including a complete two-client loopback match, reconnection, win and rematch. Mahjong reran 290 core tests, 61 purchase and presentation tests and a saved-hand claim flow on this package revision. | Offline two-phone QR and code joins, guest lock, same board and turn, finish and compare both results. Record the build and device versions. |

### Mahjong parity after transport extraction

A matched control uses the original app and packages at `2c20e23` with the
same updated UI driver as the candidate. On iOS and iPadOS 27.3, eight tests
per build passed across 17e, Duo and iPad. The 25 paired captures included
15 phone, eight folded-device and two tablet scenes. Full images include
system clock and indicator changes. Outside system regions 19 matched exactly.
Three localized home screens varied by at most 2/255 on 55–120 pixels, two
Duo table edges by at most 7/255 on 62 and 90 pixels, and one Duo table by
1/255 on 5,965 pixels. No visible content, geometry or interaction difference
was identified in these scenes. The source guard covers app code, assets,
localizations, plist, launch settings and source and resource build inputs.

## Build and release

For #57 and #58 see [the routing matrix](CloudRouting.md). The local
`BoardGamesCI` run passed 40 tests (8 app, 11 rules, 21 shared). The routing
self-test and two Git diff predictions passed. No live Cloud workflow,
automatic start, tester access or upload has been verified.

## Remaining work

- #59–61 cover shared rooms and switching, independent purchases and host recovery.
- #62–66 cover BoardKit, 中国象棋, 跳棋, 军棋 and 国际象棋.
- #67–69 cover Card Games, private hands, 大老二 and the six-workflow matrix.
- #70–72 cover the next game choices, physical acceptance and the repository rehearsal.
