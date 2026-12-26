# 同桌棋院 · Board Games

Track the first TestFlight build and launch in the [1.0 release checklist](../../QA/BoardGamesRelease.md).

Open [PlayTogether.xcworkspace](../../PlayTogether.xcworkspace) and select
`BoardGames`. The app uses iOS 17 or later and the local [Gomoku](../../Games/Board/Gomoku/README.md),
[Go](../../Games/Board/Go/README.md),
[Xiangqi](../../Games/Board/Xiangqi/README.md),
[Chinese Checkers](../../Games/Board/Star/README.md),
[Junqi](../../Games/Board/Junqi/README.md) and
[Chess](../../Games/Board/Chess/README.md) rules.
Run `xcodegen generate --spec Apps/BoardGames/project.yml` from the repository
root after changing targets or adding files. Keep Mahjong at its existing path.

| Scheme | Purpose |
| --- | --- |
| `BoardGames` | Regular app and `BoardGames` plan for app and UI tests |
| `BoardGamesCI` | App tests plus all rules engines, BoardKit, room and purchase policy suites |
| `BoardGamesPurchases` | Debug only local StoreKit catalog and `BoardPurchases` plan |

Use a separate validation bundle suffix when running tests alongside existing
installs. Set the same suffix on both QA builds. Public QR codes use
`board-games://join/<UUID>`. In-app scanning accepts the public scheme, while
system routing in QA uses the scheme registered by that build. Bonjour uses
`_boards._tcp`. Each app owns its purchase products, license cache and saves.
Prices in the local fixture are for automated testing.

## Play

On first launch, choose 简体中文, 繁體中文, English or Español. The globe on
the home screen changes this app's language independently of Card Games
and the device. Choose one of the six illustrated boards to see its
rules, available modes and setup options. Switching games in setup keeps
the mode. At a local result, rematch or choose a new game. Shared-screen
Junqi always uses 翻棋. The gear opens feedback, purchase, support and
privacy settings.

Tap your nickname to edit it, refresh suggestions or page through family
titles. Only Save changes your name. New names can use up to 12 characters
and 240 UTF-8 bytes. Existing names up to 18 characters still work. Name
changes apply to new memberships. A returning seat keeps the name it had
when it joined. People sharing a name have distinct room numbers.

The home screen offers the latest dated practice and a list when there
are multiple saves or an older undated save. Five new computer practice
games are free per local day across all six titles. Resuming is free. Starting
over requires confirmation before replacing a save. Junqi variants and Go
sizes have separate slots. All player counts in Chinese Checkers share
one slot, so you can resume a four-player game while choosing a new
two-player game.

In Gomoku and Go, tap once or drag to an intersection and lift. In Xiangqi,
tap a piece and its destination, or drag it there. The current side faces the player in
shared-screen mode. Each nearby player sees their own side at the bottom.
The family rules simplify perpetual check and chase. Flip the board
without changing seats. Replay shows the stone sequence as it was when opened.
The live game continues and closing replay returns to its current state.

**Instant** is the default. Tap or drag to play without a countdown. Set
**Confirm Move** in Settings or at the table to preview on this
device in all six games. Choose another destination, cancel, or confirm
immediately. Only the confirmation button submits a preview. Changing
modes, flipping the board, leaving the foreground or changing the active
position clears it. A waiting member coming or going preserves it. The board has its own space so status, messages and controls
cannot shift the grid.

**Board magnifier** is on by default for Gomoku, Go, Xiangqi, Chinese Checkers
and Chess. Hold for about 120 ms to see the target and its neighbors at 2×.
The window adapts to the available space. Slide to aim and lift to use your
selected move mode. Toggle it in Settings or in Move controls.

Junqi uses the tile's own animation without a magnifier. In Instant mode,
hold a covered piece for 350 ms and release on the same piece to reveal it.
Sliding away cancels the reveal. In Confirm Move, select a tile and tap Reveal.

Move sounds are on by default. The switch in Settings affects only this device. Previewing, undoing or replaying a move
is silent. The app respects Silent mode.

In computer practice, leaving preserves the match. Undo returns to the previous
human decision. In shared or nearby Gomoku, Go, Chess and Xiangqi the player who moved last can
request a takeback. The opponent may agree, decline or play on. Both devices
need a build with undo support. A new host or guest hides the control when
the other device lacks support. Gomoku uses freestyle rules with no clock.
Xiangqi players may also offer a draw. A replacement cancels pending offers.
Reconnecting to your own seat preserves them. Practice saves are independent
and share the app's daily allowance.

