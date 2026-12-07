import Foundation
import XCTest
@testable import FuzhouCore

final class RiichiMatchTests: XCTestCase {
    private let northWind = TileKind(.wind, 4)
    private let eastWind = TileKind(.wind, 1)

    func testDoubleRiichiDepositIppatsuAndUraSurviveRestore() throws {
        let (deck, draws, dora, ura) = try makeDeck(east: readyRack(wait: northWind), draws: [
            eastWind, .init(.characters, 1), .init(.bamboo, 9), .init(.circles, 9), northWind,
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .riichi)
        XCTAssertEqual(match.table(for: .east).riichiDoraIndicators, [dora])
        XCTAssertEqual(match.table(for: .east).remaining, 69)
        XCTAssertEqual(match.scores, [30_000, 30_000, 30_000, 30_000])
        XCTAssertTrue(match.apply(.declareReady(draws[0].id), by: .east))
        passClaims(&match)
        XCTAssertEqual(match.table(for: .south).riichiDepositPoints, 1_000)
        XCTAssertEqual(match.table(for: .south).players[Seat.east.id].score, 29_000)
        XCTAssertEqual(match.table(for: .south).riichiDeclarationDiscards?[.east], draws[0].id)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        for seat in [Seat.south, .west, .north] {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertEqual(match.table(for: .east).drawn, draws[4])
        XCTAssertTrue(match.apply(.win, by: .east))
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(result.wins.first?.lines,
                       [.init(.riichiDoubleReady, 2), .init(.riichiIppatsu, 1), .init(.noCallsSelfDraw, 1),
                        .init(.riichiDora, 2), .init(.riichiUraDora, 1), .init(.riichiFu, 30)])
        XCTAssertEqual(result.riichiUraIndicators, [ura])
        XCTAssertEqual(match.scores, [48_000, 24_000, 24_000, 24_000])
        XCTAssertEqual(match.table(for: .east).riichiDepositPoints, 0)
    }

    func testPassingAHandWithoutYakuStillCausesTemporaryFuriten() throws {
        let (deck, draws, _, _) = try makeDeck(east: readyRack(wait: northWind), draws: [
            eastWind, northWind, .init(.bamboo, 9), .init(.circles, 9), northWind,
        ])
        var match = FuzhouMatch(deck: deck, ruleset: .riichi)
        XCTAssertTrue(match.apply(.discard(draws[0].id), by: .east))
        passClaims(&match)
        XCTAssertTrue(match.apply(.discard(draws[1].id), by: .south))
        XCTAssertFalse(match.legalMoves(for: .east).contains(.win))
        passClaims(&match)
        XCTAssertEqual(match.table(for: .east).viewerIsFuriten, true)
        XCTAssertNil(match.table(for: .west).viewerIsFuriten)
        for seat in [Seat.west, .north] {
            XCTAssertTrue(match.apply(.discard(draws[seat.id].id), by: seat))
            passClaims(&match)
        }
        XCTAssertNil(match.table(for: .east).viewerIsFuriten)
        XCTAssertTrue(match.apply(.win, by: .east))
    }

    func testExhaustiveDrawRequiresRiichiPlayerToRevealAndKeepsTheDeposit() throws {
        let (deck, draws, _, _) = try makeDeck(east: readyRack(wait: northWind),
                                              south: readyRack(wait: TileKind(.dragon, 1)), draws: [eastWind])
        let tinyWall = Array(deck.prefix(14)) + Array(deck.suffix(53))
        var match = FuzhouMatch(deck: tinyWall, ruleset: .riichi)
        XCTAssertEqual(match.table(for: .east).remaining, 0)
        XCTAssertTrue(match.apply(.declareReady(draws[0].id), by: .east))
        passClaims(&match, beforeDraw: true)
        XCTAssertEqual(match.table(for: .east).step, .drawTenpai)
        XCTAssertEqual(match.table(for: .east).moves, [.revealTenpai])
        XCTAssertNil(match.table(for: .south).revealedTenpaiHands)
        let eastHand = match.table(for: .east).hand
        XCTAssertTrue(match.apply(.revealTenpai, by: .east))
        let ongoing = match.table(for: .south)
        XCTAssertEqual(ongoing.moves, [.revealTenpai, .pass])
        XCTAssertEqual(ongoing.revealedTenpaiHands, [.east: eastHand])
        XCTAssertNil(ongoing.settledHands)
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.table(for: .south).revealedTenpaiHands, ongoing.revealedTenpaiHands)
        let wire = try JSONDecoder().decode(TableState.self, from: JSONEncoder().encode(ongoing))
        XCTAssertEqual(wire.revealedTenpaiHands, ongoing.revealedTenpaiHands)
        for seat in [Seat.south, .west, .north] where match.table(for: seat).step == .drawTenpai {
            if match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        }
        XCTAssertEqual(match.result?.regional?.riichiTenpai, [.east])
        XCTAssertEqual(match.scores, [32_000, 29_000, 29_000, 29_000])
        let defaultTable = match.table(for: .west)
        XCTAssertNil(defaultTable.settledHands)
        XCTAssertEqual(defaultTable.revealedTenpaiHands, [.east: eastHand])
        let reviewed = match.table(for: .west, revealsSettledHands: true)
        XCTAssertEqual(reviewed.settledHands?.keys.sorted(by: { $0.id < $1.id }), [.east, .west])
        match.nextRound()
        XCTAssertEqual(match.table(for: .east).dealer, .east)
        XCTAssertEqual(match.table(for: .east).continuation, 1)
        XCTAssertEqual(match.table(for: .east).riichiDepositPoints, 1_000)
        XCTAssertNil(match.table(for: .east).revealedTenpaiHands)
    }

    func testRonOnTheDeclarationDiscardVoidsTheRiichiDeposit() throws {
        let westWind = TileKind(.wind, 3)
        let (deck, draws, _, _) = try makeDeck(east: readyRack(wait: northWind),
                                              south: readyRack(wait: westWind), draws: [westWind])
        var match = FuzhouMatch(deck: deck, ruleset: .riichi)
        XCTAssertTrue(match.apply(.declareReady(draws[0].id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        XCTAssertEqual(match.result?.regional?.wins.first?.lines, [.init(.humanWin, 5)])
        XCTAssertEqual(match.scores, [22_000, 38_000, 30_000, 30_000])
        XCTAssertEqual(match.table(for: .south).riichiDepositPoints, 0)
        match.nextRound()
        XCTAssertEqual(match.table(for: .south).continuation, 0)
    }

    private func passClaims(_ match: inout FuzhouMatch, beforeDraw: Bool = false) {
        for seat in Seat.allCases {
            if beforeDraw, match.table(for: seat).step != .claim { continue }
            if match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        }
    }

    private func readyRack(wait: TileKind) -> [TileKind] {
        [2, 3, 4, 5, 6, 7].map { TileKind(.characters, $0) }
            + [4, 5, 6].map { TileKind(.circles, $0) } + [2, 3, 4].map { TileKind(.bamboo, $0) } + [wait]
    }

    private func makeDeck(east: [TileKind], south: [TileKind]? = nil, draws: [TileKind])
        throws -> ([Tile], [Tile], Tile, Tile) {
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let eastRack = try east.map(take)
        let southRack = try south?.map(take)
        let draws = try draws.map(take)
        let dora = try take(.init(.wind, 3))
        let ura = try take(.init(.circles, 3))
        let reserve = Array(pool.prefix(4)) + [dora, ura] + Array(pool[4..<12])
        pool.removeFirst(12)
        let dealt = eastRack.indices.flatMap { index in
            [eastRack[index], southRack?[index] ?? pool.removeFirst(), pool.removeFirst(), pool.removeFirst()]
        }
        return (reserve + pool + draws.reversed() + dealt.reversed(), draws, dora, ura)
    }
}
