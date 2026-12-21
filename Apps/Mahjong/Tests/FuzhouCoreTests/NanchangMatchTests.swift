import Foundation
import XCTest
@testable import FuzhouCore

final class NanchangMatchTests: XCTestCase {
    func testAnHonorChowUsesPrintedJingAndIsOnlyOfferedToNextSeat() throws {
        let north = TileKind(.wind, 4)
        let east = TileKind(.wind, 1)
        let south = TileKind(.wind, 2)
        let west = TileKind(.wind, 3)
        let lower = TileKind(.dragon, 3)
        let scenario = try deck(opening: [.south: [east, south, west], .west: [east, south, west]],
                                extra: north, upper: north, lower: lower)
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .nanchang)
        XCTAssertEqual(match.table(for: .east).remaining, 49)
        XCTAssertEqual(match.table(for: .east).wildcardKinds, [north, east])
        XCTAssertEqual(match.table(for: .east).nanchangLowerJing, [lower, .init(.dragon, 1)])
        XCTAssertTrue(match.apply(.discard(scenario.extra.id), by: .east))
        let chows = match.legalMoves(for: .south).filter {
            if case .meld(.chow, _) = $0 { true } else { false }
        }
        XCTAssertEqual(chows.count, 3)
        XCTAssertFalse(match.legalMoves(for: .west).contains {
            if case .meld(.chow, _) = $0 { true } else { false }
        })
        let printed = try XCTUnwrap(chows.first { move in
            guard case .meld(.chow, let ids) = move else { return false }
            return Set(ids.compactMap { id in match.table(for: .south).hand.first { $0.id == id }?.kind }) == [east, south]
        })
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(printed, by: .south))
        passClaims(&match)
        let exposed = try XCTUnwrap(match.table(for: .south).players[Seat.south.id].melds.first)
        XCTAssertEqual(exposed.tiles.map(\.kind), [east, south, north])
        XCTAssertNil(exposed.wildcardRepresentations)
    }

    func testJingPairWaitPaysOnSelfDrawAndShowsPhysicalSubstitution() throws {
        let jing = TileKind(.dragon, 1)
        let drawn = TileKind(.bamboo, 9)
        let tiles = [1, 2, 3, 4, 5, 6].map { TileKind(.circles, $0) }
            + [2, 3, 4].map { TileKind(.characters, $0) }
            + [TileKind(.wind, 2), .init(.wind, 3), .init(.wind, 4), jing, drawn]
        let discard = RegionalWinContext(winningTile: drawn, source: .west, seatWind: .south, prevailingWind: .east)
        XCTAssertNil(NanchangScoring.best(concealed: tiles, melds: [], wildcards: [jing],
                                        otherSeatsHaveJing: true, winner: .south, dealer: .east, context: discard))
        let selfDraw = RegionalWinContext(winningTile: drawn, source: nil, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(NanchangScoring.best(concealed: tiles, melds: [], wildcards: [jing],
                                                      otherSeatsHaveJing: true, winner: .south, dealer: .east,
                                                      context: selfDraw))
        XCTAssertEqual(score.lines, [.init(.standardWin, 1), .init(.nanchangJingWait, 2), .init(.selfDraw, 2)])
        XCTAssertEqual(score.transfers, [-13, 31, -9, -9])
        let group = try XCTUnwrap(score.winningGroup)
        XCTAssertEqual(score.shape.groups[group].tiles, [jing, drawn])
        XCTAssertEqual(score.shape.groups[group].wildcardFaces, [0: drawn])
    }

    func testSevenStarsUsesAllSevenNaturalHonorsAndStacksWithDoubleGerman() throws {
        let honors = (1...4).map { TileKind(.wind, $0) } + (1...3).map { TileKind(.dragon, $0) }
        let loose = [1, 4, 7].map { TileKind(.bamboo, $0) } + [1, 4, 7].map { TileKind(.circles, $0) }
        let drawn = TileKind(.characters, 4)
        let context = RegionalWinContext(winningTile: drawn, source: nil, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(NanchangScoring.best(concealed: honors + loose + [drawn], melds: [],
            wildcards: [.init(.wind, 1), .init(.wind, 2)], otherSeatsHaveJing: false,
            winner: .south, dealer: .east, context: context))
        XCTAssertEqual(score.lines, [.init(.nanchangSevenStars, 4), .init(.nanchangDoubleGerman, 4), .init(.selfDraw, 2)])
        XCTAssertEqual(score.transfers, [-69, 143, -37, -37])
        XCTAssertEqual(score.shape.groups.first?.kind, .special)
        XCTAssertNil(score.shape.groups.first?.wildcardFaces)
    }

    func testLowerJingSettlesAtOpeningAndUpperJingOnAnExhaustiveDraw() throws {
        let primary = TileKind(.dragon, 1)
        let secondary = TileKind(.dragon, 2)
        let lower = TileKind(.bamboo, 9)
        let lowerNext = TileKind(.bamboo, 1)
        let scenario = try deck(opening: [.east: [primary, primary, secondary, secondary, lower, lowerNext]],
                                extra: .init(.bamboo, 4), upper: primary, lower: lower)
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .nanchang)
        let openingScores = match.table(for: .east).players.map(\.score)
        XCTAssertNotEqual(openingScores, [0, 0, 0, 0])
        XCTAssertEqual(openingScores.reduce(0, +), 0)
        for _ in 0..<90 where match.result == nil {
            let table = match.table(for: .east)
            let draw = try XCTUnwrap(match.table(for: table.current).drawn)
            XCTAssertTrue(match.apply(.discard(draw.id), by: table.current))
            passClaims(&match)
        }
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertTrue(result.wins.isEmpty)
        let opening = (result.adjustments ?? []).filter { $0.reason == .nanchangLowerJing }
        let closing = (result.adjustments ?? []).filter { $0.reason == .nanchangUpperJing }
        XCTAssertFalse(opening.isEmpty)
        XCTAssertFalse(closing.isEmpty)
        XCTAssertEqual(opening.reduce(into: [0, 0, 0, 0]) { values, item in
            values[item.receiver.id] += item.amount
            values[item.payer.id] -= item.amount
        }, openingScores)
        XCTAssertEqual(match.scores.reduce(0, +), 0)
        match.nextRound()
        XCTAssertEqual(match.dealer, .east)
    }

    func testNearbyRejoinKeepsBothJingRevealsAndScores() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .nanchang)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .nanchang)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.wildcardKinds, before.wildcardKinds)
        XCTAssertEqual(after.nanchangLowerJing, before.nanchangLowerJing)
        XCTAssertEqual(after.players.map(\.score), before.players.map(\.score))
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func deck(opening: [Seat: [TileKind]], extra: TileKind, upper: TileKind, lower: TileKind) throws
        -> (deck: [Tile], extra: Tile) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let upper = try take(upper)
        let lower = try take(lower)
        let extra = try take(extra)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        pool.insert(contentsOf: [upper, lower], at: 2)
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return (pool + [extra] + dealt.reversed(), extra)
    }
}