## Nearby rooms

Choose **Create Room** on Home to host immediately. The first room uses
Gomoku. Later rooms default to the last game you hosted. Invite friends
with the code, QR or share link. **Change Game** lets you change games,
board sizes, variants or player counts in the waiting room. Tap **Done**
to share the rules without starting or disconnecting anyone. Only the
host needs an active trial or lifetime unlock to open a new room.

Choose **Join Room** on Home to browse nearby rooms, scan a QR code or
enter an invitation code. Check the host, game and whether new members
will have to wait. Joining is free.

With exactly enough available players, tap **Start Game** directly. For a
duel, the host can swap who starts. The room never starts automatically.
Check teams for four-player Junqi. Choose players when there are extra
people or computer seats. Resting members are excluded. A disconnected
seat stays reserved until explicitly released.

The host edits the next lineup privately. Everyone else keeps the current
result until a new round starts.

- **再来一局** keeps the same people, rules and computers, with the usual
  rotation of sides or starting turn.
- **更换棋手** lets you pick different players for the same game. A request takes
  priority in suggestions, followed by waiting time and room order.
- **更换游戏** lets you change the rules, size, number of players or game. Check
  the selected and waiting names before starting. A change in availability
  during editing requires another review. Browsing a different game and
  coming back preserves the seat order and any places left vacant.

Guests can ask to play, withdraw a request, rest until they return or
suggest a game. Up to six people can stay connected. Offline reservations
count toward that limit. Chinese Checkers computers use separate places
and require at least two human players. Hosts can sit out and still manage
the room, except in Junqi, where the host plays and all seats are human.
Waiting members can watch the public board, step through recent moves, return
to live play and request a seat. When a round ends, an open spectator
view stays on the final move until the viewer returns to the room or a
new round starts. Only Gomoku offers a replay to members arriving after
the result. Older hosts may return the viewer to the room at the end.
Players alone receive their playable positions. Junqi withholds the board
during deployment and masks private ranks in live play and replay.

On iPhone Duo in Book, the board occupies the left pane. In Tabletop the
board defaults to the lower pane for players and the upper pane for viewers.
Use Board Position to choose either pane or return to Automatic. Separate
preferences for playing and watching persist on this device. Rotating or
changing the pane keeps an unconfirmed move when the turn is unchanged.
From any game, Play Nearby offers Create Room and Join Room. The browser
lists the chosen game first and keeps other rooms available.

An active player's disconnection pauses play. A waiting player's absence
does not. Rejoin on the original device. The invitation checks again while
the previous connection closes. Use **Search Again** if the seat still looks busy.
Returning to a reserved seat uses the room nickname shown in the preview.
After the host releases a reservation, join with your current nickname.

While disconnected, **Return Home** only exits on this device. The host
may still hold your seat and wait for you. Reconnect before choosing
**Leave Room** to give up your seat. Once the host receives an active
player’s departure, the room shows their place as locked until the host
chooses **Room → End Round**. A new or returning guest can wait in another
open place if one is available. Ending the round keeps everyone else in
the room and clears the locked place without scoring. In the lobby
or after a result, the host may explicitly release an offline reservation.
Wait for offline members to reconnect before changing rules, or release
their seats. To close the room for everyone, confirm **结束房间**.

Home shows one saved host room. Tap its card to return, continue, recover
or see the result. **Room Options** on the card also lets a host discard
the save without buying access or creating another room. **Create Room**
first shows the saved game and
room code. Resume it, cancel to keep both the save and your new setup, or
confirm **End Room and Create New**. Resuming a game in progress or
viewing a result stays free after a trial expires. Creating a new room
or resuming a lobby requires hosting access. The old save remains usable
if writing the replacement fails. A successful replacement ends recovery
for everyone in the old room. **Join Room** is only for guests. Check Wi-Fi and Local Network permission before retrying
a failed connection. New rooms use distinct
advertised game IDs. Earlier rooms and their checkpoints retain their
original rules, including the previous replacement approval flow. Finish
those rooms before creating a new one.

## Practice difficulty

Each game remembers Easy, Medium or Hard locally, starting at Medium.
Select a level in game setup or in the move menu during a game. The
host also controls the level of any computer seats in Chinese Checkers.
A change applies to the next computer decision and keeps the saved game.

