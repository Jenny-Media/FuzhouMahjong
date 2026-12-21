import XCTest
@testable import ChessCore

final class ChessResultsTests: XCTestCase {
    func testCheckmateReplayUndoAndRematch() throws {
        var game = ChessGame()
        game.play("f2f3 e7e5 g2g4 d8h4")
        let result = try game.restored()
        XCTAssertEqual(game, result)
        XCTAssertEqual(game.outcome, .won(.black))
        XCTAssertEqual(game.checkedSide, .white)
        XCTAssertEqual(game.finish, .checkmate)
        XCTAssertNil(game.turn)
        XCTAssertNil(game.computerMove())
        XCTAssertTrue(game.legalMoves.isEmpty)
        XCTAssertFalse(game.play(move("a2a3"), by: .white))
        XCTAssertFalse(game.resign(.white))
        XCTAssertFalse(game.agreeDraw())
        XCTAssertEqual(game.replay(through: -1), ChessGame())
        XCTAssertEqual(game.replay(through: .max), result)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, result.replay(through: 3))
        XCTAssertEqual(game.turn, .black)
        game.play("d8h4")
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game.whiteSeat, 1)
        XCTAssertEqual(game.turn, .white)
        XCTAssertEqual(game.moves, [])
        XCTAssertNil(game.finish)
        XCTAssertEqual(try game.restored(), game)
        game.play("e2e4")
        XCTAssertTrue(game.resign(.black))
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game, ChessGame())
    }

    func testStalemateAndMaterial() {
        let stalemate = ChessGame(start: position("7k/5K2/6Q1/8/8/8/8/8 b - -"))
        XCTAssertEqual(stalemate.finish, .stalemate)
        XCTAssertFalse(stalemate.inCheck)
        XCTAssertEqual(stalemate.outcome, .draw)
        for rank in ["8", "1B6", "1N6", "1B1b1B2"] {
            let game = ChessGame(start: position("7k/8/8/8/8/8/\(rank)/K7 w - -"))
            XCTAssertEqual(game.finish, .insufficientMaterial)
            XCTAssertEqual(game.outcome, .draw)
        }
        for rank in ["1NN5", "1Bb5", "1BN5", "1N1n4", "1P6"] {
            let game = ChessGame(start: position("7k/8/8/8/8/8/\(rank)/K7 w - -"))
            XCTAssertEqual(game.outcome, .playing)
        }
    }

    func testThirdOccurrenceSurvivesSaveAndUndoWithUnusedEnPassantSquare() throws {
        var game = ChessGame()
        game.play("a2a4 g8f6 g1f3 f6g8 f3g1")
        XCTAssertEqual(game.outcome, .playing)
        game = try game.restored()
        game.play("g8f6 g1f3 f6g8")
        XCTAssertEqual(game.outcome, .playing)
        game.play("f3g1")
        XCTAssertEqual(game.finish, .repetition)
        XCTAssertEqual(game.outcome, .draw)
        game = try game.restored()
        XCTAssertTrue(game.undo())
        XCTAssertNil(game.finish)
        game.play("f3g5")
        XCTAssertEqual(game.outcome, .playing)
    }

    func testFiftyMoveClockResetAndMatePriority() {
        let before = ChessGame(start: position("7k/8/8/8/8/2n5/5P2/K1R5 w - - 99 60"))
        var game = before
        game.play("c1c3")
        XCTAssertEqual(game.halfmoveClock, 0)
        XCTAssertEqual(game.outcome, .playing)
        game = before
        game.play("f2f3")
        XCTAssertEqual(game.halfmoveClock, 0)
        game = before
        game.play("c1d1")
        XCTAssertEqual(game.finish, .fiftyMove)
        XCTAssertEqual(game.outcome, .draw)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, before)

        game = ChessGame(start: position("7k/5K2/8/6Q1/8/8/8/8 w - - 99 60"))
        game.play("g5g7")
        XCTAssertEqual(game.finish, .checkmate)
    }

    func testOffBoardResultsAreIndependentActions() throws {
        var game = ChessGame()
        game.play("e2e4 e7e5")
        let original = game
        XCTAssertTrue(game.resign(.white))
        XCTAssertEqual(game.finish, .resignation)
        XCTAssertEqual(game.winner, .black)
        XCTAssertEqual(try game.restored(), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, original)
        XCTAssertTrue(game.agreeDraw())
        XCTAssertEqual(game.finish, .agreedDraw)
        XCTAssertEqual(try game.restored(), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, original)
    }

    func testRejectInvalidSeatMoveAndConflictingResults() throws {
        func reject(_ text: String) {
            XCTAssertThrowsError(try JSONDecoder().decode(ChessGame.self, from: Data(text.utf8)))
        }
        reject(#"{"whiteSeat":-1,"moves":[]}"#)
        reject(#"{"whiteSeat":0,"moves":[],"agreedDraw":true,"resignedBy":"black"}"#)
        reject(#"{"whiteSeat":0,"moves":[{"from":{"row":1,"column":0},"to":{"row":3,"column":0}}]}"#)
        var game = ChessGame()
        game.play("f2f3 e7e5 g2g4 d8h4")
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        payload["agreedDraw"] = true
        XCTAssertThrowsError(try JSONDecoder().decode(ChessGame.self, from: JSONSerialization.data(withJSONObject: payload)))
        payload.removeValue(forKey: "agreedDraw")
        payload["moves"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game.moves + [move("a2a3")]))
        XCTAssertThrowsError(try JSONDecoder().decode(ChessGame.self, from: JSONSerialization.data(withJSONObject: payload)))
    }

    func testComputerFindsMateAndLeavesPositionUnchangedAtEveryLevel() {
        var game = ChessGame()
        game.play("f2f3 e7e5 g2g4")
        let start = game
        for difficulty in ChessDifficulty.allCases {
            XCTAssertEqual(game.computerMove(difficulty: difficulty), move("d8h4"))
            XCTAssertEqual(game, start)
        }
    }

    func testCompleteComputerGameCanResumeReplayAndSwapColors() throws {
        var game = ChessGame()
        for _ in 0..<500 {
            guard let turn = game.turn else { break }
            let choice = try XCTUnwrap(game.computerMove(difficulty: .easy))
            XCTAssertTrue(game.play(choice, by: turn))
            if game.moves.count == 9 { game = try game.restored() }
        }
        XCTAssertNotNil(game.finish)
        let saved = try game.restored()
        XCTAssertEqual(saved, game)
        var replay = saved.replay(through: saved.moves.count - 1)
        let last = try XCTUnwrap(saved.lastMove)
        let side = try XCTUnwrap(replay.turn)
        XCTAssertTrue(replay.play(last, by: side))
        XCTAssertEqual(replay, saved)
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game.whiteSeat, 1)
    }

    func testComputerLooksAheadToAvoidLosingTheQueen() {
        let game = ChessGame(start: position("r6k/p7/8/8/8/8/8/Q5K1 w - -"))
        let trap = move("a1a7")
        XCTAssertEqual(game.computerMove(difficulty: .easy), trap)
        for difficulty in [ChessDifficulty.medium, .hard] {
            let reply = game.computerMove(difficulty: difficulty)
            XCTAssertNotEqual(reply, trap)
            XCTAssertTrue(game.legalMoves.contains(where: { $0 == reply }))
        }
    }
}
