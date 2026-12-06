import Foundation
import XCTest
@testable import FuzhouCore

final class TaiwaneseMatchTests: XCTestCase {
    func testTaiwanesePublishedHandAndDealerPayment() throws {
        let hand = [1, 2, 3, 4, 5, 6].map { TileKind(.characters, $0) }
            + [6, 7, 8, 9, 9].map { TileKind(.circles, $0) }
            + [4, 5, 6].map { TileKind(.bamboo, $0) }
        let redDragon = TileKind(.dragon, 1)
        let exposed = Meld(kind: .pung, tiles: (1...3).map { Tile(id: $0, kind: redDragon) }, from: .north)
        let discard = RegionalWinContext(winningTile: .init(.bamboo, 6), source: .west,
                                         seatWind: .south, prevailingWind: .east)
        let drawn = RegionalWinContext(winningTile: discard.winningTile, source: nil,
                                       seatWind: .south, prevailingWind: .east)
        let called = try XCTUnwrap(TaiwaneseScoring.best(concealed: hand, melds: [exposed], flowers: [],
                                                        ready: nil, context: discard))
        XCTAssertEqual(called.tai, 1)
        XCTAssertEqual(called.lines, [.init(.dragonPungs, 1)])
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: .west, dealer: .east,
                                                  continuation: 0, tai: called.tai, eightFlowers: false),
                       [0, 1_200, -1_200, 0])
        let selfDraw = try XCTUnwrap(TaiwaneseScoring.best(concealed: hand, melds: [exposed], flowers: [],
                                                          ready: nil, context: drawn))
        XCTAssertEqual(selfDraw.tai, 2)
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: nil, dealer: .east,
                                                  continuation: 0, tai: selfDraw.tai, eightFlowers: false),
                       [-1_600, 4_400, -1_400, -1_400])
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: nil, dealer: .east,
                                                  continuation: 1, tai: 3, eightFlowers: false),
                       [-2_200, 5_400, -1_600, -1_600])
    }

    func testTaiwaneseDealsReplacesFlowersAndRestores() throws {
        var unused = Tile.fullSet
        let flowerIndex = try XCTUnwrap(unused.firstIndex { $0.kind == TileKind(.flower, 1) })
        let flower = unused.remove(at: flowerIndex)
        let natural = unused.filter { !$0.kind.suit.isBonus }
        let dealt = [flower] + Array(natural.prefix(64))
        let used = Set(dealt.map(\.id))
        let tail = unused.filter { !used.contains($0.id) }
        var match = FuzhouMatch(deck: tail + Array(dealt.reversed()), ruleset: .taiwanese16)
        let east = match.table(for: .east)
        XCTAssertEqual(east.players.map(\.rackCount), [17, 16, 16, 16])
        XCTAssertEqual(east.players[Seat.east.id].exposedFlowers, [flower])
        XCTAssertEqual(east.remaining, 62)
        XCTAssertTrue(east.hand.allSatisfy { !$0.kind.suit.isBonus })
        XCTAssertNotNil(east.drawn)
        XCTAssertNil(east.gold)

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east), east)
        for _ in 0..<450 where match.result == nil {
            let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertTrue(match.apply(move, by: seat))
        }
        XCTAssertNotNil(match.result)
        XCTAssertEqual(match.scores.reduce(0, +), 120_000)
        let repeats = match.result?.winner == nil || match.result?.winner == .east
        match.nextRound()
        XCTAssertEqual(match.continuation, repeats ? 1 : 0)
        XCTAssertEqual(match.dealer, repeats ? .east : .south)
    }

    func testEightFlowerAwardHasNoBasePayment() {
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .east, source: nil, dealer: .east, continuation: 2,
                                                  tai: nil, eightFlowers: true), [4_800, -1_600, -1_600, -1_600])
    }
}