| Game | Easy | Medium | Hard |
| --- | --- | --- | --- |
| Gomoku | Build own lines | Block wins and forks | Compare forcing moves and replies |
| Xiangqi | Seek captures | Consider material at risk | Read captures and recaptures |
| Chinese Checkers | Step or single jump | Plan multi-jump routes | Leave jumps for trailing pieces |
| Junqi | Prefer attacking | Evaluate visible battles | Protect the flag and avoid costly blind attacks |
| Chess | Search one ply | Two plies | Three plies |
| Go | Prefer captures | Save threatened chains | Read possible recaptures |

## Go

Choose 9×9, 13×13 or 19×19. Each size has its own practice save. All sizes
share one difficulty preference and the same daily allowance as other games.
To finish, pass on consecutive turns. Mark dead groups, check the area score
and accept on both sides. Any change cancels the previous approval. Resume
play if the players disagree. In practice the computer follows a pass with
a pass and accepts the human’s markings.

## Chess

Select a practice level on the home screen. Each move starts by choosing
a piece. Tap the destination once or drag directly there. On the last rank,
choose a queen, rook, bishop or knight before the move is sent. Games are
untimed. A third occurrence or the fifty-move rule draws automatically.

Try a nearby game with 1. a4 c5 2. Ra3 c4 3. Ra1 a6 4. b4. Lock and
unlock Black's phone before capturing en passant with cxb3. Finish with
5. f3 e5 6. g4 Qh4#. Compare both replays, then swap colors on rematch.

## Group games

Choose 2, 3, 4 or 6 seats for Chinese Checkers. Computer practice fills all
other seats. On a shared screen everyone takes a turn. For a nearby match
choose how many computer players to add, leaving at least two human places.
Each player sees their own camp at the bottom. A symbol on each marble and
a numbered goal distinguish the camps. Tap a marble, then tap a highlighted
destination or drag to it. The game finds a shortest legal route, including
multiple jumps. Replay advances by one complete turn at a time.

In Chinese Checkers, shared-screen players can undo the last move once.
In practice, undo takes back your move and the computer replies. Nearby
players can cancel a preview in **Confirm Move** but cannot take back a
submitted move. Draws are automatic. See the [rules](../../Games/Board/Star/README.md#end-of-play)
for the turn limit and blocked positions.

Try four devices in one room. Let two guests wait through a Gomoku game,
then start four-player Chinese Checkers. Check that each player sees their
own camp and the same turn. Disconnect a guest partway through choosing
a jump. The board must be unchanged when they return. Have them play
the complete route once and compare all four move counts. Repeat with
two people and two computers, then try a rotated opening on rematch.

## Junqi

Choose a variant before starting. 翻棋 lets two people share a screen.
For a private setup use one device per player or play against computers.
Each variant keeps an independent practice save. Swap two pieces in
your formation or shuffle it, then confirm. Only the completed formation
goes to the host. In 明棋 everyone sees the ranks after the last player
confirms. In 暗棋 the opponent's ranks stay hidden. The host resolves
battles. In Instant mode, hold a covered piece for 350 ms and release
on the same piece. Lifting early or sliding off cancels. VoiceOver can
activate a covered piece without holding. In Confirm Move mode, select a
covered piece and tap Reveal. A hold cannot bypass confirmation. The
preview never shows a rank or battle result. Tap or drag to move normally.

For a team test, invite four players and a fifth waiting member. Compare
opposite partners in 四暗 and 双明 before and after all four confirm.
Only 双明 shares a partner's ranks after setup. Repeat after locking and
rejoining. Compare the battle result and each player's replay. The
waiting member should see no board until setup completes and no private ranks in live play or replay. The first flag capture
ends the team game under the current family rules.

## Two-phone acceptance run

Record the source revision, version and build, both models and OS versions,
languages, network state and purchase fixtures in the [milestone log](../../QA/PlayTogetherMilestone.md).
Use the test catalog on the host to start a trial before disconnecting from
the internet. Use a free guest. For the offline run keep Wi-Fi enabled on both
devices with cellular data off and no shared access point.

1. Host a room. On the other phone check the rules before joining by QR. Start
   another game with a four-character code. Verify the other app's rooms and
   invitation links cannot be used.
2. Choose Confirm Move, tap H8, wait five seconds and cancel. Check that
   White never sees a stone or gets a turn. Switch back to Instant.
   Play black at H8, white at H9 and black at I8. Lock and unlock the guest.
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
