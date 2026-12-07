import Foundation
import XCTest
@testable import FuzhouCore

final class HongKongModernMatchTests: XCTestCase {
    func testHeavenlyTingAndTwoWinnersOnTheFirstDiscardAfterAResume() throws {
        let opening = try sharedWait()
        var match = FuzhouMatch(deck: opening.deck, ruleset: .hongKongModern16)
        let waiting = match.table(for: .south)
        XCTAssertEqual(waiting.hand.count, 16)
        XCTAssertEqual(waiting.step, .openingBonuses)
        XCTAssertEqual(waiting.moves, [.revealOpeningBonuses, .pass])
        XCTAssertTrue(match.apply(.revealOpeningBonuses, by: .south))
        while let seat = Seat.allCases.first(where: { match.legalMoves(for: $0).contains(.revealOpeningBonuses) }) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        XCTAssertEqual(match.table(for: .east).drawn, opening.extra)
        XCTAssertTrue(match.apply(.discard(opening.extra.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .west))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let wins = try XCTUnwrap(match.result?.regional?.wins)
        XCTAssertEqual(wins.map(\.winner), [.south, .west])
        XCTAssertTrue(wins[0].lines.contains(.init(.heavenlyReady, 40)))
        XCTAssertTrue(wins[0].lines.contains(.init(.hkImmediateWin, 5)))
        for win in wins { XCTAssertTrue(win.lines.contains(.init(.hkDoubleWin, 5))) }
        let balances = try XCTUnwrap(match.table(for: .south).hongKongModernBalances)
        XCTAssertEqual(balances.map(\.debtor), [.east, .east])
        XCTAssertEqual(balances.map(\.amount), wins.map { $0.total + 1 })
        XCTAssertEqual(match.table(for: .south).players.map(\.score), [0, 0, 0, 0])
    }

    func testPassingWhileTingLocksAllWinsForTheHand() throws {
        let opening = try sharedWait()
        var match = FuzhouMatch(deck: opening.deck, ruleset: .hongKongModern16)
        XCTAssertTrue(match.apply(.revealOpeningBonuses, by: .south))
        while let seat = Seat.allCases.first(where: { match.legalMoves(for: $0).contains(.revealOpeningBonuses) }) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        XCTAssertTrue(match.apply(.discard(opening.extra.id), by: .east))
        XCTAssertTrue(match.apply(.pass, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let table = match.table(for: .south)
        let drawn = try XCTUnwrap(table.drawn)
        XCTAssertEqual(drawn.kind, opening.extra.kind)
        XCTAssertEqual(table.moves, [.discard(drawn.id)])
        XCTAssertTrue(table.players[Seat.south.id].winBlocked == true)
        XCTAssertTrue(match.apply(.discard(drawn.id), by: .south))
        XCTAssertEqual(match.table(for: .south).riichiDeclarationDiscards?[.south], drawn.id)
    }

    func testSevenFlowersChoicePaysImmediatelyOrCarriesTheHandWin() throws {
        let bonuses = Tile.fullSet.filter { $0.kind.suit.isBonus }.map(\.kind)
        let opening = try scheduledDeck(opening: [.north: Array(bonuses.prefix(7)), .south: [bonuses[7]]],
                                         extra: TileKind(.circles, 8))
        let match = FuzhouMatch(deck: opening.deck, ruleset: .hongKongModern16)
        let table = match.table(for: .north)
        XCTAssertEqual(table.step, .openingFlowerWin)
        XCTAssertEqual(table.moves, [.win, .pass])
        XCTAssertEqual(table.hongKongFlowerPattern, .hkRobbingAFlower)
        XCTAssertEqual(table.hongKongFlowerOffer?.kind, bonuses[7])
        var playedOn = match
        XCTAssertTrue(playedOn.apply(.pass, by: .north))
        XCTAssertEqual(playedOn.table(for: .north).players.map(\.score), [0, -30, 0, 30])
        XCTAssertNotEqual(playedOn.table(for: .north).step, .openingFlowerWin)
        XCTAssertNil(playedOn.result)
        var won = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(won.apply(.win, by: .north))
        let win = try XCTUnwrap(won.result?.regional?.wins.first)
        XCTAssertEqual(win.lines, [.init(.hkRobbingAFlower, 30)])
        XCTAssertEqual(win.source, .south)
        XCTAssertEqual(win.winningTile.kind, bonuses[7])
        XCTAssertEqual(Set(win.winningHand.map(\.kind)), Set(bonuses))
        XCTAssertEqual(won.table(for: .north).hongKongModernBalances?.first?.amount, 30)
        XCTAssertEqual(won.table(for: .north).players.map(\.score), [0, 0, 0, 0])
    }

    func testLaTikRoundsUpForADragAndDownForAHalfPayment() throws {
        let first = HongKongModernBalance(creditor: .east, debtor: .south, amount: 11, wins: 2)
        let next = HongKongModernSettlement.settle([first], wins: [.init(seat: .east, source: .south, points: 20)],
                                                   dealer: .north, carry: 0)
        XCTAssertEqual(next.outstanding.first, .init(creditor: .east, debtor: .south, amount: 37, wins: 3))
        XCTAssertTrue(next.payments.isEmpty)
        let reversed = HongKongModernSettlement.settle(next.outstanding, wins: [.init(seat: .south, source: .east, points: 13)],
                                                      dealer: .north, carry: 0)
        let kick = try XCTUnwrap(reversed.payments.first)
        XCTAssertTrue(kick.kicked)
        XCTAssertEqual(kick.amount, 18)
        XCTAssertEqual(reversed.outstanding.first?.amount, 13)
        let collected = HongKongModernSettlement.settle(reversed.outstanding,
            wins: [.init(seat: .west, source: .east, points: 10)], dealer: .north, carry: 0)
        XCTAssertEqual(collected.payments.first?.amount, 13)
        XCTAssertEqual(collected.payments.first?.kicked, false)
        let drawn = HongKongModernSettlement.settle([], wins: [.init(seat: .south, source: nil, points: 10)], dealer: .north, carry: 2)
        XCTAssertEqual(drawn.outstanding.map(\.amount), [10, 10, 15])
    }

    func testEligibleDebtorCanCutOneBalanceFromTheScorecard() throws {
        let opening = try sharedWait()
        var match = FuzhouMatch(deck: opening.deck, ruleset: .hongKongModern16)
        while let seat = Seat.allCases.first(where: { match.legalMoves(for: $0).contains(.revealOpeningBonuses) }) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        XCTAssertTrue(match.apply(.discard(opening.extra.id), by: .east))
        XCTAssertTrue(match.apply(.win, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }

        // Set up a saved match that already has one three-hand balance.
        let encoded = try JSONEncoder().encode(match)
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var regional = try XCTUnwrap(saved["regionalMatch"] as? [String: Any])
        regional["hongKongBalances"] = [
            ["creditor": Seat.south.id, "debtor": Seat.east.id, "amount": 37, "wins": 3],
            ["creditor": Seat.south.id, "debtor": Seat.north.id, "amount": 12, "wins": 2],
        ]
        saved["regionalMatch"] = regional
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONSerialization.data(withJSONObject: saved))
        let cut = Move.cutHongKongDrag(creditor: .south)
        XCTAssertFalse(match.apply(cut, by: .north))
        XCTAssertTrue(match.apply(cut, by: .east))
        XCTAssertFalse(match.apply(cut, by: .east))
        XCTAssertEqual(match.result?.regional?.adjustments?.last?.reason, .hkCutDrag)
        XCTAssertEqual(match.result?.delta(for: .east), -37)
        XCTAssertEqual(match.result?.delta(for: .south), 37)
        XCTAssertEqual(match.table(for: .south).players.map(\.score), [-37, 37, 0, 0])
        XCTAssertEqual(match.table(for: .south).hongKongModernBalances?.map(\.amount), [12])
    }

    func testSpecialHandsAndBiPatternLiGuAreScoredWithThe2025Table() throws {
        let windAndDragon = RegionalHand.kinds.filter { $0.suit.isHonor }
        let isolated = [Suit.characters, .circles, .bamboo].flatMap { suit in
            let start = suit.rawValue
            return [1 + start, 4 + start, 7 + start].map { TileKind(suit, $0) }
        } + windAndDragon
        let eye = windAndDragon[0]
        let context = RegionalWinContext(winningTile: eye, source: .west, seatWind: .east, prevailingWind: .south)
        let conditions = HongKongModernScoring.Conditions(context: context, ting: .closed, immediate: false,
                                                           rivers: 28, consecutiveReplacements: 0, discardWinners: 1)
        let spread = try XCTUnwrap(HongKongModernScoring.best(concealed: isolated + [eye], melds: [], flowers: [], conditions: conditions))
        XCTAssertTrue(spread.lines.contains(.init(.hkSixteenIsolated, 60)))
        XCTAssertTrue(spread.lines.contains(.init(.hkSixteenGates, 20)))
        XCTAssertTrue(spread.lines.contains(.init(.hkIsolatedStraight, 30)))
        XCTAssertTrue(spread.lines.contains(.init(.hkClosedTing, 15)))
        XCTAssertFalse(spread.lines.contains { $0.pattern == .concealed })

        let orphans = RegionalHand.kinds.filter(\.isTerminalOrHonor) + [eye]
        let straight = [7, 8, 9].map { TileKind(.bamboo, $0) }
        let orphan = try XCTUnwrap(HongKongModernScoring.best(concealed: orphans + straight, melds: [], flowers: [], conditions: conditions))
        XCTAssertTrue(orphan.lines.contains(.init(.thirteenOrphans, 120)))
        XCTAssertTrue(orphan.lines.contains(.init(.hkOrphanGates, 20)))

        let numbered = (1...6).flatMap { [TileKind(.circles, $0), TileKind(.circles, $0)] }
        let secondEye = TileKind(.bamboo, 7)
        let both = numbered + [eye, eye, eye, secondEye, secondEye]
        let bi = try XCTUnwrap(HongKongModernScoring.best(concealed: both, melds: [], flowers: [], conditions: conditions))
        XCTAssertTrue(bi.lines.contains(.init(.hkLiGu, 40)))
        XCTAssertTrue(bi.lines.contains(.init(.hkPairs6, 60)))
        XCTAssertTrue(bi.lines.contains(.init(.twoIdenticalSequencesTwice, 20)))
        XCTAssertEqual(bi.lines.count { $0.pattern == .hkClosedTing }, 2)
    }

    func testRoomReconnectKeepsSixteenTileRulesAndHand() throws {
        var room = NearbyMatch(hostName: "Host", ruleset: .hongKongModern16)
        let guest = UUID()
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after.ruleset, .hongKongModern16)
        XCTAssertEqual(after.ruleset.rackSize, 16)
        XCTAssertEqual(after.hand, before.hand)
        XCTAssertEqual(after.moves, before.moves)
    }

    private func sharedWait() throws -> (deck: [Tile], extra: Tile) {
        let target = TileKind(.circles, 8)
        let south = [1, 2, 3].map { TileKind(.characters, $0) } + [4, 5, 6].map { TileKind(.circles, $0) }
            + [7, 8, 9].map { TileKind(.bamboo, $0) } + Array(repeating: TileKind(.dragon, 1), count: 3)
            + Array(repeating: TileKind(.dragon, 2), count: 3) + [target]
        let west = [5, 6, 7].map { TileKind(.characters, $0) } + [1, 2, 3].map { TileKind(.circles, $0) }
            + [3, 4, 5].map { TileKind(.bamboo, $0) } + Array(repeating: TileKind(.wind, 1), count: 3)
            + Array(repeating: TileKind(.wind, 2), count: 3) + [target]
        return try scheduledDeck(opening: [.south: south, .west: west], extra: target, next: [target])
    }

    private func scheduledDeck(opening: [Seat: [TileKind]], extra: TileKind, next: [TileKind] = []) throws
        -> (deck: [Tile], extra: Tile) {
        var pool = Tile.fullSet
        func take(_ face: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == face })
            return pool.remove(at: index)
        }
        let first = try take(extra)
        let next = try next.map(take)
        var racks = try Seat.allCases.map { try opening[$0, default: []].map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 16 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = stride(from: 0, to: 16, by: 4).flatMap { index in
            racks.flatMap { $0[index..<(index + 4)] }
        }
        return (pool + next.reversed() + [first] + dealt.reversed(), first)
    }
}
