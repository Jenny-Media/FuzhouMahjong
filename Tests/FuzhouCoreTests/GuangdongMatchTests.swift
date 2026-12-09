import Foundation
import XCTest
@testable import FuzhouCore

final class GuangdongMatchTests: XCTestCase {
    func testDiscardCannotWinButTheSameTileCanBeRobbedFromAnAddedKong() throws {
        let five = TileKind(.circles, 5)
        let horse = TileKind(.wind, 4)
        let south = [1, 2, 3, 4, 5, 6].map { TileKind(.characters, $0) }
            + [2, 3, 4].map { TileKind(.bamboo, $0) }
            + [TileKind(.circles, 4), .init(.circles, 6), .init(.dragon, 2), .init(.dragon, 2)]
        let scenario = try deck(opening: [.south: south, .west: [five, five]],
                                head: [.init(.characters, 8), .init(.bamboo, 8), .init(.circles, 8), five],
                                extra: five, horse: horse)
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .guangdongPushDown)
        XCTAssertNil(match.result)
        XCTAssertEqual(match.table(for: .east).remaining, 82)
        XCTAssertTrue(match.apply(.discard(scenario.extra.id), by: .east))
        let southMoves = match.legalMoves(for: .south)
        XCTAssertFalse(southMoves.contains(.win))
        XCTAssertFalse(southMoves.contains { if case .meld(.chow, _) = $0 { true } else { false } })
        let pung = try XCTUnwrap(match.legalMoves(for: .west).first {
            if case .meld(.pung, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(pung, by: .west))
        passClaims(&match)
        let west = try XCTUnwrap(match.table(for: .west).hand.first)
        XCTAssertTrue(match.apply(.discard(west.id), by: .west))
        passClaims(&match)
        for seat in [Seat.north, .east, .south] {
            let drawn = try XCTUnwrap(match.table(for: seat).drawn)
            XCTAssertTrue(match.apply(.discard(drawn.id), by: seat))
            passClaims(&match)
        }
        let westDraw = try XCTUnwrap(match.table(for: .west).drawn)
        XCTAssertEqual(westDraw.kind, five)
        XCTAssertTrue(match.apply(.meld(.addedKong, [westDraw.id]), by: .west))
        XCTAssertTrue(match.legalMoves(for: .south).contains(.win))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .south))
        passClaims(&match)
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(result.wins.first?.source, .west)
        XCTAssertEqual(result.wins.first?.lines, [.init(.standardWin, 1), .init(.robbingKong, 1)])
        XCTAssertEqual(result.guangdongHorse?.kind, horse)
        XCTAssertTrue(result.adjustments?.isEmpty ?? true)
        XCTAssertEqual(match.scores, [0, 6, -6, 0])
    }

    func testHorseMirrorsKongsAndWinsUsingTheDealersSignedShare() {
        let base: [RegionalScoreTransfer] = [
            .init(payer: .south, receiver: .east, amount: 3, reason: .kong),
            .init(payer: .north, receiver: .south, amount: 2, reason: .kong),
            .init(payer: .south, receiver: .west, amount: 4, reason: .guangdongHorse),
        ]
        XCTAssertEqual(GuangdongScoring.horseSeat(.init(.dragon, 2), dealer: .east), .south)
        XCTAssertEqual(GuangdongScoring.horseSeat(.init(.circles, 9), dealer: .west), .west)
        XCTAssertEqual(GuangdongScoring.horseTransfers(base: base, horse: .south, dealer: .east), [
            .init(payer: .east, receiver: .south, amount: 3, reason: .guangdongHorse),
            .init(payer: .north, receiver: .east, amount: 2, reason: .guangdongHorse),
            .init(payer: .east, receiver: .west, amount: 4, reason: .guangdongHorse),
        ])
        XCTAssertEqual(GuangdongScoring.winTransfers(points: 4, winner: .east, liable: nil), [12, -4, -4, -4])
        XCTAssertEqual(GuangdongScoring.winTransfers(points: 4, winner: .east, liable: .north), [12, 0, 0, -12])
    }

    func testSevenPairsAllowFourAlikeAndCountAsABigHand() throws {
        let dots = [1, 1, 1, 1, 3, 3, 5, 5].map { TileKind(.circles, $0) }
        let bamboo = [2, 2, 6, 6, 9, 9].map { TileKind(.bamboo, $0) }
        let drawn = try XCTUnwrap(bamboo.last)
        let context = RegionalWinContext(winningTile: drawn, source: nil, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(GuangdongScoring.best(concealed: dots + bamboo, melds: [], context: context))
        XCTAssertEqual(score.lines, [.init(.sevenPairs, 1)])
        XCTAssertEqual(score.perPayer, 4)
    }

    func testAReconnectingGuestKeepsGuangdongGame() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .guangdongPushDown)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .guangdongPushDown)
        XCTAssertEqual(after.hand, before.hand)
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func deck(opening: [Seat: [TileKind]], head: [TileKind], extra: TileKind, horse: TileKind) throws
        -> (deck: [Tile], extra: Tile) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let horse = try take(horse)
        let extra = try take(extra)
        let head = try head.map(take)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return ([horse] + pool + head.reversed() + [extra] + dealt.reversed(), extra)
    }
}
