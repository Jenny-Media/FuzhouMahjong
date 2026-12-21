import Foundation
import XCTest
@testable import FuzhouCore

final class XiamenMatchTests: XCTestCase {
    private let gold = TileKind(.circles, 9)
    private let white = XiamenScoring.white

    func testYoujinCrossesThreeStagesAndSurvivesRestore() throws {
        let rack = kinds(.characters, [1, 2, 3, 4, 5, 6]) + kinds(.bamboo, [2, 3, 4, 6, 7, 8])
            + kinds(.circles, [3, 4]) + [gold, gold]
        let discard = TileKind(.wind, 4)
        let repeated = kinds(.characters, [7, 8, 9])
        let head = repeated + [TileKind(.circles, 5)] + repeated + [gold] + repeated + [TileKind(.dragon, 1)]
        let fixture = try makeDeck(opening: [.east: rack], head: head, extra: discard)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertEqual(match.table(for: .east).wildcardKinds, [gold])
        XCTAssertEqual(match.table(for: .east).xiamenWhiteFace, gold)
        XCTAssertTrue(match.apply(.declareYoujin(fixture.extra.id), by: .east))
        passClaims(&match)
        try advanceOpponents(&match, protected: false)

        let first = match.table(for: .east)
        XCTAssertEqual(first.players[0].xiamenYoujin, 1)
        XCTAssertEqual(first.drawn?.kind, .init(.circles, 5))
        XCTAssertTrue(first.moves.contains(.win))
        let forDouble = try XCTUnwrap(first.moves.first {
            if case .declareYoujin = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(forDouble, by: .east))
        try advanceOpponents(&match, protected: true)

        let second = match.table(for: .east)
        XCTAssertEqual(second.players[0].xiamenYoujin, 2)
        XCTAssertEqual(second.drawn?.kind, gold)
        let forTriple = try XCTUnwrap(second.moves.first {
            if case .declareYoujin = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(forTriple, by: .east))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        try advanceOpponents(&match, protected: true)

        let third = match.table(for: .east)
        XCTAssertEqual(third.players[0].xiamenYoujin, 3)
        XCTAssertEqual(third.drawn?.kind, .init(.dragon, 1))
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.lines.last, .init(.xiamenYoujin, 12))
        XCTAssertEqual(win.total % 12, 0)
        let pair = try XCTUnwrap(win.groups.first { $0.kind == .pair })
        XCTAssertEqual(Set(pair.tiles.map(\.kind)), Set([gold, .init(.dragon, 1)]))
        XCTAssertEqual(win.winningTile.id, third.drawn?.id)
        XCTAssertEqual(match.scores.reduce(0, +), 0)
    }

    func testWhiteDragonUsesTheGoldFaceInChowButTrueGoldCannot() throws {
        let five = TileKind(.circles, 5)
        let four = TileKind(.circles, 4)
        let six = TileKind(.circles, 6)
        let fixture = try makeDeck(opening: [.south: [white, five, six]], extra: four, indicator: five)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertTrue(match.apply(.discard(fixture.extra.id), by: .east))
        let before = match.table(for: .south)
        let whiteID = try XCTUnwrap(before.hand.first { $0.kind == white }?.id)
        let naturalFiveID = try XCTUnwrap(before.hand.first { $0.kind == five }?.id)
        let chow = try XCTUnwrap(before.moves.first {
            if case .meld(.chow, let ids) = $0 { ids.contains(whiteID) } else { false }
        })
        XCTAssertFalse(before.moves.contains {
            if case .meld(.chow, let ids) = $0 { ids.contains(naturalFiveID) } else { false }
        })
        XCTAssertTrue(match.apply(chow, by: .south))
        passClaims(&match)
        let result = try XCTUnwrap(match.table(for: .south).players[1].melds.first)
        XCTAssertEqual(result.wildcardRepresentations, [whiteID: five])
        XCTAssertEqual(result.tiles.map(\.kind), [four, white, six])
    }

    func testDiscardedWhiteDragonCanCompleteAChowAsTheGoldFace() throws {
        let four = TileKind(.circles, 4)
        let five = TileKind(.circles, 5)
        let six = TileKind(.circles, 6)
        let fixture = try makeDeck(opening: [.south: [four, six]], extra: white, indicator: five)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertTrue(match.apply(.discard(fixture.extra.id), by: .east))
        let rack = Set(match.table(for: .south).hand.filter { $0.kind == four || $0.kind == six }.map(\.id))
        let chow = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .meld(.chow, let ids) = $0 { return ids.allSatisfy(rack.contains) }
            return false
        })
        XCTAssertTrue(match.apply(chow, by: .south))
        passClaims(&match)
        let meld = try XCTUnwrap(match.table(for: .south).players[Seat.south.id].melds.first)
        XCTAssertEqual(meld.tiles.map(\.kind), [four, white, six])
        XCTAssertEqual(meld.wildcardRepresentations, [fixture.extra.id: five])
    }

    func testWhiteDragonPungCanBecomeAnAddedKong() throws {
        let additionalDraws = kinds(.circles, [3, 4, 6]) + [white]
        let fixture = try makeDeck(opening: [.south: [white, white]], head: additionalDraws, extra: white)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertTrue(match.apply(.discard(fixture.extra.id), by: .east))
        let pung = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .meld(.pung, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(pung, by: .south))
        passClaims(&match)
        for seat in [Seat.south, .west, .north, .east] {
            let table = match.table(for: seat)
            let draw = table.drawn.map { Move.discard($0.id) }
            let discard = try XCTUnwrap(draw.flatMap { table.moves.contains($0) ? $0 : nil } ?? table.moves.first {
                if case .discard = $0 { true } else { false }
            })
            XCTAssertTrue(match.apply(discard, by: seat))
            passClaims(&match)
        }
        let fourth = try XCTUnwrap(match.table(for: .south).drawn)
        XCTAssertEqual(fourth.kind, white)
        XCTAssertTrue(match.apply(.meld(.addedKong, [fourth.id]), by: .south))
        passClaims(&match)
        let kong = try XCTUnwrap(match.table(for: .south).players[Seat.south.id].melds.first)
        XCTAssertEqual(kong.kind, .addedKong)
        XCTAssertEqual(kong.wildcardRepresentations?.count, 4)
        XCTAssertTrue(kong.wildcardRepresentations?.values.allSatisfy { $0 == gold } == true)
    }

    func testSingletonHonorFollowsAnEarlierDiscard() throws {
        let north = TileKind(.wind, 4)
        let fixture = try makeDeck(opening: [.south: [north]], head: [.init(.circles, 5)], extra: north)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertTrue(match.apply(.discard(fixture.extra.id), by: .east))
        passClaims(&match)
        let board = match.table(for: .south)
        let singleton = try XCTUnwrap(board.hand.first { $0.kind == north })
        XCTAssertEqual(board.moves.filter { if case .discard = $0 { true } else { false } }, [.discard(singleton.id)])
    }

    func testOpeningHeavenlyWinPreemptsAnotherPlayersThreeGold() throws {
        let rack = kinds(.characters, [1, 1, 1, 1, 2, 3]) + kinds(.bamboo, [2, 3, 4, 6, 7, 8])
            + kinds(.circles, [3, 4, 5]) + [TileKind(.wind, 4)]
        let fixture = try makeDeck(opening: [.east: rack, .south: [gold, gold, gold]], extra: .init(.wind, 4))
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .xiamen)
        XCTAssertNil(match.result)
        let first = match.table(for: .east)
        XCTAssertTrue(first.moves.contains(.win))
        XCTAssertTrue(first.moves.allSatisfy {
            if case .discard = $0 { return true }
            return $0 == .win
        })
        let one = TileKind(.characters, 1)
        let kong = Move.meld(.concealedKong, first.hand.filter { $0.kind == one }.map(\.id).sorted())
        XCTAssertFalse(match.apply(kong, by: .east))
        var passed = match
        XCTAssertTrue(match.apply(.win, by: .east))
        XCTAssertEqual(match.result?.winner, .east)
        XCTAssertEqual(match.result?.regional?.wins.first?.lines.last, .init(.heavenlyWin, 4))
        XCTAssertTrue(passed.apply(.discard(fixture.extra.id), by: .east))
        XCTAssertEqual(passed.result?.winner, .south)
        XCTAssertEqual(passed.result?.regional?.wins.first?.lines.last, .init(.xiamenThreeGold, 4))
    }

    func testXiamenNearbyRoomPreservesGoldAndRack() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .xiamen)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let first = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(first.ruleset, .xiamen)
        XCTAssertNotNil(first.wildcardKinds)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let second = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(second.wildcardKinds, first.wildcardKinds)
        XCTAssertEqual(second.hand, first.hand)
    }

    private func advanceOpponents(_ match: inout FuzhouMatch, protected: Bool) throws {
        for seat in [Seat.south, .west, .north] {
            let table = match.table(for: seat)
            XCTAssertEqual(table.current, seat)
            let moves = table.moves
            if protected {
                XCTAssertTrue(moves.allSatisfy {
                    switch $0 { case .discard, .win: true; default: false }
                })
            }
            let preferred = table.drawn.map { Move.discard($0.id) }
            let move = try XCTUnwrap(preferred.flatMap { moves.contains($0) ? $0 : nil } ?? moves.first {
                if case .discard = $0 { true } else { false }
            })
            XCTAssertTrue(match.apply(move, by: seat))
            if protected {
                XCTAssertTrue(Seat.allCases.allSatisfy { !match.legalMoves(for: $0).contains(.pass) })
            } else {
                passClaims(&match)
            }
        }
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func kinds(_ suit: Suit, _ ranks: [Int]) -> [TileKind] { ranks.map { TileKind(suit, $0) } }

    private func makeDeck(opening: [Seat: [TileKind]], head: [TileKind] = [], extra: TileKind,
                          indicator: TileKind? = nil) throws -> (deck: [Tile], extra: Tile) {
        let goldKind = indicator ?? gold
        var pool = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let reveal = try take(goldKind)
        let extra = try take(extra)
        let head = try head.map(take)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 16 {
                let index = try XCTUnwrap(pool.firstIndex { $0.kind.suit.isNumbered && $0.kind != goldKind })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let first = pool.removeFirst()
        let dealt = (0..<16).flatMap { index in racks.map { $0[index] } }
        return ([first, reveal] + pool + head.reversed() + [extra] + dealt.reversed(), extra)
    }
}
