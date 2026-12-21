import Foundation
import XCTest
@testable import FuzhouCore

final class TianjinMatchTests: XCTestCase {
    func testCatchFiveAddsToTheStraightBeforeOtherMultipliers() throws {
        let characters = kinds(.characters, [1, 2, 3, 4, 6, 7, 8, 9])
        let other = kinds(.bamboo, [2, 3, 4]) + kinds(.wind, [4, 4])
        let five = TileKind(.characters, 5)
        let red = TileKind(.dragon, 1)
        let wild = Set(TianjinScoring.wildcardKinds(indicator: red))
        let score = try XCTUnwrap(TianjinScoring.best(beforeWin: characters + other, melds: [],
                                                       winningTile: five, wildcards: wild, afterKong: false))
        XCTAssertEqual(score.points, 14)
        XCTAssertEqual(score.lines, [.init(.tianjinFiveAndDragon, 7), .init(.tianjinNatural, 2)])
        XCTAssertEqual(score.shape.groups[try XCTUnwrap(score.winningGroup)].tiles, kinds(.characters, [4, 5, 6]))
        let ownSuit = Set(TianjinScoring.wildcardKinds(indicator: .init(.characters, 8)))
        let own = try XCTUnwrap(TianjinScoring.best(beforeWin: characters + other, melds: [],
                                                     winningTile: five, wildcards: ownSuit, afterKong: false))
        XCTAssertEqual(own.points, 14)
        XCTAssertTrue(own.lines.contains(.init(.tianjinOwnDragon, 2)))
    }

    func testDoubleWildcardWaitNeedsItsOwnSetToCombineWithCatchFiveAndDragon() throws {
        let white = TileKind(.dragon, 3)
        let red = TileKind(.dragon, 1)
        XCTAssertEqual(TianjinScoring.wildcardKinds(indicator: white), [white, red])
        let rack = kinds(.circles, Array(1...9)) + kinds(.wind, [2, 2]) + [white, red]
        let drawn = TileKind(.characters, 5)
        let score = try XCTUnwrap(TianjinScoring.best(beforeWin: rack, melds: [], winningTile: drawn,
                                                       wildcards: [white, red], afterKong: false))
        XCTAssertEqual(score.points, 14)
        XCTAssertEqual(score.lines, [.init(.tianjinFiveAndDragon, 7), .init(.tianjinWildcardWait, 2)])
        XCTAssertEqual(score.shape.groups[try XCTUnwrap(score.winningGroup)].tiles, [white, drawn, red])
    }

    func testDiscardingAWildcardBlocksOnlyThatPlayersFutureWinsAndPersists() throws {
        let white = TileKind(.dragon, 3)
        let east = kinds(.characters, [1, 2, 3]) + kinds(.bamboo, [4, 5, 6])
            + kinds(.circles, [1, 2, 3, 6, 7, 8, 8])
        let (deck, draws) = try makeDeck(east: east, indicator: white, draws: [
            white, .init(.wind, 2), .init(.wind, 1), .init(.wind, 3), .init(.circles, 5),
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .tianjin, tianjinReserveCount: 8)
        XCTAssertEqual(match.table(for: .east).wildcardKinds, [white, .init(.dragon, 1)])
        XCTAssertTrue(match.legalMoves(for: .east).contains(.win))
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        XCTAssertEqual(match.table(for: .east).players[Seat.east.id].winBlocked, true)
        XCTAssertNil(match.table(for: .south).players[Seat.east.id].winBlocked)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        for seat in [Seat.south, .west, .north] {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertEqual(match.table(for: .east).drawn, draws[4])
        XCTAssertFalse(match.legalMoves(for: .east).contains(.win))
    }

    func testConcealedKongUsesTheReserveAndEarnsTwoPerOpponent() throws {
        let white = TileKind(.dragon, 3)
        let five = TileKind(.bamboo, 5)
        let rack = [five, five, five] + kinds(.characters, Array(1...9)) + kinds(.wind, [2])
        let reserveDraw = TileKind(.wind, 2)
        let (deck, _) = try makeDeck(east: rack, indicator: white, draws: [five], replacement: reserveDraw)
        var match = FuzhouMatch(deck: deck, ruleset: .tianjin, tianjinReserveCount: 8)
        let remaining = match.table(for: .east).remaining
        let move = try XCTUnwrap(match.legalMoves(for: .east).first {
            if case .meld(.concealedKong, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(move, by: .east))
        XCTAssertEqual(match.table(for: .east).remaining, remaining)
        XCTAssertEqual(match.table(for: .east).drawn?.kind, reserveDraw)
        XCTAssertEqual(match.table(for: .south).players.map(\.score), [6, -2, -2, -2])
        XCTAssertTrue(match.apply(.win, by: .east))
        XCTAssertEqual(match.result?.regional?.adjustments?.count, 3)
        XCTAssertEqual(match.scores, [54, -18, -18, -18])
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func makeDeck(east: [TileKind], indicator: TileKind, draws: [TileKind], replacement: TileKind? = nil)
        throws -> ([Tile], [Tile]) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let eastRack = try east.map(take)
        let live = try draws.map(take)
        let indicatorTile = try take(indicator)
        var reserve = try replacement.map { [try take($0)] } ?? []
        while reserve.count < 8 { reserve.append(pool.removeFirst()) }
        let dealt = eastRack.flatMap { tile in [tile, pool.removeFirst(), pool.removeFirst(), pool.removeFirst()] }
        return (reserve + [indicatorTile] + pool + live.reversed() + dealt.reversed(), live)
    }
}
