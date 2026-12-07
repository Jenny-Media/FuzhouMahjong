import Foundation
import XCTest
@testable import FuzhouCore

final class MCRMatchTests: XCTestCase {
    func testChickenIsLegalButFlowersCannotRaiseAnUnderMinimumHand() throws {
        let chow = Meld(kind: .chow, tiles: physical([1, 2, 3].map { TileKind(.characters, $0) }), from: .east)
        let five = TileKind(.characters, 5)
        let pair = [TileKind(.wind, 4), .init(.wind, 4)]
        var context = RegionalWinContext(winningTile: five, source: .east, seatWind: .south, prevailingWind: .east)
        let chicken = [3, 4, 5].map { TileKind(.circles, $0) } + [6, 7, 8].map { TileKind(.bamboo, $0) }
            + pair + [five, five, five]
        let score = try XCTUnwrap(MCRScoring.best(concealed: chicken, melds: [chow], flowers: 1, context: context, lastCopy: false))
        XCTAssertEqual(score.fans, [.chickenHand])
        XCTAssertEqual(score.qualifyingFan, 8)
        XCTAssertEqual(score.total, 9)
        XCTAssertEqual(MCRScoring.transfers(fan: score.total, winner: .south, source: .east), [-17, 33, -8, -8])

        let sixFan = [2, 3, 4].map { TileKind(.circles, $0) } + [3, 4, 5].map { TileKind(.bamboo, $0) }
            + pair + [five, five, five]
        XCTAssertNil(MCRScoring.best(concealed: sixFan, melds: [chow], flowers: 8, context: context, lastCopy: false))
        let lastCopy = try XCTUnwrap(MCRScoring.best(concealed: sixFan, melds: [chow], flowers: 1, context: context, lastCopy: true))
        XCTAssertEqual(lastCopy.fans, [.mixedShiftedChows, .lastCopy])
        XCTAssertEqual(lastCopy.total, 11)

        context.robbedKong = true
        let robbery = try XCTUnwrap(MCRScoring.best(concealed: sixFan, melds: [chow], flowers: 0, context: context, lastCopy: true))
        XCTAssertEqual(robbery.fans, [.robbingKong, .mixedShiftedChows])
    }

