# 中国象棋 · Xiangqi

This is an untimed family ruleset for two players. Red moves first. One move
relocates a piece to a different intersection, capturing an enemy piece if
present. A player must leave their own general safe. The generals may never
face each other along an open file. Play ends before a general is captured.

## Movement

- The general moves one point horizontally or vertically within its own
  three-by-three palace. An advisor moves one point diagonally in that palace.
- An elephant moves two points diagonally, stays on its own side of the river
  and needs an empty midpoint.
- A horse moves two points along one axis and one along the other. Its first
  orthogonal step along the longer axis must be clear.
- A chariot moves horizontally or vertically along a clear line.
- A cannon moves like a chariot to empty points. To capture, it must jump
  exactly one intervening piece of either side.
- A soldier advances one point. After crossing the river, it can also move
  one point to either side. It never moves backward.

The board has nine files and ten ranks. In the game model, black starts at
row 0 and red at row 9. Columns increase from 0 to 8 from red's left. The
river separates rows 4 and 5. Palaces span columns 3 through 5 in the three
ranks nearest each side.

## Ending a game

The player with no legal move loses, both in check (checkmate) and out of
check (stalemate). A player can resign even on the other player's turn.
The players can also agree to a draw.

For repeated positions this game uses a simplified rule for family play.
The same pieces by kind and color on the same points with the same side to
move count as the same position. At the third occurrence, inspect all moves
since the first occurrence, including both intervening cycles.

1. A side giving check on every one of its turns loses if the other did not
   also give perpetual check. Mutual perpetual check draws.
2. Otherwise, a side making a chase on every one of its turns loses if the
   other side did not also do so. A chase means the just-moved horse, chariot
   or cannon could legally capture the same individual enemy horse, chariot
   or cannon if allowed to move again. Protected targets count. Discovered
   threats from other pieces do not count. Alternating between two horses
   does not qualify, even if the horses look identical.
3. All other repetitions draw. A game also draws after 120 consecutive turns
   without a capture, counting one player's move as one turn. Immobilization
   and repetition take precedence on the final turn.

For example, with generals at (9,4) and (0,4) and a red soldier at (5,4),
a red chariot moving between (1,3) and (1,4) can keep checking as the black
general alternates between (0,4) and (0,3). Repeating that cycle twice costs
red the game. In a separate position with the same generals and soldier, a
red chariot shuttling between (6,0) and (6,2) chases a black horse moving
between (3,2) and (4,0). The same penalty applies after two cycles.

## XiangqiCore

Seat 0 starts as red and the seats exchange colors on rematch. A saved game
contains the red seat, ordered moves and any resignation or agreed draw.
Decoding replays those moves from the opening, rejecting illegal actions and
recomputing the board, checks, repetition and final result. An undo reverses
one move or the latest resignation or agreed draw. The room or app handles
consent. Replay takes a move count, with zero showing the starting position.

Computer practice uses a deterministic opponent. It takes an immediate win,
then ranks moves by the value captured, the opponent's best available capture,
check, progress and central control. Ties follow source and destination in
row order. Run `swift test` from this directory to exercise the package.
