import Foundation
import XCTest
@testable import FuzhouCore

final class VietnameseMatchTests: XCTestCase {
    func testClassicWallIncludesEightKhungAndBankingUsesTheReserve() throws {
        let dot = TileKind(.khung, 2)
        let royal = TileKind(.emperorFlower, 3)
        let scenario = try scheduledDeck(opening: [.east: [dot, royal]], extra: .init(.bamboo, 8))
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .vietnameseClassical)
        XCTAssertEqual(VietnameseScoring.tileSet.count, 160)
        XCTAssertEqual(Set(VietnameseScoring.tileSet.map(\.id)).count, 160)
        XCTAssertEqual(VietnameseScoring.tileSet.count { $0.kind.suit == .khung }, 8)
        let before = match.table(for: .east)
        XCTAssertEqual(before.remaining, 81)
        XCTAssertEqual(before.players[0].exposedFlowers?.map(\.kind), [royal])
        XCTAssertEqual(before.players.map(\.score), [300, 300, 300, 300])
        let joker = try XCTUnwrap(before.hand.first { $0.kind == dot })
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.replaceFlower(joker.id), by: .east))
        let after = match.table(for: .east)
        XCTAssertEqual(after.players[0].exposedFlowers?.map(\.kind), [royal, dot])
        XCTAssertEqual(after.remaining, 81)
        XCTAssertEqual(after.players[0].rackCount, 14)
        XCTAssertEqual(after.lastDraw?.fromReserve, true)
    }

    func testDotKhungFillsADotChowButCannotFillBambooOrAQuad() throws {
        let khung = TileKind(.khung, 2)
        let dotFaces = [3, 4, 5].map { TileKind(.circles, $0) }
        let bambooFaces = [3, 4, 5].map { TileKind(.bamboo, $0) }
        let accepted = try XCTUnwrap(SubstitutedHand.fit([khung, dotFaces[1], dotFaces[2]],
            template: .init(kind: .sequence, faces: dotFaces), wildcards: [khung],
            canRepresent: VietnameseScoring.canRepresent))
        XCTAssertEqual(accepted.wildcardFaces, [0: dotFaces[0]])
        XCTAssertNil(SubstitutedHand.fit([khung, bambooFaces[1], bambooFaces[2]],
            template: .init(kind: .sequence, faces: bambooFaces), wildcards: [khung],
            canRepresent: VietnameseScoring.canRepresent))
        XCTAssertFalse(VietnameseScoring.canRepresent(VietnameseScoring.bigFlower, dotFaces[0]))

        let five = TileKind(.circles, 5)
        let deck = try scheduledDeck(opening: [.south: [five, five, khung]], extra: five)
        var match = FuzhouMatch(deck: deck.deck, ruleset: .vietnameseClassical)
        XCTAssertTrue(match.apply(.discard(deck.extra.id), by: .east))
        let moves = match.legalMoves(for: .south)
        XCTAssertTrue(moves.contains { if case .substitutedMeld(.pung, _, _) = $0 { true } else { false } })
        XCTAssertFalse(moves.contains { if case .meld(.openKong, _) = $0 { true } else { false } })
    }

    func testCalledJokerCanBeRedeemedOnALaterTurnAndBankedAcrossSave() throws {
        let red = TileKind(.dragon, 1)
        let joker = VietnameseScoring.anything
        let path = [TileKind(.bamboo, 8), .init(.circles, 8), .init(.characters, 8), red]
        let scenario = try scheduledDeck(opening: [.south: [red, joker]], extra: red, subsequent: path)
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .vietnameseClassical)
        let khung = try XCTUnwrap(match.table(for: .south).hand.first { $0.kind == joker })
        XCTAssertTrue(match.apply(.discard(scenario.extra.id), by: .east))
        let call = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .substitutedMeld(.pung, _, [TileSubstitution(id: khung.id, face: red)]) = $0 { return true }
            return false
        })
        XCTAssertTrue(match.apply(call, by: .south))
        passClaims(&match)
        let exposed = try XCTUnwrap(match.table(for: .south).players[Seat.south.id].melds.first)
        XCTAssertEqual(exposed.wildcardRepresentations, [khung.id: red])
        XCTAssertFalse(match.legalMoves(for: .south).contains { if case .redeemJoker = $0 { true } else { false } })
        let loosen = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .discard = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(loosen, by: .south))
        passClaims(&match)
        for seat in [Seat.west, .north, .east] {
            let draw = try XCTUnwrap(match.table(for: seat).drawn)
            XCTAssertTrue(match.apply(.discard(draw.id), by: seat))
            passClaims(&match)
        }
        let before = match.table(for: .south)
        let natural = try XCTUnwrap(before.drawn)
        XCTAssertEqual(natural.kind, red)
        let redeem = Move.redeemJoker(khung.id, using: natural.id)
        XCTAssertTrue(before.moves.contains(redeem))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(redeem, by: .south))
        let after = match.table(for: .south)
        XCTAssertEqual(after.players[Seat.south.id].exposedFlowers, [khung])
        XCTAssertEqual(after.players[Seat.south.id].melds.first?.tiles.map(\.kind), [red, red, red])
        XCTAssertEqual(after.remaining, before.remaining)
    }

    func testPublishedPaymentExamplesAndFlatPhanAfterMun() {
        XCTAssertEqual(VietnameseScoring.transfers(phan: 3, winner: .south, source: .east, liable: nil), [-8, 16, -4, -4])
        XCTAssertEqual(VietnameseScoring.transfers(phan: 5, winner: .south, source: nil, liable: nil), [-32, 96, -32, -32])
        XCTAssertEqual(VietnameseScoring.transfers(phan: 9, winner: .south, source: .east, liable: .east), [-182, 182, 0, 0])
        XCTAssertEqual(VietnameseScoring.transfers(phan: 0, winner: .south, source: nil, liable: nil), [-1, 3, -1, -1])
        XCTAssertEqual(VietnameseScoring.payment(phan: 12, doubled: true), 128)
    }

    func testDragonLiabilityOnlyAppliesToTheThirdDragonFeed() throws {
        let red = TileKind(.dragon, 1)
        let green = TileKind(.dragon, 2)
        let white = TileKind(.dragon, 3)
        let pair = TileKind(.bamboo, 6)
        let spare = [TileKind(.bamboo, 2), TileKind(.bamboo, 3)]
        for feedsThird in [false, true] {
            let wait = feedsThird ? [white, white, pair, pair] : [white, white, white, pair]
            let east = [red, red, green, green] + wait + [2, 3, 4].map { TileKind(.circles, $0) } + spare
            let fixture = try scheduledDeck(opening: [.east: east], extra: .init(.bamboo, 1),
                                            subsequent: [red, green, feedsThird ? white : pair])
            var game = FuzhouMatch(deck: fixture.deck, ruleset: .vietnameseClassical)
            XCTAssertTrue(game.apply(.discard(fixture.extra.id), by: .east))
            passClaims(&game)
            for (dragon, discard) in zip([red, green], spare) {
                let draw = try XCTUnwrap(game.table(for: .south).drawn)
                XCTAssertEqual(draw.kind, dragon)
                XCTAssertTrue(game.apply(.discard(draw.id), by: .south))
                let pung = try XCTUnwrap(game.legalMoves(for: .east).first {
                    if case .meld(.pung, _) = $0 { return true }
                    return false
                })
                XCTAssertTrue(game.apply(pung, by: .east))
                passClaims(&game)
                let cut = try XCTUnwrap(game.table(for: .east).hand.first { $0.kind == discard })
                XCTAssertTrue(game.apply(.discard(cut.id), by: .east))
                passClaims(&game)
            }
            let winningTile = try XCTUnwrap(game.table(for: .south).drawn)
            XCTAssertEqual(winningTile.kind, feedsThird ? white : pair)
            XCTAssertTrue(game.apply(.discard(winningTile.id), by: .south))
            XCTAssertTrue(game.apply(.win, by: .east))
            passClaims(&game)
            let win = try XCTUnwrap(game.result?.regional?.wins.first)
            XCTAssertTrue(win.lines.contains { $0.pattern == .bigDragons })
            let transfers = VietnameseScoring.transfers(phan: win.total, winner: .east, source: .south,
                                                         liable: feedsThird ? .south : nil)
            XCTAssertEqual(game.scores, transfers.map { 300 + $0 })
        }
    }

    func testAnIdleWinnerPassesDealerInTheOppositeDirectionToPlay() throws {
        let north = TileKind(.wind, 4)
        let rack = [1, 2, 3].map { TileKind(.characters, $0) } + [4, 5, 6].map { TileKind(.circles, $0) }
            + [7, 8, 9].map { TileKind(.bamboo, $0) } + [TileKind(.dragon, 1), .init(.dragon, 1), .init(.dragon, 1), north]
        let scenario = try scheduledDeck(opening: [.south: rack], extra: north)
        var match = FuzhouMatch(deck: scenario.deck, ruleset: .vietnameseClassical)
        XCTAssertTrue(match.apply(.discard(scenario.extra.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        XCTAssertEqual(match.result?.regional?.wins.first?.winner, .south)
        XCTAssertTrue(match.result?.regional?.wins.first?.lines.contains(.init(.earthlyWin, 12)) == true)
        match.nextRound()
        XCTAssertEqual(match.dealer, .north)
        XCTAssertEqual(match.table(for: .south).wind(for: .north), .east)
    }

    func testConcealedKongShowsThreeFacesToOpponents() throws {
        let face = TileKind(.circles, 5)
        let fixture = try scheduledDeck(opening: [.east: [face, face, face]], extra: face)
        var match = FuzhouMatch(deck: fixture.deck, ruleset: .vietnameseClassical)
        let tiles = match.table(for: .east).hand.filter { $0.kind == face }
        let kong = Move.meld(.concealedKong, (tiles.map(\.id) + [fixture.extra.id]).sorted())
        XCTAssertTrue(match.apply(kong, by: .east))
        let table = match.table(for: .south)
        let east = table.players[Seat.east.id]
        XCTAssertNil(east.concealedKongPositions)
        XCTAssertEqual(table.ruleset.concealedKongBacks, [1])
        XCTAssertEqual(table.displayedMelds(for: east).first??.kind, .concealedKong)
        XCTAssertEqual(table.displayedMelds(for: east).first??.tiles.map(\.kind), Array(repeating: face, count: 4))
    }

    func testNearbyReconnectKeepsTheSameRulesAndBank() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .vietnameseClassical)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .vietnameseClassical)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.players.map(\.score), before.players.map(\.score))
    }

    private func passClaims(_ match: inout FuzhouMatch) {
        for seat in Seat.allCases where match.table(for: seat).step == .claim
            && match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
    }

    private func scheduledDeck(opening: [Seat: [TileKind]], extra: TileKind, subsequent: [TileKind] = []) throws
        -> (deck: [Tile], extra: Tile) {
        var pool = VietnameseScoring.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let extra = try take(extra)
        let subsequent = try subsequent.map(take)
        var racks = try Seat.allCases.map { try (opening[$0] ?? []).map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 { racks[seat.id].append(pool.removeFirst()) }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return (pool + subsequent.reversed() + [extra] + dealt.reversed(), extra)
    }
}