    func testKnittedStraightUsesPhysicalTilesAndCanScoreAllTypes() throws {
        let knitted = [1, 4, 7].map { TileKind(.characters, $0) }
            + [2, 5, 8].map { TileKind(.circles, $0) } + [3, 6, 9].map { TileKind(.bamboo, $0) }
        let west = TileKind(.wind, 3)
        let white = TileKind(.dragon, 3)
        let context = RegionalWinContext(winningTile: white, source: .east, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(MCRScoring.best(concealed: knitted + [west, west, west, white, white],
            melds: [], flowers: 0, context: context, lastCopy: false))
        XCTAssertTrue(score.fans.contains(.knittedStraight))
        XCTAssertTrue(score.fans.contains(.allTypes))
        XCTAssertEqual(score.shape.groups.first?.kind, .special)
        XCTAssertEqual(Set(try XCTUnwrap(score.shape.groups.first?.tiles)), Set(knitted))
    }

    func testBigFourWindsCountsFourKongsWithoutImpliedWindFan() throws {
        let melds = (1...4).map { wind in
            Meld(kind: .concealedKong, tiles: physical(Array(repeating: TileKind(.wind, wind), count: 4)), from: nil)
        }
        let pair = TileKind(.dragon, 3)
        var context = RegionalWinContext(winningTile: pair, source: nil, seatWind: .east, prevailingWind: .east)
        context.kongChain = 1
        context.lastTile = true
        let score = try XCTUnwrap(MCRScoring.best(concealed: [pair, pair], melds: melds, flowers: 8,
                                                context: context, lastCopy: true))
        XCTAssertEqual(Set(score.fans),
                       [.bigFourWinds, .fourKongs, .allHonors, .fourConcealedPungs, .lastDraw, .kongReplacement, .fullyConcealed, .lastCopy])
        XCTAssertEqual(score.total, 336)
        XCTAssertEqual(score.lines.reduce(0) { $0 + $1.value }, score.total)
    }

    func testNineGatesRequiresTheNineSidedWaitBeforeDrawingOrClaiming() throws {
        let suit = Suit.characters
        let waiting = [1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9].map { TileKind(suit, $0) }
        let eight = TileKind(suit, 8)
        let three = TileKind(suit, 3)
        let flushTiles = waiting.filter { $0 != three } + [eight, three]
        for source in [nil, Seat.east] {
            let context = RegionalWinContext(winningTile: eight, source: source, seatWind: .south, prevailingWind: .east)
            let nineGates = try XCTUnwrap(MCRScoring.best(concealed: waiting + [eight],
                melds: [], flowers: 0, context: context, lastCopy: false))
            XCTAssertTrue(nineGates.fans.contains(.nineGates))
            XCTAssertFalse(nineGates.fans.contains(.fullFlush))
            XCTAssertEqual(nineGates.fans.contains(.fullyConcealed), source == nil)

            let flushContext = RegionalWinContext(winningTile: three, source: source, seatWind: .south, prevailingWind: .east)
            let flush = try XCTUnwrap(MCRScoring.best(concealed: flushTiles,
                melds: [], flowers: 0, context: flushContext, lastCopy: false))
            XCTAssertFalse(flush.fans.contains(.nineGates))
            XCTAssertTrue(flush.fans.contains(.fullFlush))
        }
    }

    func testTwoConcealedKongsDoNotCountTheSameTwoSetsTwice() throws {
        let kongs = [TileKind(.characters, 1), TileKind(.bamboo, 9)].map { face in
            Meld(kind: .concealedKong, tiles: physical(Array(repeating: face, count: 4)), from: nil)
        }
        let south = TileKind(.wind, 2)
        let red = TileKind(.dragon, 1)
        let chow = [7, 8, 9].map { TileKind(.circles, $0) }
        let context = RegionalWinContext(winningTile: red, source: nil, seatWind: .west, prevailingWind: .east)

        let openPung = Meld(kind: .pung, tiles: physical([south, south, south]), from: .south)
        let twoConcealed = try XCTUnwrap(MCRScoring.best(concealed: chow + [red, red],
            melds: kongs + [openPung], flowers: 0, context: context, lastCopy: false))
        XCTAssertEqual(Set(twoConcealed.fans),
                       [.twoConcealedKongs, .allTypes, .outsideHand, .terminalPung, .singleWait, .selfDraw])
        XCTAssertEqual(twoConcealed.total, 23)
        XCTAssertEqual(MCRScoring.transfers(fan: twoConcealed.total, winner: .west, source: nil), [-31, -31, 93, -31])

        let openChow = Meld(kind: .chow, tiles: physical(chow), from: .south)
        let threeConcealed = try XCTUnwrap(MCRScoring.best(concealed: [south, south, south, red, red],
            melds: kongs + [openChow], flowers: 0, context: context, lastCopy: false))
        XCTAssertTrue(threeConcealed.fans.contains(.twoConcealedKongs))
        XCTAssertTrue(threeConcealed.fans.contains(.threeConcealedPungs))
        XCTAssertEqual(threeConcealed.total, 39)
    }

    func testSeatRotationAndTablePointsSurviveAReopenedMatch() throws {
        var random = MCRTestRandom(state: 7)
        var match = FuzhouMatch(using: &random, ruleset: .mcr)
        let first = match.dealer
        let relative = [[0, 1, 2, 3], [1, 0, 3, 2], [2, 3, 1, 0], [3, 2, 0, 1]]
        for hand in 0..<16 {
            let order = relative[hand / 4].map { first.advanced($0) }
            let table = match.table(for: .south)
            XCTAssertEqual(table.seats, order)
            XCTAssertEqual(table.dealer, order[hand % 4])
            XCTAssertEqual(table.wind(for: .south).id, (try XCTUnwrap(order.firstIndex(of: .south)) - hand % 4 + 4) % 4)
            XCTAssertEqual(table.wind.rawValue, hand / 4)
            for _ in 0..<100 where match.result == nil {
                let seat = match.current
                let state = match.table(for: seat)
                let draw = try XCTUnwrap(state.drawn)
                XCTAssertTrue(match.apply(.discard(draw.id), by: seat))
                for other in Seat.allCases where match.table(for: other).step == .claim
                    && match.legalMoves(for: other).contains(.pass) {
                    XCTAssertTrue(match.apply(.pass, by: other))
                }
            }
            XCTAssertNotNil(match.result)
            if hand == 15 {
                let points = try XCTUnwrap(match.result?.regional?.mcrTablePoints)
                XCTAssertEqual(Set(points.values), [1.75])
                XCTAssertTrue(match.matchFinished)
            } else {
                match.nextRound()
                if hand % 4 == 3 {
                    match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
                }
            }
        }
    }

    func testAFlowerDrawOffersReplacementOrDiscard() throws {
        var deck = Tile.fullSet
        let flowerIndex = try XCTUnwrap(deck.firstIndex { $0.kind == TileKind(.flower, 1) })
        let flower = deck.remove(at: flowerIndex)
        let replacement = deck.removeFirst()
        let openingTiles = Array(deck.filter { !$0.kind.suit.isBonus }.suffix(53))
        let openingIDs = Set(openingTiles.map(\.id))
        deck.removeAll { openingIDs.contains($0.id) }
        let scheduled = [replacement] + deck + [flower] + openingTiles
        var match = FuzhouMatch(deck: scheduled, ruleset: .mcr)
        let first = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertTrue(match.apply(.discard(first.id), by: .east))
        for seat in Seat.allCases where match.table(for: seat).step == .claim
            && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let before = match.table(for: .south)
        XCTAssertEqual(before.drawn, flower)
        XCTAssertTrue(before.moves.contains(.replaceFlower(flower.id)))
        XCTAssertTrue(before.moves.contains(.discard(flower.id)))
        XCTAssertFalse(before.moves.contains(.win))
        XCTAssertTrue(match.apply(.replaceFlower(flower.id), by: .south))
        let after = match.table(for: .south)
        XCTAssertEqual(after.drawn, replacement)
        XCTAssertEqual(after.players[Seat.south.id].exposedFlowers, [flower])
        XCTAssertEqual(after.lastDraw?.flowersReplaced, 1)
        XCTAssertEqual(after.remaining, before.remaining - 1)
    }

    func testNearbyRestorePreservesMCRAndItsSeatOrder() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .mcr)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .mcr)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.seats, before.seats)
    }

    private func physical(_ faces: [TileKind]) -> [Tile] {
        faces.enumerated().map { Tile(id: $0.offset, kind: $0.element) }
    }
}

private struct MCRTestRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 2862933555777941757 &+ 3037000493
        return state
    }
}
