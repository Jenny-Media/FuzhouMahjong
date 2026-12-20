# BoardKit

Swift 6 primitives for board games. Run `swift test` from this directory.

## Rendering and input

Build one `BoardGrid` or `StarBoard` per viewer. Keep moves in canonical
coordinates. A grid can flip 180°, and a star can rotate in 60° steps. Feed
local view coordinates to `hitTest` and draw pieces at `center`. On grids,
place accessibility buttons in `hitTarget` so the outer rim stays tappable.
The app supplies localized piece and position names, selection feedback and
a visible last-move marker.

Pass legal taps and drag updates to `BoardSelection`. A second tap on the same
point or a drag ending at the preview returns the proposed move. Cancel on
board changes, lost input permission, rotation or entry into replay. Validate
the proposed move again through the game.

## History and agreement

Use `BoardReplay(publicMoves:)` for already-visible moves and replay its
`visibleMoves` through the game's rules. For a game with hidden information,
build the replay on the host using `init(privateMoves:gameEnded:project:)`.
During play the replay is empty. After play the projection decides what each
viewer may see. Keep the source history out of guest snapshots.

Apply `BoardAgreement.Action` on the host with the seat and revision checked
by the room. The game supplies the permitted requests. Undo and draw require
all players' approval. A request can be withdrawn or declined. Either player
may resign during play. Commit a returned effect through the game's own
rules atomically with the agreement change. Call `positionChanged()` after
each move and on rematch to expire earlier requests.

## Timed games

Use `BoardClock` only for a timed ruleset. On the host, start the active
seat and advance by elapsed seconds before each action. Check `expiredSeat`
before applying a move. Call `finishTurn()` once per accepted move to credit
the increment, then start the next seat. Pause before saving or disconnecting.
The game decides the result of a timeout.
