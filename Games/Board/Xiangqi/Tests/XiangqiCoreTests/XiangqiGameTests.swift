import XCTest
@testable import XiangqiCore

private func point(_ row: Int, _ col: Int) -> XiangqiPoint {
    XiangqiPoint(row: row, column: col)
}

private func move(_ row: Int, _ col: Int, _ newRow: Int, _ newCol: Int) -> XiangqiMove {
    XiangqiMove(from: point(row, col), to: point(newRow, newCol))
}

private func red(_ kind: XiangqiKind) -> XiangqiPiece {
    XiangqiPiece(side: .red, kind: kind)
}

private func black(_ kind: XiangqiKind) -> XiangqiPiece {
    XiangqiPiece(side: .black, kind: kind)
}

private func position(_ pieces: [XiangqiPoint: XiangqiPiece], turn: XiangqiSide = .red) -> XiangqiGame {
    var board = [point(9, 4): red(.general), point(0, 4): black(.general), point(5, 4): red(.soldier)]
    board.merge(pieces) { _, occupant in occupant }
    return XiangqiGame(start: XiangqiPosition(pieces: board, side: turn))
}

private func repeatCycle(_ moves: [XiangqiMove], from start: XiangqiGame) throws -> XiangqiGame {
    var game = start
    for _ in 0..<2 {
        for move in moves {
            let turn = try XCTUnwrap(game.turn)
            XCTAssertTrue(game.play(move, by: turn), "\(move)")
        }
    }
    return game
}

final class XiangqiGameTests: XCTestCase {
    func testOpeningAndRejectedMovesLeaveNoTrace() {
        var game = XiangqiGame()
        let opening = game
        XCTAssertEqual(game.turn, .red)
        XCTAssertEqual(game.redSeat, 0)
        XCTAssertEqual(game.legalMoves.count, 44)
        XCTAssertEqual(game.piece(at: point(0, 3)), black(.advisor))
        XCTAssertEqual(game.piece(at: point(9, 4)), red(.general))
        XCTAssertTrue(game.legalMoves(from: point(0, 1)).isEmpty)
        XCTAssertFalse(game.play(move(6, 0, 5, 0), by: .black))
        for invalid in [
            move(3, 0, 4, 0), move(9, 0, 6, 0), move(9, 0, 9, 0), move(9, 0, 8, 1),
            move(9, 0, .max, 0), move(.min, 0, 1, 0), move(9, 0, 9, -1),
        ] {
            XCTAssertFalse(game.play(invalid, by: .red))
        }
        XCTAssertFalse(game.undo())
        XCTAssertFalse(game.rematch())
        XCTAssertEqual(game, opening)
    }

    func testPalaceAndFacingGenerals() {
        let game = XiangqiGame(start: XiangqiPosition(pieces: [
            point(7, 4): red(.general), point(7, 3): red(.advisor), point(0, 3): black(.general),
        ], side: .red))
        XCTAssertEqual(Set(game.legalMoves(from: point(7, 4)).map(\.to)), [point(7, 5), point(8, 4)])
        XCTAssertEqual(game.legalMoves(from: point(7, 3)), [move(7, 3, 8, 4)])

        var pin = position([point(5, 4): red(.chariot)])
        XCTAssertFalse(pin.play(move(5, 4, 5, 3), by: .red))
        XCTAssertFalse(pin.play(move(5, 4, 0, 4), by: .red))
        XCTAssertTrue(pin.play(move(5, 4, 3, 4), by: .red))
        XCTAssertEqual(pin.checkedSide, .black)
        XCTAssertFalse(pin.play(move(0, 4, 1, 4), by: .black))
        XCTAssertTrue(pin.play(move(0, 4, 0, 3), by: .black))
        XCTAssertNil(pin.checkedSide)
    }

    func testHorseLegElephantEyeAndRiver() {
        let game = position([
            point(5, 2): red(.horse), point(4, 2): black(.soldier),
            point(9, 2): red(.elephant), point(8, 1): red(.soldier),
        ])
        let horse = game.legalMoves(from: point(5, 2)).map(\.to)
        XCTAssertFalse(horse.contains(point(3, 1)))
        XCTAssertFalse(horse.contains(point(3, 3)))
        XCTAssertTrue(horse.contains(point(4, 0)))
        XCTAssertEqual(game.legalMoves(from: point(9, 2)), [move(9, 2, 7, 4)])

        let elephant = position([point(5, 2): red(.elephant)])
        XCTAssertEqual(Set(elephant.legalMoves(from: point(5, 2)).map(\.to)), [point(7, 0), point(7, 4)])
    }

    func testSoldiersAdvanceAndThenMayMoveSideways() {
        let game = position([point(4, 0): red(.soldier)])
        XCTAssertEqual(game.legalMoves(from: point(5, 4)), [move(5, 4, 4, 4)])
        XCTAssertEqual(Set(game.legalMoves(from: point(4, 0)).map(\.to)), [point(3, 0), point(4, 1)])
        let mirror = position([point(5, 8): black(.soldier), point(4, 0): black(.soldier)], turn: .black)
        XCTAssertEqual(mirror.legalMoves(from: point(4, 0)), [move(4, 0, 5, 0)])
        XCTAssertEqual(Set(mirror.legalMoves(from: point(5, 8)).map(\.to)), [point(6, 8), point(5, 7)])
    }

