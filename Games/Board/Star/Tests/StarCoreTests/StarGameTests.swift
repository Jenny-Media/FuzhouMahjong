import BoardKit
import Foundation
@testable import StarCore
import XCTest

final class StarGameTests: XCTestCase {
    private func hole(_ q: Int, _ r: Int) -> StarPoint {
        guard let point = StarPoint(q: q, r: r) else { preconditionFailure("Invalid fixture hole") }
        return point
    }

    private func saved(_ game: StarGame) throws -> StarGame {
        try JSONDecoder().decode(StarGame.self, from: JSONEncoder().encode(game))
    }

    func testAllLayoutsHaveTenMarblesPerSeatAndOppositeTargets() throws {
        for count in [0, 1, 5, 7, Int.min, Int.max] { XCTAssertNil(StarGame(seatCount: count)) }
        let layouts = [[0, 3], [0, 2, 4], [0, 1, 3, 4], [0, 1, 2, 3, 4, 5]]
        XCTAssertEqual(StarGame.supportedSeatCounts, layouts.map(\.count))
        XCTAssertEqual(StarPoint.all.filter { StarGame.camp(at: $0) == nil }.count, 61)
        for layout in layouts {
            let game = try XCTUnwrap(StarGame(seatCount: layout.count))
            XCTAssertEqual(game.turn, 0)
            XCTAssertEqual(game.outcome, .playing)
            XCTAssertEqual(game.position.marbles.count, 10 * layout.count)
            for (seat, home) in layout.enumerated() {
                XCTAssertEqual(game.homeCamp(for: seat), home)
                XCTAssertEqual(game.targetCamp(for: seat), (home + 3) % 6)
                let marbles = StarPoint.all.filter { game.piece(at: $0) == seat }
                XCTAssertEqual(marbles.count, 10)
                for point in marbles {
                    XCTAssertEqual(StarGame.camp(at: point), home)
                    XCTAssertEqual(StarGame.camp(at: point.rotated(by: 3)), game.targetCamp(for: seat))
                    XCTAssertGreaterThan(point.rotated(by: -home).r, 4)
                }
            }
            XCTAssertEqual(try saved(game), game)
        }
    }

