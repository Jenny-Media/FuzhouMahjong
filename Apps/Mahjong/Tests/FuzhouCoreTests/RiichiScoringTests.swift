import XCTest
@testable import FuzhouCore

final class RiichiScoringTests: XCTestCase {
    func testPinfuKeepsTwentyFuOnSelfDrawAndThirtyOnRon() throws {
        let hand = tiles(.characters, [2, 3, 4, 5, 6, 7]) + tiles(.circles, [4, 5, 6])
            + tiles(.bamboo, [2, 3, 4]) + tiles(.wind, [4, 4])
        let winning = TileKind(.characters, 7)
        let ron = RiichiScoring.Conditions(winningTile: winning, selfDraw: false, seatWind: .south, roundWind: .east)
        let tsumo = RiichiScoring.Conditions(winningTile: winning, selfDraw: true, seatWind: .south, roundWind: .east)
        let claim = try XCTUnwrap(RiichiScoring.best(concealed: hand, melds: [], conditions: ron))
        let draw = try XCTUnwrap(RiichiScoring.best(concealed: hand, melds: [], conditions: tsumo))
        XCTAssertEqual(claim.hanLines, [.init(.riichiPinfu, 1)])
        XCTAssertEqual(claim.fu, 30)
        XCTAssertEqual(claim.base, 240)
        XCTAssertEqual(draw.hanLines, [.init(.noCallsSelfDraw, 1), .init(.riichiPinfu, 1)])
        XCTAssertEqual(draw.fu, 20)
        XCTAssertEqual(draw.base, 320)
    }

    func testDoraCannotSupplyTheFirstYakuAndIndicatorsWrap() {
        let meld = Meld(kind: .chow, tiles: tiles(.characters, [1, 2, 3]).compactMap { kind in
            Tile.fullSet.first { $0.kind == kind }
        }, from: .west)
        let hand = tiles(.characters, [5, 6, 7]) + tiles(.circles, [2, 3, 4])
            + tiles(.bamboo, [4, 5, 6]) + tiles(.wind, [4, 4])
        var conditions = RiichiScoring.Conditions(winningTile: .init(.characters, 7), selfDraw: false,
                                                   seatWind: .south, roundWind: .east)
        conditions.dora = [.init(.characters, 7)]
        XCTAssertNil(RiichiScoring.best(concealed: hand, melds: [meld], conditions: conditions))
        conditions.finalDiscard = true
        XCTAssertEqual(RiichiScoring.best(concealed: hand, melds: [meld], conditions: conditions)?.hanLines,
                       [.init(.lastDiscard, 1), .init(.riichiDora, 1)])
        XCTAssertEqual(RiichiScoring.dora(after: .init(.dragon, 2)), .init(.dragon, 1))
        XCTAssertEqual(RiichiScoring.dora(after: .init(.dragon, 1)), .init(.dragon, 3))
        XCTAssertEqual(RiichiScoring.dora(after: .init(.wind, 4)), .init(.wind, 1))
        XCTAssertEqual(RiichiScoring.dora(after: .init(.bamboo, 9)), .init(.bamboo, 1))
    }

    func testWrcUsesTwoFuForDoubleWindPairAndRaisedScoringLimits() throws {
        let meld = Meld(kind: .chow, tiles: tiles(.characters, [1, 2, 3]).compactMap { kind in
            Tile.fullSet.first { $0.kind == kind }
        }, from: .north)
        let hand = tiles(.bamboo, [3, 3, 3]) + tiles(.circles, [4, 4, 4])
            + tiles(.characters, [4, 5, 6]) + tiles(.wind, [1, 1])
        var conditions = RiichiScoring.Conditions(winningTile: .init(.characters, 6), selfDraw: false,
                                                   seatWind: .east, roundWind: .east)
        conditions.finalDiscard = true
        let score = try XCTUnwrap(RiichiScoring.best(concealed: hand, melds: [meld], conditions: conditions))
        XCTAssertEqual(score.fu, 30)
        XCTAssertEqual(RiichiScoring.base(han: 4, fu: 30), 2_000)
        XCTAssertEqual(RiichiScoring.base(han: 13, fu: 30), 8_000)
        XCTAssertEqual(RiichiScoring.base(han: 3, fu: 25), 800)
    }

    func testLiabilityHonbaAndDepositsPayExactlyOnce() {
        XCTAssertEqual(RiichiScoring.transfers(base: 8_000, winner: .east, source: .west, dealer: .east,
                                              honba: 1, pot: 1_000, liabilities: [.south]), [49_300, -24_000, -24_300, 0])
        XCTAssertEqual(RiichiScoring.transfers(base: 16_000, winner: .east, source: nil, dealer: .east,
                                              honba: 1, pot: 0, liabilities: [.south]), [96_300, -64_100, -16_100, -16_100])
        XCTAssertEqual(RiichiScoring.notenTransfers(tenpai: [.south]), [-1_000, 3_000, -1_000, -1_000])
        XCTAssertEqual(RiichiScoring.uma(for: [39_500, 39_500, 23_000, 16_000]), [10_000, 10_000, -5_000, -15_000])
    }

    private func tiles(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }
}
