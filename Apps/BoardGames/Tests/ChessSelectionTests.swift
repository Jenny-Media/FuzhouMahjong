import ChessCore
import XCTest
@testable import BoardGames

final class ChessSelectionTests: XCTestCase {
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
    }

    func testChoosingKnightCommitsOnePromotionAndKeepsItInReplay() throws {
        var board = ChessGame()
        for (a, b) in [(48,32), (15,31), (32,24), (31,39), (24,16), (39,47), (16,9), (47,54)] {
            let from = ChessPoint(row: a / 8, column: a % 8)
            let to = ChessPoint(row: b / 8, column: b % 8)
            XCTAssertTrue(board.play(.init(from: from, to: to), by: try XCTUnwrap(board.turn)))
        }
        var input = ChessSelection()
        let target = ChessPoint(row: 0, column: 0)
        XCTAssertNil(input.tap(.init(row: 1, column: 1), in: board))
        XCTAssertNil(input.tap(target, in: board))
        XCTAssertNil(input.tap(target, in: board))
        XCTAssertEqual(Set(input.promotionChoices.compactMap(\.promotion)), Set(ChessKind.promotions))
        XCTAssertEqual(board.moves.count, 8)
        XCTAssertTrue(board.play(try XCTUnwrap(input.promote(.knight, in: board)), by: .white))
        XCTAssertTrue(input.promotionChoices.isEmpty)
        XCTAssertNil(input.promote(.queen, in: board))
        XCTAssertEqual(board.piece(at: target)?.kind, .knight)
        XCTAssertEqual(board.replay(through: 8).piece(at: target)?.kind, .rook)
        XCTAssertEqual(try JSONDecoder().decode(ChessGame.self, from: JSONEncoder().encode(board)), board)
    }
}
