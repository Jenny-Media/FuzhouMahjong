import Foundation
import XCTest
@testable import FuzhouCore

final class AustralianWAMatchTests: XCTestCase {
    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] { ranks.map { TileKind(suit, $0) } }

    private var pureStraight: [TileKind] {
        kinds(.circles, Array(1...9) + [8, 8, 8, 4, 4])
    }

    func testExactTournamentFormsAndExposureRestrictions() throws {
        let straight = pureStraight
        let closedFit = try XCTUnwrap(AustralianWAScoring.win(concealed: straight, melds: [], seatWind: .east,
                                                               limits: true, used: []))
        XCTAssertEqual(closedFit.number, 32)
        XCTAssertNil(AustralianWAScoring.win(concealed: straight, melds: [], seatWind: .east, limits: true, used: [32]))
        XCTAssertTrue(AustralianWAScoring.fishing(concealed: Array(straight.dropLast()), melds: [],
                                                  seatWind: .east, limits: true, used: []))

        let meld = Meld(kind: .chow, tiles: straight.prefix(3).enumerated().map { Tile(id: $0.offset, kind: $0.element) },
                        from: .north)
        XCTAssertFalse(AustralianWAScoring.allows(melds: [meld], seatWind: .east, limits: false, used: []))
        XCTAssertTrue(AustralianWAScoring.allows(melds: [meld], seatWind: .east, limits: true, used: []))
        XCTAssertEqual(AustralianWAScoring.win(concealed: Array(straight.dropFirst(3)), melds: [meld],
                                               seatWind: .east, limits: true, used: [])?.number, 32)

        let mixed = [.characters, .circles, .bamboo] as [Suit]
        let winds = kinds(.wind, [1, 2, 3, 4, 4])
        let runs = [1, 4, 7].flatMap { start in zip(mixed, start...(start + 2)).map(TileKind.init) }
        XCTAssertEqual(AustralianWAScoring.win(concealed: winds + runs, melds: [], seatWind: .east,
                                               limits: false, used: [])?.number, 3)
        XCTAssertNil(AustralianWAScoring.win(concealed: winds + runs, melds: [], seatWind: .east,
                                             limits: false, used: [3]))
    }

    func testSavedFishingDeclarationAllowsDiscardWinAndCrossesOffHand() throws {
        let groups = kinds(.characters, [1, 1, 1, 4, 4, 4]) + kinds(.circles, [2, 2, 2])
            + kinds(.bamboo, [3, 3, 3])
        let wait = TileKind(.wind, 4)
        let open = TileKind(.dragon, 1)
        let test = try deck(east: groups + [wait], extra: open, southDraw: wait)
        var match = FuzhouMatch(deck: test.deck, ruleset: .australianWA)
        let start = match.table(for: .east)
        XCTAssertNil(start.players[Seat.east.id].declaredReady)
        XCTAssertTrue(start.moves.contains(.declareReady(test.extra.id)))

        var skipped = match
        XCTAssertTrue(skipped.apply(.discard(test.extra.id), by: .east))
        passClaims(&skipped)
        XCTAssertEqual(skipped.table(for: .south).drawn, test.southDraw)
        XCTAssertTrue(skipped.apply(.discard(test.southDraw.id), by: .south))
        XCTAssertFalse(skipped.legalMoves(for: .east).contains(.win))

        XCTAssertTrue(match.apply(.declareReady(test.extra.id), by: .east))
        passClaims(&match)
        XCTAssertEqual(match.table(for: .north).players[Seat.east.id].declaredReady, true)
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.table(for: .east), match.table(for: .east))
        match = restored
        XCTAssertTrue(match.apply(.discard(test.southDraw.id), by: .south))
        XCTAssertTrue(match.apply(.win, by: .east))
        passClaims(&match)
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.australianHandNumber, 14)
        XCTAssertEqual(win.lines, [.init(.standardWin, 6)])
        XCTAssertEqual(match.scores, [6, 0, 0, 0])
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).australianUsedHands, [14])
        XCTAssertNil(match.table(for: .east).players[Seat.east.id].declaredReady)
        XCTAssertEqual(match.table(for: .east).dealer, .south)
    }

    func testPerthAwardsDoNotChargeOtherPlayers() {
        let flowers = (1...4).map { Tile(id: $0, kind: .init(.flower, $0)) }
        let kong = Meld(kind: .concealedKong, tiles: (5...8).map { Tile(id: $0, kind: .init(.wind, 1)) }, from: nil)
        XCTAssertEqual(AustralianWAScoring.bonusLines(flowers: flowers, seatWind: .east, melds: [kong],
                                                    fishing: true, winning: false),
                       [.init(.seatFlowers, 1), .init(.flowerSet, 4), .init(.waKongs, 1), .init(.waFishing, 3)])
        XCTAssertEqual(AustralianWAScoring.bonusLines(flowers: flowers, seatWind: .east, melds: [kong],
                                                    fishing: true, winning: true),
                       [.init(.seatFlowers, 1), .init(.flowerSet, 4), .init(.waKongs, 1)])
        XCTAssertEqual(AustralianWAScoring.bonusLines(flowers: flowers, seatWind: .east, melds: [kong],
                                                    fishing: false, winning: false),
                       [.init(.seatFlowers, 1), .init(.flowerSet, 4)])
    }

    func testConcealedKongFaceIsPublic() throws {
        let face = TileKind(.circles, 5)
        let east = kinds(.characters, Array(1...9)) + [face, face, face, .init(.wind, 4)]
        let fixture = try deck(east: east, extra: face, southDraw: .init(.dragon, 1))
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .australianWA)
        let ids = match.table(for: .east).hand.filter { $0.kind == face }.map(\.id) + [fixture.extra.id]
        XCTAssertTrue(match.apply(.meld(.concealedKong, ids.sorted()), by: .east))
        passClaims(&match)
        let table = match.table(for: .south)
        let opponent = table.players[Seat.east.id]
        XCTAssertNil(opponent.concealedKongPositions)
        XCTAssertEqual(table.ruleset.concealedKongBacks, [0, 3])
        XCTAssertEqual(table.displayedMelds(for: opponent), opponent.melds.map(Optional.some))
        let kong = try XCTUnwrap(opponent.melds.first)
        XCTAssertEqual(kong.kind, .concealedKong)
        XCTAssertEqual(kong.tiles.map(\.kind), Array(repeating: face, count: 4))
    }

    func testNearbyGuestKeepsPerthSheetAfterReconnect() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .australianWA)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(before.ruleset, .australianWA)
        XCTAssertEqual(before.australianUsedHands, [])
        room.disconnect(.south)
        XCTAssertTrue(room.paused)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertFalse(room.paused)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.australianUsedHands, before.australianUsedHands)
        XCTAssertEqual(after.hand, before.hand)
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func deck(east: [TileKind], extra: TileKind, southDraw: TileKind) throws
        -> (deck: [Tile], extra: Tile, southDraw: Tile) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let opened = try take(extra)
        let next = try take(southDraw)
        let east = try east.map(take)
        let dealt = (0..<13).flatMap { index in [east[index], pool.removeFirst(), pool.removeFirst(), pool.removeFirst()] }
        return (pool + [next, opened] + dealt.reversed(), opened, next)
    }
}
