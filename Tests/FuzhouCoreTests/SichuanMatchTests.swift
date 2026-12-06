import Foundation
import XCTest
@testable import FuzhouCore

final class SichuanMatchTests: XCTestCase {
    func testMissingSuitIsPrivateUntilEveryoneChoosesAndMustBeDiscardedFirst() throws {
        var match = FuzhouMatch(ruleset: .sichuanBloodBattle)
        XCTAssertEqual(match.table(for: .south).step, .chooseMissingSuit)
        XCTAssertEqual(match.table(for: .east).remaining, 55)
        let dealer = match.table(for: .east)
        let chosen = try XCTUnwrap(dealer.hand.first?.kind.suit)
        XCTAssertTrue(match.apply(.chooseMissingSuit(chosen), by: .east))
        XCTAssertFalse(match.apply(.chooseMissingSuit(.characters), by: .east))
        XCTAssertNil(match.table(for: .south).players[Seat.east.id].missingSuit)
        XCTAssertEqual(match.table(for: .east).players[Seat.east.id].missingSuit, chosen)
        for seat in Seat.allCases where seat != .east {
            XCTAssertTrue(match.apply(.chooseMissingSuit(.circles), by: seat))
        }
        let east = match.table(for: .east)
        let all = east.hand + [east.drawn].compactMap { $0 }
        XCTAssertTrue(all.filter { $0.kind.suit == chosen }.allSatisfy { east.moves.contains(.discard($0.id)) })
        XCTAssertTrue(all.filter { $0.kind.suit != chosen }.allSatisfy { !east.moves.contains(.discard($0.id)) })
        XCTAssertEqual(east.players[Seat.east.id].missingSuit, chosen)
    }

