import BoardKit
import Foundation
@testable import StarCore
import XCTest

final class StarFinishTests: XCTestCase {
    private func hole(_ q: Int, _ r: Int) -> StarPoint {
        guard let point = StarPoint(q: q, r: r) else { preconditionFailure("Invalid fixture hole") }
        return point
    }

    /// Move one file at a time towards the central axis, always advancing one row.
    private func toCenter(_ bottom: StarPoint) -> [StarPoint] {
        var route = [bottom]
        var point = bottom
        while point.r > 0 {
            let file = point.q * 2 + point.r < 0 ? point.q + 1 : point.q
            point = hole(file, point.r - 1)
            route.append(point)
        }
        return route
    }

    private func shuttle(_ game: inout StarGame, seat: Int, file: Int) {
        let camp = game.homeCamp(for: seat)
        let inside = hole(file, 5).rotated(by: camp)
        let outside = hole(file, 4).rotated(by: camp)
        let path = game.piece(at: inside) == seat ? [inside, outside] : [outside, inside]
        XCTAssertTrue(game.play(StarMove(path: path), by: seat))
    }

    func testFirstToFillOppositeCampWinsAndRematchRotatesOpeningSeat() throws {
        // The other two seats shuttle on the outer edges. Bring seat 0's front
        // row out first and fill the target camp from the tip back to the front.
        var game = try XCTUnwrap(StarGame(seatCount: 3))
        let opening = game
        let bottom = StarPoint.all.filter { game.piece(at: $0) == 0 }
        for (source, opposite) in zip(bottom, bottom.reversed()) {
            let climb = toCenter(source)
            let finish = toCenter(opposite).dropLast().reversed().map { $0.rotated(by: 3) }
            let route = climb + finish
            for (from, to) in zip(route, route.dropFirst()) {
                XCTAssertEqual(game.turn, 0)
                XCTAssertNil(game.winner)
                if game.moves.count == 357 {
                    XCTAssertEqual(game.computerMove()?.path.last, to)
                }
                XCTAssertTrue(game.play(StarMove(path: [from, to]), by: 0))
                if game.turn != nil {
                    shuttle(&game, seat: 1, file: -1)
                    shuttle(&game, seat: 2, file: -4)
                }
            }
        }
        XCTAssertEqual(game.moves.count, 358)
        XCTAssertEqual(game.winner, 0)
        XCTAssertEqual(game.outcome, .won(0))
        XCTAssertNil(game.turn)
        XCTAssertNil(game.computerMove())
        XCTAssertEqual(game.replay(through: 0), opening)
        let final = try JSONDecoder().decode(StarGame.self, from: JSONEncoder().encode(game))
        XCTAssertEqual(final, game)
        let move = try XCTUnwrap(game.lastMove)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game.turn, 0)
        XCTAssertNil(game.winner)
        XCTAssertTrue(game.play(move, by: 0))
        XCTAssertEqual(game, final)
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game.startingSeat, 1)
        XCTAssertEqual(game.turn, 1)
        XCTAssertEqual(game.position, opening.position)
        XCTAssertTrue(game.moves.isEmpty)
        XCTAssertFalse(game.rematch())
    }

    func testAFullCampWithAnOpposingMarbleDoesNotWin() {
        let target = StarPosition.camps[3]
        var marbles = Dictionary(uniqueKeysWithValues: target.map { ($0, 0) })
        marbles[target[0]] = 1
        XCTAssertFalse(StarPosition(marbles: marbles).occupies(3, seat: 0))
        marbles[target[0]] = 0
        XCTAssertTrue(StarPosition(marbles: marbles).occupies(3, seat: 0))
    }

    func testNoActionCanFollowAnEndAndUndoRestoresTheTurn() throws {
        for seats in StarGame.supportedSeatCounts {
            var game = try XCTUnwrap(StarGame(seatCount: seats))
            let opening = game
            XCTAssertFalse(game.resign(seats))
            XCTAssertTrue(game.resign(1))
            XCTAssertEqual(game.winner, seats == 2 ? 0 : nil)
            XCTAssertFalse(game.agreeDraw())
            XCTAssertNil(game.turn)
            XCTAssertEqual(try roundTrip(game), game)
            XCTAssertTrue(game.undo())
            XCTAssertEqual(game, opening)
            XCTAssertTrue(game.agreeDraw())
            XCTAssertFalse(game.resign(0))
            XCTAssertEqual(try roundTrip(game), game)
            XCTAssertTrue(game.undo())
            XCTAssertEqual(game, opening)
            XCTAssertFalse(game.undo())
            for round in 1...seats {
                XCTAssertTrue(game.resign(0))
                XCTAssertTrue(game.rematch())
                XCTAssertEqual(game.turn, round % seats)
                XCTAssertEqual(try roundTrip(game), game)
            }
        }
    }

    func testTurnLimitDrawCanUndoLastStep() throws {
        var game = StarGame()
        for _ in 0..<StarGame.turnsPerSeat {
            shuttle(&game, seat: 0, file: -4)
            shuttle(&game, seat: 1, file: -4)
        }
        XCTAssertEqual(game.outcome, .draw)
        XCTAssertEqual(try roundTrip(game), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game.moves.count, 239)
        XCTAssertEqual(game.turn, 1)
    }

    private func roundTrip(_ game: StarGame) throws -> StarGame {
        try JSONDecoder().decode(StarGame.self, from: JSONEncoder().encode(game))
    }

    func testDecodingRejectsUnknownHolesIllegalTurnsAndConflictingResults() throws {
        let decoder = JSONDecoder()
        for bad in [
            #"{"seatCount":5,"startingSeat":0,"moves":[]}"#,
            #"{"seatCount":2,"startingSeat":2,"moves":[]}"#,
            #"{"seatCount":2,"startingSeat":0,"moves":[[-1,21]]}"#,
            #"{"seatCount":2,"startingSeat":0,"moves":[[10,121]]}"#,
            #"{"seatCount":2,"startingSeat":0,"moves":[[0,1]]}"#,
            #"{"seatCount":2,"startingSeat":0,"moves":[[]]}"#,
            #"{"seatCount":2,"startingSeat":0,"moves":[],"resignedBy":1,"agreedDraw":true}"#,
        ] {
            XCTAssertThrowsError(try decoder.decode(StarGame.self, from: Data(bad.utf8)))
        }
        let first = [hole(-4, 6), hole(-4, 4)]
        let encoded = try JSONEncoder().encode(StarMove(path: first))
        let invalid = "{\"seatCount\":2,\"startingSeat\":0,\"moves\":[\(String(decoding: encoded, as: UTF8.self)),\(String(decoding: encoded, as: UTF8.self))]}"
        XCTAssertThrowsError(try decoder.decode(StarGame.self, from: Data(invalid.utf8)))
    }
}
