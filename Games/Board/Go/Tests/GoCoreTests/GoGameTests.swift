import BoardKit
import Foundation
import GoCore
import XCTest

final class GoGameTests: XCTestCase {
    private func position(_ points: [Int]) throws -> GoGame {
        var game = GoGame()
        for point in points {
            XCTAssertTrue(game.play(.place(point), by: try XCTUnwrap(game.turn)), "Point \(point)")
        }
        return game
    }

    private func restored(_ game: GoGame) throws -> GoGame {
        try JSONDecoder().decode(GoGame.self, from: JSONEncoder().encode(game))
    }

    func testCornerCaptureSuicideAndIllegalTurns() throws {
        let capture = try position([9, 0, 1])
        XCTAssertNil(capture.stones[0])
        XCTAssertEqual(capture.lastCaptures, [0])
        var game = try position([1, 80, 9])
        let original = game
        for point in [0, -1, 80, 81, Int.max] {
            XCTAssertFalse(game.play(.place(point), by: .white))
        }
        XCTAssertFalse(game.play(.pass, by: .black))
        XCTAssertFalse(game.play(.mark(1), by: .white))
        XCTAssertEqual(game, original)
    }

    func testMultiStoneCapture() throws {
        let game = try position([9, 0, 10, 1, 2])
        XCTAssertEqual(game.lastCaptures, [0, 1])
        XCTAssertNil(game.stones[0])
        XCTAssertNil(game.stones[1])
    }

    func testKoPersistsThroughRecoveryAndResume() throws {
        var game = try restored(position([1, 2, 9, 12, 19, 20, 80, 10, 11]))
        XCTAssertEqual(game.lastCaptures, [10])
        XCTAssertFalse(game.play(.place(10), by: .white))
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertTrue(game.play(.pass, by: .black))
        XCTAssertTrue(game.play(.resume, by: .white))
        XCTAssertFalse(game.play(.place(10), by: .white))
        XCTAssertTrue(game.play(.place(50), by: .white))
        XCTAssertTrue(game.play(.place(55), by: .black))
        XCTAssertTrue(game.play(.place(10), by: .white))
        XCTAssertEqual(game.lastCaptures, [11])
        XCTAssertTrue(game.undo())
        XCTAssertTrue(game.canPlace(10))
    }

    func testOppositeCornersLeaveSharedSpaceNeutralAndWhiteWinsByKomi() throws {
        var game = try position([0, 80])
        XCTAssertTrue(game.play(.pass, by: .black))
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertTrue(game.scoring)
        XCTAssertEqual(game.score.black, 1)
        XCTAssertEqual(game.score.white, 8.5)
        XCTAssertTrue(game.play(.accept, by: .black))
        XCTAssertNil(game.winner)
        game = try restored(game)
        XCTAssertTrue(game.play(.accept, by: .white))
        XCTAssertEqual(game.winner, .white)
    }

    func testScoringRequiresTwoApprovalsOfSamePosition() throws {
        var game = try position([1, 79, 9, 78])
        XCTAssertTrue(game.play(.pass, by: .black))
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertTrue(game.scoring)
        XCTAssertFalse(game.play(.place(0), by: .black))
        XCTAssertFalse(game.play(.mark(0), by: .black))
        XCTAssertEqual(game.score.black, 3)
        XCTAssertEqual(game.score.white, 9.5)
        XCTAssertTrue(game.play(.accept, by: .black))
        XCTAssertFalse(game.play(.accept, by: .black))
        XCTAssertTrue(game.play(.mark(78), by: .white))
        XCTAssertEqual(game.dead, [78, 79])
        XCTAssertEqual(game.score.black, 81)
        XCTAssertNil(game.acceptedBy)
        XCTAssertTrue(game.play(.mark(79), by: .white))
        XCTAssertTrue(game.dead.isEmpty)
        XCTAssertTrue(game.play(.accept, by: .white))
        game = try restored(game)
        XCTAssertEqual(game.turn, .black)
        XCTAssertTrue(game.play(.accept, by: .black))
        XCTAssertEqual(game.winner, .white)
        XCTAssertNil(game.turn)
        XCTAssertFalse(game.play(.resume, by: .white))
        XCTAssertEqual(try restored(game), game)
        XCTAssertEqual(game.replay(through: 4).turn, .black)
        XCTAssertTrue(game.rematch())
        XCTAssertEqual(game.blackSeat, 1)
        XCTAssertTrue(game.moves.isEmpty)
    }

    func testCancellingAnApprovalKeepsMarksAndRestoresTheApprovingTurn() throws {
        var game = try position([1, 79])
        XCTAssertTrue(game.play(.pass, by: .black))
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertTrue(game.play(.mark(79), by: .black))
        let marked = game
        XCTAssertTrue(game.play(.accept, by: .black))
        game.cancelScoreApproval()
        game.cancelScoreApproval()
        XCTAssertEqual(game, marked)
        XCTAssertEqual(try restored(game), marked)
        XCTAssertTrue(game.play(.accept, by: .black))
        XCTAssertTrue(game.play(.accept, by: .white))
        let result = game
        game.cancelScoreApproval()
        XCTAssertEqual(game, result)
    }

    func testScoringDisputeResumesOriginalTurn() throws {
        var game = try position([40])
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertTrue(game.play(.pass, by: .black))
        XCTAssertTrue(game.play(.mark(40), by: .white))
        XCTAssertTrue(game.play(.accept, by: .white))
        XCTAssertTrue(game.play(.resume, by: .black))
        XCTAssertTrue(game.dead.isEmpty)
        XCTAssertNil(game.acceptedBy)
        XCTAssertEqual(game.turn, .white)
        XCTAssertFalse(game.undo())
        XCTAssertTrue(game.play(.pass, by: .white))
        XCTAssertFalse(game.scoring)
        XCTAssertTrue(game.resign(.white))
        XCTAssertEqual(try restored(game).winner, .black)
    }

    func testInvalidHistoriesRejected() throws {
        let opening = try position([0])
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(opening)) as? [String: Any])
        let moves = try XCTUnwrap(data["moves"] as? [Any])
        data["moves"] = moves + moves
        XCTAssertThrowsError(try JSONDecoder().decode(GoGame.self, from: JSONSerialization.data(withJSONObject: data)))
    }

    func testAllSizesAndPracticeLevelsFinishAfterPass() throws {
        for size in GoSize.allCases {
            for difficulty in BoardDifficulty.allCases {
                var game = GoGame(size: size)
                let move = try XCTUnwrap(game.computerMove(difficulty: difficulty))
                XCTAssertTrue(game.play(move, by: .black))
                XCTAssertTrue(game.play(.pass, by: .white))
                XCTAssertEqual(game.computerMove(difficulty: difficulty), .pass)
                XCTAssertTrue(game.play(.pass, by: .black))
                XCTAssertTrue(game.play(.accept, by: .white))
                XCTAssertEqual(game.computerMove(difficulty: difficulty), .accept)
                XCTAssertTrue(game.play(.accept, by: .black))
                XCTAssertTrue(game.rematch())
                XCTAssertEqual(game.size, size)
            }
        }
    }
}
