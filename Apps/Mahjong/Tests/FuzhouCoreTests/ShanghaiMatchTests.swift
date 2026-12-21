import Foundation
import XCTest
@testable import FuzhouCore

final class ShanghaiMatchTests: XCTestCase {
    func testKnockingLocksTheRackAndMissingASelfDrawBlocksLaterWins() throws {
        let south = [1, 2, 3].map { TileKind(.characters, $0) }
            + (3...8).map { TileKind(.bamboo, $0) }
            + [1, 1, 4, 5].map { TileKind(.circles, $0) }
        let kinds: [TileKind] = [
            .init(.characters, 8), .init(.characters, 9), .init(.circles, 3), .init(.characters, 7),
            .init(.characters, 6), .init(.circles, 3), .init(.characters, 5), .init(.characters, 4),
            .init(.bamboo, 1), .init(.circles, 6),
        ]
        let (deck, draws) = try makeDeck(south: south, draws: kinds)
        var match = FuzhouMatch(deck: deck, ruleset: .shanghaiKnocking)

        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        passClaims(&match)
        XCTAssertNotNil(match.table(for: .south).drawn)
        XCTAssertFalse(match.table(for: .south).moves.contains(.declareReady(-1)))
        XCTAssertTrue(match.apply(.declareReady(draws[1].id), by: .south))
        passClaims(&match)
        XCTAssertEqual(match.table(for: .north).players[Seat.south.id].declaredReady, true)

        XCTAssertTrue(match.apply(.discard(draws[2].id), by: .west))
        XCTAssertFalse(match.legalMoves(for: .south).contains(.win), "Discard wins need one counted hua")
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(draws[3].id), by: .north))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(draws[4].id), by: .east))
        passClaims(&match)

        let board = match.table(for: .south)
        XCTAssertEqual(Set(board.moves), [.win, .discard(draws[5].id)])
        XCTAssertTrue(match.apply(.discard(draws[5].id), by: .south))
        passClaims(&match)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .south).players[Seat.south.id].winBlocked, true)
        XCTAssertNil(match.table(for: .east).players[Seat.south.id].winBlocked)
        for (seat, index) in [(Seat.west, 6), (.north, 7), (.east, 8)] {
            XCTAssertTrue(match.apply(.discard(draws[index].id), by: seat))
            passClaims(&match)
        }
        XCTAssertEqual(match.table(for: .south).drawn, draws[9])
        XCTAssertEqual(match.legalMoves(for: .south), [.discard(draws[9].id)])
        XCTAssertTrue(match.hasComputerMove(excluding: Set(Seat.allCases)))
        let (seat, forced) = try XCTUnwrap(match.nextComputerMove(excluding: Set(Seat.allCases)))
        XCTAssertEqual(seat, .south)
        XCTAssertEqual(forced, .discard(draws[9].id))
    }

    func testDragonIsExposedAsAFlowerAndNeverAppearsInTheRack() throws {
        let redDragon = TileKind(.dragon, 1)
        let rack = [redDragon] + (1...4).flatMap { rank in [TileKind(.bamboo, rank), TileKind(.bamboo, rank), TileKind(.bamboo, rank)] }
        let (deck, _) = try makeDeck(south: rack, draws: [.init(.circles, 2)])
        let match = FuzhouMatch(deck: deck, ruleset: .shanghaiKnocking)
        let guest = match.table(for: .south)
        XCTAssertEqual(guest.hand.count, 13)
        XCTAssertTrue(guest.hand.allSatisfy { $0.kind.suit != .dragon })
        XCTAssertEqual(guest.players[Seat.south.id].exposedFlowers?.map(\.kind), [redDragon])
        XCTAssertEqual(match.table(for: .east).players[Seat.south.id].exposedFlowers?.map(\.kind), [redDragon])
    }

    func testOneDiscardCanSettleBothKnockedWinnersAndPassTheDealToTheSource() throws {
        let south = [1, 2, 3].map { TileKind(.characters, $0) }
            + (3...8).map { TileKind(.bamboo, $0) }
            + [1, 1, 4].map { TileKind(.circles, $0) } + [.init(.dragon, 1)]
        let west = [4, 5, 6, 8, 8].map { TileKind(.characters, $0) }
            + [1, 2, 3].map { TileKind(.bamboo, $0) }
            + [4, 7, 8, 9].map { TileKind(.circles, $0) } + [.init(.dragon, 2)]
        let kinds: [TileKind] = [.init(.characters, 9), .init(.characters, 7), .init(.wind, 1), .init(.circles, 3)]
        let (deck, draws) = try makeDeck(south: south, west: west, draws: kinds,
                                         openingReplacements: [.init(.circles, 5), .init(.circles, 5)])
        var match = FuzhouMatch(deck: deck, ruleset: .shanghaiKnocking)
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        passClaims(&match)
        XCTAssertTrue(match.apply(.declareReady(draws[1].id), by: .south))
        passClaims(&match)
        XCTAssertTrue(match.apply(.declareReady(draws[2].id), by: .west))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(draws[3].id), by: .north))
        XCTAssertTrue(match.apply(.win, by: .south))
        XCTAssertNil(match.result)
        XCTAssertTrue(match.apply(.win, by: .west))
        let settlement = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(Set(settlement.wins.map(\.winner)), [.south, .west])
        XCTAssertEqual(match.scores, [0, 4, 4, -8])
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).dealer, .north)
    }

    func testPureFlushLimitRisesWithDrawStreakAndNoFlowerDiscardStillFails() throws {
        let hand = [1, 2, 3, 2, 3, 4, 4, 5, 6, 7, 8, 9, 1, 1].map { TileKind(.circles, $0) }
        let draw = RegionalWinContext(winningTile: .init(.circles, 9), source: nil, seatWind: .south, prevailingWind: .east)
        let discard = RegionalWinContext(winningTile: draw.winningTile, source: .west, seatWind: .south, prevailingWind: .east)
        XCTAssertEqual(ShanghaiScoring.best(concealed: hand, melds: [], flowers: [], context: draw,
                                           drawStreak: 0, rolledDouble: false)?.points, 20)
        XCTAssertEqual(ShanghaiScoring.best(concealed: hand, melds: [], flowers: [], context: draw,
                                           drawStreak: 1, rolledDouble: false)?.points, 40)
        XCTAssertNil(ShanghaiScoring.best(concealed: hand, melds: [], flowers: [], context: discard,
                                         drawStreak: 0, rolledDouble: true))
    }

    func testThreeCallContractChangesEachApplicablePayment() {
        XCTAssertEqual(ShanghaiScoring.transfers(points: 4, winner: .south, source: nil, robbedKong: false,
                                                 contracts: [.west], discarderKnocked: false), [-4, 20, -12, -4])
        XCTAssertEqual(ShanghaiScoring.transfers(points: 4, winner: .south, source: .east, robbedKong: false,
                                                 contracts: [.west], discarderKnocked: true), [-4, 8, -4, 0])
        XCTAssertEqual(ShanghaiScoring.transfers(points: 4, winner: .south, source: .east, robbedKong: true,
                                                 contracts: [.west], discarderKnocked: false), [-12, 24, -12, 0])
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.table(for: seat).step == .claim && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func makeDeck(south: [TileKind], west: [TileKind]? = nil, draws: [TileKind],
                          openingReplacements: [TileKind] = []) throws -> ([Tile], [Tile]) {
        var pool = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let rack = try south.map(take)
        let westRack = try west?.map(take)
        let live = try draws.map(take)
        let replacements = try openingReplacements.map(take)
        let dealt = (0..<13).flatMap { index in
            [pool.removeFirst(), rack[index], westRack?[index] ?? pool.removeFirst(), pool.removeFirst()]
        }
        return (replacements + pool + live.reversed() + dealt.reversed(), live)
    }
}
