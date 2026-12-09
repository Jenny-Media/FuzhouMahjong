import Foundation
import XCTest
@testable import FuzhouCore

final class HangzhouMatchTests: XCTestCase {
    func testWhiteDragonFloatRestoresAndDoublesTheNextWildcardWait() throws {
        let white = HangzhouScoring.wildcard
        let east = tiles(.characters, [1, 2, 3]) + tiles(.bamboo, [4, 5, 6]) + tiles(.circles, [7, 8, 9])
            + tiles(.dragon, [2, 2, 2]) + [white]
        let south = tiles(.bamboo, [4, 7, 7, 9, 9]) + tiles(.circles, [1, 2, 3])
            + tiles(.characters, [6, 8, 9]) + [white, white]
        let northWind = TileKind(.wind, 4)
        let (deck, draws) = try makeDeck(racks: [.east: east, .south: south], draws: [
            white, .init(.wind, 2), .init(.bamboo, 3), .init(.circles, 4), northWind,
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .hangzhou)
        XCTAssertEqual(match.table(for: .east).wildcardKinds, [white])
        XCTAssertEqual(match.table(for: .east).remaining, 83)
        XCTAssertTrue(match.legalMoves(for: .east).contains(.win))
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        let guest = match.table(for: .south)
        XCTAssertEqual(guest.step, .turn, "White dragon cannot be claimed")
        XCTAssertNil(guest.whiteDragonFloatCount)
        XCTAssertEqual(match.table(for: .east).whiteDragonFloatCount, 1)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        for seat in [Seat.south, .west, .north] {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.total, 4)
        XCTAssertEqual(win.lines, [.init(.hangzhouWhiteWait, 2), .init(.hangzhouFloat, 2)])
        XCTAssertEqual(win.groups.first?.tiles.map(\.kind), [white, northWind])
        XCTAssertTrue(win.groups.first?.tiles.contains(draws[4]) == true)
        XCTAssertEqual(match.scores, [96, -32, -32, -32])
    }

    func testOnlyDealerAndNonDealerCanWinOnEachOthersDiscard() throws {
        let west = tiles(.characters, [2, 3, 4, 5, 6, 7]) + tiles(.circles, [3, 4, 5, 8])
            + tiles(.bamboo, [4, 5, 6])
        let eight = TileKind(.circles, 8)
        let (deck, draws) = try makeDeck(racks: [.west: west], draws: [
            .init(.wind, 4), eight, .init(.bamboo, 9), .init(.wind, 3), eight,
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .hangzhou)
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(draws[1].id), by: .south))
        XCTAssertFalse(match.legalMoves(for: .west).contains(.win))
        passClaims(&match)
        for seat in [Seat.west, .north] {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertTrue(match.apply(.discard(draws[4].id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .west))
        XCTAssertEqual(match.scores, [-8, 0, 8, 0])
        match.nextRound()
        XCTAssertEqual(match.table(for: .west).dealer, .west)
    }

    func testNaturalAndWildcardLuxuryPairsUseDifferentMultipliers() throws {
        let white = HangzhouScoring.wildcard
        let before = tiles(.characters, [2, 2, 2, 2, 5, 5]) + tiles(.bamboo, [1, 1, 8, 8])
            + tiles(.circles, [4, 4, 9])
        let normal = RegionalWinContext(winningTile: .init(.circles, 9), source: nil, seatWind: .south, prevailingWind: .east)
        let clean = try XCTUnwrap(HangzhouScoring.best(beforeWin: before, melds: [], context: normal, floating: nil))
        XCTAssertEqual(clean.multiplier, 8)
        XCTAssertTrue(clean.lines.contains(.init(.hangzhouNaturalPairs, 2)))
        let wildcard = RegionalWinContext(winningTile: white, source: nil, seatWind: .south, prevailingWind: .east)
        let mixed = try XCTUnwrap(HangzhouScoring.best(beforeWin: before, melds: [], context: wildcard, floating: nil))
        XCTAssertEqual(mixed.multiplier, 4)
        XCTAssertFalse(mixed.lines.contains(.init(.hangzhouNaturalPairs, 2)))
    }

    func testWildcardGroupingUsesPhysicalFacesAndSupportsTwoWildcardKinds() throws {
        let white = HangzhouScoring.wildcard
        let red = TileKind(.dragon, 1)
        let hand = tiles(.wind, [3, 3]) + tiles(.bamboo, [8, 9]) + tiles(.circles, [2, 2]) + [white, red]
        let groups = try XCTUnwrap(WildcardHand.groups(hand, wildcards: [white, red], sets: 2))
        XCTAssertEqual(groups.flatMap(\.tiles).sorted(), hand.sorted())
        XCTAssertTrue(groups.contains { $0.kind == .sequence })
        XCTAssertNil(WildcardHand.groups(tiles(.wind, [2, 3]), wildcards: [white, red], sets: 0))
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.table(for: seat).step == .claim && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func tiles(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func makeDeck(racks: [Seat: [TileKind]], draws: [TileKind]) throws -> ([Tile], [Tile]) {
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
        let dealt = (0..<13).flatMap { index in
            Seat.allCases.map { specified[$0]?[index] ?? pool.removeFirst() }
        }
        return (pool + live.reversed() + dealt.reversed(), live)
    }
}
