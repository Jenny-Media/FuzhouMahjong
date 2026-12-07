import Foundation
import XCTest
@testable import FuzhouCore

final class NingboMatchTests: XCTestCase {
    func testFlowerRevealMakesOnlyTheOtherThreeInItsFamilyWild() throws {
        let indicator = TileKind(.season, 1)
        let wild = TileKind(.season, 2)
        let ordinary = TileKind(.flower, 1)
        let deck = try scheduledDeck(opening: [.south: [wild, ordinary]], indicator: indicator, extra: .init(.bamboo, 4))
        let match = FuzhouMatch(deck: deck, ruleset: .ningbo)
        let table = match.table(for: .south)
        XCTAssertEqual(table.wildcardKinds, [wild, .init(.season, 3), .init(.season, 4)])
        XCTAssertTrue(table.hand.contains { $0.kind == wild })
        XCTAssertEqual(table.players[Seat.south.id].exposedFlowers?.map(\.kind), [ordinary])
        XCTAssertEqual(table.players[Seat.south.id].rackCount, 13)
    }

    func testLoneCaishenCanWinOnADrawAndShowsItsRepresentedFace() throws {
        let wild = TileKind(.dragon, 1)
        let five = TileKind(.characters, 5)
        let groups = [1, 2, 5, 7].map { chow(suit: .characters, start: $0) }
        let discard = RegionalWinContext(winningTile: five, source: .west, seatWind: .south, prevailingWind: .east)
        XCTAssertNil(NingboScoring.best(concealed: [wild, five], melds: groups, flowers: [], wildcards: [wild],
                                       context: discard))
        let draw = RegionalWinContext(winningTile: five, source: nil, seatWind: .south, prevailingWind: .east)
        let win = try XCTUnwrap(NingboScoring.best(concealed: [wild, five], melds: groups, flowers: [], wildcards: [wild],
                                                  context: draw))
        XCTAssertEqual(win.tai, 7)
        XCTAssertTrue(win.lines.contains(.init(.ningboCaishenWait, 1)))
        XCTAssertEqual(win.shape.groups.first?.wildcardFaces?.values.first, five)
    }

    func testThisPresetNeedsMoreThanFourTai() throws {
        let five = TileKind(.circles, 5)
        let groups = [chow(suit: .circles, start: 1), chow(suit: .circles, start: 4),
                      chow(suit: .circles, start: 7), chow(suit: .bamboo, start: 3)]
        let context = RegionalWinContext(winningTile: five, source: nil, seatWind: .south, prevailingWind: .east)
        XCTAssertNil(NingboScoring.best(concealed: [five, five], melds: groups, flowers: [],
                                       wildcards: [], context: context))
        let flower = Tile(id: 500, kind: .init(.flower, 2))
        let win = try XCTUnwrap(NingboScoring.best(concealed: [five, five], melds: groups, flowers: [flower],
                                                  wildcards: [], context: context))
        XCTAssertEqual(win.tai, 5)
    }

    func testThreeCallsFromOneOpponentCreateABilateralBaoAcrossSave() throws {
        let targets = [1, 4, 7].map { TileKind(.characters, $0) }
        let extra = TileKind(.circles, 4)
        let deck = try scheduledDeck(opening: [.east: targets, .south: targets.flatMap { [$0, $0] }],
                                     indicator: .init(.bamboo, 9), extra: extra)
        var match = FuzhouMatch(deck: deck, ruleset: .ningbo)
        for (index, face) in targets.enumerated() {
            let offered = try XCTUnwrap(match.table(for: .east).hand.first { $0.kind == face })
            XCTAssertTrue(match.apply(.discard(offered.id), by: .east))
            let pung = try XCTUnwrap(match.legalMoves(for: .south).first {
                if case .meld(.pung, _) = $0 { true } else { false }
            })
            XCTAssertTrue(match.apply(pung, by: .south))
            passClaims(&match)
            let south = match.table(for: .south)
            XCTAssertEqual(south.ningboBaoPartners, index == 2 ? [.east] : nil)
            XCTAssertFalse(south.moves.contains { move in
                if case .meld(let kind, _) = move { return kind.isKong }
                return false
            })
            let discard = try XCTUnwrap(south.moves.first { move in
                guard case .discard(let id) = move, let tile = south.hand.first(where: { $0.id == id }) else { return false }
                return !targets.contains(tile.kind)
            })
            XCTAssertTrue(match.apply(discard, by: .south))
            passClaims(&match)
            for seat in [Seat.west, .north] {
                let draw = try XCTUnwrap(match.table(for: seat).drawn)
                XCTAssertTrue(match.apply(.discard(draw.id), by: seat))
                passClaims(&match)
            }
        }
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east).ningboBaoPartners, [.south])
        XCTAssertEqual(match.table(for: .south).ningboBaoPartners, [.east])
        XCTAssertNil(match.table(for: .west).ningboBaoPartners)
        XCTAssertEqual(NingboScoring.transfers(tai: 5, winner: .south, source: nil,
                                               partners: [.east], kongSource: nil, robbed: false), [-25, 25, 0, 0])
        XCTAssertEqual(NingboScoring.transfers(tai: 5, winner: .south, source: .west,
                                               partners: [.east], kongSource: nil, robbed: false), [-10, 20, -10, 0])
        XCTAssertEqual(NingboScoring.transfers(tai: 5, winner: .south, source: nil,
                                               partners: [.east], kongSource: .east, robbed: false), [-50, 50, 0, 0])
    }

    func testNearbyKeepsCaishenAndPlayerRackOnReconnect() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .ningbo)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .ningbo)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.wildcardKinds, before.wildcardKinds)
    }

    private func chow(suit: Suit, start: Int) -> Meld {
        let tiles = (0...2).map { Tile(id: start * 10 + $0, kind: .init(suit, start + $0)) }
        return Meld(kind: .chow, tiles: tiles, from: .east)
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.table(for: seat).step == .claim
            && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func scheduledDeck(opening: [Seat: [TileKind]], indicator: TileKind, extra: TileKind) throws -> [Tile] {
        var pool = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let extra = try take(extra)
        let indicator = try take(indicator)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        pool.insert(indicator, at: 2)
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return pool + [extra] + dealt.reversed()
    }
}
