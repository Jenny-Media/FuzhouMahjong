import Foundation
import BoardKit
import XCTest
@testable import JunqiCore

final class JunqiGameTests: XCTestCase {
    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    /// Preserve a legal army while fixing the ranks used by a reference line.
    private func layout(_ seat: Int, placing changes: [(Int, JunqiRank)]) -> [JunqiRank] {
        let board = JunqiBoard(variant: .hidden)
        let points = board.home(for: seat)
        var ranks: [JunqiRank] = [
            .engineer, .flag, .mine, .mine, .mine, .brigade, .bomb, .bomb, .battalion, .company,
            .engineer, .battalion, .regiment, .company, .platoon, .regiment, .army,
            .brigade, .division, .division, .commander, .company, .engineer, .platoon, .platoon,
        ]
        var fixed = Set<Int>()
        for (point, rank) in changes {
            let index = points.firstIndex(of: point)!
            let source = ranks.indices.first { !fixed.contains($0) && ranks[$0] == rank }!
            ranks.swapAt(index, source)
            fixed.insert(index)
        }
        XCTAssertTrue(board.valid(ranks, for: seat))
        return ranks
    }

    private func duel(_ variant: JunqiVariant = .hidden,
                      target: JunqiRank = .platoon) -> JunqiGame {
        var game = JunqiGame(variant: variant)
        XCTAssertTrue(game.play(.deploy(layout(0, placing: [(30, .commander)])), by: 0))
        let other = layout(1, placing: [
            (1, .flag), (0, .engineer), (5, .brigade), (10, .battalion),
            (15, .company), (20, .platoon), (25, target),
        ])
        XCTAssertTrue(game.play(.deploy(other), by: 1))
        return game
    }

    func testFlipGameThroughFlagCaptureAndReplay() throws {
        let board = JunqiBoard(variant: .flip)
        let points = board.home(for: 0) + board.home(for: 1)
        var deck = JunqiGame.flipArmy
        deck.swapAt(points.firstIndex(of: 30)!, deck.firstIndex(of: .init(owner: 0, rank: .commander))!)
        deck.swapAt(points.firstIndex(of: 25)!, deck.firstIndex(of: .init(owner: 1, rank: .flag))!)
        var game = JunqiGame(variant: .flip, startingSeat: 0, deck: deck)
        let opening = game.view(for: 0)
        XCTAssertEqual(opening.pieces.compactMap { $0 }.count, 50)
        XCTAssertTrue(opening.pieces.compactMap { $0 }.allSatisfy { $0.owner == nil && $0.rank == nil })
        XCTAssertFalse(opening.canFlip(-1))
        XCTAssertFalse(opening.canFlip(36))
        XCTAssertTrue(opening.canFlip(30))
        XCTAssertFalse(game.play(.flip(30), by: 1))
        XCTAssertTrue(game.play(.flip(30), by: 0))
        XCTAssertFalse(game.play(.flip(30), by: 1))
        XCTAssertTrue(game.play(.flip(25), by: 1))
        game = try roundTrip(game)
        XCTAssertEqual(game.computerMove(), .move(from: 30, to: 25))
        XCTAssertTrue(game.play(.move(from: 30, to: 25), by: 0))
        XCTAssertEqual(game.result, .win(0))
        XCTAssertNil(game.turn)
        XCTAssertFalse(game.play(.flip(31), by: 1))
        XCTAssertEqual(game.nextRound().turn, 1)
        let final = try roundTrip(game.view(for: 0))
        XCTAssertEqual(final.replay(at: 0), opening)
        XCTAssertEqual(final.replay(at: 1)?.pieces[25], JunqiPiece(owner: nil, rank: nil))
        XCTAssertNil(final.replay(at: 4))
        XCTAssertEqual(final.lastMove, .moved(from: 30, to: 25, battle: .flagCaptured))
    }

