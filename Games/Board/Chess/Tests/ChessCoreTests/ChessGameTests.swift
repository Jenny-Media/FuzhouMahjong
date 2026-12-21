import XCTest
@testable import ChessCore

final class ChessGameTests: XCTestCase {
    func testCoordinatesAndRejectedMovesLeavePositionUntouched() {
        var game = ChessGame()
        XCTAssertEqual(game.piece(at: ChessPoint(row: 0, column: 3)), ChessPiece(side: .black, kind: .queen))
        XCTAssertEqual(game.piece(at: ChessPoint(row: 7, column: 4)), ChessPiece(side: .white, kind: .king))
        XCTAssertEqual(Set(game.legalMoves(from: square("b1"))), [move("b1a3"), move("b1c3")])
        let outside = ChessPoint(row: .min, column: .max)
        XCTAssertNil(game.piece(at: outside))
        XCTAssertFalse(game.play(ChessMove(from: outside, to: square("e4")), by: .white))
        XCTAssertFalse(game.play(ChessMove(from: square("e2"), to: outside), by: .white))
        XCTAssertFalse(game.play(move("e2e4"), by: .black))
        XCTAssertFalse(game.play(move("e2e4", promotion: .queen), by: .white))
        XCTAssertFalse(game.play(move("e2e5"), by: .white))
        XCTAssertFalse(game.play(move("e1g1"), by: .white))
        XCTAssertFalse(game.play(move("c1h6"), by: .white))
        XCTAssertFalse(game.play(move("e7e6"), by: .white))
        XCTAssertFalse(game.undo())
        XCTAssertFalse(game.rematch())
        XCTAssertEqual(game, ChessGame())
    }

