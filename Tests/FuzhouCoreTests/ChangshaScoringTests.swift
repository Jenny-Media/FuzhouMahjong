import Foundation
import XCTest
@testable import FuzhouCore

final class ChangshaScoringTests: XCTestCase {
    func testSmallHandNeeds258AsItsPairBeforeAnyEventBonuses() {
        let sets = tiles(.characters, [1, 2, 3]) + tiles(.circles, [2, 3, 4, 4, 5, 6])
            + tiles(.bamboo, [7, 8, 9])
        let ordinary = sets + tiles(.bamboo, [5, 5])
        XCTAssertEqual(ChangshaScoring.best(concealed: ordinary, melds: [], events: [])?.basePoints, 1)
        XCTAssertEqual(ChangshaScoring.best(concealed: ordinary, melds: [], events: [.afterKong])?.basePoints, 6)
        let disallowed = sets + tiles(.bamboo, [3, 3])
        XCTAssertNil(ChangshaScoring.best(concealed: disallowed, melds: [], events: [.afterKong]))
    }

    func testTwoBirdsMultiplyOnlyPaymentsInvolvingTheirSeats() {
        let winnerBird = TileKind(.bamboo, 2)
        let dealerBird = TileKind(.characters, 9)
        let westBird = TileKind(.circles, 3)
        XCTAssertEqual(ChangshaScoring.transfers(base: 12, winner: .south, source: nil, dealer: .east,
                                                 birds: [winnerBird, dealerBird]), [-52, 100, -24, -24])
        XCTAssertEqual(ChangshaScoring.transfers(base: 1, winner: .south, source: .east, dealer: .east,
                                                 birds: [westBird, dealerBird]), [-4, 4, 0, 0])
    }

    func testOpeningClaimsReturnOnlyRelevantTileFacesUnlessTheFullRackIsNeeded() {
        let concealed = Tile.fullSet.filter { $0.kind == TileKind(.characters, 1) }
            + [TileKind(.characters, 2), .init(.bamboo, 6), .init(.circles, 4)].compactMap { kind in
                Tile.fullSet.first { $0.kind == kind }
            }
        let quarter = ChangshaScoring.openingBonuses(concealed)
        XCTAssertEqual(quarter.map(\.pattern), [.changshaOpeningQuad])
        XCTAssertEqual(quarter.flatMap(\.revealed).count, 4)
        let withoutDots = concealed.filter { $0.kind.suit != .circles }
        let disclosed = ChangshaScoring.openingBonuses(withoutDots)
        XCTAssertEqual(disclosed.first { $0.pattern == .changshaOpeningMissingSuit }?.revealed, withoutDots)
    }

