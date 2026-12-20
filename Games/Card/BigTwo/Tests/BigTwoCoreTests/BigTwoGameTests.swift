import CardKit
import Foundation
import XCTest
@testable import BigTwoCore

final class BigTwoGameTests: XCTestCase {
    private let three = BigTwoRules.openingCard

    func testTurnOwnershipOpeningAndAtomicRejection() throws {
        var game = BigTwoGame(seed: 42)
        let before = game
        let seat = try XCTUnwrap(game.turn)
        let next = (seat + 1) % 4
        let view = game.view(for: seat)
        let another = try XCTUnwrap(view.hand.first(where: { $0 != three }))
        XCTAssertTrue(view.isOpening)
        XCTAssertFalse(view.canPass)
        XCTAssertFalse(view.canPlay([another]))
        XCTAssertTrue(view.canPlay([three]))
        XCTAssertNil(game.nextRound())
        XCTAssertFalse(game.play(.play([three]), by: next))
        XCTAssertFalse(game.play(.play([three]), by: -1))
        XCTAssertFalse(game.play(.pass, by: seat))
        XCTAssertFalse(game.play(.play([another]), by: seat))
        XCTAssertFalse(game.play(.play([three, three]), by: seat))
        XCTAssertFalse(game.play(.play([]), by: seat))
        XCTAssertEqual(game, before)

        XCTAssertTrue(game.play(.play([three]), by: seat))
        let afterOpening = game
        XCTAssertFalse(game.play(.play([three]), by: next))
        XCTAssertFalse(game.play(.play([another]), by: next))
        XCTAssertFalse(game.view(for: next).canPlay([another]))
        XCTAssertFalse(game.play(.pass, by: seat))
        XCTAssertEqual(game, afterOpening)
    }

    func testOpeningCanContainThreeOfDiamondsInACombination() throws {
        for seed in UInt64(0)..<100 {
            var game = BigTwoGame(seed: seed)
            let opener = try XCTUnwrap(game.turn)
            let view = game.view(for: opener)
            guard let other = view.hand.first(where: { $0.rank == .three && $0 != three }) else { continue }
            XCTAssertTrue(game.play(.play([other, three]), by: opener))
            let next = game.view(for: game.turn)
            XCTAssertEqual(next.lead?.kind, .pair)
            XCTAssertEqual(next.lead?.cards, [three, other])
            XCTAssertFalse(next.canPlay([try XCTUnwrap(next.hand.last)]))
            return
        }
        XCTFail("No fixture with an opening pair")
    }

    func testPassReentryAndNewTrickAfterThreePasses() throws {
        var game = BigTwoGame(seed: 93)
        let first = try XCTUnwrap(game.turn)
        let second = (first + 1) % 4
        let third = (first + 2) % 4
        XCTAssertTrue(game.play(.play([three]), by: first))
        XCTAssertTrue(game.play(.pass, by: second))
        let small = try XCTUnwrap(game.view(for: third).hand.first)
        XCTAssertTrue(game.play(.play([small]), by: third))
        XCTAssertEqual(game.view(for: third).passes, 0)
        XCTAssertTrue(game.play(.pass, by: (first + 3) % 4))
        XCTAssertTrue(game.play(.pass, by: first))
        XCTAssertEqual(game.view(for: second).passes, 2)
        let large = try XCTUnwrap(game.view(for: second).hand.last)
        XCTAssertTrue(game.play(.play([large]), by: second))
        for offset in 1...3 {
            let actor = (second + offset) % 4
            XCTAssertTrue(game.play(.pass, by: actor))
            XCTAssertEqual(game.view(for: nil).lastPassedSeat, actor)
        }
        let fresh = game.view(for: second)
        XCTAssertEqual(fresh.turn, second)
        XCTAssertNil(fresh.lead)
        XCTAssertEqual(fresh.lastPlay?.seat, second)
        XCTAssertFalse(fresh.isOpening)
        XCTAssertFalse(fresh.canPass)
        XCTAssertFalse(game.play(.pass, by: second))
        XCTAssertTrue(game.play(.play([try XCTUnwrap(fresh.hand.first)]), by: second))
    }

