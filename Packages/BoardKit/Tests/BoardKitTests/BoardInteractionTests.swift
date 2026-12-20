import BoardKit
import Foundation
import XCTest

final class BoardInteractionTests: XCTestCase {
    func testTapChangesPreviewAndRequiresSecondLegalTapToCommit() {
        var input = BoardSelection<Int>()
        XCTAssertNil(input.tap(11, allowed: true))
        XCTAssertEqual(input.preview, 11)
        XCTAssertNil(input.tap(12, allowed: true))
        XCTAssertEqual(input.preview, 12)
        XCTAssertNil(input.tap(12, allowed: false))
        XCTAssertNil(input.preview)
        XCTAssertNil(input.tap(12, allowed: true))
        XCTAssertEqual(input.tap(12, allowed: true), 12)
        XCTAssertNil(input.preview)
    }

    func testDraggingOnlyCommitsAtTheLastLegalPreview() {
        var input = BoardSelection<Int>()
        input.drag(over: 1, allowed: true)
        input.drag(over: nil, allowed: false)
        XCTAssertNil(input.preview)
        XCTAssertNil(input.endDrag(at: 1, allowed: true))
        input.drag(over: 2, allowed: true)
        XCTAssertNil(input.endDrag(at: 2, allowed: false))
        input.drag(over: 2, allowed: true)
        input.cancel()
        XCTAssertNil(input.endDrag(at: 2, allowed: true))
        input.drag(over: 2, allowed: true)
        XCTAssertNil(input.endDrag(at: 3, allowed: true))
        input.drag(over: 3, allowed: true)
        XCTAssertEqual(input.endDrag(at: 3, allowed: true), 3)
        XCTAssertNil(input.preview)
        XCTAssertNil(input.endDrag(at: 3, allowed: true))
    }

    func testReplayMovesBackwardAndForwardWithoutChangingTheGame() {
        let moves = [BoardPoint(row: 0, column: 0), BoardPoint(row: 2, column: 3)]
        var replay = BoardReplay(publicMoves: moves)
        XCTAssertEqual(replay.lastMove, moves.last)
        XCTAssertTrue(replay.seek(to: 0))
        XCTAssertNil(replay.lastMove)
        XCTAssertTrue(replay.visibleMoves.isEmpty)
        XCTAssertTrue(replay.seek(to: 1))
        XCTAssertEqual(replay.lastMove, moves.first)
        XCTAssertFalse(replay.seek(to: .min))
        XCTAssertFalse(replay.seek(to: .max))
        XCTAssertEqual(replay.cursor, 1)
        XCTAssertEqual(Array(replay.visibleMoves), [moves[0]])
        XCTAssertTrue(replay.seek(to: 2))
        XCTAssertEqual(Array(replay.visibleMoves), moves)
        XCTAssertEqual(replay.moves, moves)
    }

    func testHiddenGamesWithholdHistoryDuringPlayAndProjectOnlyPublicFieldsAfterward() throws {
        struct Move {
            let piece: String
            let revealedPosition: Int?
        }
        let moves = [Move(piece: "private", revealedPosition: nil), Move(piece: "secret", revealedPosition: 9)]
        let playing = BoardReplay<Int>(privateMoves: moves, gameEnded: false) { _ in
            XCTFail("The projection must not even run during play")
            return 0
        }
        XCTAssertEqual(playing.cursor, 0)
        XCTAssertTrue(playing.moves.isEmpty)
        XCTAssertNil(playing.lastMove)
        let finished = BoardReplay(privateMoves: moves, gameEnded: true) { $0.revealedPosition }
        let encoded = try JSONEncoder().encode(finished.moves)
        XCTAssertEqual(String(decoding: encoded, as: UTF8.self), "[9]")
    }

    func testClockPausesAndAddsIncrementOnlyOnValidTurnCompletion() throws {
        var clock = try XCTUnwrap(BoardClock(secondsPerPlayer: 60, increment: 2, seatCount: 3))
        XCTAssertFalse(clock.start(3))
        XCTAssertTrue(clock.start(1))
        XCTAssertFalse(clock.start(0))
        clock.advance(by: 4.5)
        clock.advance(by: -.infinity)
        clock.advance(by: .nan)
        clock.advance(by: -1)
        clock.pause()
        clock.advance(by: 70)
        XCTAssertFalse(clock.finishTurn())
        XCTAssertEqual(clock.remaining, [60, 55.5, 60])
        let saved = try JSONEncoder().encode(clock)
        clock = try JSONDecoder().decode(BoardClock.self, from: saved)
        XCTAssertTrue(clock.start(1))
        XCTAssertTrue(clock.finishTurn())
        XCTAssertFalse(clock.finishTurn())
        XCTAssertEqual(clock.remaining, [60, 57.5, 60])
        XCTAssertTrue(clock.start(2))
        clock.advance(by: 61)
        XCTAssertEqual(clock.expiredSeat, 2)
        XCTAssertEqual(clock.remaining, [60, 57.5, 0])
        XCTAssertNil(clock.activeSeat)
        XCTAssertFalse(clock.start(0))
        XCTAssertFalse(clock.finishTurn())
        XCTAssertNil(BoardClock(secondsPerPlayer: -1))
        XCTAssertNil(BoardClock(secondsPerPlayer: .infinity))
        XCTAssertNil(BoardClock(secondsPerPlayer: 10, increment: -1))
    }
}
