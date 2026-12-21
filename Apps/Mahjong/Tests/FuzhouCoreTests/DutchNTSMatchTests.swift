import Foundation
import XCTest
@testable import FuzhouCore

final class DutchNTSMatchTests: XCTestCase {
    func testOrdinaryWinRequiresTwoDoublesAndScoresTheWinningPair() throws {
        let winningTile = TileKind(.circles, 8)
        let concealed = kinds(.characters, [2, 3, 4, 5, 6, 7]) + kinds(.circles, [3, 4, 5, 8, 8])
            + kinds(.bamboo, [4, 5, 6])
        let discard = RegionalWinContext(winningTile: winningTile, source: .west, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(DutchNTSScoring.best(concealed: concealed, melds: [], context: discard))
        XCTAssertEqual(score.points, 96)
        XCTAssertEqual(score.lines, [.init(.ntsBasePoints, 24), .init(.allSequences, 1), .init(.noTerminals, 1)])
        XCTAssertEqual(score.winsPriority, 5)

        let withTerminal = [TileKind(.characters, 1)] + concealed.dropFirst(3)
            + kinds(.characters, [2, 3])
        XCTAssertNil(DutchNTSScoring.best(concealed: withTerminal, melds: [], context: discard))
        let draw = RegionalWinContext(winningTile: winningTile, source: nil, seatWind: .south, prevailingWind: .east)
        XCTAssertNotNil(DutchNTSScoring.best(concealed: withTerminal, melds: [], context: draw))
    }

    func testWindAndIrregularLimitHandValuesAndReciprocalSettlement() {
        let east = TileKind(.wind, 1)
        XCTAssertEqual(DutchNTSScoring.settleLosingHand([east, east], melds: [],
                                                       seatWind: .east, prevailingWind: .east), 32)
        let orphans = RegionalHand.kinds.filter(\.isTerminalOrHonor)
        XCTAssertEqual(DutchNTSScoring.settleLosingHand(orphans, melds: [],
                                                       seatWind: .north, prevailingWind: .east), 1_000)
        XCTAssertEqual(DutchNTSScoring.transfers(values: [8, 88, 4, 16], winner: .south, dealer: .east),
                       [-184, 352, -108, -60])
        XCTAssertEqual(DutchNTSScoring.transfers(values: [2_000, 0, 0, 0], winner: .east, dealer: .east),
                       [12_000, -4_000, -4_000, -4_000])
    }

    func testPairWinOutranksCloserChowAndPersistsSettlement() throws {
        let west = kinds(.characters, [2, 3, 4, 6, 7, 8]) + kinds(.circles, [3, 4]) + kinds(.bamboo, [3, 4, 5, 8, 8])
        let north = kinds(.characters, [3, 4, 5]) + kinds(.circles, [5, 6, 7, 8]) + kinds(.bamboo, [2, 3, 4, 6, 7, 8])
        let (deck, draws, _) = try makeDeck(racks: [.west: west, .north: north], draws: [.init(.wind, 4), .init(.circles, 5)])
        var match = FuzhouMatch(deck: deck, ruleset: .dutchNTS)
        XCTAssertEqual(match.table(for: .east).remaining, 69)
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        XCTAssertTrue(match.apply(.discard(draws[1].id), by: .south))
        XCTAssertTrue(match.apply(.win, by: .west))
        XCTAssertNil(match.result)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .north))
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(result.wins.map(\.winner), [.north])
        XCTAssertEqual(result.wins.first?.groups.first?.tiles.map(\.kind), kinds(.circles, [5, 5]))
        XCTAssertEqual(result.handValues?[.north], 88)
        XCTAssertEqual(result.delta(for: .north), 352)
        XCTAssertEqual(match.scores.reduce(0, +), 0)
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.result?.regional, result)
    }

    func testKongReplacementDoesNotChangeTheRemainingLiveWall() throws {
        let rack = kinds(.circles, [5, 5, 5]) + kinds(.characters, [1, 2, 3, 4, 5, 6, 7, 8, 9]) + [.init(.wind, 2)]
        let (deck, _, reserves) = try makeDeck(racks: [.east: rack], draws: [.init(.circles, 5)],
                                               reserves: [.init(.wind, 2)])
        var match = FuzhouMatch(deck: deck, ruleset: .dutchNTS)
        let kong = try XCTUnwrap(match.legalMoves(for: .east).first {
            if case .meld(.concealedKong, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(kong, by: .east))
        XCTAssertEqual(match.table(for: .east).drawn, reserves[0])
        XCTAssertEqual(match.table(for: .east).remaining, 69)
        XCTAssertEqual(match.table(for: .south).players[Seat.east.id].concealedKongPositions, [0])
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east).remaining, 69)
        XCTAssertEqual(match.table(for: .east).drawn, reserves[0])
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func makeDeck(racks: [Seat: [TileKind]], draws: [TileKind],
                          reserves: [TileKind] = []) throws -> ([Tile], [Tile], [Tile]) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let specified = try racks.mapValues { rack in
            XCTAssertEqual(rack.count, 13)
            return try rack.map(take)
        }
        let live = try draws.map(take)
        let dead = try reserves.map(take)
        let dealt = (0..<13).flatMap { index in
            Seat.allCases.map { specified[$0]?[index] ?? pool.removeFirst() }
        }
        return (dead + pool + live.reversed() + dealt.reversed(), live, dead)
    }
}