    func testChariotsCannotJumpAndCannonsNeedExactlyOneScreenToCapture() {
        var game = XiangqiGame()
        XCTAssertFalse(game.play(move(9, 0, 5, 0), by: .red))
        XCTAssertFalse(game.play(move(7, 1, 2, 1), by: .red))
        XCTAssertFalse(game.play(move(7, 1, 1, 1), by: .red))
        XCTAssertTrue(game.play(move(7, 1, 0, 1), by: .red))
        XCTAssertEqual(game.piece(at: point(0, 1)), red(.cannon))

        var double = position([
            point(7, 1): red(.cannon), point(4, 1): black(.horse),
            point(3, 1): red(.soldier), point(0, 1): black(.horse),
        ])
        XCTAssertFalse(double.play(move(7, 1, 0, 1), by: .red))
        XCTAssertTrue(double.play(move(7, 1, 5, 1), by: .red))
    }

    func testAddingAScreenWouldExposeTheGeneral() {
        var game = position([
            point(2, 4): black(.cannon), point(7, 0): red(.chariot),
            point(6, 8): red(.soldier),
        ])
        XCTAssertTrue(game.inCheck)
        XCTAssertFalse(game.play(move(6, 8, 5, 8), by: .red))
        XCTAssertTrue(game.play(move(7, 0, 7, 4), by: .red))
        XCTAssertFalse(game.inCheck)
    }

    func testHardDefendsMateEvenWhenAnotherCaptureCostsMore() throws {
        let game = XiangqiGame(start: XiangqiPosition(pieces: [
            point(0, 4): black(.general), point(0, 3): black(.advisor), point(2, 1): black(.horse),
            point(0, 0): black(.chariot), point(5, 8): black(.chariot),
            point(9, 5): red(.general), point(0, 1): red(.soldier), point(1, 3): red(.soldier),
            point(0, 2): red(.chariot), point(7, 8): red(.chariot),
        ], side: .black))
        // Taking the chariot exposes a chariot and a cheaper advisor. Only
        // taking the advisor mates, so material alone cannot rule it out.
        var trap = game
        XCTAssertTrue(trap.play(move(5, 8, 7, 8), by: .black))
        XCTAssertTrue(trap.legalMoves.contains(move(0, 1, 0, 0)))
        XCTAssertTrue(trap.play(move(0, 2, 0, 3), by: .red))
        XCTAssertEqual(trap.finish, .checkmate)

        var defended = game
        let choice = try XCTUnwrap(game.computerMove(difficulty: .hard))
        XCTAssertTrue(defended.play(choice, by: .black))
        for reply in defended.legalMoves {
            var next = defended
            XCTAssertTrue(next.play(reply, by: .red))
            XCTAssertNotEqual(next.winner, .red, "Lost immediately to \(reply)")
        }
    }

    func testComputerTakesImmediateWinAndCheckmateEndsPlay() throws {
        var game = position([point(1, 0): red(.chariot), point(2, 1): red(.chariot)])
        var computer = game
        let best = try XCTUnwrap(computer.computerMove())
        XCTAssertEqual(best, computer.computerMove())
        XCTAssertTrue(computer.play(best, by: .red))
        XCTAssertEqual(computer.winner, .red)

        XCTAssertTrue(game.play(move(2, 1, 0, 1), by: .red))
        XCTAssertEqual(game.finish, .checkmate)
        XCTAssertEqual(game.checkedSide, .black)
        XCTAssertEqual(game.outcome, .won(.red))
        XCTAssertNil(game.turn)
        XCTAssertNil(game.computerMove())
        XCTAssertTrue(game.legalMoves.isEmpty)
        XCTAssertFalse(game.resign(.black))
        XCTAssertFalse(game.agreeDraw())
        XCTAssertTrue(game.undo())
        XCTAssertNil(game.finish)
        XCTAssertEqual(game.turn, .red)
    }

    func testStalematedSideLoses() {
        var game = XiangqiGame(start: XiangqiPosition(pieces: [
            point(9, 4): red(.general), point(0, 3): black(.general), point(2, 0): red(.chariot),
        ], side: .red))
        XCTAssertTrue(game.play(move(2, 0, 1, 0), by: .red))
        XCTAssertFalse(game.inCheck)
        XCTAssertEqual(game.winner, .red)
        XCTAssertEqual(game.finish, .stalemate)
    }