    func testOpeningBonusAndTwoTileKongCanBeSavedAndSettled() throws {
        let rack = tiles(.characters, [1, 2, 3, 2]) + tiles(.circles, [2, 3, 4])
            + tiles(.bamboo, [5, 5, 5, 7, 8, 9])
        let drawn = TileKind(.bamboo, 5)
        let reveals: [TileKind] = [.init(.circles, 1), .init(.characters, 2)]
        let birds: [TileKind] = [.init(.characters, 2), .init(.circles, 5)]
        let (deck, revealedTiles, birdTiles) = try makeDeck(east: rack, drawn: drawn, kongReveals: reveals, birds: birds)
        var match = FuzhouMatch(deck: deck, ruleset: .changsha)
        XCTAssertEqual(match.table(for: .east).remaining, 55)
        XCTAssertEqual(match.table(for: .east).openingBonuses, [.changshaOpeningQuad])
        XCTAssertTrue(match.apply(.revealOpeningBonuses, by: .east))
        for seat in Seat.allCases where match.table(for: seat).step == .openingBonuses {
            if match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        }
        XCTAssertEqual(match.table(for: .south).revealedOpeningTiles?[.east]?.map(\.kind), Array(repeating: drawn, count: 4))
        XCTAssertEqual(match.table(for: .south).players.map(\.score), [6, -2, -2, -2])
        let choices = match.legalMoves(for: .east)
        let kong = try XCTUnwrap(choices.first { if case .sealKong(.concealedKong, _) = $0 { true } else { false } })
        XCTAssertTrue(choices.contains { if case .meld(.concealedKong, _) = $0 { true } else { false } })
        XCTAssertTrue(match.apply(kong, by: .east))
        let board = match.table(for: .east)
        XCTAssertEqual(board.step, .kongReveal)
        XCTAssertEqual(board.kongRevealTiles, revealedTiles)
        XCTAssertEqual(board.moves, [.claimKongReveal(revealedTiles[1].id, .win), .pass])
        XCTAssertEqual(match.table(for: .south).moves, [])
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.claimKongReveal(revealedTiles[1].id, .win), by: .east))
        XCTAssertEqual(match.result?.regional?.wins.first?.lines, [.init(.afterKong, 6)])
        XCTAssertEqual(match.result?.regional?.changshaBirds, birdTiles)
        XCTAssertEqual(match.scores, [62, -30, -16, -16])
    }

    func testDifferentPlayersCanWinOnDifferentRevealedTiles() throws {
        let rack = tiles(.characters, [1, 2, 3, 2]) + tiles(.circles, [2, 3, 4])
            + tiles(.bamboo, [5, 5, 5, 7, 8, 9])
        let south = tiles(.characters, [3, 4, 5]) + tiles(.circles, [1, 2, 3, 5, 6, 7]) + tiles(.bamboo, [1, 2, 3, 8])
        let west = tiles(.characters, [6, 7, 8]) + tiles(.circles, [4, 5, 6, 5]) + tiles(.bamboo, [2, 3, 4, 6, 7, 8])
        let (deck, reveals, birds) = try makeDeck(east: rack, south: south, west: west, drawn: .init(.bamboo, 5),
            kongReveals: [.init(.bamboo, 8), .init(.circles, 5)], birds: [.init(.bamboo, 1), .init(.characters, 3)])
        var match = FuzhouMatch(deck: deck, ruleset: .changsha)
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let kong = try XCTUnwrap(match.legalMoves(for: .east).first {
            if case .sealKong(.concealedKong, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(kong, by: .east))
        XCTAssertTrue(match.apply(.claimKongReveal(reveals[0].id, .win), by: .south))
        XCTAssertNil(match.result)
        XCTAssertTrue(match.apply(.claimKongReveal(reveals[1].id, .win), by: .west))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(result.wins.map(\.winningTile), reveals)
        XCTAssertTrue(result.wins.allSatisfy { $0.lines == [.init(.afterKongDiscard, 6)] })
        XCTAssertEqual(result.changshaBirds, birds)
        XCTAssertEqual(match.scores, [-42, 14, 28, 0])
        let table = match.table(for: .south)
        XCTAssertEqual(table.discardTimeline?.suffix(2).map(\.id), reveals.map(\.id))
        XCTAssertEqual(table.regionalDiscardWinners, [reveals[0].id: [.south], reveals[1].id: [.west]])
        match.nextRound()
        XCTAssertEqual(match.table(for: .south).dealer, .east)
        XCTAssertNil(match.table(for: .south).regionalDiscardWinners)
    }

    private func makeDeck(east: [TileKind], south: [TileKind]? = nil, west: [TileKind]? = nil,
                          drawn: TileKind, kongReveals: [TileKind], birds: [TileKind])
        throws -> ([Tile], [Tile], [Tile]) {
        var pool = Tile.fullSet.filter { $0.kind.suit.isNumbered }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let rack = try east.map(take)
        let southRack = try south?.map(take)
        let westRack = try west?.map(take)
        let opening = try take(drawn)
        let reveals = try kongReveals.map(take)
        let birds = try birds.map(take)
        let dealt = rack.indices.flatMap { index in
            [rack[index], southRack?[index] ?? pool.removeFirst(), westRack?[index] ?? pool.removeFirst(), pool.removeFirst()]
        }
        return (reveals + pool + birds.reversed() + [opening] + dealt.reversed(), reveals, birds)
    }

    private func tiles(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }
}