    func testStepStopsAndInvalidInputsNeverChangeTurn() {
        var game = StarGame()
        let start = game
        let origin = hole(-4, 5), step = hole(-4, 4)
        let choices = game.legalDestinations(after: [origin])
        XCTAssertEqual(Set(choices), Set([step, hole(-3, 4)]))
        XCTAssertTrue(game.legalDestinations(after: [origin, step]).isEmpty)
        XCTAssertTrue(game.legalDestinations(after: [hole(4, -5)]).isEmpty)
        let badPaths = [
            [], [origin], [hole(0, 0), hole(1, 0)], [hole(4, -5), hole(4, -4)],
            [origin, hole(-3, 5)], [origin, hole(-4, 3)], [origin, step, hole(-3, 4)],
            [origin, step, hole(-2, 2)], [origin, origin],
        ]
        for path in badPaths {
            let move = StarMove(path: path)
            XCTAssertFalse(game.isLegal(move))
            XCTAssertFalse(game.play(move, by: 0))
            XCTAssertEqual(game, start)
        }
        let move = StarMove(path: [origin, step])
        XCTAssertFalse(game.play(move, by: 1))
        XCTAssertEqual(game, start)
        XCTAssertTrue(game.play(move, by: 0))
        XCTAssertEqual(game.turn, 1)
        XCTAssertFalse(game.play(move, by: 0))
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, start)
    }

    private func chainOpening() -> StarGame {
        var game = StarGame()
        XCTAssertTrue(game.play(StarMove(path: [hole(-3, 5), hole(-3, 4)]), by: 0))
        XCTAssertTrue(game.play(StarMove(path: [hole(4, -6), hole(4, -4)]), by: 1))
        return game
    }

    func testCorrectAChainedJumpWithoutPublishingThePreview() throws {
        var game = chainOpening()
        let before = game
        let origin = hole(-4, 6), middle = hole(-4, 4), final = hole(-2, 4)
        var selection = StarSelection()
        selection.tap(hole(4, -4), in: game)
        XCTAssertTrue(selection.path.isEmpty)
        selection.tap(origin, in: game)
        XCTAssertNil(selection.move)
        selection.tap(middle, in: game)
        XCTAssertTrue(game.legalDestinations(after: selection.path).contains(final))
        selection.tap(final, in: game)
        XCTAssertEqual(selection.path, [origin, middle, final])
        selection.tap(middle, in: game)
        XCTAssertEqual(selection.move, StarMove(path: [origin, middle]))
        selection.stepBack()
        XCTAssertEqual(selection.path, [origin])
        selection.tap(hole(0, 0), in: game)
        XCTAssertEqual(selection.path, [origin])
        selection.tap(origin, in: game)
        XCTAssertEqual(selection, StarSelection())
        selection.tap(hole(-4, 5), in: game)
        selection.tap(origin, in: game)
        selection.tap(middle, in: game)
        selection.tap(final, in: game)
        XCTAssertEqual(game, before)
        let move = try XCTUnwrap(selection.move)
        XCTAssertTrue(game.play(move, by: 0))
        XCTAssertEqual(game.moves.count, before.moves.count + 1)
        XCTAssertEqual(game.lastMove, move)
        XCTAssertEqual(game.turn, 1)
        XCTAssertNil(game.piece(at: origin))
        XCTAssertNil(game.piece(at: middle))
        XCTAssertEqual(game.piece(at: final), 0)
        XCTAssertEqual(game.piece(at: hole(-4, 5)), 0)
        XCTAssertEqual(game.piece(at: hole(-3, 4)), 0)
        XCTAssertEqual(try saved(game), game)
        XCTAssertEqual(game.replay(through: 2), before)
        XCTAssertEqual(game.replay(through: -1), StarGame())
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, before)
    }

    func testBadFinalJumpRejectsTheEntireRoute() {
        var game = chainOpening()
        let before = game
        let a = hole(-4, 6), b = hole(-4, 4), c = hole(-2, 4)
        for path in [[a, b, a], [a, b, c, b], [a, b, c, hole(0, 4)], [a, b, hole(-3, 3)], [a, c]] {
            XCTAssertTrue(game.legalDestinations(after: path).isEmpty)
            XCTAssertFalse(game.play(StarMove(path: path), by: 0))
            XCTAssertEqual(game, before)
        }
    }

    func testJumpOverOpponentDoesNotCaptureOrAllowOccupiedLanding() {
        let from = hole(0, 0), jumped = hole(0, 1), end = hole(0, 2)
        var position = StarPosition(marbles: [from: 0, jumped: 1, hole(1, 0): 0, hole(2, 0): 1])
        XCTAssertFalse(position.play(StarMove(path: [from, hole(2, 0)]), by: 0))
        XCTAssertTrue(position.play(StarMove(path: [from, end]), by: 0))
        XCTAssertEqual(position.marbles[jumped], 1)
        XCTAssertEqual(position.marbles[end], 0)
        XCTAssertEqual(position.marbles.count, 4)
    }

    func testBlockedSeatCanMoveAsSoonAsOneJumpLandingOpens() {
        let center = hole(0, 0)
        let inner = StarPoint.all.filter { max(abs($0.q), abs($0.r), abs($0.q + $0.r)) <= 2 }
        var marbles = Dictionary(uniqueKeysWithValues: inner.map { ($0, 1) })
        marbles[center] = 0
        let blocked = StarPosition(marbles: marbles)
        XCTAssertFalse(blocked.canMove(0))
        XCTAssertTrue(blocked.canMove(1))
        let landing = hole(2, 0)
        marbles[landing] = nil
        let open = StarPosition(marbles: marbles)
        XCTAssertTrue(open.canMove(0))
        XCTAssertEqual(open.destinations(after: [center], for: 0), [landing])
    }

    func testHardBringsLastMarbleHomeInsteadOfCyclingInsideCamp() throws {
        // Easy supplies a repeatable opponent. Hard used to shuffle nine
        // finished marbles while the last one waited outside until the draw.
        var game = StarGame()
        while let seat = game.turn {
            let step = try XCTUnwrap(game.computerMove(difficulty: seat == 0 ? .easy : .hard))
            guard game.play(step, by: seat) else { return XCTFail("Illegal move") }
        }
        XCTAssertEqual(game.winner, 1)
    }

    func testComputerPlaysLegalDeterministicRoutesForEverySeatCount() throws {
        for count in StarGame.supportedSeatCounts {
            var game = try XCTUnwrap(StarGame(seatCount: count))
            for _ in 0..<(count * 3) {
                let seat = try XCTUnwrap(game.turn)
                let move = try XCTUnwrap(game.computerMove())
                XCTAssertEqual(move, game.computerMove())
                XCTAssertTrue(game.isLegal(move))
                XCTAssertTrue(game.play(move, by: seat))
                XCTAssertEqual(game.position.marbles.count, count * 10)
            }
            XCTAssertEqual(try saved(game), game)
        }
    }
}
