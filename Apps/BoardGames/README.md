# 同桌棋院 · Board Games

Open [PlayTogether.xcworkspace](../../PlayTogether.xcworkspace) and select
`BoardGames`. The app uses iOS 17 or later and the local [Gomoku](../../Games/Board/Gomoku/README.md)
and [Xiangqi](../../Games/Board/Xiangqi/README.md) rules.
Run `xcodegen generate --spec Apps/BoardGames/project.yml` from the repository
root after changing targets or adding files. Keep Mahjong at its existing path.

| Scheme | Purpose |
| --- | --- |
| `BoardGames` | Regular app and `BoardGames` plan for app and UI tests |
| `BoardGamesCI` | App tests plus both rules engines, BoardKit, room and purchase policy suites |
| `BoardGamesPurchases` | Debug only local StoreKit catalog and `BoardPurchases` plan |

Use a separate validation bundle suffix when running tests alongside existing
installs. Set the same suffix on both QA builds. Public QR codes use
`board-games://join/<UUID>`. In-app scanning accepts the public scheme, while
system routing in QA uses the scheme registered by that build. Bonjour uses
`_boards._tcp`. Each app owns its purchase products, license cache and saves.
Prices in the local fixture are for automated testing.

## Play

Pick a game before choosing a mode. Tap a Gomoku intersection to preview
and tap it again to confirm. In Xiangqi, choose a piece, select a marked
destination and tap again to commit. The current side faces the player in
shared-screen mode. Each nearby player sees their own side at the bottom.
The family rules simplify perpetual check and chase. Flip the board
without changing seats. Replay shows the stone sequence as it was when opened.
The live game continues and closing replay returns to its current state.

In computer practice, leaving preserves the match. Undo returns to the previous
human decision. In a shared or nearby game, the player who moved last can
request a takeback. The opponent may agree, decline or play on. Both devices
need a build with undo support. A new host or guest hides the control when
the other device lacks support. Gomoku uses freestyle rules with no clock.
Xiangqi players may also offer a draw. A replacement cancels pending offers.
Reconnecting to your own seat preserves them. Practice saves are independent
and share the app's daily allowance. Both nearby games use the same invitation
and host recovery slot. After a result the host may rematch or choose the other
title if supported by everyone. Wait for offline players to reconnect or
explicitly release the seat.

## Two-phone acceptance run

Record the source revision, version and build, both models and OS versions,
languages, network state and purchase fixtures in the [milestone log](../../QA/PlayTogetherMilestone.md).
Use the test catalog on the host to start a trial before disconnecting from
the internet. Use a free guest. For the offline run keep Wi-Fi enabled on both
devices with cellular data off and no shared access point.

1. Host a room. On the other phone check the rules before joining by QR. Start
   another game with a four-character code. Verify the other app's rooms and
   invitation links cannot be used.
2. Play black at H8, white at H9 and black at I8. Lock and unlock the guest.
   Check the same three stones, seat, turn and names on both devices. Try an
   undo request, first declining and then accepting it.
3. Interrupt the host before and after a confirmed placement. Relaunch and
   choose to resume. Rejoin with the guest's original phone. Inspect both
   positions and verify the interrupted move appears at most once. Check
   missing-host feedback and retry.
4. Finish a line of five, compare the result, replay the final move and
   rematch. Check black changes sides. Verify a missing invitation preserves
   the active board. End the game and confirm the save has been removed.
5. Repeat with the local network permission denied, then restored. Check
   VoiceOver, Reduce Motion and independent languages. Recheck a saved
   Mahjong hand and invitation using the same shared package revision.
6. At a Gomoku result, switch to Xiangqi. Keep the same invitation. Send a
   takeback, interrupt the guest, reopen and accept. Play to a result. Compare
   move order and position, then rematch and verify the guest starts as red.

Keep physical results separate from simulator, loopback and TestFlight records.
