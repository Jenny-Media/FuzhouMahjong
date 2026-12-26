import Foundation
import XCTest
@testable import FuzhouCore

final class SanmaMatchTests: XCTestCase {
    func testNorthExtractionKeepsThreeSeatsAndUsesReplacementWithoutKanDora() throws {
        let concealed = kinds(.bamboo, [2, 3, 4, 5, 6, 7])
            + kinds(.circles, [3, 4, 5, 6, 7, 8, 5])
        let (deck, opened, replacement) = try makeDeck(east: concealed, replacement: .init(.circles, 5))
        var match = FuzhouMatch(deck: deck, ruleset: .sanma)
        let initial = match.table(for: .east)
        XCTAssertEqual(initial.players.map(\.seat), [.east, .south, .west])
        XCTAssertEqual(initial.remaining, 54)
        XCTAssertEqual(initial.riichiDoraIndicators?.count, 1)
        XCTAssertTrue(match.legalMoves(for: .north).isEmpty)
        XCTAssertTrue(match.apply(.extractNorth(opened.id), by: .east))
        passClaims(&match)
        let after = match.table(for: .east)
        XCTAssertEqual(after.exposedNorthTiles?[.east], [opened])
        XCTAssertEqual(after.drawn, replacement)
        XCTAssertEqual(after.riichiDoraIndicators, initial.riichiDoraIndicators)
        XCTAssertEqual(after.remaining, 53)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.validHostedState)
        XCTAssertEqual(match.table(for: .west).exposedNorthTiles?[.east], [opened])
        XCTAssertTrue(match.apply(.win, by: .east))
        let lines = try XCTUnwrap(match.result?.regional?.wins.first?.lines)
        XCTAssertTrue(lines.contains(.init(.afterKong, 1)))
        XCTAssertTrue(lines.contains(.init(.sanmaNorthDora, 1)))
        XCTAssertTrue(lines.contains(.init(.sanmaRedDora, 2)))
        XCTAssertEqual(match.scores[Seat.north.id], 0)
        XCTAssertEqual(match.scores[Seat.south.id], match.scores[Seat.west.id])
        XCTAssertEqual(match.scores.reduce(0, +), 105_000)
    }

    func testNorthCanBeClaimedWithAYakuWithoutAwardingRobbingQuad() throws {
        let north = SanmaScoring.north
        let east = kinds(.bamboo, [1, 2, 3, 4, 5, 6, 7, 8, 9]) + kinds(.circles, [1, 1, 6, 7])
        let south = kinds(.bamboo, [1, 2, 3, 4, 5, 6]) + kinds(.circles, [3, 4, 5, 6, 7, 8]) + [north]
        let west = kinds(.circles, [1, 2, 3, 4, 5, 6, 7, 8, 9, 3, 4, 5]) + [north]
        let (deck, opened, _) = try makeDeck(east: east, south: south, west: west, replacement: .init(.bamboo, 9))
        var match = FuzhouMatch(deck: deck, ruleset: .sanma)
        XCTAssertTrue(match.apply(.extractNorth(opened.id), by: .east))
        XCTAssertFalse(match.legalMoves(for: .south).contains(.win))
        XCTAssertTrue(match.apply(.win, by: .west))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.source, .east)
        XCTAssertTrue(win.lines.contains(.init(.halfFlush, 3)))
        XCTAssertFalse(win.lines.contains(where: { $0.pattern == .robbingKong }))
        XCTAssertTrue(match.table(for: .west).exposedNorthTiles?.isEmpty == true)
    }

    func testThreeSeatNearbyTableHasNoFourthReservation() {
        var room = NearbyMatch(hostName: "Host", ruleset: .sanma)
        XCTAssertEqual(room.join(key: UUID(), name: "Second"), .south)
        let third = UUID()
        XCTAssertEqual(room.join(key: third, name: "Third"), .west)
        XCTAssertNil(room.join(key: UUID(), name: "Fourth"))
        XCTAssertTrue(room.start())
        room.disconnect(.west)
        XCTAssertTrue(room.paused)
        XCTAssertEqual(room.join(key: third, name: "Third"), .west)
        XCTAssertFalse(room.paused)
        XCTAssertEqual(room.update(for: .west).table?.players.map(\.seat), [.east, .south, .west])
    }

    func testThreeSeatScoringAndEndConditions() {
        XCTAssertEqual(SanmaScoring.tileSet.count, 108)
        XCTAssertEqual(SanmaScoring.dora(after: .init(.characters, 1)), .init(.characters, 9))
        XCTAssertEqual(SanmaScoring.dora(after: .init(.characters, 9)), .init(.characters, 1))
        XCTAssertEqual(RiichiScoring.base(han: 4, fu: 30, roundsUpToMangan: false), 1_920)
        XCTAssertEqual(SanmaScoring.transfers(base: 1_920, winner: .south, source: nil,
                                               dealer: .east, honba: 1, pot: 1_000, liable: nil), [-4_000, 7_100, -2_100, 0])
        XCTAssertEqual(SanmaScoring.transfers(base: 1_920, winner: .south, source: .west,
                                               dealer: .east, honba: 1, pot: 0, liable: nil), [0, 7_900, -7_900, 0])
        XCTAssertEqual(SanmaScoring.notenTransfers(tenpai: [.west]), [-1_000, -1_000, 2_000, 0])
        XCTAssertFalse(SanmaScoring.finished(scores: [38_000, 37_000, 30_000, 0], handIndex: 5,
                                               dealer: .west, startingDealer: .east, repeats: false))
        XCTAssertTrue(SanmaScoring.finished(scores: [31_000, 29_000, 45_000, 0], handIndex: 5,
                                              dealer: .west, startingDealer: .east, repeats: true))
    }

    func testYakumanResponsibilityUsesFullValueAndChargesHonbaToTheLiableSeat() {
        XCTAssertEqual(SanmaScoring.transfers(base: 16_000, winner: .south, source: nil,
                                               dealer: .east, honba: 1, pot: 1_000, liable: .west),
                       [0, 65_200, -64_200, 0])
        XCTAssertEqual(SanmaScoring.transfers(base: 16_000, winner: .south, source: .east,
                                               dealer: .east, honba: 1, pot: 1_000, liable: .west),
                       [-32_000, 65_200, -32_200, 0])
        XCTAssertEqual(SanmaScoring.transfers(base: 8_000, winner: .east, source: .south,
                                               dealer: .east, honba: 1, pot: 0, liable: .south),
                       [48_200, -48_200, 0, 0])
    }

    func testBigThreeDragonsSelfDrawChargesOnlyThePlayerWhoFedTheLastDragon() throws {
        let dragons = kinds(.dragon, [1, 2, 3])
        let east = kinds(.dragon, [1, 1, 2, 2, 3, 3]) + kinds(.wind, [1, 1]) + kinds(.bamboo, [2, 3, 6, 8, 9])
        let wallDraws = dragons + kinds(.characters, [1, 9]) + kinds(.bamboo, [4])
        let (deck, opened, _) = try makeDeck(east: east, replacement: .init(.circles, 5), wallDraws: wallDraws)
        var match = FuzhouMatch(deck: deck, ruleset: .sanma)
        XCTAssertTrue(match.apply(.discard(opened.id), by: .east))
        passClaims(&match)
        for (dragon, extra) in zip(dragons, kinds(.bamboo, [6, 8, 9])) {
            let drawn = try XCTUnwrap(match.table(for: .south).drawn)
            XCTAssertEqual(drawn.kind, dragon)
            XCTAssertTrue(match.apply(.discard(drawn.id), by: .south))
            let pung = try XCTUnwrap(match.legalMoves(for: .east).first { move in
                if case .meld(.pung, _) = move { return true }
                return false
            })
            XCTAssertTrue(match.apply(pung, by: .east))
            passClaims(&match)
            let discard = try XCTUnwrap(match.table(for: .east).hand.first { $0.kind == extra })
            XCTAssertTrue(match.apply(.discard(discard.id), by: .east))
            passClaims(&match)
        }
        for seat in [Seat.south, .west] {
            let drawn = try XCTUnwrap(match.table(for: seat).drawn)
            XCTAssertTrue(match.apply(.discard(drawn.id), by: seat))
            passClaims(&match)
        }
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .east))
        let settlement = try XCTUnwrap(match.result?.regional)
        XCTAssertTrue(settlement.wins.first?.lines.contains(.init(.bigDragons, 1)) == true)
        XCTAssertEqual(settlement.transfers, [48_000, -48_000, 0, 0])
        XCTAssertEqual(match.scores, [83_000, -13_000, 35_000, 0])
        XCTAssertTrue(match.matchFinished)
    }

    func testPongCanUseTwoOrdinaryFivesAndKeepTheRedAfterResume() throws {
        let face = TileKind(.circles, 5)
        let fives = SanmaScoring.tileSet.filter { $0.kind == face }
        let offered = try XCTUnwrap(fives.last)
        let held = Array(fives.dropLast())
        let red = try XCTUnwrap(held.first { SanmaScoring.redFives.contains($0.id) })
        let ordinary = held.filter { $0.id != red.id }.map(\.id)
        var pool = SanmaScoring.tileSet.filter { $0.kind != face }
        var racks = [[], held, []]
        for seat in SanmaScoring.seats {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        var match = FuzhouMatch(deck: pool + [offered] + dealt.reversed(), ruleset: .sanma)
        XCTAssertTrue(match.apply(.discard(offered.id), by: .east))
        let withoutRed = Move.meld(.pung, ordinary)
        let withRed = Move.meld(.pung, [red.id, ordinary[0]])
        XCTAssertTrue(match.legalMoves(for: .south).contains(withRed))
        XCTAssertTrue(match.legalMoves(for: .south).contains(withoutRed))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(withoutRed, by: .south))
        passClaims(&match)
        let table = match.table(for: .south)
        XCTAssertTrue(table.hand.contains(red))
        XCTAssertFalse(table.players[Seat.south.id].melds.flatMap(\.tiles).contains(red))
    }

    func testOnlyForwardPongClearsTemporaryFuritenOnDiscardAfterResume() throws {
        let five = TileKind(.circles, 5)
        let six = TileKind(.circles, 6)
        let seven = TileKind(.circles, 7)
        let eastWind = TileKind(.wind, 1)
        let south = kinds(.dragon, [1, 1, 1]) + kinds(.circles, [9, 9, 9, 2, 3, 4, 6, 7]) + [eastWind, eastWind]

        for reverse in [false, true] {
            let draws = reverse ? [five, six] : kinds(.bamboo, [1, 2]) + [five, eastWind, six]
            let (deck, scheduled) = try scheduledDeck(south: south, west: reverse ? [five, five, eastWind] : [],
                                                       draws: draws)
            var match = FuzhouMatch(deck: deck, ruleset: .sanma)
            if reverse {
                XCTAssertTrue(match.apply(.discard(scheduled[0].id), by: .east))
                XCTAssertTrue(match.legalMoves(for: .south).contains(.win))
                XCTAssertTrue(match.apply(.pass, by: .south))
                try pong(&match, seat: .west)
                let wind = try XCTUnwrap(match.table(for: .west).hand.first { $0.kind == eastWind })
                XCTAssertTrue(match.apply(.discard(wind.id), by: .west))
            } else {
                for seat in [Seat.east, .south] {
                    XCTAssertTrue(match.apply(.discard(scheduled[seat.id].id), by: seat))
                    passClaims(&match)
                }
                XCTAssertTrue(match.apply(.discard(scheduled[2].id), by: .west))
                XCTAssertTrue(match.legalMoves(for: .south).contains(.win))
                XCTAssertTrue(match.apply(.pass, by: .south))
                passClaims(&match)
                XCTAssertTrue(match.apply(.discard(scheduled[3].id), by: .east))
            }
            try pong(&match, seat: .south)
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            let pending = match.table(for: .south)
            XCTAssertEqual(pending.viewerIsFuriten, true)
            let throwSeven = try XCTUnwrap(pending.hand.first { $0.kind == seven })
            XCTAssertTrue(match.apply(.discard(throwSeven.id), by: .south))
            passClaims(&match)
            XCTAssertEqual(match.table(for: .south).viewerIsFuriten, reverse ? true : nil)
            XCTAssertTrue(match.apply(.discard(try XCTUnwrap(scheduled.last).id), by: .west))
            XCTAssertEqual(match.legalMoves(for: .south).contains(.win), !reverse)
        }
    }

    private func pong(_ match: inout FuzhouMatch, seat: Seat) throws {
        let move = try XCTUnwrap(match.legalMoves(for: seat).first {
            if case .meld(.pung, _) = $0 { return true }
            return false
        })
        XCTAssertTrue(match.apply(move, by: seat))
        passClaims(&match)
    }

    private func scheduledDeck(south: [TileKind], west: [TileKind], draws: [TileKind]) throws -> ([Tile], [Tile]) {
        var pool = SanmaScoring.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let scheduled = try draws.map(take)
        var racks = [[], try south.map(take), try west.map(take)]
        for seat in SanmaScoring.seats {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return (pool + scheduled.reversed() + dealt.reversed(), scheduled)
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in SanmaScoring.seats where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] {
        ranks.map { TileKind(suit, $0) }
    }

    private func makeDeck(east: [TileKind], south: [TileKind]? = nil, west: [TileKind]? = nil,
                          replacement: TileKind, wallDraws: [TileKind] = []) throws -> ([Tile], Tile, Tile) {
        var pool = SanmaScoring.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let east = try east.map(take)
        let south = try south?.map(take)
        let west = try west?.map(take)
        let north = try take(SanmaScoring.north)
        let replacement = try take(replacement)
        let dora = try take(.init(.characters, 9))
        let wallDraws = try wallDraws.map(take)
        let reserve = [replacement] + Array(pool.prefix(3)) + [dora] + Array(pool[3..<12])
        pool.removeFirst(12)
        let dealt = east.indices.flatMap { index in
            [east[index], south?[index] ?? pool.removeFirst(), west?[index] ?? pool.removeFirst()]
        }
        return (reserve + pool + wallDraws.reversed() + [north] + dealt.reversed(), north, replacement)
    }
}