    func testTwoPlayersWinSameDiscardAndTheOthersKeepPlaying() throws {
        let south = tiles(.circles, [1, 2, 4, 5, 6, 7, 8, 9]) + tiles(.bamboo, [4, 5, 6, 1, 1])
        let west = tiles(.circles, [1, 2, 9, 9]) + tiles(.characters, [1, 2, 3, 4, 5, 6, 7, 8, 9])
        let discard = TileKind(.circles, 3)
        var match = FuzhouMatch(deck: try deck(south: south, west: west, dealerDraw: discard), ruleset: .sichuanBloodBattle)
        for (seat, suit) in [(Seat.east, Suit.bamboo), (.south, .characters), (.west, .bamboo), (.north, .characters)] {
            XCTAssertTrue(match.apply(.chooseMissingSuit(suit), by: seat))
        }
        let thrown = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertEqual(thrown.kind, discard)
        XCTAssertTrue(match.apply(.discard(thrown.id), by: .east))
        XCTAssertTrue(match.legalMoves(for: .south).contains(.win))
        XCTAssertTrue(match.legalMoves(for: .west).contains(.win))
        XCTAssertTrue(match.apply(.win, by: .south))

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.legalMoves(for: .west).contains(.win))
        XCTAssertTrue(match.apply(.win, by: .west))
        if match.legalMoves(for: .north).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: .north)) }

        let board = match.table(for: .east)
        XCTAssertNil(board.result)
        XCTAssertEqual(board.current, .north)
        XCTAssertTrue(board.moves.isEmpty)
        XCTAssertEqual(board.players.filter { $0.alreadyWon == true }.map(\.seat), [.south, .west])
        XCTAssertEqual(board.regionalDiscardWinners?[thrown.id], [.south, .west])
        XCTAssertEqual(board.players.map(\.score).reduce(0, +), 0)
        XCTAssertTrue(match.legalMoves(for: .south).isEmpty)
        for _ in 0..<400 where match.result == nil {
            let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertTrue(match.apply(move, by: seat))
        }
        let outcome = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(Array(outcome.wins.prefix(2).map(\.winner)), [.south, .west])
        XCTAssertEqual(match.scores.reduce(0, +), 0)
    }

    func testPureSevenPairsAndKongBloomUseWMTReferenceValues() throws {
        let pairs = tiles(.circles, [1, 1, 2, 2, 3, 3, 4, 4, 6, 6, 7, 7, 9, 9])
        let score = try XCTUnwrap(SichuanScoring.best(concealed: pairs, melds: [], missing: .characters))
        XCTAssertEqual(score.points, 8)
        XCTAssertTrue(score.lines.contains(.init(.sevenPairs, 2)))
        let context = RegionalWinContext(winningTile: .init(.circles, 9), source: nil,
                                         seatWind: .south, prevailingWind: .east, kongChain: 1)
        let outcome = SichuanScoring.settlement(base: 2, winner: .south, context: context,
                                                active: [.east, .south, .north], kongDiscarder: .east)
        XCTAssertEqual(outcome.deltas, [-9, 9, 0, 0])
    }

    func testLastDiscardBonusRequiresTheFinalTileFromTheWall() throws {
        for discardsLastDraw in [false, true] {
            var unused = Tile.fullSet.filter { $0.kind.suit.isNumbered }
            func take(_ kind: TileKind) throws -> Tile {
                let index = try XCTUnwrap(unused.firstIndex { $0.kind == kind })
                return unused.remove(at: index)
            }
            let winningTile = try take(.init(.circles, 3))
            let otherTile = try take(.init(.bamboo, 9))
            let finalDraw = discardsLastDraw ? winningTile : otherTile
            let heldTile = discardsLastDraw ? otherTile : winningTile
            let precedingDraws = try tiles(.characters, [6, 7, 8]).map(take)
            let dealerExtra = try take(.init(.characters, 9))
            let east = try (tiles(.circles, [1, 2, 4, 5, 6, 7, 8, 9]) + tiles(.bamboo, [4, 5, 6, 1, 1])).map(take)
            func fillRack(_ count: Int) throws -> [Tile] {
                try (0..<count).map { _ in
                    let index = try XCTUnwrap(unused.firstIndex { $0.kind.suit != .characters })
                    return unused.remove(at: index)
                }
            }
            let south = try fillRack(13), west = try fillRack(13), north = [heldTile] + (try fillRack(12))
            let deal = (0..<13).flatMap { [east[$0], south[$0], west[$0], north[$0]] }
            let deck = [finalDraw] + precedingDraws + unused + [dealerExtra] + deal.reversed()
            XCTAssertEqual(deck.count, 108)
            var match = FuzhouMatch(deck: deck, ruleset: .sichuanBloodBattle)
            for seat in Seat.allCases { XCTAssertTrue(match.apply(.chooseMissingSuit(.characters), by: seat)) }

            for _ in 0..<120 {
                let table = match.table(for: .east)
                if table.step == .claim {
                    for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
                        XCTAssertTrue(match.apply(.pass, by: seat))
                    }
                } else if table.remaining > 0 {
                    let tile = try XCTUnwrap(match.table(for: table.current).drawn)
                    XCTAssertTrue(match.apply(.discard(tile.id), by: table.current))
                } else {
                    break
                }
            }

            XCTAssertEqual(match.table(for: .east).remaining, 0)
            XCTAssertEqual(match.table(for: .north).drawn, finalDraw)
            XCTAssertTrue(match.apply(.discard(winningTile.id), by: .north))
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertTrue(match.apply(.win, by: .east))
            for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
                XCTAssertTrue(match.apply(.pass, by: seat))
            }
            let outcome = try XCTUnwrap(match.result)
            let win = try XCTUnwrap(outcome.regional?.wins.first)
            XCTAssertEqual(win.winningTile, winningTile)
            XCTAssertEqual(win.total, 1)
            XCTAssertEqual(win.lines.contains(.init(.lastDiscard, 1)), discardsLastDraw)
            XCTAssertEqual(outcome.delta(for: .east), discardsLastDraw ? 2 : 1)
        }
    }

    private func tiles(_ suit: Suit, _ ranks: [Int]) -> [TileKind] { ranks.map { TileKind(suit, $0) } }

    private func deck(south: [TileKind], west: [TileKind], dealerDraw: TileKind) throws -> [Tile] {
        var remaining = Tile.fullSet.filter { $0.kind.suit.isNumbered }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(remaining.firstIndex { $0.kind == kind })
            return remaining.remove(at: index)
        }
        let southTiles = try south.map(take)
        let westTiles = try west.map(take)
        let dealerExtra = try take(dealerDraw)
        let east = try (0..<13).map { _ in
            let index = try XCTUnwrap(remaining.firstIndex { $0.kind.suit != .bamboo })
            return remaining.remove(at: index)
        }
        let north = (0..<13).map { _ in remaining.removeFirst() }
        let deal = (0..<13).flatMap { [east[$0], southTiles[$0], westTiles[$0], north[$0]] }
        return remaining + [dealerExtra] + Array(deal.reversed())
    }
}
