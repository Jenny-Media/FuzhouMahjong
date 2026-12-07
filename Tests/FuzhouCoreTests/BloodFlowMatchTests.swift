import Foundation
import XCTest
@testable import FuzhouCore

final class BloodFlowMatchTests: XCTestCase {
    func testOpeningDealerIsRandomInSoloAndNearbyMatches() throws {
        var dealers = Set<Seat>()
        for seed in 0..<32 {
            var soloRandom = DealerRandom(state: UInt64(seed))
            var nearbyRandom = DealerRandom(state: UInt64(seed))
            let solo = FuzhouMatch(using: &soloRandom, ruleset: .sichuanBloodFlow)
            var nearby = NearbyMatch(hostName: "Host", ruleset: .sichuanBloodFlow)
            XCTAssertEqual(nearby.join(key: UUID(), name: "Guest"), .south)
            XCTAssertTrue(nearby.start(using: &nearbyRandom))
            let guest = try XCTUnwrap(nearby.update(for: .south).table)
            XCTAssertEqual(guest.dealer, solo.dealer)
            let dealt = Seat.allCases.map { solo.table(for: $0) }
            XCTAssertEqual(dealt.map { rack($0).count }, Seat.allCases.map { $0 == solo.dealer ? 14 : 13 })
            dealers.insert(solo.dealer)
        }
        XCTAssertEqual(dealers, Set(Seat.allCases))
    }

    func testExchangeStaysPrivateAndKeepsOneExtraDealerTileAcrossRestore() throws {
        var match = FuzhouMatch(ruleset: .sichuanBloodFlow)
        let before = Seat.allCases.map { rack(match.table(for: $0)) }
        var selections: [[Int]] = []
        for seat in Seat.allCases {
            let table = match.table(for: seat)
            XCTAssertEqual(table.step, .exchangeTiles)
            let move = try XCTUnwrap(table.moves.first)
            guard case .exchangeTiles(let ids) = move else { return XCTFail("Expected a three-tile exchange") }
            let other = try XCTUnwrap(before[seat.id].first { !ids.contains($0.id) })
            XCTAssertFalse(match.apply(.exchangeTiles([ids[0], ids[0], other.id].sorted()), by: seat))
            let own = before[seat.id].filter { ids.contains($0.id) }
            XCTAssertEqual(Set(own.map(\.kind.suit)).count, 1)
            selections.append(ids)
            XCTAssertTrue(match.apply(move, by: seat))
            XCTAssertFalse(match.apply(move, by: seat))
            if seat != .north {
                XCTAssertEqual(match.table(for: seat).step, .exchangeTiles)
                XCTAssertEqual(rack(match.table(for: seat)), before[seat.id])
            }
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        }
        for seat in Seat.allCases {
            let table = match.table(for: seat)
            XCTAssertEqual(table.step, .chooseMissingSuit)
            let kept = Set(before[seat.id].map(\.id)).subtracting(selections[seat.id])
            XCTAssertEqual(Set(rack(table).map(\.id)), kept.union(selections[seat.advanced(-1).id]))
            XCTAssertEqual(rack(table).count, seat == table.dealer ? 14 : 13)
            XCTAssertEqual(table.moves.count, 3)
        }
    }

    func testWinnerKeepsPlayingAndEveryonePaysOnSecondWin() throws {
        var unused = Tile.fullSet.filter { $0.kind.suit.isNumbered }
        func take(_ suit: Suit, _ rank: Int) throws -> Tile {
            let index = try XCTUnwrap(unused.firstIndex { $0.kind == TileKind(suit, rank) })
            return unused.remove(at: index)
        }
        let firstWin = try take(.circles, 3)
        let secondWin = try take(.circles, 3)
        let incoming = try [1, 2, 4].map { try take(.circles, $0) }
        let kept = try [5, 6, 7, 8, 9].map { try take(.circles, $0) }
            + [4, 5, 6, 1, 1].map { try take(.bamboo, $0) }
        let outgoing = try [incoming, Array(1...3).map { try take(.characters, $0) },
                            Array(4...6).map { try take(.characters, $0) },
                            Array(7...9).map { try take(.characters, $0) }]
        let racks = outgoing.enumerated().map { index, tiles in
            tiles + (index == Seat.south.id ? kept : (0..<10).map { _ in unused.removeFirst() })
        }
        let deal = (0..<13).flatMap { index in racks.map { $0[index] } }
        var match = FuzhouMatch(deck: unused + [secondWin, firstWin] + deal.reversed(), ruleset: .sichuanBloodFlow)
        for seat in Seat.allCases {
            XCTAssertTrue(match.apply(.exchangeTiles(outgoing[seat.id].map(\.id).sorted()), by: seat))
        }
        for seat in Seat.allCases {
            XCTAssertTrue(match.apply(.chooseMissingSuit(seat == .south ? .characters : .bamboo), by: seat))
        }
        XCTAssertTrue(match.apply(.discard(firstWin.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let locked = match.table(for: .south)
        XCTAssertEqual(locked.current, .south)
        XCTAssertEqual(locked.drawn, secondWin)
        XCTAssertEqual(Set(locked.moves), [.win, .discard(secondWin.id)])
        XCTAssertEqual(locked.players[Seat.south.id].bloodFlowWinningTiles, [firstWin])
        XCTAssertNil(locked.players[Seat.south.id].alreadyWon)
        XCTAssertEqual(locked.players[Seat.south.id].score, 1)
        XCTAssertEqual(locked.regionalDiscardWinners?[firstWin.id], [.south])
        XCTAssertTrue(match.apply(.win, by: .south))
        let continued = match.table(for: .east)
        XCTAssertNil(continued.result)
        XCTAssertEqual(continued.current, .west)
        XCTAssertEqual(continued.players.map(\.score), [-3, 7, -2, -2])
        XCTAssertEqual(continued.players[Seat.south.id].bloodFlowWinningTiles, [firstWin, secondWin])

        for _ in 0..<350 where match.result == nil {
            let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertTrue(match.apply(move, by: seat))
        }
        let settled = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(match.table(for: .east).remaining, 0)
        XCTAssertEqual(settled.wins.prefix(2).map(\.winningTile), [firstWin, secondWin])
        XCTAssertEqual(settled.wins.prefix(2).map(\.total), [1, 2])
        XCTAssertEqual(match.scores.reduce(0, +), 0)
    }

    func testHi8CapsCombinedFanAndScoresTerminalGroups() throws {
        let tiles = [1, 2, 3, 1, 2, 3, 7, 8, 9, 7, 8, 9, 9, 9].map { TileKind(.circles, $0) }
        let context = RegionalWinContext(winningTile: .init(.circles, 9), source: .north,
                                         seatWind: .south, prevailingWind: .east,
                                         robbedKong: true, lastTile: true, opening: .firstDiscard)
        let score = try XCTUnwrap(SichuanScoring.best(concealed: tiles, melds: [], missing: .bamboo,
                                                       opening: .firstDiscard, bloodFlow: context))
        XCTAssertEqual(score.points, 16)
        XCTAssertTrue(score.lines.contains(.init(.terminalInEveryGroup, 2)))
        XCTAssertTrue(score.lines.contains(.init(.robbingKong, 1)))
        XCTAssertFalse(score.lines.contains { $0.pattern == .earthlyWin })
    }

    private func rack(_ table: TableState) -> [Tile] {
        table.hand + [table.drawn].compactMap { $0 }
    }
}

private struct DealerRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
        return state
    }
}
