import Foundation
import XCTest
@testable import FuzhouCore

final class RegionalMatchTests: XCTestCase {
    func testNewTableSelectionKeepsTheBundledCatalogAndFallsBackForDeferredRules() {
        let bundled = FuzhouRuleset.builtIn + FuzhouRuleset.regionalRulesets
        XCTAssertEqual(FuzhouRuleset.regionalRulesets.count + 1, 27)
        XCTAssertEqual(bundled.map(\.newTableSelection), bundled)
        XCTAssertEqual(FuzhouRuleset.legacy.newTableSelection, .pureSuit)
        for ruleset in FuzhouRuleset.importedRulesets {
            XCTAssertFalse(bundled.contains(ruleset))
            XCTAssertEqual(ruleset.newTableSelection, .pureSuit)
        }
    }

    func testHongKongGuideHandSettlesBothWays() throws {
        let dots = dots([4, 4, 4, 5, 6, 7, 7, 8, 9])
        let hand = dots + [.init(.wind, 3), .init(.wind, 3)]
        let chow = Meld(kind: .chow, tiles: (1...3).map { Tile(id: $0, kind: .init(.circles, $0)) }, from: .east)
        let discard = RegionalWinContext(winningTile: .init(.circles, 9), source: .north,
                                         seatWind: .south, prevailingWind: .east)
        let selfDraw = RegionalWinContext(winningTile: discard.winningTile, source: nil,
                                          seatWind: .south, prevailingWind: .east)

        let called = try XCTUnwrap(HongKongScoring.best(concealed: hand, melds: [chow], context: discard))
        XCTAssertEqual(called.faan, 3)
        XCTAssertEqual(called.lines, [RegionalScoreLine(.halfFlush, 3)])
        XCTAssertEqual(HongKongScoring.transfers(faan: called.faan, winner: .south, context: discard,
                                                  liable: nil), [0, 32, 0, -32])
        let drew = try XCTUnwrap(HongKongScoring.best(concealed: hand, melds: [chow], context: selfDraw))
        XCTAssertEqual(drew.faan, 4)
        XCTAssertEqual(HongKongScoring.transfers(faan: drew.faan, winner: .south, context: selfDraw,
                                                  liable: nil), [-32, 96, -32, -32])
    }

    func testHongKongRejectsShapeBelowMinimumAndNeverSequencesHonors() {
        let hand = [1, 2, 3, 4, 5, 6].map { TileKind(.characters, $0) } + dots([2, 3, 4])
            + [6, 7, 8].map { TileKind(.bamboo, $0) } + [.init(.dragon, 3), .init(.dragon, 3)]
        let discard = RegionalWinContext(winningTile: .init(.bamboo, 8), source: .north,
                                         seatWind: .south, prevailingWind: .east)
        XCTAssertNil(HongKongScoring.best(concealed: hand, melds: [], context: discard))
        var invalid = hand
        invalid.replaceSubrange(6..<9, with: [.init(.wind, 1), .init(.wind, 2), .init(.wind, 3)])
        XCTAssertTrue(RegionalHand.shapes(invalid, sets: 4, exposed: 0).isEmpty)
    }

    func testHongKongOrphansCanRobConcealedKong() throws {
        let hand = [Suit.characters, .circles, .bamboo].flatMap { suit in
            [TileKind(suit, 1), TileKind(suit, 9)]
        } + [1, 2, 3, 4].map { TileKind(.wind, $0) }
            + [1, 1, 2, 3].map { TileKind(.dragon, $0) }
        let context = RegionalWinContext(winningTile: .init(.dragon, 1), source: .west,
                                         seatWind: .south, prevailingWind: .east, robbedKong: true)
        let result = try XCTUnwrap(HongKongScoring.best(concealed: hand, melds: [], context: context,
                                                        orphansOnly: true))
        XCTAssertEqual(result.faan, 10)
        XCTAssertEqual(result.lines, [RegionalScoreLine(.thirteenOrphans, 10)])
        XCTAssertEqual(HongKongScoring.transfers(faan: result.faan, winner: .south, context: context,
                                                  liable: .north), [0, 768, -768, 0])
    }

    func testHongKongMatchDealsResumesAndFinishesThroughTheSharedEntryPoint() throws {
        var match = FuzhouMatch(ruleset: .hongKongClassical)
        let dealer = match.table(for: .east)
        let guest = match.table(for: .south)
        XCTAssertEqual(dealer.hand.count, 13)
        XCTAssertNotNil(dealer.drawn)
        XCTAssertEqual(dealer.remaining, 83)
        XCTAssertEqual(dealer.players.map(\.rackCount), [14, 13, 13, 13])
        XCTAssertNil(dealer.gold)
        XCTAssertNil(guest.drawn)
        XCTAssertTrue(guest.moves.isEmpty)
        let bytes = try JSONEncoder().encode(match)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: bytes)
        XCTAssertEqual(match.table(for: .east), dealer)
        XCTAssertEqual(match.ruleset, .hongKongClassical)

        for _ in 0..<450 where match.result == nil {
            let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertTrue(match.apply(move, by: seat))
        }
        XCTAssertNotNil(match.result)
        XCTAssertEqual(match.scores.reduce(0, +), 0)
        match.nextRound()
        XCTAssertEqual(match.dealer, .south)
        XCTAssertEqual(match.roundNumber, 2)
        XCTAssertEqual(match.table(for: .south).ruleset, .hongKongClassical)
    }

    private func dots(_ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(.circles, $0) }
    }
}