    func testPerpetualCheckLosesAtThirdOccurrence() throws {
        var game = try repeatCycle([
            move(1, 3, 1, 4), move(0, 4, 0, 3), move(1, 4, 1, 3), move(0, 3, 0, 4),
        ], from: position([point(1, 3): red(.chariot)]))
        XCTAssertEqual(game.finish, .repeatedCheck)
        XCTAssertEqual(game.winner, .black)
        XCTAssertEqual(game.moves.count, 8)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game.checkedSide, .black)
        XCTAssertEqual(game.outcome, .playing)
        XCTAssertTrue(game.play(move(0, 3, 0, 4), by: .black))
        XCTAssertEqual(game.finish, .repeatedCheck)
    }

    func testPerpetualChaseFollowsTheSameMovingHorse() throws {
        let game = try repeatCycle([
            move(6, 0, 6, 2), move(3, 2, 4, 0), move(6, 2, 6, 0), move(4, 0, 3, 2),
        ], from: position([point(6, 0): red(.chariot), point(3, 2): black(.horse)]))
        XCTAssertEqual(game.finish, .repeatedChase)
        XCTAssertEqual(game.winner, .black)
    }

    func testThreatsToDifferentHorsesAreNotPerpetualChase() throws {
        let game = try repeatCycle([
            move(6, 0, 6, 2), move(0, 4, 0, 3), move(6, 2, 6, 0), move(0, 3, 0, 4),
        ], from: position([
            point(6, 0): red(.chariot), point(3, 2): black(.horse), point(3, 0): black(.horse),
        ]))
        XCTAssertEqual(game.finish, .repetition)
        XCTAssertEqual(game.outcome, .draw)
    }

    func testQuietDrawAfterSixtyRoundsWithoutACapture() {
        let reds = [
            point(7, 8), point(7, 7), point(7, 6), point(7, 5),
            point(6, 5), point(6, 6), point(6, 7), point(6, 8),
        ]
        let blacks = [
            point(2, 0), point(2, 1), point(2, 2), point(3, 2), point(3, 1), point(3, 0), point(1, 0),
        ]
        var game = position([reds[0]: red(.chariot), blacks[0]: black(.chariot)])
        for i in 0..<60 {
            for side in [XiangqiSide.red, .black] {
                let path = side == .red ? reds : blacks
                let action = XiangqiMove(from: path[i % path.count], to: path[(i + 1) % path.count])
                XCTAssertTrue(game.play(action, by: side))
            }
        }
        XCTAssertEqual(game.finish, .noCapture)
        XCTAssertEqual(game.outcome, .draw)
    }

    func testSavedPositionRetainsRepetitionAndReplayIsIndependent() throws {
        let cycle = [
            move(9, 1, 7, 2), move(0, 1, 2, 2), move(7, 2, 9, 1), move(2, 2, 0, 1),
        ]
        let game = try repeatCycle(cycle, from: XiangqiGame())
        XCTAssertEqual(game.finish, .repetition)
        XCTAssertEqual(game.replay(through: -1), XiangqiGame())
        XCTAssertEqual(game.replay(through: 99), game)
        var resumed = try roundTrip(game.replay(through: 7))
        XCTAssertEqual(resumed.turn, .black)
        XCTAssertTrue(resumed.play(cycle[3], by: .black))
        XCTAssertEqual(resumed, game)
        XCTAssertEqual(try roundTrip(game), game)
    }

    func testCaptureUndoDrawResignationAndSeatRotation() throws {
        var game = XiangqiGame()
        XCTAssertTrue(game.play(move(7, 1, 0, 1), by: .red))
        XCTAssertTrue(game.play(move(0, 0, 0, 1), by: .black))
        XCTAssertEqual(try roundTrip(game), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game.piece(at: point(0, 1)), red(.cannon))
        XCTAssertEqual(game.piece(at: point(0, 0)), black(.chariot))
        let active = game
        XCTAssertTrue(game.agreeDraw())
        XCTAssertEqual(game.finish, .agreedDraw)
        XCTAssertEqual(try roundTrip(game), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, active)
        XCTAssertTrue(game.resign(.red))
        XCTAssertEqual(game.winner, .black)
        XCTAssertEqual(try roundTrip(game), game)
        XCTAssertTrue(game.undo())
        XCTAssertEqual(game, active)
        XCTAssertTrue(game.resign(.black))
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game.turn, .red)
        XCTAssertEqual(game.redSeat, 1)
        XCTAssertTrue(game.moves.isEmpty)
        XCTAssertEqual(try roundTrip(game), game)
    }

    func testDecodeRejectsInvalidSeatIllegalMoveAndConflictingResults() {
        let invalid = [
            #"{"redSeat":2,"moves":[]}"#,
            #"{"redSeat":0,"moves":[{"from":{"row":0,"column":0},"to":{"row":1,"column":0}}]}"#,
            #"{"redSeat":0,"moves":[],"resignedBy":"red","agreedDraw":true}"#,
        ]
        for sample in invalid {
            XCTAssertThrowsError(try JSONDecoder().decode(XiangqiGame.self, from: Data(sample.utf8)))
        }
    }

    private func roundTrip(_ game: XiangqiGame) throws -> XiangqiGame {
        try JSONDecoder().decode(XiangqiGame.self, from: JSONEncoder().encode(game))
    }
}
