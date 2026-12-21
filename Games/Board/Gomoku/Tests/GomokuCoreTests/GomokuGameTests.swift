import Foundation
import GomokuCore
import XCTest

final class GomokuGameTests: XCTestCase {
    private func point(_ row: Int, _ column: Int) -> GomokuPoint {
        GomokuPoint(row: row, column: column)
    }

    private func replay(_ moves: [GomokuPoint], file: StaticString = #filePath, line: UInt = #line) -> GomokuGame {
        var game = GomokuGame()
        for (index, move) in moves.enumerated() {
            let stone: GomokuStone = index.isMultiple(of: 2) ? .black : .white
            XCTAssertTrue(game.place(move, by: stone), "Failed at move \(index + 1)", file: file, line: line)
        }
        return game
    }

    private func restored(_ game: GomokuGame) throws -> GomokuGame {
        try JSONDecoder().decode(GomokuGame.self, from: JSONEncoder().encode(game))
    }

    func testBlackMayOpenAnywhereAndIllegalPlacementsChangeNothing() {
        var game = GomokuGame()
        XCTAssertEqual(GomokuGame.size, 15)
        XCTAssertEqual(game.turn, .black)
        XCTAssertNil(game.lastMove)
        XCTAssertFalse(game.undo())
        XCTAssertFalse(game.rematch())
        XCTAssertFalse(game.place(point(0, 0), by: .white))
        XCTAssertTrue(game.canPlace(at: point(14, 0)))
        XCTAssertTrue(game.place(point(14, 0), by: .black))
        XCTAssertEqual(game.stone(at: point(14, 0)), .black)
        XCTAssertEqual(game.turn, .white)

        let before = game
        XCTAssertFalse(game.place(point(13, 0), by: .black))
        XCTAssertFalse(game.canPlace(at: point(14, 0)))
        XCTAssertFalse(game.place(point(14, 0), by: .white))
        for invalid in [point(-1, 1), point(15, 0), point(1, -1), point(0, 15),
                        point(.max, 0), point(1, .min)] {
            XCTAssertFalse(game.canPlace(at: invalid))
            XCTAssertNil(game.stone(at: invalid))
            XCTAssertFalse(game.place(invalid, by: .white))
        }
        XCTAssertEqual(game, before)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, GomokuGame())
    }

    func testClosingAGapAtEachEdgeAndDiagonalHighlightsTheWholeLine() throws {
        let lines = [
            (10...14).map { point(14, $0) },
            (0...4).map { point($0, 0) },
            (0...4).map { point($0, $0) },
            (0...4).map { point($0, 14 - $0) },
        ]
        for line in lines {
            var game = replay([
                line[0], point(8, 1), line[1], point(8, 3),
                line[3], point(8, 5), line[4], point(8, 7),
            ])
            let beforeWin = game
            XCTAssertEqual(game.outcome, .playing)
            XCTAssertTrue(game.winningLine.isEmpty)
            XCTAssertTrue(game.place(line[2], by: .black))
            XCTAssertEqual(game.outcome, .won(.black))
            XCTAssertEqual(game.winner, .black)
            XCTAssertEqual(game.winningLine, line)
            XCTAssertEqual(game.lastMove, line[2])
            XCTAssertNil(game.turn)
            XCTAssertNil(game.computerMove())
            let finished = try restored(game)
            XCTAssertFalse(game.canPlace(at: point(9, 9)))
            XCTAssertFalse(game.place(point(9, 9), by: .white))
            XCTAssertFalse(game.resign(.black))
            XCTAssertEqual(game, finished)
            XCTAssertTrue(game.undo())
            XCTAssertEqual(game, beforeWin)
        }
    }

    func testWhiteWinsByJoiningAnOverline() {
        let game = replay([
            point(0, 0), point(13, 5), point(0, 2), point(13, 6),
            point(0, 4), point(13, 7), point(0, 6), point(13, 9),
            point(0, 8), point(13, 10), point(0, 10), point(13, 8),
        ])
        XCTAssertEqual(game.outcome, .won(.white))
        XCTAssertEqual(game.winningLine, (5...10).map { point(13, $0) })
    }

    func testResignationUndoAndAlternatingRematchesSurviveRestore() throws {
        let original = replay([point(4, 5)])
        XCTAssertEqual(original.blackSeat, 0)
        var game = try restored(original)
        XCTAssertTrue(game.resign(.black))
        XCTAssertEqual(game.outcome, .resigned(.black))
        XCTAssertEqual(game.winner, .white)
        XCTAssertNil(game.turn)
        XCTAssertTrue(game.winningLine.isEmpty)
        XCTAssertFalse(game.resign(.white))
        XCTAssertFalse(game.place(point(5, 6), by: .white))
        game = try restored(game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, original)
        XCTAssertTrue(game.resign(.white))
        XCTAssertTrue(game.rematch())
        game = try restored(game)
        XCTAssertEqual(game.blackSeat, 1)
        XCTAssertEqual(game.turn, .black)
        XCTAssertTrue(game.moves.isEmpty)
        XCTAssertNil(game.stone(at: point(4, 5)))
        XCTAssertNil(game.winner)
        XCTAssertTrue(game.resign(.black))
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game, GomokuGame())
    }

    /// Repeated pairs alternate color every row, so no direction has a run of five.
    private func fullBoardMoves(winningLastMove: Bool) throws -> [GomokuPoint] {
        var black: [GomokuPoint] = []
        var white: [GomokuPoint] = []
        for row in 0..<15 {
            for column in 0..<15 {
                let move = point(row, column)
                var isBlack = (2 * row + column) % 4 < 2
                if winningLastMove {
                    // Reserve (0, 2) to join a six. Balance the colors at the bottom edge.
                    if move == point(0, 2) { continue }
                    if [point(0, 3), point(14, 0), point(14, 12)].contains(move) { isBlack.toggle() }
                }
                if isBlack { black.append(move) } else { white.append(move) }
            }
        }
        var moves = zip(black, white).flatMap { [$0.0, $0.1] }
        if winningLastMove {
            moves.append(point(0, 2))
        } else {
            moves.append(try XCTUnwrap(black.last))
        }
        return moves
    }

    func testFullBoardDrawAndUndo() throws {
        let moves = try fullBoardMoves(winningLastMove: false)
        var game = replay(moves)
        XCTAssertEqual(game.moves.count, 225)
        XCTAssertEqual(game.outcome, .draw)
        XCTAssertNil(game.winner)
        XCTAssertNil(game.turn)
        XCTAssertNil(game.computerMove())
        XCTAssertTrue(game.winningLine.isEmpty)
        XCTAssertEqual(try restored(game), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game.turn, .black)
        XCTAssertEqual(game.computerMove(), moves.last)
    }

    func testWinTakesPrecedenceOverDrawOnTheLastIntersection() throws {
        let game = replay(try fullBoardMoves(winningLastMove: true))
        XCTAssertEqual(game.moves.count, 225)
        XCTAssertEqual(game.outcome, .won(.black))
        XCTAssertEqual(game.winningLine, (0...5).map { point(0, $0) })
    }

    func testDecodeRejectsInvalidSeatCoordinatesDuplicatesAndPlayAfterWin() throws {
        struct Save: Encodable {
            var blackSeat = 0
            var moves: [GomokuPoint]
            var resignedBy: GomokuStone?
        }
        let win = [
            point(0, 0), point(1, 0), point(0, 1), point(1, 1), point(0, 2),
            point(1, 2), point(0, 3), point(1, 3), point(0, 4),
        ]
        for invalid in [
            Save(blackSeat: 2, moves: []), Save(moves: [point(.max, 0)]),
            Save(moves: [point(0, 0), point(0, 0)]), Save(moves: win + [point(8, 5)]),
            Save(moves: win, resignedBy: .white),
        ] {
            let data = try JSONEncoder().encode(invalid)
            XCTAssertThrowsError(try JSONDecoder().decode(GomokuGame.self, from: data))
        }
    }

    func testComputerPrefersCloserOfTwoImmediateWins() {
        let game = replay([
            point(7, 2), point(0, 0), point(7, 3), point(0, 2),
            point(7, 4), point(0, 4), point(7, 5), point(0, 6),
        ])
        XCTAssertEqual(game.computerMove(), point(7, 6))
    }

    func testComputerWinsBeforeBlockingAnEarlierThreat() {
        var game = replay([
            point(2, 0), point(0, 0), point(2, 1), point(0, 1),
            point(2, 3), point(0, 2), point(2, 4), point(0, 3),
        ])
        XCTAssertEqual(game.computerMove(), point(2, 2))
        XCTAssertTrue(game.place(point(2, 2), by: .black))
        XCTAssertEqual(game.winner, .black)
    }

    func testComputerBlocksABrokenDiagonalAndCreatesAnOpenFour() {
        let defense = replay([
            point(0, 14), point(5, 1), point(1, 13), point(5, 3),
            point(3, 11), point(5, 5), point(4, 10),
        ])
        XCTAssertEqual(defense.computerMove(), point(2, 12))
        XCTAssertNotEqual(defense.computerMove(difficulty: .easy), point(2, 12))
        XCTAssertEqual(defense.computerMove(difficulty: .hard), point(2, 12))
        let attack = replay([
            point(7, 5), point(5, 1), point(7, 6), point(5, 3), point(7, 8), point(5, 5),
        ])
        XCTAssertEqual(attack.computerMove(), point(7, 7))
    }

    func testAutomatedMatchAlwaysMakesLegalMovesAndFinishes() throws {
        var game = GomokuGame()
        XCTAssertEqual(game.computerMove(), point(7, 7))
        while let stone = game.turn {
            let move = try XCTUnwrap(game.computerMove())
            XCTAssertEqual(game.computerMove(), move)
            guard game.moves.count < 225, game.place(move, by: stone) else {
                return XCTFail("Computer proposed an illegal move")
            }
        }
        XCTAssertTrue(game.winner != nil || game.outcome == .draw)
        XCTAssertNil(game.computerMove())
        XCTAssertEqual(try restored(game), game)
    }
}
