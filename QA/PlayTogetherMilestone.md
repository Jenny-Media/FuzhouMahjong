# Play Together milestone evidence

[Milestone 1](https://github.com/Jenny-Media/PlayTogether/milestone/1) covers
issues #52–72. This log records local checkpoints. An automated pass covers
only the cases listed. Keep real-device acceptance, Cloud results and internal
distribution separate.

Open [the workspace](../PlayTogether.xcworkspace) to try
[Mahjong](../Apps/Mahjong/FuzhouMahjong.xcodeproj),
[Board Games](../Apps/BoardGames/README.md) or
[Card Games](../Apps/CardGames/README.md). The six board games and Big Two are local candidates.
No signed archive, real-device result, live workflow change, tester access
or publication is implied by the evidence below.

## Board Games · six-game candidate

[PR 78](https://github.com/Jenny-Media/PlayTogether/pull/78) merged at
`ffa2a8d` after review of the move controls. The follow-up app at
`cb1edd9` adds [Go](../Games/Board/Go/README.md) and remembers one
practice difficulty for each game.

- BoardGamesCI passed 206 tests, including legal decisions at all three
  levels, hidden-rank invariance, loopback scoring and reconnection, and
  a guest advertising the older game set. All four Board Games local
  StoreKit cases passed. No new purchase identifiers are needed.
- Ten focused iPhone UI tests and four iPad UI tests passed, covering
  practice, the home screen in four languages and all three Go sizes.
  The iPhone Duo check confirmed separation of the board and controls
  in both postures
  after preserving the toolbar buttons' individual accessibility identifiers.
- The local site build verified 16 pages and 536 references. The home
  and rules pages passed 32 phone and desktop checks across Chromium
  and WebKit with the four new iPhone captures.
- The unsigned iOS Release build included the localized Go strings and
  privacy manifest. See the [release checklist](BoardGamesRelease.md)
  for the remaining two-device and TestFlight checks.

## Shared workspace and nearby play

| Issue | Automated evidence | Remaining checks |
| --- | --- | --- |
| #52 | [Baseline and reproducible tests](MahjongRegression.md) at `2c20e23`. Original 285 SwiftPM tests. At `da51277` both SwiftPM and Xcode ran 287. An isolated deliberate failure produced exit 65. [Live Cloud and tester settings](CloudRouting.md) recorded. | Refresh before editing. |
| #53 | `a18f6e0` clean generation and generic simulator builds for both apps. Both suffixed apps installed on one iPhone 17e simulator. Opening each invitation foregrounded its own app and reached the room code or search. | Recheck release identities on signed builds. |
| #54 | `13144ac` old-host/new-guest and new-host/old-guest over encrypted loopback via `QA/check_mahjong_compatibility.py`. Both dealt, disconnected and recovered the same hand. The fixture supplies endpoint metadata. App service and invite parser tests cover cross-app isolation. | Confirm Bonjour discovery and QR isolation over real Wi-Fi. |
| #55 | `74f49a9` passed 21 shared tests. Seat counts 2, 3, 4, 6 and 8 use game fixtures. Socket tests cover private views, reconnection, replacement, missing acknowledgements and rematches. | Repeat interrupted play on devices. |
| #56 | `24aef60` passed 11 rules tests. Board Games ran 8 app tests and 2 UI tests on each of iPhone 17e and iPad Pro 13-inch (M5), including a complete two-client loopback match, reconnection, win and rematch. Mahjong reran 290 core tests, 61 purchase and presentation tests and a saved-hand claim flow on this package revision. | Offline two-phone QR and code joins, guest lock, same board and turn, finish and compare both results. Record the build and device versions. |

At `a99effd` (#53), both generated plists, projects and shared schemes matched
the committed files in a checkout named `FuzhouMahjong`. After the move,
[regenerate all three projects](CloudRouting.md#regenerate-the-projects) from
their app directories. XcodeGen now derives the Mahjong package reference
from `Apps/Mahjong` inside the checkout.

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
self-test passed. Five actual Git diffs were evaluated as both PRs and
main pushes. All ten predictions matched the expected products. These were local
predictions. The [actual pre-migration runs](CloudRouting.md#actual-runs-before-migration)
show two website-only merges triggered the shipping app. Apple rejected
both uploads because 1.6.0 is closed. The live main workflow still targets
both internal and external groups. It now [starts manually](CloudRouting.md#manual-starts).

## Shared access (#60)

The Mahjong facade keeps the production and validation bundle identities,
license cache keys, trial history, two-hand limit and saved-hand slots.
The root Swift package passed 292 tests (226 rules, 13 access, 53 nearby).
Eight standalone policy tests cover independent allowances and grants,
including pending and unverified events for another product. Mahjong's 61
native StoreKit and presentation tests passed with the isolated adapter.
The expanded `FuzhouMahjongCI` simulator scheme passed all 300 tests.

The same eight UI tests passed across the three devices. Of the 25 matched
captures, 20 matched exactly outside system regions. The three localized
home screens varied by at most 2/255 on 65–70 pixels, and the two Duo table
edges varied by at most 7/255 on 62 and 90 pixels. The iPad landscape clock
and indicators occupy the right edge in the stored portrait image. No visible
Mahjong layout or text changes were identified. Rerun after shared changes.

Board Games uses an independent local StoreKit catalog and access policy.
Its four StoreKit tests passed for catalog retry, free guest seat recovery,
trial restoration and expiry, cached access and refund. The app uses the
localized price from StoreKit. Two daily practice games, unlimited same-screen
play and a 14-day trial are provisional. The fixture price is test data.
Joining, reconnecting and continuing an existing game remain free. Confirm
terms, real products, offline behavior and restore with the owner and test
accounts before distribution. The 17e UI tests exercised leaving and
resuming practice and opening and closing the access sheet. The latter passed
on a focused rerun after the decorative cover stopped intercepting taps.

## Host recovery and shared groups (#61 and #59)

The 17e simulator `BoardGamesCI` run passed 58 tests (10 app, 11 rules,
29 nearby, 8 access). One app-hosted test uses a unique device-only Keychain
service. It released the original host session, loaded the committed move in
a new session, rejoined the guest with the same reservation, submitted the
next move and checked explicit deletion. This simulates a session restart.
Verify full process termination on real phones separately.

The 29 nearby tests also passed on macOS. In-memory failure fixtures cover
interruptions around receipts, rules version mismatch, failed saves and
deletions, aborted listener startup and a completed game. The two original
Mahjong compatibility directions passed again on encrypted loopback.
Four connected clients switched from a two-seat fixture to a four-seat
fixture, rotated seats and rematched. Waiting members received no private
hand, and the host rejected stale moves. See #63 and #64 below for switches
between playable titles.

At `2e36fa7` the Mahjong simulator CI scheme passed 300 tests and the eight
matched UI cases passed. Of the 25 captures, the four localized home scenes
varied by at most 2/255 on 65–120 pixels outside system areas. Other differences
were confined to the clock, device cutout and system indicator regions.

The subsequent shared lobby changes passed two focused Board Games UI tests
on the 17e. A valid link dismisses an open offer, a missing destination leaves
the ongoing board unchanged, and free joining precedes hosting. The host must
have access when starting a new round, including from a restored lobby.
The 32 shared tests include fresh guest retry during socket teardown, a
waiting player leaving without blocking a duel, and a switch that waits for
all four required players. The tests use an in-process room or loopback.
At this checkpoint the Board Games lobby advertised two-human Gomoku only.
Subsequent checkpoints below expand the list and seat counts.

## Board controls (#62)

[BoardKit](../Packages/BoardKit/README.md) covers intersections, squares and
the star grid, orientation, hit testing, previews, replay, hidden history,
optional clocks and offers. Gomoku stays untimed. It uses a separate replay
view and supports undo by agreement between people or back to the previous
human decision in practice. Legacy saves and guest views are covered.
Both players need support for a nearby takeback.

The 17e simulator ran 78 BoardGamesCI tests (13 app, 14 BoardKit, 11 Gomoku,
32 nearby, 8 access). The 17e and iPad each passed the 13 app and six UI
tests, then two focused loopback tests and one UI test after review. The Duo
test passed in book and tabletop positions with controls clear of the fold.
See the [two-phone protocol](../Apps/BoardGames/README.md) for physical QA.

A repeated StoreKit simulation exposed a refund that was verified while
the app still showed lifetime access. The revised test verifies the grant
before refunding it and requires revocation from the listener. Foreground
reconciliation is tested separately. Ten isolated iterations and a subsequent
12 invocations of the four-test suite passed. The earlier timing issue could
not be attributed to a specific event order. Check real sandbox accounts too.
Both projects regenerated cleanly. Unsigned generic iOS Release builds passed
for Mahjong 1.6.0 (76) and Board Games 1.0.0 (1).

The matched UI run at `99e05a7` passed all eight cases. In 21 of 25 scenes
the app pixels matched the original control. The localized home scenes
differed by at most 2/255 on 65–120 pixels. On the Duo a separate difference
at the bottom of the folded chow capture was the system home indicator.
The side-by-side report paired all 50 images. The source guard passed.

## Chinese chess and room switching (#63 and #59)

[Xiangqi](../Games/Board/Xiangqi/README.md) uses an untimed family ruleset
with a simplified definition of perpetual chase. It supports computer
practice, shared screens and nearby play. The host can change titles after
a result. Code and list joins show the same rules preview as a scanned link.

The 17e simulator passed 104 tests in BoardGamesCI (18 app, 14 BoardKit,
11 Gomoku, 15 Xiangqi, 38 nearby, 8 access). A two-client encrypted loopback
test used one room for Gomoku and Xiangqi, rejoined during a pending undo,
compared all moves through an eight-ply repetition draw, swapped colors on
rematch and returned to Gomoku. A replacement cancels old offers. A rejected
switch leaves a live game intact. The tests also covered both directions of
Gomoku-only room interoperability. Old and new Mahjong builds dealt and
recovered the same hand in both host directions on this shared package.

Both Xiangqi UI paths passed on 17e alongside all six regular Gomoku flows.
The initial resignation test selected two nested XCTest nodes representing
the same alert button. Using the outer match, as in the Gomoku flow, completed
the interaction. Verify radio discovery, live changes to Bonjour records,
guest lock, host process recovery and rematches on two real phones.

The iPad repeated all 18 app tests and eight UI cases. Unsigned Release
builds for both apps passed. At `f86e6e6` Mahjong passed 300 CI tests, 61
StoreKit and presentation tests, and eight UI cases. The paired report
compares 25 scenes with the original build at `2c20e23`. Outside system
regions, 20 matched exactly. Three localized home screens differed by at
most 2/255 on 55–70 pixels. Two Duo table edges differed by at most 7/255
on 62 and 90 pixels. No visible UI difference was identified in these cases.

## Chinese Checkers and waiting players (#64 and #59)

[Chinese Checkers](../Games/Board/Star/README.md) supports 2, 3, 4 and 6
seats. The 12 rules tests cover each seating layout, path editing, invalid
final jumps, a three-player win, rematch and saved-game reconstruction.
The 17e simulator passed 123 tests in BoardGamesCI (25 app, 14 BoardKit,
11 Gomoku, 15 Xiangqi, 12 Chinese Checkers, 38 nearby and 8 access).

Over encrypted loopback, two people played Gomoku while two waited with
no board. All four then joined Chinese Checkers through the original
connections. A guest left mid-selection and recovered the same seat and
turn. The unconfirmed path never reached the host. Confirming two jumps
advanced the revision once. A separate case used two people and two
computers, rejected a stale computer decision and checked the rematch.
Regressions cover the difference between a reserved seat and an unused
group slot, including replacement approval and filling a new game.

After the layout refinements, 17e and iPad each passed 25 app tests and
10 UI cases, including route correction and undo after three computer
turns. The folded Duo test passed in book and tabletop positions for
Gomoku. Low disk space interrupted a rebuild and an iPad install. Both
simulator suites completed using the updated test products with
`test-without-building`.

The shared package passed its 38 macOS tests and both original Mahjong
compatibility directions after the seating changes. The 292 Mahjong package
tests passed with `swift test --build-system native` and temporary storage
on the external drive after the default linker ran out of space. The
Mahjong source guard passed.

At `a99effd` all eight Mahjong UI cases passed. Outside system regions,
20 of 25 scenes matched the original exactly. Two localized home screens
differed by at most 2/255 on 55 and 70 pixels and three Duo table edges
by at most 7/255 on 62–90 pixels. The iPad overview differences were in the
rotated system status bar. All 50 full captures were paired by device,
test and scene. No visible change to the Mahjong UI was identified.

After review the practice button names the number of seats in the saved
Chinese Checkers game. A 17e UI test changed the picker to two, resumed
the advertised four-seat save at move four and undid the round of moves.
The Xiangqi resume and undo case also passed.

## Private military chess (#65)

All five [Junqi variants](../Games/Board/Junqi/README.md) are available
for local QA. Shared screens support 翻棋. Practice and nearby play also
support 暗棋, 明棋, 四暗 and 双明. These use sequential private deployment
and the first captured flag ends a team game. All variants need playgroup
feedback before committing the rules for release.

The 17e BoardGamesCI scheme passed 142 tests, including 17 Junqi rules
tests and 27 app tests. The rules fixtures include complete games, legally
shuffled armies, hidden information in encoded data and role-specific
replay. In encrypted loopback, every deployment variant survived a guest
disconnect. Guests saw their own ranks, with partner or opponent ranks
added only when the chosen rules allowed them. A waiting participant got
no position. Play continued through a resignation, replay and rematch.

After review the board retains its draft when the phone rotates. Five
focused app cases and two UI flows passed on both 17e and iPad. They
covered changing orientation mid-setup, confirming, resuming practice,
flipping a piece, replay and rematch. The first turn test had looked for
a text node instead of the combined accessible player label. Verify the
two- and four-device flows, including the role of a fifth waiting member.
The Mahjong guard passed. Its inputs and shared packages stayed unchanged
since the render check at `a99effd`.

## International chess (#66)

The [chess rules](../Games/Board/Chess/README.md) use three practice
levels, no clock and automatic draws for threefold repetition and the
fifty-move rule. The 17e passed all 163 BoardGamesCI tests and four
isolated StoreKit cases. The 18 rules tests included legal move counts,
promotion, pins, draws and computer play through a result. An encrypted
loopback guest rejoined before an en passant capture. Castling rights,
counters and move history survived. Both clients reached checkmate, swapped
colors, reconnected and drew by repetition. The same invitation also
worked for the original Xiangqi and Gomoku regression cases.

Six focused app tests and three UI cases passed on each of 17e and iPad.
Review caught a shifted board caused by the outer notation rim. The new
test checks the alignment of opposite squares. A pawn capture onto an
empty square now uses capture feedback and the VoiceOver announcement
uses chess coordinates. The localized menus exposed all five game names
in English and Spanish. The Mahjong guard passed with no changes to its
app or package inputs. Test the chess script on two physical phones.

## Card Games and Big Two (#67 and #68)

The [card app](../Apps/CardGames/README.md) has an independent bundle,
StoreKit fixture, practice and host saves, reservation history, invite URL
and Bonjour service. [CardKit](../Packages/CardKit/README.md) handles
standard and custom decks, deals, hand order and selection, table piles
and labeled card faces. [Big Two](../Games/Card/BigTwo/README.md) owns
the rules, comparison order, passing, scoring and computer decisions.

The 17e passed 74 CardGamesCI tests (8 app, 9 CardKit, 11 Big Two,
38 room and 8 access) and four simulated StoreKit tests. With four
clients and separately with two clients plus two computers, encrypted
loopback games reached a result and rematched. Checks compared every
seat's private projection after each move. A guest rejoined after a
disconnect with the same cards, turn and scores. Another test restored
a host session from the Keychain. These tests supply a local endpoint.
They do not exercise discovery, camera access or device locking.

Review caught a replacement inheriting prior scores. A changed group now
starts a new series while retaining the current cards. A returning guest
keeps the original series. Duplicate names have seat numbers, and unreadable
practice data calls for an explicit choice before a new deal. The suite
also covers malformed guest history, invitation isolation and stale computer
decisions.

Both 17e and iPad passed eight app tests and four UI flows. The invitation
case dismissed an offer without a purchase, refused a missing host and kept
the active hand intact. The practice check compared exact card identities
before and after leaving. The folded Duo kept public plays and private
cards in separate panes in book and tabletop orientations. Review found
that a decorative card overlapped the Spanish player count. The corrected
banner passed a fresh 17e run and visual check. All 185 compiler-emitted
card strings have English, Spanish and Traditional Chinese translations
alongside the Simplified Chinese source.

## Three products (#53, #67 and #69)

The 17e simulator contained all three separate validation installs. Reading
the installed manifests confirmed the product-specific services, registered
URL schemes with the expected QA suffixes, and icons. Board Games and Card
Games have original icons and localized camera and local network prompts.
The Board Games test for English and Spanish menus passed again.

The [routing matrix](CloudRouting.md) passed its six self-tests and
14 predictions for the PR and push cases. Live evidence remains open.
At this checkpoint the new Mahjong CI scheme passed 300 tests
and the purchase and presentation suite passed 61. The UI source guard
matched `2c20e23`. No app, project or shared dependency used by Mahjong
changed after the 25-pair comparison at `a99effd`.

From a clean archive of `2bdc575` named `FuzhouMahjong`, all three
XcodeGen projects, plists and shared schemes reproduced byte for byte.
All three workspace schemes built unsigned for generic iOS in Release
configuration. The resulting manifests identified the expected icons
and the following versions, URL schemes and Bonjour services.

| Bundle | Version and build | Link scheme | Service |
| --- | --- | --- | --- |
| `media.jenny.FuzhouMahjong` | 1.6.0 (76) | `fuzhou-mahjong` | `_fuzhou._tcp` |
| `media.jenny.BoardGames` | 1.0.0 (1) | `board-games` | `_boards._tcp` |
| `media.jenny.CardGames` | 1.0.0 (1) | `card-games` | `_cards._tcp` |

The two new apps contain all four localizations of the display name and
camera and network permission prompts. The compiler warning about actor
isolation at `App/DiscardFlight.swift:71` also appears in the original
Mahjong build. That file is unchanged. Confirm signing, build numbering
and eligibility for distribution with separate archives.

## Recovery and parity checkpoint

App and package revision `f649697` was compared with Mahjong `2c20e23`.
The change preserved the contents of `App/` and `AppInfo.plist`. All three
projects, plists and shared schemes regenerated byte for byte from a clean
archive. All three unsigned generic iOS Release builds passed with the
identifiers and versions above. The existing DiscardFlight warning remains.

| Check | Local result |
| --- | --- |
| #52 and #54 | The UI source guard passed. 293 root Swift package tests, 40 shared room tests, both mixed-version Mahjong loopback directions and 301 Mahjong CI simulator tests passed. The new literal archive test reads both saved hands, rack order, clock, allowance and trial history through two launches. |
| #55, #59 and #65 | The host identifies the member and game position before handing over an army. Regression coverage includes two simultaneous vacancies, duplicate names and a remapped roster. Background, failed and waiting browsers invalidate old discoveries. The room advertises open, full, returning or replacement status. Full rooms disable the destructive switch in both apps. Availability is a hint. The host decides at join time. |
| #60 and #61 | A malformed seat entry reproduced a blocked join before the fix. Both apps now preserve valid reservations and back up the damaged file. The new practice tests cover a damaged game, a truncated archive, valid sibling games and the remaining allowance. Only Board Games and Card Games opt into repair. An unreadable outer archive still needs its backup for investigation. |
| #61 and #68 | Each [two-process check](HostRelaunch.md) passed on the 17e simulator. The second process verified the original room, host key, seat, turn and exact guest view after one acknowledged move. Gomoku finished and swapped colors. Big Two finished with two computer seats, matching scores and a fresh deal. Both cleared the host checkpoint. A separate restore test preserved duplicate public result names after a guest left. |
| #56–#68 | BoardGamesCI passed 171 tests and CardGamesCI passed 76. Each local StoreKit plan passed four tests. Counts overlap across schemes. No test was skipped. |
| #71 and #72 | [Store drafts and device steps](PhysicalAcceptance.md) are ready for review. [Path predictions](RepositoryLayout.md#check-path-conditions-before-a-move) cover the root and proposed paths. No folders or integrations moved. |

The eight Mahjong UI cases passed across the 17e, Duo and iPad Pro 13-inch
(M5) on 27.3. The comparator matched all 25 reference frames to themselves
and rejected a pair of exports omitting the same two iPad frames.
All 25 candidate frames differed when including system chrome. The iPad
home indicator faded between runs. Outside the documented system regions,
20 matched exactly. English, Spanish and Simplified Chinese home scenes
differed on 121, 70 and 55 pixels respectively by at most 2/255 per channel.
Two Duo tabletop frames differed on 90 pixels each by at most 7/255 and
matched the prior candidate outside the system regions. No visible change
to Mahjong content, controls or geometry was identified in these scenes.

Reviewing the Xcode result bundles exposed two test setup warnings in
Mahjong and a Card Games audio warning. In `f12ef63` the two StoreKit
fixtures start the transaction listener on the purchasing instance. The
offline relaunch still checks the cache before starting any listener.
The 61-test purchase and presentation plan and the two isolated tests
passed with no runtime warnings. No Mahjong shipping file changed.

At `cf6e422` the Big Two tap sound starts on a dedicated actor. The
76-test Card Games scheme, all four phone UI tests and the folded Duo
test passed again without the main-thread audio warning. The clean
unsigned Card Games Release build passed. Three Board Games UI cases
also passed for the guest lobby, an unavailable invitation during play
and computer chess practice recovery. All 17 final Xcode result bundles
reported zero failures, skips and runtime warnings. The app compiler
warning described above is separate. Verify actual sounds, haptics
and the silent switch on physical devices.

## Full rooms and host recovery (#55, #59, #61, #62)

At `1341a56`, all 41 shared tests passed on macOS. The full-room
loopback test created a separate session for each of 2, 3, 4, 6 and 8
players. The host lost a request before handling it, then the guest
lost the acknowledgement after an explicit retry. Both losses led to
a new connection. Each player retained the correct private hand and
turn. Every session finished with the same ordered, duplicate-free
history. These endpoints bypass radio discovery.

A restored host can wait for automatic recovery or retry discovery.
The listener tests cover both paths and existing socket survival.
Two applicants with the same nickname now see distinct seat request
numbers. The host can match one number to the intended player, including
in the confirmation and VoiceOver value. The socket test admitted only
the selected applicant and verified both directions of the earlier
approval message format. The number identifies a pending request.
The reservation token remains private.

At `15142e8` both simulator apps passed [separate process restarts](HostRelaunch.md)
after an acknowledged move. The new process restored the position,
finished and rematched. The Board Games home screen now offers local
move sounds. The cue test covers a committed move, a muted or inactive
view, a jump in history, undo and a Junqi resignation. Physical sound,
haptic and network permission checks remain open.

At `53e007e`, the test for Junqi replay scopes its query to the replay
board. The simulator exposes the live board behind the sheet with the
same piece IDs. The test checked orientation after flipping the live
board, moved back in history, then resigned and rematched. The Gomoku
test also checked that resizing clears a pending preview. The waiting
room scrolls, Junqi previews include seating details and the host only
offers supported Chinese Checkers configurations.

Both apps also passed an [upgrade in place](HostRelaunch.md#upgrade-between-builds)
on the 17e simulator. The earlier build at `11d8aa5` saved an acknowledged
move in 1.0.0 (1). The new build at `53e007e` launched in a separate process
as 1.0.1 (2) using the same QA identity. Both sessions restored the host
key, seat, turn and exact guest view, finished and rematched. The version
overrides applied to these fixtures only. A signed upgrade remains untested.

### Mahjong comparison

The source guard passed against `2c20e23`. The app source, assets,
strings and plist are unchanged. The 293 root Swift package tests and
both mixed-version hand recovery directions passed. The eight UI
tests passed on the same three iOS and iPadOS 27.3 simulators.

All 25 full-frame comparisons reported changes including system chrome.
Outside the documented system regions, 18 matched exactly. Three phone
scenes varied on 55–77 pixels by at most 2/255 per channel. Four Duo
tabletop scenes varied on 12, 62, 90 and 6,055 pixels respectively.
The largest difference was 7/255. In the last scene 5,965 of the pixels
changed by only 1/255 compared with the previous checkpoint, and the
remaining 90 matched it. Both tablet scenes matched outside system
regions. A second reviewer checked the new differences in the original
screenshots, including the folded chow selector, replacement tile and
Spanish lacquer table. No visible change to game content, layout,
selection or controls was identified in the tested scenes.

### Final local checks

The verified app revision is `53e007e`. Board Games rebuilt after the
replay change. Card Games and Mahjong have identical app and package
sources to the three-product Release run at `15142e8`. All three
unsigned Release builds passed. The original compiler warning at
`App/DiscardFlight.swift:71` remains. The local routing predictor
passed seven self-tests and selected all three apps for the shared
package change. No live settings changed.

| Simulator checks | Mahjong | Board Games | Card Games |
| --- | ---: | ---: | ---: |
| CI scheme | 301 | 173 | 77 |
| Purchase and presentation plan | 61 | 4 | 4 |
| Focused UI tests | 8 | 10 | 5 |

The 22 final result bundles include four same-version restart steps
and four upgrade steps. They recorded zero failures, skipped tests or
runtime warnings. The corrected Junqi case passed both alone and in
the full eight-case Board Games phone rerun. Shared package tests
repeat across schemes. The counts are per run.

## Remaining work

- #57, #58 and #69 have [manual Cloud validation](CloudRouting.md#mahjong-integration-check)
  and a [Board Games beta record](BoardGamesRelease.md). GitHub showed no
  Apple checks on the merge commit. Cloud and upload histories were checked
  after the rename. A future Mahjong upload needs a new version.
  Card Games distribution remains deferred.
- #54–#68 and #71 need [physical runs and release evidence](PhysicalAcceptance.md).
  Prioritize a two-phone offline Gomoku game, then larger tables and private
  games. Check accessibility, sounds, recovery and real test accounts.
- #70 has an [offline experiment and candidate comparisons](FamilyPlaytests.md).
  Collect real playgroup and pricing feedback before choosing an addition.
- #73 and #76 merged. Finish the [integration checks](BoardGamesRelease.md#integration-checklist-for-73)
  for the separate [Mahjong move](RepositoryLayout.md), including the two
  main-branch Cloud project paths after merge.
