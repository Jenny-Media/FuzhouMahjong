import Foundation
import XCTest
@testable import FuzhouCore

final class SingaporeMatchTests: XCTestCase {
    func testOpeningAnimalPairPaysImmediatelyAndSurvivesSave() throws {
        let pair = [TileKind(.animal, 1), TileKind(.animal, 2)]
        let match = FuzhouMatch(deck: try deck(opening: [.south: pair]).tiles, ruleset: .singapore)
        let board = match.table(for: .east)
        XCTAssertEqual(board.remaining, 78)
        XCTAssertEqual(board.players[Seat.south.id].exposedFlowers?.map(\.kind), pair)
        XCTAssertEqual(board.players.map(\.score), [-4, 12, -4, -4])
        for seat in Seat.allCases {
            let table = match.table(for: seat)
            XCTAssertEqual(table.hand.count, 13)
            XCTAssertTrue(table.hand.allSatisfy { !$0.kind.suit.isBonus })
        }
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.table(for: .south), match.table(for: .south))
        XCTAssertEqual(Tile.fullSet.count, 144)
        XCTAssertEqual(FuzhouRuleset.singapore.tileSet.count, 148)
    }

    func testSevenFlowersTakeTheEighthFromAnotherPlayer() throws {
        let south = (1...4).map { TileKind(.flower, $0) } + (1...3).map { TileKind(.season, $0) }
        let finalSeason = TileKind(.season, 4)
        let match = FuzhouMatch(deck: try deck(opening: [.south: south, .west: [finalSeason]]).tiles,
                                ruleset: .singapore)
        let result = try XCTUnwrap(match.result)
        let settlement = try XCTUnwrap(result.regional)
        let win = try XCTUnwrap(settlement.wins.first)
        XCTAssertTrue(result.isEightFlowersOnly)
        XCTAssertEqual(win.winner, .south)
        XCTAssertEqual(win.source, .west)
        XCTAssertEqual(win.lines, [.init(.sevenFlowers, 10)])
        XCTAssertEqual(win.total, 5)
        XCTAssertEqual(win.winningTile.kind, finalSeason)
        XCTAssertEqual(win.winningHand.count, 8)
        let board = match.table(for: .east, revealsSettledHands: true)
        XCTAssertFalse(board.settledHands?.values.flatMap { $0 }.contains { $0.kind == finalSeason } ?? true)
        XCTAssertEqual(board.players.map(\.score), [-44, 164, -76, -44])
    }

    func testLastLiveDrawCanEndWithoutADiscard() throws {
        var match = FuzhouMatch(deck: Array(Tile.fullSet.filter { !$0.kind.suit.isBonus }.prefix(68)),
                                ruleset: .singapore)
        let table = match.table(for: .east)
        XCTAssertEqual(table.remaining, 0)
        XCTAssertTrue(table.moves.contains(.pass))
        XCTAssertFalse(table.moves.contains { if case .discard = $0 { true } else { false } })
        XCTAssertTrue(match.apply(.pass, by: .east))
        XCTAssertEqual(match.table(for: .east).step, .finished)
        XCTAssertTrue(match.table(for: .east).discardTimeline?.isEmpty == true)
        XCTAssertNil(match.result?.winner)
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).dealer, .east)
    }

    func testPingWuWaitRuleAndFanMinimum() throws {
        let sequences = [1, 2, 3].map { TileKind(.characters, $0) }
            + [4, 5, 6].map { TileKind(.bamboo, $0) }
            + (4...9).map { TileKind(.circles, $0) }
        let singleWait = RegionalWinContext(winningTile: .init(.characters, 2), source: .west,
                                            seatWind: .south, prevailingWind: .east)
        let hand = sequences + [.init(.wind, 4), .init(.wind, 4)]
        XCTAssertNil(SingaporeScoring.best(concealed: hand, melds: [], bonuses: [], context: singleWait))
        let wallWin = RegionalWinContext(winningTile: singleWait.winningTile, source: nil,
                                         seatWind: .south, prevailingWind: .east)
        XCTAssertEqual(SingaporeScoring.best(concealed: hand, melds: [], bonuses: [], context: wallWin)?.lines,
                       [.init(.pingWu, 4)])
        let cat = Tile(id: 144, kind: .init(.animal, 1))
        XCTAssertEqual(SingaporeScoring.best(concealed: hand, melds: [], bonuses: [cat], context: singleWait)?.fan, 1)
        XCTAssertEqual(SingaporeScoring.transfers(fan: 3, winner: .south, source: .west, liable: nil), [-8, 32, -16, -8])
        XCTAssertEqual(SingaporeScoring.transfers(fan: 3, winner: .south, source: .west, liable: .west), [0, 32, -32, 0])
    }

    func testFreshDiscardNearExhaustionMakesDiscarderPayAll() throws {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let southKinds = [1, 2, 3].map { TileKind(.characters, $0) }
            + [4, 5, 6].map { TileKind(.bamboo, $0) }
            + (4...8).map { TileKind(.circles, $0) }
            + [4, 4].map { TileKind(.wind, $0) }
        let south = try southKinds.map(take)
        let winningTile = try take(.init(.circles, 9))
        let dealt = (0..<13).flatMap { index in [pool.removeFirst(), south[index], pool.removeFirst(), pool.removeFirst()] }
        var match = FuzhouMatch(deck: Array(pool.prefix(18)) + [winningTile] + dealt.reversed(), ruleset: .singapore)
        XCTAssertEqual(match.table(for: .east).remaining, 3)
        XCTAssertTrue(match.apply(.discard(winningTile.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        XCTAssertEqual(match.result?.regional?.wins.first?.lines, [.init(.pingWu, 4)])
        XCTAssertEqual(match.scores, [-64, 64, 0, 0])
    }

    func testPassedPongStaysUnavailableUntilThePlayerMoves() throws {
        let five = TileKind(.circles, 5)
        let fixture = try deck(opening: [.west: [five, five]], draws: [five, five])
        var match = FuzhouMatch(deck: fixture.tiles, ruleset: .singapore)
        XCTAssertTrue(match.apply(.discard(fixture.draws[0].id), by: .east))
        XCTAssertTrue(match.legalMoves(for: .west).contains { isMeld($0, .pung) })
        XCTAssertTrue(match.apply(.pass, by: .west))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(fixture.draws[1].id), by: .south))
        XCTAssertFalse(match.legalMoves(for: .west).contains { isMeld($0, .pung) })
    }

    func testMatchingLastDiscardCannotBePongedOrChowed() throws {
        let five = TileKind(.circles, 5)
        let fixture = try deck(opening: [.east: [.init(.circles, 4), five, five, .init(.circles, 6)]],
                               draws: [five, .init(.dragon, 1), .init(.dragon, 2), five])
        var match = FuzhouMatch(deck: fixture.tiles, ruleset: .singapore)
        for seat in [Seat.east, .south, .west] {
            XCTAssertTrue(match.apply(.discard(fixture.draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertTrue(match.apply(.discard(fixture.draws[3].id), by: .north))
        XCTAssertFalse(match.legalMoves(for: .east).contains { isMeld($0, .pung) || isMeld($0, .chow) })
    }

    func testChowClearsAnEarlierPassedPongRestriction() throws {
        let five = TileKind(.circles, 5)
        let fixture = try deck(opening: [.west: [five, five, .init(.bamboo, 3), .init(.bamboo, 5)]],
                               draws: [five, .init(.bamboo, 4), five])
        var match = FuzhouMatch(deck: fixture.tiles, ruleset: .singapore)
        XCTAssertTrue(match.apply(.discard(fixture.draws[0].id), by: .east))
        XCTAssertTrue(match.apply(.pass, by: .west))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(fixture.draws[1].id), by: .south))
        let chow = try XCTUnwrap(match.legalMoves(for: .west).first { isMeld($0, .chow) })
        XCTAssertTrue(match.apply(chow, by: .west))
        passClaims(&match)
        let west = match.table(for: .west)
        let discard = try XCTUnwrap(west.hand.first { $0.kind != five && west.moves.contains(.discard($0.id)) })
        XCTAssertTrue(match.apply(.discard(discard.id), by: .west))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(fixture.draws[2].id), by: .north))
        XCTAssertTrue(match.legalMoves(for: .west).contains { isMeld($0, .pung) })
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func isMeld(_ move: Move, _ expected: MeldKind) -> Bool {
        if case .meld(let actual, _) = move { return actual == expected }
        return false
    }

    private func deck(opening: [Seat: [TileKind]], draws: [TileKind] = []) throws -> (tiles: [Tile], draws: [Tile]) {
        var pool = FuzhouRuleset.singapore.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        var scheduled = try draws.map(take)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        if scheduled.isEmpty {
            let dealerIndex = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
            scheduled.append(pool.remove(at: dealerIndex))
        }
        let deal = (0..<13).flatMap { index in racks.map { $0[index] } }
        return (pool + scheduled.reversed() + deal.reversed(), scheduled)
    }
}
