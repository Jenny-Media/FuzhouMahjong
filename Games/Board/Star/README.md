# 跳棋 · Chinese Checkers

Each player races ten marbles to the opposite camp. The first player to
occupy all ten holes there with their own marbles wins immediately. An
opponent in the camp still occupies that hole. Players may enter, cross and
leave any camp, including their own destination.

## Seats

Camp 0 is the bottom arm of an unrotated board. Count clockwise in 60°
steps. A seat's destination lies three arms from home. The order in each
row follows game seats starting with 0.

| Seats | Homes | Destinations |
| --- | --- | --- |
| 2 | 0, 3 | 3, 0 |
| 3 | 0, 2, 4 | 3, 5, 1 |
| 4 | 0, 1, 3, 4 | 3, 4, 0, 1 |
| 6 | 0, 1, 2, 3, 4, 5 | 3, 4, 5, 0, 1, 2 |

Seat 0 opens the first round. Seats play in ascending order, wrapping to 0.
Skip a seat with no legal move. On a rematch everyone keeps their camp and
the next seat opens. A viewer can put their home at the bottom by passing
`-game.homeCamp(for: seat)` to `StarBoard` as its clockwise rotation.
Moves always use the original `StarPoint` coordinates.

## One turn

1. Choose one of your own marbles.
2. Either step into one adjacent empty hole, or jump over an adjacent
   marble into the empty hole immediately beyond it. All six directions
   and all marble colors are valid. Jumped marbles stay in place.
3. A step ends the route. After each jump, stop or jump again with the
   same marble. The direction may change. The origin and earlier landings
   cannot be revisited. Long jumps and mixed step and jump routes are illegal.
4. Tap the landing or drag the marble there. For example, the opening jump from
   `(-4, 6)` over `(-4, 5)` to `(-4, 4)` has two points in its path,
   the origin and the landing.

Keep `StarSelection` on the selecting device. Mark every reachable hole,
using a shortest legal route for each destination. A tap on the original
marble cancels the selection. Clear it on seat, turn, board or connection changes.
Submit one `StarMove` containing the complete path. The host verifies the
acting seat and every segment before changing the board.

## Changing a move

In **Confirm Move**, you can change the landing or cancel the preview before
you submit it. Other devices never see the preview. A multi-jump route counts
as one move.

| Mode | Undo during play |
| --- | --- |
| Pass and Play | Undo the last move once, including every jump in the route. |
| Computer practice | When your turn returns, undo your last move and all computer replies to it. |
| Nearby | A submitted move is final, even in a two-player game. |

## End of play

Players cannot offer a draw in any mode. The game ends in a draw if nobody
can move or the total number of moves reaches 120 times the number of seats
(240 moves for two players). A win on the final move takes precedence.

Resignation ends the round. In a duel the other player wins. In a larger
game the result records which player resigned and awards no winner.

## Computer, saves and verification

The computer checks every adjacent step and searches reachable jump
landings in order of fewest jumps. It prioritizes a winning move, then
weighs progress toward open destination holes, camp entry, central routes
and recent reversals. Equal choices follow a fixed traversal order.

Saves contain the seat count, opening seat, routes and any off-board end
decision. Route coordinates are indices 0 through 120 ordered by row
`r`, then file `q`. Decoding replays every move to recover the turn,
occupancy and result. Replay starts at move 0 and includes any off-board
result at the final move. `StarCore` can replay a draw by agreement from a
save. The app's `StarMatch` rejects draw and undo requests during play.

Run `swift test` in this directory. The fixtures exercise all seating layouts,
opponent jumps, route editing, illegal final landings, an occupied target
camp, a complete three-seat win, undo, the turn limit, rematches, computer
moves and save validation.