    func testCompletedHandsWithResumesAndCumulativeScores() throws {
        var game = BigTwoGame(seed: 12)
        for hand in 1...4 {
            let prior = game.scores
            XCTAssertEqual(game.handNumber, hand)
            XCTAssertEqual(game.moveCount, 0)
            XCTAssertEqual(game.scoreChanges, [0, 0, 0, 0])
            XCTAssertEqual(game.view(for: nil).counts, [13, 13, 13, 13])
            var used = Set<PlayingCard>()
            while let seat = game.turn {
                guard game.moveCount < 208 else { return XCTFail("Hand did not finish") }
                let move = try XCTUnwrap(game.computerMove())
                let view = game.view(for: seat)
                XCTAssertTrue(view.canAct)
                XCTAssertNil(game.view(for: (seat + 1) % 4).computerMove())
                switch move {
                case .pass: XCTAssertTrue(view.canPass)
                case .play(let cards):
                    XCTAssertTrue(view.canPlay(cards))
                    XCTAssertTrue(used.isDisjoint(with: cards))
                    used.formUnion(cards)
                }
                let count = game.moveCount
                guard game.play(move, by: seat) else { return XCTFail("Computer move rejected") }
                XCTAssertEqual(game.moveCount, count + 1)
                if count % 9 == 1 || game.turn == nil {
                    let restored = try roundTrip(game)
                    XCTAssertEqual(restored, game)
                    for seat in 0..<4 {
                        let projected = game.view(for: seat)
                        XCTAssertEqual(try roundTrip(projected), restored.view(for: seat))
                    }
                    game = restored
                }
            }
            let winner = try XCTUnwrap(game.winner)
            let result = game.view(for: winner)
            XCTAssertEqual(result.counts[winner], 0)
            XCTAssertEqual(result.counts.reduce(0, +) + used.count, 52)
            XCTAssertGreaterThan(game.scoreChanges[winner], 0)
            XCTAssertEqual(game.scores, zip(prior, game.scoreChanges).map(+))
            XCTAssertEqual(game.scores.reduce(0, +), 0)
            XCTAssertNil(game.computerMove())
            XCTAssertFalse(game.play(.pass, by: winner))
            let updated = game.scores
            game = try XCTUnwrap(game.nextRound(seed: UInt64(hand)))
            XCTAssertEqual(game.scores, updated)
        }
    }

    func testPlayerAndSpectatorWireViewsContainOnlyPermittedCards() throws {
        var game = BigTwoGame(seed: 352)
        var publicCards = Set<PlayingCard>()
        for _ in 0...10 {
            for seat: Int? in [nil, -1, 0, 1, 2, 3, 4] {
                let view = game.view(for: seat)
                let viewer = seat.flatMap { (0..<4).contains($0) ? $0 : nil }
                XCTAssertEqual(view.viewer, viewer)
                XCTAssertEqual(view.hand.count, viewer.map { view.counts[$0] } ?? 0)
                let json = try object(view)
                XCTAssertNil(json["hands"])
                XCTAssertEqual(try allFaces(in: json), publicCards.union(view.hand))
                XCTAssertEqual(try roundTrip(view), view)
            }
            guard let turn = game.turn else { break }
            let move = try XCTUnwrap(game.computerMove())
            if case .play(let cards) = move { publicCards.formUnion(cards) }
            XCTAssertTrue(game.play(move, by: turn))
        }
    }

    func testSwappingOpponentsHiddenHandsDoesNotChangeDecisionOrPayload() throws {
        var game = BigTwoGame(seed: 820)
        let opener = try XCTUnwrap(game.turn)
        XCTAssertTrue(game.play(.play([three]), by: opener))
        let actor = try XCTUnwrap(game.turn)
        var host = try object(game)
        var hands = try XCTUnwrap(host["hands"] as? [[Any]])
        hands.swapAt((actor + 1) % 4, (actor + 2) % 4)
        host["hands"] = hands
        let other = try decode(BigTwoGame.self, host)
        XCTAssertNotEqual(other, game)
        XCTAssertEqual(game.view(for: actor), other.view(for: actor))
        XCTAssertEqual(game.view(for: nil), other.view(for: nil))
        XCTAssertEqual(game.computerMove(), other.computerMove())
    }

    func testDecodingRejectsInvalidHistoryAndHiddenHandInjection() throws {
        let game = BigTwoGame(seed: 8)
        let original = try object(game)
        var payload = original
        var hands = try XCTUnwrap(payload["hands"] as? [[Any]])
        hands[1][0] = hands[0][0]
        payload["hands"] = hands
        XCTAssertThrowsError(try decode(BigTwoGame.self, payload))

        let turn = try XCTUnwrap(game.turn)
        let opening = try object(BigTwoMove.play([three]))
        let pass = try object(BigTwoMove.pass)
        let invalid: [String: Any] = [
            "first": -1, "version": 999, "handNumber": Int.max,
            "prior": [Int.max, 0, 1, 0], "moves": [opening, pass, pass, pass, opening],
        ]
        for (key, bad) in invalid {
            payload = original
            var round = try XCTUnwrap(payload["round"] as? [String: Any])
            round[key] = bad
            payload["round"] = round
            XCTAssertThrowsError(try decode(BigTwoGame.self, payload), key)
        }
        var viewer = try object(game.view(for: turn))
        viewer.removeValue(forKey: "viewer")
        XCTAssertThrowsError(try decode(BigTwoView.self, viewer))
        viewer["viewer"] = (turn + 1) % 4
        XCTAssertThrowsError(try decode(BigTwoView.self, viewer))
        viewer["viewer"] = 4
        XCTAssertThrowsError(try decode(BigTwoView.self, viewer))
    }

    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decode<T: Decodable>(_ type: T.Type, _ object: [String: Any]) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }

    private func allFaces(in value: Any) throws -> Set<PlayingCard> {
        if let object = value as? [String: Any] {
            if object["rank"] != nil || object["suit"] != nil {
                return [try decode(PlayingCard.self, object)]
            }
            return try allFaces(in: Array(object.values))
        }
        if let array = value as? [Any] {
            var cards = Set<PlayingCard>()
            for item in array { cards.formUnion(try allFaces(in: item)) }
            return cards
        }
        return []
    }
}