    func testCastlingBothSidesRestoresRightsAndCounters() throws {
        var game = ChessGame()
        game.play("g1f3 g8f6 g2g3 g7g6 f1g2 f8g7")
        let initial = try game.restored()
        XCTAssertEqual(initial.halfmoveClock, 2)
        XCTAssertEqual(initial.fullmoveNumber, 4)
        XCTAssertTrue(initial.legalMoves.contains(move("e1g1")))
        game.play("e1g1 e8g8")
        game = try game.restored()
        XCTAssertEqual(game.halfmoveClock, 4)
        XCTAssertEqual(game.fullmoveNumber, 5)
        for color in [ChessSide.white, .black] {
            let row = color.homeRow
            XCTAssertEqual(game.piece(at: ChessPoint(row: row, column: 6)), ChessPiece(side: color, kind: .king))
            XCTAssertEqual(game.piece(at: ChessPoint(row: row, column: 5)), ChessPiece(side: color, kind: .rook))
            XCTAssertNil(game.piece(at: ChessPoint(row: row, column: 4)))
            XCTAssertNil(game.piece(at: ChessPoint(row: row, column: 7)))
            XCTAssertFalse(game.hasCastlingRight(for: color, kingSide: true))
            XCTAssertFalse(game.hasCastlingRight(for: color, kingSide: false))
        }
        XCTAssertEqual(game.replay(through: 6), initial)
        XCTAssertTrue(game.undo())
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, initial)
    }

    func testCastlingPathPinsAndRookRights() {
        let castle = move("e1g1")
        for fen in [
            "k3r3/8/8/8/8/8/8/4K2R w K -", // in check
            "k4r2/8/8/8/8/8/8/4K2R w K -", // transit
            "k5r1/8/8/8/8/8/8/4K2R w K -", // destination
            "7k/8/8/8/8/8/7n/4K2R w K -", // pinned attacker controls f1
            "k7/8/8/8/8/8/8/4K3 w K -",   // rook absent
            "k7/8/8/8/8/8/8/4K2R w - -",  // lost right
        ] {
            XCTAssertFalse(position(fen).legalMoves.contains(castle), fen)
        }
        var game = ChessGame(start: position("1r2k3/8/8/8/8/8/8/R3K3 w Q -"))
        game.play("e1c1") // b1 can be attacked
        XCTAssertEqual(game.piece(at: square("d1")), ChessPiece(side: .white, kind: .rook))
        XCTAssertNil(game.piece(at: square("a1")))

        let start = position("r3k2r/8/8/8/8/8/8/R3K2R w KQkq -")
        game = ChessGame(start: start)
        game.play("a1a8")
        for color in [ChessSide.white, .black] {
            XCTAssertFalse(game.hasCastlingRight(for: color, kingSide: false))
            XCTAssertTrue(game.hasCastlingRight(for: color, kingSide: true))
        }
        game = ChessGame(start: start)
        game.play("h1h2 h8h7 h2h1 h7h8")
        XCTAssertFalse(game.current.repeats(start))
        XCTAssertFalse(game.legalMoves.contains(castle))
    }

    func testEnPassantSurvivesSaveOnlyForImmediateReply() throws {
        var game = ChessGame()
        game.play("e2e4 a7a6 e4e5 d7d5")
        game = try game.restored()
        XCTAssertEqual(game.enPassantTarget, square("d6"))
        let before = game
        game.play("e5d6")
        XCTAssertNil(game.piece(at: square("d5")))
        XCTAssertEqual(game.piece(at: square("d6")), ChessPiece(side: .white, kind: .pawn))
        XCTAssertNil(game.enPassantTarget)
        XCTAssertEqual(game.halfmoveClock, 0)
        XCTAssertEqual(try game.restored(), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, before)
        game.play("g1f3 g8f6")
        XCTAssertNil(game.enPassantTarget)
        XCTAssertFalse(game.play(move("e5d6"), by: .white))
    }

    func testEnPassantKingSafetyAndRepetition() {
        let exposed = "7k/8/8/r4pPK/8/8/8/8 w - "
        let illegal = position(exposed + "f6")
        XCTAssertFalse(illegal.legalMoves.contains(move("g5f6")))
        XCTAssertTrue(illegal.repeats(position(exposed + "-")))
        let checked = "7k/8/8/5pP1/6K1/8/8/8 w - "
        let legal = position(checked + "f6")
        XCTAssertTrue(legal.inCheck)
        XCTAssertTrue(legal.legalMoves.contains(move("g5f6")))
        XCTAssertFalse(legal.repeats(position(checked + "-")))
    }

    func testQuietAndCapturingPromotionsAndUnderpromotionReplay() throws {
        let start = ChessGame(start: position("r6k/1P6/8/8/8/8/8/4K3 w - -"))
        XCTAssertEqual(start.legalMoves(from: square("b7")).count, 8)
        for invalid in [nil, .pawn, .king] as [ChessKind?] {
            var game = start
            XCTAssertFalse(game.play(move("b7a8", promotion: invalid), by: .white))
            XCTAssertEqual(game, start)
        }
        for kind in ChessKind.promotions {
            var game = start
            XCTAssertTrue(game.play(move("b7b8", promotion: kind), by: .white))
            XCTAssertEqual(game.piece(at: square("b8"))?.kind, kind)
        }
        var game = ChessGame()
        game.play("a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2")
        XCTAssertTrue(game.play(move("b7a8", promotion: .knight), by: .white))
        XCTAssertFalse(game.hasCastlingRight(for: .black, kingSide: false))
        XCTAssertTrue(game.play(move("g2h1", promotion: .bishop), by: .black))
        let saved = try game.restored()
        XCTAssertEqual(saved, game)
        XCTAssertEqual(saved.piece(at: square("a8")), ChessPiece(side: .white, kind: .knight))
        XCTAssertEqual(saved.piece(at: square("h1")), ChessPiece(side: .black, kind: .bishop))
        XCTAssertEqual(saved.replay(through: 8).piece(at: square("b7"))?.kind, .pawn)
    }
}