    func testHiddenAndOpenGamesThroughCaptureWithHostRestore() throws {
        for variant in [JunqiVariant.hidden, .open] {
            var game = duel(variant)
            let opening = game.view(for: 1)
            XCTAssertEqual(opening.pieces[30]?.rank, variant == .open ? .commander : nil)
            XCTAssertEqual(opening.moveCount, 0)
            XCTAssertEqual(opening.lastMove, .deployed)
            XCTAssertEqual(game.turn, 0)
            let path = [30, 25, 20, 15, 10, 5, 0, 1]
            for index in 0..<(path.count - 1) {
                if index == 3 {
                    let saved = game
                    game = try roundTrip(saved)
                    XCTAssertEqual(game, saved)
                }
                XCTAssertTrue(game.play(.move(from: path[index], to: path[index + 1]), by: 0))
                if index < path.count - 2 {
                    let waiting: JunqiMove = index.isMultiple(of: 2)
                        ? .move(from: 29, to: 23) : .move(from: 23, to: 29)
                    XCTAssertTrue(game.play(waiting, by: 1))
                }
            }
            let final = try roundTrip(game.view(for: 1))
            XCTAssertEqual(final.moveCount, 13)
            XCTAssertEqual(final.replay(at: 0), opening)
            XCTAssertEqual(final.replay(at: 1)?.pieces[25]?.rank, variant == .open ? .commander : nil)
            XCTAssertEqual(final.pieces[1]?.rank, variant == .open ? .commander : nil)
            XCTAssertEqual(final.lastMove, .moved(from: 0, to: 1, battle: .flagCaptured))
            XCTAssertEqual(final.result, .win(0))
            XCTAssertEqual(try roundTrip(game), game)
            XCTAssertEqual(game.nextRound().turn, 1)
        }
    }

    func testCommanderLossExposesFlagsOnlyFromThatTurn() throws {
        var game = duel(.hidden, target: .commander)
        let before = game.view(for: nil)
        XCTAssertFalse(before.pieces.contains { $0?.rank != nil })
        XCTAssertTrue(game.play(.move(from: 30, to: 25), by: 0))
        let after = try roundTrip(game.view(for: nil))
        XCTAssertEqual(after.lastMove, .moved(from: 30, to: 25, battle: .bothRemoved))
        XCTAssertNil(after.pieces[30])
        XCTAssertNil(after.pieces[25])
        XCTAssertEqual(after.pieces.compactMap { $0?.rank }, [.flag, .flag])
        XCTAssertEqual(after.replay(at: 0), before)
        XCTAssertTrue(after.targets(from: 29).isEmpty)
    }

    func testInvalidInputsDoNotMutateHostOrAdvanceTurn() throws {
        var game = JunqiGame(variant: .hidden, startingSeat: 1)
        let empty = game
        XCTAssertFalse(game.play(.deploy([]), by: 1))
        XCTAssertFalse(game.play(.flip(15), by: 1))
        XCTAssertFalse(game.play(.move(from: -1, to: Int.max), by: 1))
        XCTAssertFalse(game.play(.resign, by: 0))
        XCTAssertEqual(game, empty)
        XCTAssertTrue(game.play(.resign, by: 1))
        XCTAssertEqual(game.result, .win(0))
        XCTAssertEqual(try roundTrip(game), game)
        game = duel()
        let ready = game
        XCTAssertFalse(game.play(.deploy([]), by: 0))
        XCTAssertFalse(game.play(.move(from: 30, to: 10), by: 0))
        XCTAssertFalse(game.play(.move(from: 25, to: 30), by: 0))
        XCTAssertFalse(game.play(.move(from: Int.min, to: Int.max), by: 0))
        XCTAssertEqual(game, ready)
    }

