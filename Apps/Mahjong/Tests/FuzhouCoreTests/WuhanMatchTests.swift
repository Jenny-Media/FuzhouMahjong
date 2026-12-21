import Foundation
import XCTest
@testable import FuzhouCore

final class WuhanMatchTests: XCTestCase {
    func testSmallWinRequiresChowAndTwoLaiziNeedKongReplacement() throws {
        let five = TileKind(.bamboo, 5)
        let laizi = TileKind(.wind, 4)
        let chowFaces = [1, 2, 3].map { TileKind(.bamboo, $0) }
        let chow = Meld(kind: .chow, tiles: physical(chowFaces), from: .east)
        let pung = Meld(kind: .pung, tiles: physical(Array(repeating: .init(.bamboo, 1), count: 3)), from: .east)
        let concealed = [1, 2, 3, 6, 7, 8].map { TileKind(.circles, $0) }
            + [2, 3, 4].map { TileKind(.characters, $0) } + [five, five]
        let context = RegionalWinContext(winningTile: five, source: nil, seatWind: .south, prevailingWind: .east)
        XCTAssertNil(WuhanScoring.best(concealed: concealed + chowFaces, melds: [], laizi: laizi,
                                       context: context, seaDraw: false))
        XCTAssertNil(WuhanScoring.best(concealed: concealed, melds: [pung], laizi: laizi,
                                       context: context, seaDraw: false))
        let natural = try XCTUnwrap(WuhanScoring.best(concealed: concealed, melds: [chow], laizi: laizi,
                                                       context: context, seaDraw: false))
        XCTAssertEqual(natural.lines, [.init(.standardWin, 1), .init(.wuhanHardWin, 2)])
        var doubleLaizi = concealed
        doubleLaizi[0] = laizi
        doubleLaizi[6] = laizi
        XCTAssertNil(WuhanScoring.best(concealed: doubleLaizi, melds: [chow], laizi: laizi,
                                       context: context, seaDraw: false))
        var replacement = context
        replacement.kongChain = 1
        let score = try XCTUnwrap(WuhanScoring.best(concealed: doubleLaizi, melds: [chow], laizi: laizi,
                                                     context: replacement, seaDraw: false))
        XCTAssertEqual(score.lines, [.init(.afterKong, 10)])
        XCTAssertEqual(score.shape.groups.compactMap(\.wildcardFaces).reduce(0) { $0 + $1.count }, 2)
    }

    func testRedDragonAndLaiziSingleKongsReplacePhysicalTilesAcrossRestore() throws {
        let red = WuhanScoring.red
        let laizi = TileKind(.circles, 5)
        let indicator = TileKind(.circles, 4)
        let tail = TileKind(.characters, 9)
        let deck = try scheduledDeck(east: [red, laizi], extra: .init(.bamboo, 5), indicator: indicator, firstReplacement: tail)
        var match = FuzhouMatch(deck: deck, ruleset: .wuhan)
        let opening = match.table(for: .east)
        XCTAssertEqual(opening.remaining, 72)
        XCTAssertEqual(opening.wildcardKinds, [laizi])
        let redTile = try XCTUnwrap(opening.hand.first { $0.kind == red })
        let laiziTile = try XCTUnwrap(opening.hand.first { $0.kind == laizi })
        XCTAssertTrue(match.apply(.replaceFlower(redTile.id), by: .east))
        var table = match.table(for: .east)
        XCTAssertEqual(table.drawn?.kind, tail)
        XCTAssertEqual(table.players[0].exposedFlowers, [redTile])
        XCTAssertEqual(table.players[0].rackCount, 14)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.replaceFlower(laiziTile.id), by: .east))
        table = match.table(for: .east)
        XCTAssertEqual(table.players[0].exposedFlowers, [redTile, laiziTile])
        XCTAssertEqual(table.remaining, 70)
        XCTAssertEqual(table.players[0].rackCount, 14)
    }

    func testSeaFloorGivesFourPrivateDrawsAndContinuesTheDealerOnDraw() throws {
        var random = WuhanTestRandom(state: 23)
        var match = FuzhouMatch(using: &random, ruleset: .wuhan)
        let dealer = match.dealer
        var finalSeats: [Seat] = []
        for _ in 0..<100 where match.result == nil {
            let seat = match.current
            let table = match.table(for: seat)
            if table.wuhanSeaDraw == true {
                finalSeats.append(seat)
                XCTAssertEqual(table.remaining, 4 - finalSeats.count)
                XCTAssertTrue(table.moves.allSatisfy { $0 == .win || $0 == .pass })
                let drawn = try XCTUnwrap(table.drawn)
                XCTAssertFalse(match.apply(.discard(drawn.id), by: seat))
                XCTAssertTrue(match.apply(.pass, by: seat))
            } else {
                let drawn = try XCTUnwrap(table.drawn)
                XCTAssertTrue(match.apply(.discard(drawn.id), by: seat))
                for other in Seat.allCases where match.table(for: other).step == .claim
                    && match.legalMoves(for: other).contains(.pass) {
                    XCTAssertTrue(match.apply(.pass, by: other))
                }
            }
        }
        XCTAssertEqual(Set(finalSeats), Set(Seat.allCases))
        XCTAssertEqual(finalSeats.count, 4)
        XCTAssertTrue(try XCTUnwrap(match.result?.regional).wins.isEmpty)
        XCTAssertEqual(match.scores, [0, 0, 0, 0])
        match.nextRound()
        XCTAssertEqual(match.dealer, dealer)
        XCTAssertNil(match.table(for: .east).wuhanSeaDraw)
    }

    func testPaymentUsesBothPlayersOpenAndKongDoublesAndBaoRedirectsAllShares() {
        let score = WuhanScoring.Score(shape: .init(form: .regular, groups: []),
                                       lines: [.init(.fullFlush, 10), .init(.allPungs, 10), .init(.wuhanHardWin, 2)])
        XCTAssertEqual(WuhanScoring.transfers(score: score, winner: .south, source: .west, dealer: .east,
                                               doubles: [1, 1, 2, 0], liable: nil, robbed: false),
                       [-160, 720, -480, -80])
        XCTAssertEqual(WuhanScoring.transfers(score: score, winner: .south, source: .west, dealer: .east,
                                               doubles: [1, 1, 2, 0], liable: .north, robbed: false),
                       [0, 720, 0, -720])
        XCTAssertEqual(WuhanScoring.wildcard(after: .init(.wind, 4)), .init(.dragon, 2))
        XCTAssertEqual(WuhanScoring.wildcard(after: .init(.dragon, 3)), .init(.wind, 1))
    }

    func testNearbyReconnectKeepsTheSameLaiziAndRack() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .wuhan)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .wuhan)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.wildcardKinds, before.wildcardKinds)
    }

    private func physical(_ faces: [TileKind]) -> [Tile] {
        faces.enumerated().map { Tile(id: $0.offset, kind: $0.element) }
    }

    private func scheduledDeck(east: [TileKind], extra: TileKind, indicator: TileKind, firstReplacement: TileKind) throws -> [Tile] {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let fixed = try [indicator, firstReplacement].map(take)
        let openingDraw = try take(extra)
        var racks = [try east.map(take), [], [], []]
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return fixed + pool + [openingDraw] + dealt.reversed()
    }
}

private struct WuhanTestRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 2862933555777941757 &+ 3037000493
        return state
    }
}
