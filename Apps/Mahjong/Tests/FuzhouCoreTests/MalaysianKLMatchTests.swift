import Foundation
import XCTest
@testable import FuzhouCore

final class MalaysianKLMatchTests: XCTestCase {
    private let fei = MalaysianKLScoring.fei
    private let north = TileKind(.wind, 4)

    func testPrintedScoringExampleAndMinimum() throws {
        let suits = [1, 2, 3].map { TileKind(.circles, $0) }
        let open = Meld(kind: .chow, tiles: suits.enumerated().map { Tile(id: $0.offset, kind: $0.element) }, from: .east)
        let hand = [1, 2, 3, 4, 5, 6, 7, 8, 9, 8, 8].map { TileKind(.circles, $0) }
        let bonuses: [Tile] = [.init(id: 101, kind: .init(.face, 2)), .init(id: 102, kind: .init(.animal, 1)),
                               .init(id: 103, kind: .init(.flower, 4))]
        let context = RegionalWinContext(winningTile: hand.last!, source: .east, seatWind: .south, prevailingWind: .east)
        let conditions = MalaysianKLScoring.Conditions(context: context, afterBonus: false, afterKong: false,
                                                       kongFlower: false, heavenly: false, earthly: false)
        XCTAssertNil(MalaysianKLScoring.best(concealed: hand, melds: [open],
                                             bonuses: Array(bonuses.dropLast()), conditions: conditions))
        let score = try XCTUnwrap(MalaysianKLScoring.best(concealed: hand, melds: [open], bonuses: bonuses,
                                                           conditions: conditions))
        XCTAssertEqual(score.paidFan, 5)
        XCTAssertEqual(score.rawFan, 5)
        XCTAssertEqual(MalaysianKLScoring.transfers(paidFan: score.paidFan, winner: .south, source: .east), [-10, 10, 0, 0])
        XCTAssertEqual(MalaysianKLScoring.transfers(paidFan: score.paidFan, winner: .south, source: nil), [-10, 20, -10, 0])
        XCTAssertEqual(MalaysianKLScoring.transfers(paidFan: 10, winner: .south, source: .east, dangerous: true), [-40, 40, 0, 0])
    }