    func testSeatAndSpectatorPrivacyBeforeAndAfterDeployment() throws {
        for variant in [JunqiVariant.hidden, .open, .teamHidden, .teamOpen] {
            let board = JunqiBoard(variant: variant)
            var rng = Repeatable()
            var game = JunqiGame(variant: variant)
            for seat in 0..<variant.seatCount {
                XCTAssertTrue(game.deploying)
                XCTAssertEqual(game.turn, seat)
                XCTAssertNil(game.view(for: seat).replay(at: 0))
                XCTAssertEqual(game.view(for: seat).pieces.compactMap { $0?.rank }.count, 0)
                XCTAssertTrue(game.play(.deploy(board.deployment(for: seat, using: &rng)), by: seat))
                if game.deploying {
                    XCTAssertEqual(game.view(for: seat).pieces.compactMap { $0?.rank }.count, 25)
                    XCTAssertEqual(game.view(for: nil).pieces.compactMap { $0?.rank }.count, 0)
                    for viewer in 0..<variant.seatCount {
                        let view = game.view(for: viewer)
                        for owner in 0...seat {
                            let visible = board.home(for: owner).compactMap { view.pieces[$0]?.rank }
                            XCTAssertEqual(visible.count, viewer == owner ? 25 : 0)
                        }
                    }
                    game = try roundTrip(game)
                }
            }
            XCTAssertEqual(game.turn, 0)
            for viewer in -1...variant.seatCount {
                let projected = try roundTrip(game.view(for: viewer))
                XCTAssertEqual(projected, game.view(for: viewer))
                XCTAssertEqual(projected, projected.replay(at: 0))
                for owner in 0..<variant.seatCount {
                    let visible = variant == .open || viewer == owner ||
                        (variant == .teamOpen && viewer == (owner + 2) % 4)
                    XCTAssertTrue(board.home(for: owner).allSatisfy {
                        projected.pieces[$0]?.owner == owner && (projected.pieces[$0]?.rank != nil) == visible
                    })
                }
            }
            XCTAssertEqual(game.view(for: nil), game.view(for: -1))
            XCTAssertTrue(game.play(.resign, by: 0))
            XCTAssertEqual(game.result, .win(1))
            XCTAssertEqual(game.view(for: nil).pieces.compactMap { $0?.rank }.count, variant == .open ? 50 : 0)
        }
    }

    func testDifficultyChangesDecisionsWithFixedDeployments() throws {
        var easyDiffers = false, hardDiffers = false
        for variant in [JunqiVariant.open, .hidden] {
            var game = duel(variant)
            for _ in 0..<16 {
                guard let seat = game.turn else { break }
                let standard = try XCTUnwrap(game.computerMove())
                if game.computerMove(difficulty: .easy) != standard { easyDiffers = true }
                if game.computerMove(difficulty: .hard) != standard { hardDiffers = true }
                XCTAssertTrue(game.play(standard, by: seat))
            }
        }
        XCTAssertTrue(easyDiffers)
        XCTAssertTrue(hardDiffers)
    }

