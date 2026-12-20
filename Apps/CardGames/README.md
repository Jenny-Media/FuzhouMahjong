# 同桌纸牌 · Card Games

Open [PlayTogether.xcworkspace](../../PlayTogether.xcworkspace) and select
`CardGames` for iOS 17 or later. Regenerate at the repository root with
`xcodegen generate --spec Apps/CardGames/project.yml`.

| Scheme | Use |
| --- | --- |
| `CardGames` | App and UI tests with the `CardGames` plan |
| `CardGamesCI` | App, [CardKit](../../Packages/CardKit/README.md), Big Two, shared room and access suites |
| `CardGamesPurchases` | Debug StoreKit catalog and the `CardPurchases` plan |

## Play a hand

Choose 简体中文, 繁體中文, English or Español on first launch. Use the globe
on the home screen to change the language independently of Board Games
and the device.

Start Big Two practice against three computers or invite two to four
people including the host. The host chooses how many human seats to
reserve. Computers fill the rest. The [rules and scoring](../../Games/Card/BigTwo/README.md)
are available from home, the lobby and the table. Every seat starts with
13 cards. The first play must include 3♦.

Drag a single card onto the table to play it. For a combination, tap the
cards to select them and drag any selected card to the table, or tap Play.
An invalid drop leaves the hand unchanged. Hint suggests a legal play or pass.
Use Quick Undo within 2.5 seconds, or 5 with VoiceOver, to cancel a play
or pass. The game only sends it after that window. Back, leaving the
foreground or a room revision change cancels an unsent play. On a folded
display only the private pane shows the pending card faces.

Select one card and use the sorting menu or VoiceOver
actions to move it. The selection and order stay on this device. Each
guest sees only their own hand, public plays, scores and remaining counts.

Leaving solo practice saves the hand. To recover a hosted game after a
restart, open Nearby and resume the previous table. Rejoin on the same
device. A released seat loses its reservation. A replacement takes over
the remaining hand and starts a fresh series for everyone's scores.
If discovery is unavailable after a restart, check Wi-Fi and Local Network
access and retry with the original seats intact. When transferring a seat,
compare the seat request number on both devices before approving. People
can share a nickname. The room's invitation code is the same for everyone.

## Test setup

Public links use `card-games://join/<UUID>`. In-app scans accept the
public scheme. For a parallel QA install set `VALIDATION_BUNDLE_SUFFIX`
and use that suffix on the registered system scheme too. Discovery uses
`_cards._tcp`. Never put another app's purchase IDs or recovery keys here.

The provisional catalog uses an independent trial and lifetime unlock.
A free player can start two practice hands a day. Joining, reconnecting
and resuming a hand do not require payment. Verify the real terms and
pricing separately. Use the [physical test sheet](../../QA/PhysicalAcceptance.md)
for the offline group run and [routing checks](../../QA/CloudRouting.md)
for Cloud evidence.
