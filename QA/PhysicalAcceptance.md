# Physical acceptance and independent releases (#71)

Record device, Cloud and distribution results separately. For prior
Mahjong builds see [the live history](CloudRouting.md#actual-runs-before-migration). Copy the sheet
for each candidate. Keep [simulator and loopback evidence](PlayTogetherMilestone.md)
separate. A pass requires the observed outcome on the named devices.

Before the physical run, [exercise host recovery in separate simulator
processes](HostRelaunch.md). Keep that evidence under automation.

## Candidate record

| Product and scheme | Bundle ID before any QA suffix | Example release tag |
| --- | --- | --- |
| Mahjong · `FuzhouMahjong` | `media.jenny.FuzhouMahjong` | `mahjong-v1.7.0` |
| Board Games · `BoardGames` | `media.jenny.BoardGames` | `boardgames-v1.0.0` |
| Card Games · `CardGames` | `media.jenny.CardGames` | `cardgames-v1.0.0` |

Record the actual installed version and build. The tag examples reserve no
versions. Give each run an ID and repeat rows for every device and rerun.

| Run / date | App / bundle ID | Version (build) / source SHA | Install source | Device model / OS build | Seat / language / access |
| --- | --- | --- | --- | --- | --- |
| — | — | — | — | — | — |

Use approved test devices and accounts. Keep personal saves intact. For
Mahjong upgrade coverage use a disposable test save and matching bundle
identity across versions. A separate QA install cannot prove an upgrade.

### First Board Games and Card Games device runs

For a development-only dry run, first verify which bundle suffix can
be signed with the existing development setup. Keep the approved suffix
fixed through the restart. On the host use the Debug Run action of
`BoardGamesPurchases` or `CardGamesPurchases` with its corresponding
`PurchaseTests/*.storekit` file. Confirm the local test environment
before activating the fixture. Use a separate free guest with no unlock.
An app installed outside that Run action may have no products available.
Mark the run as a local fixture even when it runs on real hardware.

Compare the host's room code before and after recovery. Have the free
guest interrupt play without tapping Leave. On reconnect, check their
original position and the host's ability to continue. A full room should
disable switching from another active game. When an original player is
offline the preview should say that only returning players may rejoin.
If the host deliberately opens the seat, the preview should indicate that a
replacement needs approval. Before approving a replacement in a private
game, read the room seat, game position and nickname on the host's screen.
Test this last step only with disposable game positions. Use two applicants
with the same nickname. Compare the seat request numbers on the host and
guest screens and in the VoiceOver confirmation. Approve the second one
for the only open seat. Verify the first receives no cards or ranks.
Earlier builds may lack request numbers. Cancel ambiguous requests and
use distinct nicknames on those builds.

Restore a paused host while local networking is unavailable. Check that
the host can see the network hint, Settings and Retry. Restore access and
check automatic recovery. Repeat using Retry and confirm that known guests
return to their original seats without receiving a new invitation.

## Offline run

1. Record the network state on **each device**. Turn cellular data off,
   leave Wi-Fi on and disconnect from access points and hotspots. Confirm
   there is no internet route. Keep this state through the rematch.
2. Deny Local Network access, observe the guidance, then restore permission
   and retry. Deny camera access and use the short code. Restore camera
   access and scan the host QR **inside the app**. Verify both joins, the
   rules preview and rejection of another product’s QR. Board and Card QA
   builds share public QR schemes with release builds. Check system links
   separately against the installed scheme.
3. Use a free guest and different languages on host and guest. Check the
   turn, primary action, private information and results with VoiceOver,
   large text and Reduce Motion. Check sound and haptics on supported devices.
   For Board Games and Card Games, set the system to English. Choose
   繁體中文 in one game and 简体中文 in the other. Relaunch both. Change one
   through the globe and verify the other game and the device keep their settings.
   Try a legal drag, an invalid drop and a tap. In Board Games, verify an
   Instant move arrives exactly once. Set only the mover to Confirm Move.
   Change the destination, wait at least five seconds and cancel. In Card Games,
   undo a legal play before the ring runs out. In both cases, verify the other
   devices retain the same turn, move count and public position. Background
   the mover with a preview or countdown active and verify no move is sent.
   Repeat and let the move complete. Exactly one move should arrive.
   In Board Games, turn off move sounds on one device. Check the other device
   still plays a single tap per move. Preview, undo, replay and resign should
   be quiet on both. Check Silent mode and relaunch with the saved preference.
4. Lock a guest on their turn. Unlock and rejoin on the original phone
   without releasing the seat. Compare state on every screen. Interrupt the
   host around a confirmed action and relaunch as described below.
5. Finish a game. Compare scores or winner, rematch, then end the session
   and return to the nearby lobby. Confirm no stale playable room remains.
   Restore the original device settings after testing.

| Scenario | What to verify |
| --- | --- |
| [Mahjong](../README.md) | Resume an earlier solo hand with the same variant, tiles, order and appearance. Pair old host with new guest and reverse roles. Check existing invitations, a mixed human and computer deal, private tiles, guest seat recovery, settlement and next hand. Background and foreground the host. |
| Mahjong host with recovery | Force quit the host after a confirmed move, without leaving the table. Relaunch on the same device and tap **恢复上次牌桌** on Home. Verify the original invitation still works. Reconnect the guest and check the same seats, private hands, rules, turn and last confirmed move on both phones. The move must appear exactly once. Explicitly end the table and relaunch to verify the save is gone. |
| Legacy Mahjong host without recovery | Force quit the host and relaunch. Only this older host should lose the table. Check that the guest can retry, cancel and join a fresh table. |
| [Board Games](../Apps/BoardGames/README.md) | Play two-phone 五子棋 through five in a row. Check turns, rematch colors and replay. With waiting enabled, add two guests, verify read-only live play, previous move, return to live and seat requests for waiting members and switch the group to four-person 跳棋. In Confirm Move, drag across multiple jumps and cancel, then tap the same destination and confirm. Compare move counts. Repeat with two humans and two computers. In 军棋, check an early lift or slide off cancels a flip. Check ranks stay private until the host accepts a release or explicit confirmation. Verify changing hints and connection messages leave the board and confirm buttons in place. |
| Board Games practice and Go | Compare the three practice levels and switch games to check each saved level. In 围棋, drag on 19×19, capture and request a takeback. Pass on both phones, mark dead groups, reconnect before the other player approves, change a proposal and confirm that both sides must accept again. Resume, finish and swap colors. Check that an older client can still play Gomoku without being switched to Go. |
| [Big Two](../Games/Card/BigTwo/README.md) | Use four human devices, then two humans and two computers. Check 13 cards each, 3♦ opening, private reordering, three passes, scoring and carryover. The returning guest must recover exactly their cards, turn and score. Nobody sees an opponent’s hand, including via VoiceOver. |
| Board and Card host restart | Terminate the host app midgame without choosing Leave. Reopen the app (Home for Board Games, Nearby for Card Games), resume the saved room and reconnect guests. Check the same invite, seats, turn and last committed action with no duplicate. Explicitly ending the room should clear recovery. |

Record each check separately. Use pass, fail, blocked or pending. Keep
evidence private and omit account details, invite codes and hidden hands.

| Run | Scenario / step | Expected | Observed | Result | Evidence / defect / retest |
| --- | --- | --- | --- | --- | --- |
| — | — | — | — | Pending | — |

## Purchases and distribution

Use an authorized sandbox or TestFlight build and record the environment.
Test the free allowance and guest rejoin. Attempt activation offline and
check for recoverable feedback. Activate a trial online, disconnect and
relaunch. Verify cached hosting, expiry and uninterrupted active play.
Repeat with the lifetime unlock. Restore each online on a second device
with the same test account. Check that restoration preserves the trial
start and leaves both other apps unchanged. Local StoreKit fixtures cover
a separate test environment.

| Candidate | [Cloud runs](CloudRouting.md) / SHA / archive build | Processing | Internal group / tester install | Physical acceptance | Store materials | Review / publication |
| --- | --- | --- | --- | --- | --- | --- |
| Mahjong | Pending | Pending | Pending | Pending | Pending | Pending / pending |
| Board Games | 1.0.0 (19), `c1da832` | Complete | Internal and external testing | Room-first update pending | [Checklist](BoardGamesRelease.md) | Public version unsubmitted |
| Card Games | Pending | Pending | Pending | Pending | Pending | Pending / pending |

For each app check localized descriptions, promotional text, screenshots,
purchase terms, reviewer notes, TestFlight instructions, support and privacy
URLs. Start with [Mahjong’s locale list](../Apps/Mahjong/AppStore/Localization/README.md),
[support](https://mj.jenny.media/support/) and [privacy](https://mj.jenny.media/privacy/).
Record separate approved URLs and materials for Board Games and Card Games.

### Board Games room first

Use the same new build on each device and disposable rooms. Record build,
OS, device model, app language, role, access and result. Build 19 reports
are a baseline. Each row below requires a new physical check.

| Check | Expected | Result |
| --- | --- | --- |
| Host | Create Room opens a waiting room directly. Share its code, link or QR. Change games before and after a friend joins. Everyone keeps the room code. | Pending |
| Guest | Join from Home with no game or save prompts. Join from setup with matching rooms first. Try scan, code and discovery, including a denied permission. | Pending |
| Start | Swap who moves first in a duel and start with a single tap. Check additional players, rest, seat requests, four-player Junqi teams and Chinese Checkers computers. | Pending |
| Recovery | Relaunch, use the Home card and reconnect. Cancel replacement without loss. End a round before switching games. Check rematch and changed seats. | Pending |
| Third device | Watch, rewind, background, reconnect and return to live play. Check that hidden Junqi ranks and private deployments never appear. | Pending |
| Practice and purchases | Start five games across titles. Resume for free. The sixth new game asks for access. Check daily reset, guest access, offline access, trial and restore. | Pending |
| Go | On 9×9, place one black stone and one white stone in opposite corners. Pass twice and check Black 1, White 8.5. Black approves once. White marks a stone dead and approves the revised score. Verify the game still needs Black’s approval. Black resumes play. Pass twice again, check the original scores and have both players approve. Verify White wins. | Pending |
| Layout | Check iPhone, iPad and Duo Book and Tabletop, rotation, large text and all four interface languages. | Pending |

### Board Games TestFlight 1.0.0 (7)

Use build 7 on both devices. Record the models, OS versions, languages,
access tiers and observed outcomes. Use disposable games when testing
departure or discard. Leave personal saves and purchase history intact.

| Check | Expected result | Observed |
| --- | --- | --- |
| Home and nickname | Choose an app language independently of system language. Change nickname, select a game and change your mind. Verify the home grid and saved practice on phone and tablet. | Pending |
| Free play | Join and rejoin free. Share one screen without limits. Start two free practice games across different titles, resume one, then check the third new game asks for access. | Pending |
| Purchases | With an eligible account, cancel first, then try the 14-day trial before lifetime. Verify restore and offline hosting. A used trial keeps its original expiry. | Pending |
| Nearby access | Host with Create Room. Join from home by discovery, code and QR. Deny then allow network access. Declining camera access still permits the code. | Pending |
| Room changes | Rematch, change players and switch from Gomoku to four-player Chinese Checkers and back. Try six players, computer seats, requests, suggestions, resting and a waiting player. | Pending |
| Recovery | Interrupt Wi-Fi and compare leaving while disconnected with leaving while connected. Check the host’s status and the guest’s seat after reconnecting. Relaunch the host and check Join Room → Resume game. | Pending |
| Information boundaries | No live position for waiting members. Verify the finished Gomoku replay and private Junqi ranks. Change the nickname while disconnected and check the returning seat. | Pending |
| Rules and input | Finish each game. Try all three practice levels, tap, drag, confirmation and VoiceOver. Check Go at all sizes, reconnect during scoring and edit a proposal. Try a small phone and iPad. | Pending |

### Board Games TestFlight 1.0.0 (1)

The owner reported four passing checks on iPhone on December 20, 2026.
Storefront, OS version, timing, cancellation and cross-device behavior
were not part of that report. Do not infer them from the installation.

Use the TestFlight install. Record the app language, storefront, device model
and iOS version without account details. Test the trial before the permanent
unlock on an eligible account. A lifetime entitlement can hide the trial.

| Check in order | Expected | Observed |
| --- | --- | --- |
| Free access | Pass and Play, join and rejoin work. Two new computer games are free per day across all games. Resume leaves the count unchanged. | Pending |
| Full access | A free 14-day offer and the localized one-time price appear. The US price is $4.99. | Pending |
| Cancel the purchase sheet | No access change or lost game. The purchase can be retried. | Pending |
| Start trial | The trial unlocks full access. | Passed on iPhone |
| Buy lifetime access | The one-time purchase unlocks full access. | Passed on iPhone |
| Restore purchases | Restore succeeds. | Passed on iPhone |
| Host without internet | An unlocked host can open a nearby room. | Passed on iPhone |
| Confirm persistence and expiry | After relaunch, unlimited practice and hosting remain available while entitled. Restoring the trial on another device preserves its original expiry. | Pending |

For product lookup errors, capture the exact text and storefront. Follow
[Apple's sandbox troubleshooting guide](https://developer.apple.com/documentation/technotes/tn3186-troubleshooting-in-app-purchases-availability-in-the-sandbox)
before changing any identifiers or prices.

## Store preparation and recovery

The [Board Games](BoardGamesStoreDraft.md) and [Big Two](CardGamesStoreDraft.md)
drafts cover the five proposed storefront locales, tester instructions and
gallery shots. Treat names, access terms and screenshots as proposals.
Use [the support checklist](SupportReadiness.md) before entering any new URL.

Tag the exact approved commit independently per product. Keep App Review
and publication as separate decisions. If a regression appears, hold that
candidate, identify affected consumers of shared code, and record the last
good tag and build. Prepare a corrected higher build with compatible saves
and entitlements. Repeat affected checks before resuming distribution.