    func testUnseenDifferencesCannotChangeViewOrAutomatedDecision() throws {
        let first = duel(.hidden, target: .platoon)
        let second = duel(.hidden, target: .commander)
        XCTAssertNotEqual(first.view(for: 1), second.view(for: 1))
        XCTAssertEqual(first.view(for: 0), second.view(for: 0))
        XCTAssertEqual(first.view(for: nil), second.view(for: nil))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(first.view(for: 0)), try encoder.encode(second.view(for: 0)))
        for level in BoardDifficulty.allCases {
            XCTAssertEqual(first.computerMove(difficulty: level), second.computerMove(difficulty: level))
        }
        let flipA = JunqiGame(variant: .flip, startingSeat: 0, deck: JunqiGame.flipArmy)
        let flipB = JunqiGame(variant: .flip, startingSeat: 0, deck: JunqiGame.flipArmy.reversed())
        XCTAssertEqual(flipA.view(for: 0), flipB.view(for: 0))
        for level in BoardDifficulty.allCases {
            XCTAssertEqual(flipA.computerMove(difficulty: level), flipB.computerMove(difficulty: level))
        }
    }

    func testAutomatedLegalGamesTerminateAndReplay() throws {
        for variant in JunqiVariant.allCases {
            var random = Repeatable()
            let deck = variant == .flip ? JunqiGame.flipArmy.shuffled(using: &random) : []
            var game = JunqiGame(variant: variant, startingSeat: 1, deck: deck)
            let board = JunqiBoard(variant: variant)
            while game.deploying, let turn = game.turn {
                XCTAssertTrue(game.play(.deploy(board.deployment(for: turn, using: &random)), by: turn))
            }
            let opening = game.view(for: 0)
            for _ in 0..<(variant.seatCount * JunqiGame.movesPerSeat) {
                guard let turn = game.turn else { break }
                let move = try XCTUnwrap(game.computerMove())
                guard game.play(move, by: turn) else { return XCTFail("Automated illegal move") }
            }
            XCTAssertNotNil(game.result)
            XCTAssertNil(game.computerMove())
            XCTAssertEqual(try roundTrip(game), game)
            let final = try roundTrip(game.view(for: 0))
            XCTAssertEqual(final.replay(at: 0), opening)
            XCTAssertLessThan(try JSONEncoder().encode(final).count, 128 * 1024)
        }
    }

    func testRejectsInvalidDeckAndForgedHistory() throws {
        let original = try JSONEncoder().encode(JunqiGame())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        json["actions"] = [["flip": ["_0": -20]]]
        XCTAssertThrowsError(try JSONDecoder().decode(JunqiGame.self, from: JSONSerialization.data(withJSONObject: json)))
        json["actions"] = []
        json["deck"] = []
        XCTAssertThrowsError(try JSONDecoder().decode(JunqiGame.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    func testRejectsInvalidReplayAndIncorrectViewer() throws {
        var game = duel()
        XCTAssertTrue(game.play(.move(from: 30, to: 25), by: 0))
        let data = try JSONEncoder().encode(game.view(for: 0))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(json["pieces"])
        var mismatched = json
        mismatched["viewer"] = 1
        XCTAssertThrowsError(try JSONDecoder().decode(JunqiView.self, from: JSONSerialization.data(withJSONObject: mismatched)))
        var badPoint = json
        badPoint["history"] = [["event": ["moved": ["from": -3, "to": 36]], "flags": []]]
        XCTAssertThrowsError(try JSONDecoder().decode(JunqiView.self, from: JSONSerialization.data(withJSONObject: badPoint)))
    }

    func testDrawLimitAndReplayKeepTurnAndPrivateRanks() throws {
        var game = duel()
        let steps: [JunqiMove] = [
            .move(from: 30, to: 36), .move(from: 29, to: 23),
            .move(from: 36, to: 30), .move(from: 23, to: 29),
        ]
        for index in 0..<(2 * JunqiGame.movesPerSeat) {
            XCTAssertTrue(game.play(steps[index % steps.count], by: index % 2))
        }
        XCTAssertEqual(game.result, .draw)
        let view = try roundTrip(game.view(for: 1))
        let penultimate = try XCTUnwrap(view.replay(at: view.moveCount - 1))
        XCTAssertNil(penultimate.result)
        XCTAssertEqual(penultimate.turn, 1)
        XCTAssertEqual(penultimate.pieces[30], JunqiPiece(owner: 0, rank: nil))
        XCTAssertEqual(penultimate, try roundTrip(penultimate))
        XCTAssertLessThan(try JSONEncoder().encode(view).count, 128 * 1024)
    }

    func testTeamRecoveryKeepsReplayPrivateForEveryRole() throws {
        for variant in [JunqiVariant.teamHidden, .teamOpen] {
            var rng = Repeatable()
            var game = JunqiGame(variant: variant, startingSeat: 3)
            let board = JunqiBoard(variant: variant)
            for seat in [3, 0, 1, 2] {
                XCTAssertTrue(game.play(.deploy(board.deployment(for: seat, using: &rng)), by: seat))
            }
            let players: [Int?] = [0, 1, 2, 3, nil]
            let before = players.map { game.view(for: $0) }
            for seat in [3, 0, 1, 2] {
                XCTAssertTrue(game.play(try XCTUnwrap(game.computerMove()), by: seat))
            }
            let restored = try roundTrip(game)
            for (index, player) in players.enumerated() {
                let view = try roundTrip(restored.view(for: player))
                XCTAssertEqual(view, game.view(for: player))
                XCTAssertEqual(view.replay(at: 0), before[index])
                for piece in view.pieces.compactMap({ $0 }) where piece.rank != nil && piece.rank != .flag {
                    let owner = try XCTUnwrap(piece.owner)
                    XCTAssertTrue(player == owner || (variant == .teamOpen && player == (owner + 2) % 4))
                }
            }
        }
    }
}
