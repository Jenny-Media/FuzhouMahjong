import Foundation
import XCTest
@testable import FuzhouCore

final class HarbinMatchTests: XCTestCase {
    func testQualifyingHandScoresClosedWaitAndDoubleLucky() throws {
        let open = Tile.fullSet.filter { $0.kind.suit == .characters && $0.kind.rank <= 3 }
        let chow = [1, 2, 3].compactMap { rank in open.first { $0.kind.rank == rank } }
        let melds = [Meld(kind: .chow, tiles: chow, from: .east)]
        let concealed = kinds(.bamboo, [3, 5]) + kinds(.circles, [2, 2, 7, 8, 9]) + kinds(.dragon, [1, 1, 1])
        let four = TileKind(.bamboo, 4)
        XCTAssertEqual(HarbinScoring.waits(concealed, melds: melds), [four])
        let lucky = try XCTUnwrap(HarbinScoring.best(concealed: concealed, melds: melds, tile: four, luckyDraw: true))
        XCTAssertEqual(lucky.lines, [.init(.closedWait, 2), .init(.harbinLuckyDraw, 2), .init(.harbinDoubleLucky, 2)])
        XCTAssertEqual(lucky.multiplier, 8)
        let nine = TileKind(.bamboo, 9)
        XCTAssertNil(HarbinScoring.best(concealed: concealed, melds: melds, tile: nine, luckyDraw: false))
        XCTAssertEqual(HarbinScoring.best(concealed: concealed, melds: melds, tile: nine, luckyDraw: true)?.multiplier, 2)
    }

    func testReadyDiscardWaivesOnlyTheSpecialDiscarderRate() {
        XCTAssertEqual(HarbinScoring.transfers(winner: .west, source: .south, readyBeforeDiscard: false,
                                                concealedSeats: [.east], multiplier: 2), [-8, -8, 18, -2])
        XCTAssertEqual(HarbinScoring.transfers(winner: .west, source: .south, readyBeforeDiscard: true,
                                                concealedSeats: [.east], multiplier: 2), [-8, -2, 12, -2])
    }

    func testOffTurnChowRequiresReadyAndRevealsBaoOnlyToThatPlayer() throws {
        let offered = TileKind(.circles, 8)
        let discard = TileKind(.bamboo, 8)
        let bao = TileKind(.bamboo, 9)
        let west = kinds(.characters, [1, 2, 3]) + kinds(.bamboo, [3, 5, 8])
            + kinds(.circles, [2, 2, 7, 9]) + kinds(.dragon, [1, 1, 1])
        let (deck, draws) = try makeDeck(west: west, bao: bao, draws: [
            .init(.circles, 8), bao, .init(.characters, 6), .init(.circles, 1), bao,
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .harbin)
        XCTAssertTrue(match.table(for: .west).wildcardKinds?.isEmpty ?? true)
        XCTAssertNil(match.table(for: .west).luckyTile)
        XCTAssertEqual(match.table(for: .east).remaining, 58)
        XCTAssertEqual(match.table(for: .east).drawn?.kind, offered)
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        let choice = try XCTUnwrap(match.legalMoves(for: .west).first {
            if case .meld(.readyChow, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(choice, by: .west))
        for seat in Seat.allCases where match.table(for: seat).step == .claim {
            if match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        }
        let pending = match.table(for: .west)
        XCTAssertTrue(pending.moves.allSatisfy { if case .declareReady = $0 { true } else { false } })
        let selected = try XCTUnwrap(pending.hand.first { $0.kind == discard })
        XCTAssertTrue(match.apply(.declareReady(selected.id), by: .west))
        XCTAssertEqual(match.table(for: .west).luckyTile, bao)
        XCTAssertNil(match.table(for: .east).luckyTile)
        let data = try JSONEncoder().encode(match)
        var restored = try JSONDecoder().decode(FuzhouMatch.self, from: data)
        XCTAssertEqual(restored.table(for: .west), match.table(for: .west))
        XCTAssertEqual(restored.table(for: .west).players[Seat.west.id].declaredReady, true)
        passClaims(&restored)
        for (index, seat) in [Seat.north, .east, .south].enumerated() {
            XCTAssertFalse(restored.legalMoves(for: seat).contains(.win))
            XCTAssertTrue(restored.apply(.discard(draws[index + 1].id), by: seat))
            passClaims(&restored)
        }
        XCTAssertEqual(restored.table(for: .west).drawn, draws[4])
        XCTAssertTrue(restored.apply(.win, by: .west))
        XCTAssertEqual(restored.result?.regional?.wins.first?.lines, [.init(.harbinLuckyDraw, 2)])
    }

    func testChowClaimsTheDiscardWhenItRetiresTheLuckyTile() throws {
        let bao = TileKind(.bamboo, 5)
        let west = kinds(.characters, Array(1...9)) + kinds(.bamboo, [1, 2, 7, 8])
        let (deck, draws) = try makeDeck(west: west, south: kinds(.bamboo, [4, 6]), bao: bao,
                                        draws: [bao, bao, .init(.circles, 1), .init(.circles, 2), bao])
        let indicator = deck[0]
        var match = FuzhouMatch(deck: deck, ruleset: .harbin)
        for seat in Seat.allCases {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        let offered = draws[4]
        XCTAssertTrue(match.apply(.discard(offered.id), by: .east))
        let chow = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .meld(.chow, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(chow, by: .south))
        passClaims(&match)
        let after = match.table(for: .south)
        XCTAssertTrue(after.players[Seat.east.id].discards.contains(indicator))
        XCTAssertFalse(after.players[Seat.east.id].discards.contains(offered))
        XCTAssertTrue(after.players[Seat.south.id].melds.flatMap(\.tiles).contains(offered))
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func makeDeck(west: [TileKind], south: [TileKind] = [], bao: TileKind, draws: [TileKind])
        throws -> ([Tile], [Tile]) {
        var pool = Tile.fullSet.filter { $0.kind.suit.isNumbered || $0.kind == HarbinScoring.redDragon }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let westRack = try west.map(take)
        let southRack = try south.map(take)
        let draws = try draws.map(take)
        let indicator = try take(bao)
        let dealt = westRack.enumerated().flatMap { index, tile in
            [pool.removeFirst(), index < southRack.count ? southRack[index] : pool.removeFirst(), tile, pool.removeFirst()]
        }
        return ([indicator] + pool + draws.reversed() + dealt.reversed(), draws)
    }
}