    func testOpeningFourFeiSettlesBeforeReplacingBonusTiles() throws {
        let result = try makeDeck(opening: [.west: [fei, fei, fei, fei, .init(.face, 1)]],
                                  extra: .init(.circles, 8))
        let match = FuzhouMatch(deck: result.deck, ruleset: .malaysianKL)
        XCTAssertEqual(FuzhouRuleset.malaysianKL.tileSet.count, 84)
        XCTAssertEqual(Set(FuzhouRuleset.malaysianKL.tileSet.map(\.id)).count, 84)
        XCTAssertEqual(Tile.fullSet.count, 144)
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.winner, .west)
        XCTAssertEqual(win.lines, [.init(.malaysianOpeningFei, 10)])
        XCTAssertEqual(win.winningHand.map(\.kind), [fei, fei, fei, fei])
        XCTAssertEqual(match.scores, [-20, -20, 40, 0])
        XCTAssertEqual(match.table(for: .west).players[2].flowerCount, 0)
    }

    func testDealerPassesFromWestToEastAfterAWinByAnotherPlayer() throws {
        let fixture = try makeDeck(opening: [.east: [fei, fei, fei, fei]], extra: .init(.circles, 8), dealer: .west)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .malaysianKL, dealer: .west)
        XCTAssertEqual(match.dealer, .west)
        XCTAssertEqual(match.result?.winner, .east)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        match.nextRound()
        XCTAssertEqual(match.roundNumber, 2)
        XCTAssertEqual(match.dealer, .east)
        XCTAssertEqual(match.table(for: .west).players.map(\.seat), [.east, .south, .west])
    }

    func testFeiMayBeOfferedForReplacementAndSurvivesSave() throws {
        let replacement = TileKind(.circles, 8)
        let result = try makeDeck(opening: [.east: [fei]], tail: [replacement], extra: .init(.wind, 1))
        var match = FuzhouMatch(deck: result.deck, ruleset: .malaysianKL)
        let before = match.table(for: .east)
        let tile = try XCTUnwrap(before.hand.first { $0.kind == fei })
        XCTAssertTrue(before.moves.contains(.offerFei(tile.id)))
        XCTAssertTrue(before.moves.contains(.discard(tile.id)))
        XCTAssertTrue(match.apply(.offerFei(tile.id), by: .east))
        let after = match.table(for: .east)
        XCTAssertEqual(after.players.first?.exposedFlowers, [tile])
        XCTAssertEqual(after.drawn?.kind, replacement)
        XCTAssertEqual(after.lastDraw?.fromReserve, true)
        XCTAssertEqual(after.remaining, before.remaining - 1)
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(restored.table(for: .east), after)
    }

    func testNaturalPongTakesPriorityOverACloserFeiPong() throws {
        let result = try makeDeck(opening: [.south: [fei, north], .west: [north, north]], extra: north)
        var match = FuzhouMatch(deck: result.deck, ruleset: .malaysianKL)
        XCTAssertTrue(match.apply(.discard(result.extra.id), by: .east))
        let wild = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .feiMeld(.pung, _, _) = $0 { true } else { false }
        })
        let natural = try XCTUnwrap(match.legalMoves(for: .west).first {
            if case .meld(.pung, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(wild, by: .south))
        XCTAssertTrue(match.apply(natural, by: .west))
        XCTAssertTrue(match.table(for: .south).players[1].melds.isEmpty)
        XCTAssertEqual(match.table(for: .west).players[2].melds.first?.tiles.map(\.kind), [north, north, north])
        XCTAssertEqual(match.table(for: .west).current, .west)
    }

    func testRaisingFeiDoesNotDrawAnExtraTile() throws {
        let result = try makeDeck(opening: [.south: [fei, north]], head: [.init(.circles, 8), .init(.circles, 9), north],
                                  extra: north)
        var match = FuzhouMatch(deck: result.deck, ruleset: .malaysianKL)
        XCTAssertTrue(match.apply(.discard(result.extra.id), by: .east))
        let wild = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .feiMeld(.pung, _, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(wild, by: .south))
        passClaims(&match)
        let meld = try XCTUnwrap(match.table(for: .south).players[1].melds.first)
        let wildcard = try XCTUnwrap(meld.tiles.first { $0.kind == fei })
        XCTAssertEqual(meld.wildcardRepresentations, [wildcard.id: north])
        let southDiscard = try XCTUnwrap(match.table(for: .south).hand.first)
        XCTAssertTrue(match.apply(.discard(southDiscard.id), by: .south))
        passClaims(&match)
        for seat in [Seat.west, .east] {
            let drawn = try XCTUnwrap(match.table(for: seat).drawn)
            XCTAssertTrue(match.apply(.discard(drawn.id), by: seat))
            passClaims(&match)
        }
        let before = match.table(for: .south)
        XCTAssertEqual(before.drawn?.kind, north)
        XCTAssertTrue(before.moves.contains(.raiseFei(wildcard.id)))
        XCTAssertTrue(match.apply(.raiseFei(wildcard.id), by: .south))
        let after = match.table(for: .south)
        XCTAssertEqual(after.drawn, wildcard)
        XCTAssertEqual(after.remaining, before.remaining)
        let natural = try XCTUnwrap(after.players[1].melds.first)
        XCTAssertEqual(natural.tiles.map(\.kind), [north, north, north])
        XCTAssertEqual(natural.id, meld.id)
        XCTAssertEqual(natural.wildcardRepresentations, [:])
    }

    func testSevenRobsOneUsesOnlyNumberedBonusesAndChargesBothRivals() throws {
        let openingFlowers = (1...4).map { TileKind(.flower, $0) } + (1...3).map { TileKind(.season, $0) }
        let missing = TileKind(.season, 4)
        let result = try makeDeck(opening: [.east: openingFlowers + [.init(.face, 1)], .south: [missing]],
                                  extra: .init(.circles, 8))
        let match = FuzhouMatch(deck: result.deck, ruleset: .malaysianKL)
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.winner, .east)
        XCTAssertEqual(win.lines, [.init(.malaysianSevenRobs, 10)])
        XCTAssertEqual(win.winningHand.count, 8)
        XCTAssertEqual(win.winningHand.last?.kind, missing)
        XCTAssertEqual(match.scores, [40, -20, -20, 0])
    }

    func testNearbyRoomUsesExactlyThreeSeats() {
        var room = NearbyMatch(hostName: "Host", ruleset: .malaysianKL)
        XCTAssertEqual(room.join(key: UUID(), name: "South"), .south)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "West"), .west)
        XCTAssertNil(room.join(key: UUID(), name: "Fourth"))
        XCTAssertTrue(room.start())
        let board = room.update(for: .west).table
        XCTAssertEqual(board?.ruleset, .malaysianKL)
        XCTAssertEqual(board?.players.map(\.seat), [.east, .south, .west])
        room.disconnect(.west)
        XCTAssertTrue(room.paused)
        XCTAssertEqual(room.join(key: guest, name: "West"), .west)
        XCTAssertEqual(room.update(for: .west).table?.hand, board?.hand)
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in MalaysianKLScoring.seats where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func makeDeck(opening: [Seat: [TileKind]], head: [TileKind] = [], tail: [TileKind] = [],
                          extra: TileKind, dealer: Seat = .east) throws -> (deck: [Tile], extra: Tile) {
        var pool = MalaysianKLScoring.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let dealerExtra = try take(extra)
        let head = try head.map(take)
        let tail = try tail.map(take)
        var racks = try MalaysianKLScoring.seats.map { try (opening[$0] ?? []).map(take) }
        for seat in MalaysianKLScoring.seats {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus && $0.kind != fei })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let order = MalaysianKLScoring.seats.indices.map { FuzhouRuleset.malaysianKL.advanced(from: dealer, by: $0) }
        var draws = (0..<3).flatMap { batch in
            order.flatMap { racks[$0.id][(batch * 4)..<(batch * 4 + 4)] }
        }
        draws += order.map { racks[$0.id][12] }
        var headTiles = head
        if headTiles.isEmpty { headTiles.append(pool.removeLast()) }
        draws.append(headTiles.removeFirst())
        draws.append(dealerExtra)
        return (tail + pool + headTiles.reversed() + draws.reversed(), dealerExtra)
    }
}
