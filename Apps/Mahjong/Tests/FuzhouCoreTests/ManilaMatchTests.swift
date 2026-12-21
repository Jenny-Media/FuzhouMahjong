import Foundation
import XCTest
@testable import FuzhouCore

final class ManilaMatchTests: XCTestCase {
    private struct FixtureRandom: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return seed
        }
    }

    private let joker = TileKind(.bamboo, 9)

    func testHonorsAreReplacedBeforeWildcardAndBonusPaymentSurvivesSave() throws {
        let bonuses = Array(repeating: TileKind(.wind, 1), count: 4)
            + Array(repeating: TileKind(.dragon, 2), count: 4)
            + (1...4).map { TileKind(.flower, $0) } + [TileKind(.season, 1)]
        let scenario = try makeDeck(opening: [.east: bonuses], extra: .init(.characters, 8))
        let match = FuzhouMatch(deck: scenario.deck, ruleset: .filipinoManila)
        let table = match.table(for: .east)
        XCTAssertEqual(table.hand.count, 16)
        XCTAssertNotNil(table.drawn)
        XCTAssertEqual(table.wildcardKinds, [joker])
        XCTAssertEqual(table.players[Seat.east.id].flowerCount, 13)
        XCTAssertEqual(Set(table.players[Seat.east.id].exposedFlowers?.map(\.kind) ?? []), Set(bonuses))
        XCTAssertEqual(table.players.map(\.score), [60, -20, -20, -20])
        XCTAssertEqual(table.remaining, 65)
        for seat in Seat.allCases {
            XCTAssertTrue(match.table(for: seat).hand.allSatisfy { $0.kind.suit.isNumbered })
        }
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.table(for: .east), table)
    }

    func testDealtPopEyeWinsImmediatelyAndCollectsFromThreeOpponents() throws {
        let scenario = try makeDeck(opening: [.west: [joker, joker, joker]], extra: .init(.characters, 8))
        let match = FuzhouMatch(deck: scenario.deck, ruleset: .filipinoManila)
        let result = try XCTUnwrap(match.result)
        let win = try XCTUnwrap(result.regional?.wins.first)
        XCTAssertEqual(result.winner, .west)
        XCTAssertNil(win.source)
        XCTAssertEqual(win.winningHand.count { $0.kind == joker }, 3)
        XCTAssertEqual(win.lines, [.init(.manilaPopEye, 100)])
        XCTAssertEqual(match.scores, [-100, -100, 300, -100])
    }

    func testJokerPairWaitAndSevenDistinctPairsUseDifferentShapes() throws {
        let sequences = kinds(.characters, [1, 2, 3, 4, 5, 6, 7, 8, 9])
            + kinds(.circles, [1, 2, 3, 7, 8, 9])
        let hand = sequences + [joker, .init(.circles, 5)]
        let score = try XCTUnwrap(ManilaScoring.best(concealed: hand, melds: [], flowers: 0,
                                                     joker: joker, beforeFifthDiscard: true))
        XCTAssertEqual(score.lines, [.init(.standardWin, 25), .init(.manilaNoFlowers, 25), .init(.concealed, 25),
                                     .init(.manilaBeforeFifth, 50), .init(.allSequences, 25),
                                     .init(.manilaJokerWait, 50), .init(.nineTileStraight, 25)])
        XCTAssertEqual(score.shape.groups.flatMap(\.tiles).sorted(), hand.sorted())
        XCTAssertEqual(ManilaScoring.transfers(score.points, winner: .south, source: .east), [-225, 225, 0, 0])
        XCTAssertEqual(ManilaScoring.transfers(score.points, winner: .south, source: nil), [-225, 675, -225, -225])

        let pairs = kinds(.characters, [1, 1, 4, 4, 7, 7]) + kinds(.bamboo, [1, 1, 4, 4, 7, 7])
            + kinds(.circles, [7, 7, 1, 2, 3])
        let seven = try XCTUnwrap(ManilaScoring.best(concealed: pairs, melds: [], flowers: 1,
                                                     joker: joker, beforeFifthDiscard: false))
        XCTAssertEqual(seven.lines, [.init(.standardWin, 25), .init(.concealed, 25), .init(.sevenPairs, 25)])
        XCTAssertEqual(seven.shape.groups.count(where: { $0.kind == .pair }), 7)
        XCTAssertEqual(seven.shape.groups.flatMap(\.tiles).sorted(), pairs.sorted())
    }

    func testDiscardWinTransfersOnlyFromDiscarderAfterRestoringClaim() throws {
        let waiting = kinds(.characters, [1, 2, 3, 4, 5, 6, 7, 8, 9])
            + kinds(.circles, [1, 2, 3, 7, 8, 9]) + [joker]
        let scenario = try makeDeck(opening: [.south: waiting], extra: .init(.circles, 5))
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .filipinoManila)
        XCTAssertTrue(match.apply(.discard(scenario.extra.id), by: .east))
        XCTAssertTrue(match.legalMoves(for: .south).contains(.win))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .south))
        for seat in [Seat.west, .north] where match.result == nil && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.total, 225)
        XCTAssertEqual(match.scores, [-225, 225, 0, 0])
        XCTAssertEqual(win.groups.flatMap(\.tiles).map(\.id).sorted(), win.winningHand.map(\.id).sorted())
    }

    func testComputerPlayersCompleteAHandAndNearbyRestoresTheSameRules() throws {
        var random = FixtureRandom(seed: 758)
        var match = FuzhouMatch(using: &random, ruleset: .filipinoManila)
        for _ in 0..<450 {
            guard let (seat, move) = match.nextComputerMove(excluding: []) else { break }
            XCTAssertTrue(match.apply(move, by: seat))
        }
        XCTAssertNotNil(match.result)
        XCTAssertEqual(match.scores.reduce(0, +), 0)
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).roundNumber, 2)
        XCTAssertNotNil(match.table(for: .east).wildcardKinds)

        var room = NearbyMatch(hostName: "Host", ruleset: .filipinoManila)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertTrue(room.paused)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertFalse(room.paused)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(before.wildcardKinds, after.wildcardKinds)
        XCTAssertEqual(before.hand, after.hand)
        XCTAssertEqual(after.ruleset, .filipinoManila)
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func makeDeck(opening: [Seat: [TileKind]], extra: TileKind) throws -> (deck: [Tile], extra: Tile) {
        var pool = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        func filler() throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind.suit.isNumbered && $0.kind != joker })
            return pool.remove(at: index)
        }
        let indicator = try take(joker)
        let dealerExtra = try take(extra)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 16 { racks[seat.id].append(try filler()) }
        }
        let bonusCount = racks.flatMap { $0 }.count(where: ManilaScoring.bonus)
        let replacements = try (0..<bonusCount).map { _ in try filler() }
        let reserve = try [filler(), filler(), indicator]
        let deal = (0..<2).flatMap { batch in
            racks.flatMap { $0[(batch * 8)..<(batch * 8 + 8)] }
        }
        return (replacements + reserve + pool + [dealerExtra] + deal.reversed(), dealerExtra)
    }
}
