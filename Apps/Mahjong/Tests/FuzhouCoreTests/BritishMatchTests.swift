import Foundation
import XCTest
@testable import FuzhouCore

final class BritishMatchTests: XCTestCase {
    func testTheKongBoxShrinksWithoutTakingLiveTiles() throws {
        let flower = TileKind(.flower, 3)
        let extra = TileKind(.circles, 5)
        let deck = try openingDeck(east: [flower], extra: extra)
        let match = FuzhouMatch(deck: deck, ruleset: .britishClassical)
        let table = match.table(for: .east)
        XCTAssertEqual(FuzhouRuleset.britishClassical.tileSet.count, 144)
        XCTAssertEqual(table.remaining, 77)
        XCTAssertEqual(table.hand.count, 13)
        XCTAssertEqual(table.drawn?.kind, extra)
        XCTAssertEqual(table.players[0].exposedFlowers?.map(\.kind), [flower])
    }

    func testSecondChowCannotCompleteARegularHandOrRobAKong() throws {
        let chow = [1, 2, 3].map { TileKind(.characters, $0) }
        let second = [1, 2, 3].map { TileKind(.bamboo, $0) }
        let red = TileKind(.dragon, 1)
        let green = TileKind(.dragon, 2)
        let pair = TileKind(.circles, 8)
        let pung = Array(repeating: red, count: 3)
        let third = Array(repeating: green, count: 3)
        let given = chow + pung + third
        let firstChow = Meld(kind: .chow, tiles: chow.enumerated().map {
            Tile(id: $0.offset, kind: $0.element)
        }, from: .east)
        let context = RegionalWinContext(winningTile: second[2], source: .west, seatWind: .south, prevailingWind: .east)
        var robbed = context
        robbed.robbedKong = true
        XCTAssertNil(BritishScoring.best(concealed: second + pung + third + [pair, pair], melds: [firstChow], flowers: [],
            conditions: .init(context: robbed, goulash: false, originalCall: false)))
        let singleChow = second + pung + third + Array(repeating: TileKind(.characters, 4), count: 3) + [pair, pair]
        XCTAssertNotNil(BritishScoring.best(concealed: singleChow, melds: [], flowers: [],
            conditions: .init(context: robbed, goulash: false, originalCall: false)))
        XCTAssertNil(BritishScoring.best(concealed: second + given + [pair, pair], melds: [], flowers: [],
            conditions: .init(context: context, goulash: false, originalCall: false)))
    }

    func testHalfLimitKnittingAndFishingUsePublishedValues() throws {
        let knitting = (1...7).flatMap { [TileKind(.characters, $0), TileKind(.circles, $0)] }
        let wait = try XCTUnwrap(knitting.last)
        let context = RegionalWinContext(winningTile: wait, source: .west, seatWind: .south, prevailingWind: .east)
        let score = BritishScoring.best(concealed: knitting, melds: [], flowers: [],
            conditions: .init(context: context, goulash: false, originalCall: false))
        XCTAssertEqual(score?.lines, [.init(.britishKnitting, 500)])
        let previous = Array(knitting.dropLast())
        let waits = BritishScoring.waits(previous, melds: [], goulash: false)
        XCTAssertTrue(waits.contains(wait))
        XCTAssertEqual(BritishScoring.losingValue(tiles: previous, melds: [], flowers: [], fishing: waits,
            seatWind: .south, prevailingWind: .east, originalCall: true, goulash: false), 200)
        XCTAssertEqual(BritishScoring.transfers(values: [20, 100, 60, 40], winner: .south, dealer: .east), [-320, 400, 0, -80])
    }

    func testDrawStartsThreePairwiseGoulashPassesAndRestoresMidExchange() throws {
        let deck = try openingDeck(east: [], extra: TileKind(.circles, 5))
        var match = FuzhouMatch(deck: deck, ruleset: .britishClassical)
        for _ in 0..<200 where match.result == nil {
            if let response = Seat.allCases.first(where: { match.legalMoves(for: $0).contains(.pass) }) {
                XCTAssertTrue(match.apply(.pass, by: response))
            } else {
                let current = match.table(for: .east).current
                let draw = try XCTUnwrap(match.table(for: current).drawn)
                XCTAssertTrue(match.apply(.discard(draw.id), by: current))
            }
        }
        XCTAssertEqual(match.result?.winner, nil)
        XCTAssertNotNil(match.result)
        match.nextRound()
        XCTAssertEqual(match.dealer, .east)
        for (index, mask) in [2, 1, 3].enumerated() {
            XCTAssertEqual(match.table(for: .east).goulashExchangePass, index + 1)
            XCTAssertEqual(match.table(for: .east).wildcardKinds, [BritishScoring.wild])
            let choices = try Seat.allCases.map { seat -> [Tile.ID] in
                let move = try XCTUnwrap(match.legalMoves(for: seat).first {
                    if case .exchangeTiles = $0 { return true }
                    return false
                })
                guard case .exchangeTiles(let ids) = move else { return [] }
                return ids
            }
            for seat in Seat.allCases {
                XCTAssertTrue(match.apply(.exchangeTiles(choices[seat.id]), by: seat))
                if seat == .south {
                    match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
                    XCTAssertFalse(match.legalMoves(for: .south).contains(.exchangeTiles(choices[seat.id])))
                }
            }
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                let ids = Set((table.hand + [table.drawn].compactMap { $0 }).map(\.id))
                XCTAssertTrue(ids.isSuperset(of: choices[seat.id ^ mask]))
                XCTAssertEqual(ids.count, seat == .east ? 14 : 13)
            }
        }
        XCTAssertEqual(match.table(for: .east).step, .turn)
        XCTAssertNil(match.table(for: .east).goulashExchangePass)
    }

    func testGoulashSecondWildTileMustCompleteTheWinningGroup() throws {
        let wild = BritishScoring.wild
        let red = TileKind(.dragon, 1)
        let green = TileKind(.dragon, 2)
        let north = TileKind(.wind, 4)
        let pair = TileKind(.bamboo, 9)
        let rack = Array(repeating: red, count: 3) + Array(repeating: green, count: 3)
            + Array(repeating: north, count: 3) + [TileKind(.bamboo, 3), wild, wild, pair, pair]
        let draw = RegionalWinContext(winningTile: wild, source: nil, seatWind: .south, prevailingWind: .east)
        let score = try XCTUnwrap(BritishScoring.best(concealed: rack, melds: [], flowers: [],
            conditions: .init(context: draw, goulash: true, originalCall: false)))
        let group = try XCTUnwrap(score.winningGroup)
        XCTAssertEqual(score.shape.groups[group].tiles.count { $0 == wild }, 2)
    }

    func testGoulashPungKeepsRepresentedFaceWhenWildComesFirst() throws {
        let wild = Tile(id: 1, kind: BritishScoring.wild)
        let dragon = TileKind(.dragon, 1)
        let pair = [2, 3].map { Tile(id: $0, kind: dragon) }
        let pung = Meld(kind: .pung, tiles: [wild] + pair, from: .east,
                        wildcardRepresentations: [wild.id: dragon])
        XCTAssertEqual(pung.representedFirstFace, dragon)
        XCTAssertNotEqual(pung.representedFirstFace, wild.kind)
    }

    func testBritishSeatCanReconnectWithTheSameRackAndRules() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .britishClassical)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .britishClassical)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.remaining, before.remaining)
    }

    private func openingDeck(east: [TileKind], extra: TileKind) throws -> [Tile] {
        var pool = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let first = try take(extra)
        var racks = [try east.map(take), [], [], []]
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return pool + [first] + dealt.reversed()
    }
}
