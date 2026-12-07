import Foundation
import XCTest
@testable import FuzhouCore

final class ZungJungMatchTests: XCTestCase {
    func testAdditiveScoringAndHighestListedLimit() throws {
        let sequences = kinds(.characters, [2, 3, 4, 4, 5, 6])
            + kinds(.bamboo, [3, 4, 5, 8, 8]) + kinds(.circles, [5, 6, 7])
        let ordinary = try XCTUnwrap(ZungJungScoring.best(concealed: sequences, melds: [],
                                                            context: context(.init(.circles, 5))))
        XCTAssertEqual(ordinary.points, 15)
        XCTAssertEqual(Set(ordinary.lines.map(\.pattern)), [.allSequences, .concealed, .noTerminals])

        let winds = kinds(.wind, [1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4]) + kinds(.dragon, [1, 1])
        let limit = try XCTUnwrap(ZungJungScoring.best(concealed: winds, melds: [], context: context(.init(.dragon, 1))))
        XCTAssertEqual(limit.points, 400)
        XCTAssertEqual(limit.lines, [.init(.bigWinds, 400)])

        let gates = kinds(.characters, [1, 1, 1, 2, 3, 4, 5, 5, 6, 7, 8, 9, 9, 9])
        let nineWay = try XCTUnwrap(ZungJungScoring.best(concealed: gates, melds: [],
                                                         context: context(.init(.characters, 5))))
        XCTAssertEqual(nineWay.lines, [.init(.nineGates, 480)])
        let otherWait = try XCTUnwrap(ZungJungScoring.best(concealed: gates, melds: [],
                                                           context: context(.init(.characters, 3))))
        XCTAssertFalse(otherWait.lines.contains { $0.pattern == .nineGates })
    }

    func testCompoundLimitCapsAdditivePatternsBeforeSplittingThePayment() throws {
        let hand = kinds(.bamboo, [1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 6, 6])
        let win = try XCTUnwrap(ZungJungScoring.best(concealed: hand, melds: [],
                                                     context: context(.init(.bamboo, 6), source: .east)))
        XCTAssertEqual(Set(win.lines.map(\.pattern)), [
            .concealed, .fullFlush, .allPungs, .concealedPungs, .fourConsecutiveTriplets,
        ])
        XCTAssertEqual(win.lines.reduce(0) { $0 + $1.value }, 440)
        XCTAssertEqual(win.points, 320)
        XCTAssertEqual(ZungJungScoring.transfers(points: win.points, winner: .south, responsible: .east),
                       [-910, 960, -25, -25])
    }

    func testTheDiscardDecidesWhetherATripletIsConcealed() throws {
        let hand = kinds(.characters, [1, 1, 1, 3, 3, 3])
            + kinds(.circles, [1, 1, 1, 5, 5, 5]) + kinds(.bamboo, [4, 4])
        let onTriplet = try XCTUnwrap(ZungJungScoring.best(concealed: hand, melds: [],
                                                           context: context(.init(.circles, 5), source: .east)))
        XCTAssertTrue(onTriplet.lines.contains(.init(.threeConcealedPungs, 30)))
        XCTAssertFalse(onTriplet.lines.contains { $0.pattern == .concealedPungs })
        let onPair = try XCTUnwrap(ZungJungScoring.best(concealed: hand, melds: [],
                                                        context: context(.init(.bamboo, 4), source: .east)))
        XCTAssertTrue(onPair.lines.contains(.init(.concealedPungs, 125)))
        XCTAssertEqual(onPair.winningGroup.map { onPair.shape.groups[$0].kind }, .pair)
    }

    func testFormalPaymentsKeepIncomeFixedAndRecognizeAnEarlierDiscard() {
        let kind = TileKind(.circles, 5)
        let tile = Tile(id: 10, kind: kind)
        let discarded = TableDiscard(seat: .north, tile: tile)
        let earlier = TableDiscard(seat: .west, tile: Tile(id: 9, kind: kind))
        let winnerDiscard = TableDiscard(seat: .south, tile: Tile(id: 8, kind: kind))
        let responsible = ZungJungScoring.responsibleSeat(winner: .south, source: .north, winningTile: tile,
                                                         discards: [earlier, discarded])
        XCTAssertEqual(responsible, .west)
        XCTAssertEqual(ZungJungScoring.transfers(points: 60, winner: .south, responsible: responsible), [-25, 180, -130, -25])

        let immune = ZungJungScoring.responsibleSeat(winner: .south, source: .north, winningTile: tile,
                                                    discards: [winnerDiscard, earlier, discarded])
        XCTAssertNil(immune)
        XCTAssertEqual(ZungJungScoring.transfers(points: 60, winner: .south, responsible: immune), [-60, 180, -60, -60])
        XCTAssertEqual(ZungJungScoring.transfers(points: 25, winner: .south, responsible: .north), [-25, 75, -25, -25])
    }

    func testZungJungStartsWithThirteenTilesAndHandsPassTheDeal() throws {
        var unused = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(unused.firstIndex { $0.kind == kind })
            return unused.remove(at: index)
        }
        let south = try (kinds(.characters, [2, 3, 4, 4, 5, 6])
            + kinds(.bamboo, [3, 4, 5, 8, 8]) + kinds(.circles, [6, 7])).map(take)
        let winningTile = try take(.init(.circles, 5))
        let deal = (0..<13).flatMap { [unused.removeLast(), south[$0], unused.removeLast(), unused.removeLast()] }
        var match = FuzhouMatch(deck: unused + [winningTile] + deal.reversed(), ruleset: .zungJung)
        let opening = match.table(for: .east)
        XCTAssertEqual(opening.step, .turn)
        XCTAssertEqual(opening.hand.count, 13)
        XCTAssertEqual(opening.drawn, winningTile)
        XCTAssertEqual(opening.remaining, 69)
        XCTAssertNil(opening.gold)
        XCTAssertTrue(match.apply(.discard(winningTile.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        let settlement = try XCTUnwrap(match.result?.regional)
        let win = try XCTUnwrap(settlement.wins.first)
        XCTAssertEqual(win.total, 170)
        XCTAssertTrue(win.lines.contains(.init(.earthlyWin, 155)))
        XCTAssertEqual(match.scores, [-460, 510, -25, -25])
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).dealer, .south)
    }

    private func context(_ winningTile: TileKind, source: Seat? = nil) -> RegionalWinContext {
        RegionalWinContext(winningTile: winningTile, source: source, seatWind: .south, prevailingWind: .east)
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }
}
