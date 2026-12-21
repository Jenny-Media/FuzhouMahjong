import ChessCore
import XCTest
@testable import BoardGames

final class ChessSelectionTests: XCTestCase {
    func testTapAndDropResolveTheSameMoveOnTheCurrentBoard() throws {
        var game = ChessGame()
        let e2 = ChessPoint(row: 6, column: 4)
        let e4 = ChessPoint(row: 4, column: 4)
        var input = ChessSelection()
        XCTAssertNil(input.tap(e2, in: game))
        let move = try XCTUnwrap(input.tap(e4, in: game))
        XCTAssertEqual(move, ChessMove(from: e2, to: e4))
        XCTAssertNil(input.origin)
        XCTAssertNil(input.tap(e4, in: game))
        XCTAssertNil(input.drop(from: e2, to: .init(row: 3, column: 4), in: game))
        XCTAssertNil(input.drop(from: e2, to: e2, in: game))
        XCTAssertEqual(input.drop(from: e2, to: e4, in: game), move)
        XCTAssertTrue(game.play(move, by: .white))
        XCTAssertNil(input.drop(from: e2, to: e4, in: game))
        XCTAssertEqual(game.moves, [move])
    }

    func testCastlePreviewMovesRookWithoutChangingGame() throws {
        var game = ChessGame()
        for (a, b) in [(52,36), (8,16), (62,45), (9,17), (61,52), (10,18)] {
            let from = ChessPoint(row: a / 8, column: a % 8)
            let to = ChessPoint(row: b / 8, column: b % 8)
            XCTAssertTrue(game.play(.init(from: from, to: to), by: try XCTUnwrap(game.turn)))
        }
        let castle = ChessMove(from: .init(row: 7, column: 4), to: .init(row: 7, column: 6))
        let preview = try XCTUnwrap(ChessSelection.projection(castle, in: game))
        XCTAssertEqual(preview.piece(at: .init(row: 7, column: 5))?.kind, .rook)
        XCTAssertNil(preview.piece(at: .init(row: 7, column: 7)))
        XCTAssertEqual(game.piece(at: .init(row: 7, column: 7))?.kind, .rook)
    }

    func testEnPassantIsACaptureOnAnEmptySquare() throws {
        var game = ChessGame()
        for (a, b) in [(52,36), (8,16), (36,28), (11,27)] {
            let from = ChessPoint(row: a / 8, column: a % 8)
            let to = ChessPoint(row: b / 8, column: b % 8)
            XCTAssertTrue(game.play(.init(from: from, to: to), by: try XCTUnwrap(game.turn)))
        }
        var selection = ChessSelection()
        let target = try XCTUnwrap(game.enPassantTarget)
        XCTAssertEqual(target.notation, "d6")
        XCTAssertNil(game.piece(at: target))
        XCTAssertNil(selection.tap(.init(row: 3, column: 4), in: game))
        XCTAssertTrue(selection.captures(at: target, in: game))
        XCTAssertFalse(selection.captures(at: .init(row: 2, column: 4), in: game))
        let capture = try XCTUnwrap(selection.tap(target, in: game))
        let projected = try XCTUnwrap(ChessSelection.projection(capture, in: game))
        XCTAssertTrue(game.play(capture, by: .white))
        XCTAssertEqual(projected, game)
        XCTAssertNil(game.piece(at: .init(row: 3, column: 3)))
    }

    func testChoosingKnightCommitsOnePromotionAndKeepsItInReplay() throws {
        var board = ChessGame()
        for (a, b) in [(48,32), (15,31), (32,24), (31,39), (24,16), (39,47), (16,9), (47,54)] {
            let from = ChessPoint(row: a / 8, column: a % 8)
            let to = ChessPoint(row: b / 8, column: b % 8)
            XCTAssertTrue(board.play(.init(from: from, to: to), by: try XCTUnwrap(board.turn)))
        }
        var input = ChessSelection()
        let source = ChessPoint(row: 1, column: 1)
        let target = ChessPoint(row: 0, column: 0)
        XCTAssertNil(input.tap(source, in: board))
        XCTAssertNil(input.tap(target, in: board))
        XCTAssertEqual(Set(input.promotionChoices.compactMap(\.promotion)), Set(ChessKind.promotions))
        input.cancel()
        XCTAssertNil(input.promote(.queen, in: board))
        XCTAssertNil(input.drop(from: source, to: target, in: board))
        XCTAssertEqual(Set(input.promotionChoices.compactMap(\.promotion)), Set(ChessKind.promotions))
        XCTAssertEqual(input.destination, target)
        XCTAssertNil(input.drop(from: source, to: .init(row: 0, column: 2), in: board))
        XCTAssertEqual(input.destination, target)
        XCTAssertEqual(board.moves.count, 8)
        XCTAssertTrue(board.play(try XCTUnwrap(input.promote(.knight, in: board)), by: .white))
        XCTAssertTrue(input.promotionChoices.isEmpty)
        XCTAssertNil(input.promote(.queen, in: board))
        XCTAssertEqual(board.piece(at: target)?.kind, .knight)
        XCTAssertEqual(board.replay(through: 8).piece(at: target)?.kind, .rook)
        XCTAssertEqual(try JSONDecoder().decode(ChessGame.self, from: JSONEncoder().encode(board)), board)
    }
}
