import Foundation
import XCTest
@testable import FuzhouCore

final class TaiwaneseMatchTests: XCTestCase {
    func testTaiwanesePublishedHandAndDealerPayment() throws {
        let hand = [1, 2, 3, 4, 5, 6].map { TileKind(.characters, $0) }
            + [6, 7, 8, 9, 9].map { TileKind(.circles, $0) }
            + [4, 5, 6].map { TileKind(.bamboo, $0) }
        let redDragon = TileKind(.dragon, 1)
        let exposed = Meld(kind: .pung, tiles: (1...3).map { Tile(id: $0, kind: redDragon) }, from: .north)
        let discard = RegionalWinContext(winningTile: .init(.bamboo, 6), source: .west,
                                         seatWind: .south, prevailingWind: .east)
        let drawn = RegionalWinContext(winningTile: discard.winningTile, source: nil,
                                       seatWind: .south, prevailingWind: .east)
        let called = try XCTUnwrap(TaiwaneseScoring.best(concealed: hand, melds: [exposed], flowers: [],
                                                        ready: nil, context: discard))
        XCTAssertEqual(called.tai, 1)
        XCTAssertEqual(called.lines, [.init(.dragonPungs, 1)])
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: .west, dealer: .east,
                                                  continuation: 0, tai: called.tai, eightFlowers: false),
                       [0, 1_200, -1_200, 0])
        let selfDraw = try XCTUnwrap(TaiwaneseScoring.best(concealed: hand, melds: [exposed], flowers: [],
                                                          ready: nil, context: drawn))
        XCTAssertEqual(selfDraw.tai, 2)
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: nil, dealer: .east,
                                                  continuation: 0, tai: selfDraw.tai, eightFlowers: false),
                       [-1_600, 4_400, -1_400, -1_400])
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .south, source: nil, dealer: .east,
                                                  continuation: 1, tai: 3, eightFlowers: false),
                       [-2_200, 5_400, -1_600, -1_600])
    }

    func testTaiwaneseDealsReplacesFlowersAndRestores() throws {
        var unused = Tile.fullSet
        let flowerIndex = try XCTUnwrap(unused.firstIndex { $0.kind == TileKind(.flower, 1) })
        let flower = unused.remove(at: flowerIndex)
        let natural = unused.filter { !$0.kind.suit.isBonus }
        let dealt = [flower] + Array(natural.prefix(64))
        let used = Set(dealt.map(\.id))
        let tail = unused.filter { !used.contains($0.id) }
        var match = FuzhouMatch(deck: tail + Array(dealt.reversed()), ruleset: .taiwanese16)
        let east = match.table(for: .east)
        XCTAssertEqual(east.players.map(\.rackCount), [17, 16, 16, 16])
        XCTAssertEqual(east.players[Seat.east.id].exposedFlowers, [flower])
        XCTAssertEqual(east.remaining, 62)
        XCTAssertTrue(east.hand.allSatisfy { !$0.kind.suit.isBonus })
        XCTAssertNotNil(east.drawn)
        XCTAssertNil(east.gold)

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east), east)
        for _ in 0..<450 where match.result == nil {
            let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertTrue(match.apply(move, by: seat))
        }
        XCTAssertNotNil(match.result)
        XCTAssertEqual(match.scores.reduce(0, +), 120_000)
        let repeats = match.result?.winner == nil || match.result?.winner == .east
        match.nextRound()
        XCTAssertEqual(match.continuation, repeats ? 1 : 0)
        XCTAssertEqual(match.dealer, repeats ? .east : .south)
    }

    func testOwnKongReplacementDoesNotCountAsFirstDraw() throws {
        let greenDragon = TileKind(.dragon, 2)
        let southKinds = Array(repeating: greenDragon, count: 3)
            + (1...6).map { TileKind(.characters, $0) }
            + (1...3).map { TileKind(.circles, $0) }
            + (1...3).map { TileKind(.bamboo, $0) }
            + [TileKind(.dragon, 1)]
        var match = try firstDrawForSouth(rack: southKinds, drawn: greenDragon, replacement: .init(.dragon, 1))
        let moves = match.legalMoves(for: .south)
        XCTAssertFalse(moves.contains(.win))
        let kong = try XCTUnwrap(moves.first { if case .meld(.concealedKong, _) = $0 { true } else { false } })
        XCTAssertTrue(match.apply(kong, by: .south))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .south))
        let lines = try XCTUnwrap(match.result?.regional?.wins.first?.lines)
        XCTAssertTrue(lines.contains(.init(.taiwaneseReplacementWin, 1)))
        XCTAssertFalse(lines.contains { $0.pattern == .earthlyWin })
    }

    func testDeclinedSelfDrawRequiresKongOfNonWinningKind() throws {
        let other = (1...3).map { TileKind(.characters, $0) }
            + (1...3).map { TileKind(.bamboo, $0) }
            + Array(repeating: TileKind(.dragon, 1), count: 3)
            + Array(repeating: TileKind(.wind, 2), count: 2)
        let cases: [(dots: [Int], draw: Int, canWinAfterKong: Bool)] = [
            ([3, 4, 5, 5, 5], 5, false),
            ([4, 5, 5, 5, 5], 3, true),
        ]
        for example in cases {
            let rack = example.dots.map { TileKind(.circles, $0) } + other
            var match = try firstDrawForSouth(rack: rack, drawn: .init(.circles, example.draw), replacement: .init(.circles, 2))
            let moves = match.legalMoves(for: .south)
            XCTAssertTrue(moves.contains(.win))
            let kong = try XCTUnwrap(moves.first { if case .meld(.concealedKong, _) = $0 { true } else { false } })
            XCTAssertTrue(match.apply(kong, by: .south))
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertEqual(match.legalMoves(for: .south).contains(.win), example.canWinAfterKong)
        }
    }

    private func firstDrawForSouth(rack: [TileKind], drawn: TileKind, replacement: TileKind) throws -> FuzhouMatch {
        var unused = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(unused.firstIndex { $0.kind == kind })
            return unused.remove(at: index)
        }
        let firstDiscard = try take(.init(.wind, 4))
        let firstDraw = try take(drawn)
        let reserve = try take(replacement)
        let south = try rack.map(take)
        func otherRack() throws -> [Tile] {
            try (0..<16).map { _ in
                let index = try XCTUnwrap(unused.firstIndex { !$0.kind.suit.isBonus })
                return unused.remove(at: index)
            }
        }
        let east = try otherRack(), west = try otherRack(), north = try otherRack()
        let deal = (0..<16).flatMap { [east[$0], south[$0], west[$0], north[$0]] }
        let deck = [reserve] + unused + [firstDraw, firstDiscard] + deal.reversed()
        var match = FuzhouMatch(deck: deck, ruleset: .taiwanese16)
        XCTAssertTrue(match.apply(.discard(firstDiscard.id), by: .east))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        return match
    }

    func testEachSeatCompletesOpeningFlowerReplacementsBeforeTheNextSeat() throws {
        var unused = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(unused.firstIndex { $0.kind == kind })
            return unused.remove(at: index)
        }

        let eastFlower = try take(.init(.flower, 1))
        let southFlower = try take(.init(.flower, 2))
        let reserveFlower = try take(.init(.season, 1))
        let eastReplacement = try take(.init(.circles, 4))
        let southReplacement = try take(.init(.bamboo, 7))
        let dealerDraw = try take(.init(.wind, 1))

        func rack(with initial: [Tile] = []) throws -> [Tile] {
            initial + (try (initial.count..<16).map { _ in
                let index = try XCTUnwrap(unused.firstIndex { !$0.kind.suit.isBonus })
                return unused.remove(at: index)
            })
        }
        let eastKinds = (1...9).map { TileKind(.characters, $0) }
            + (1...3).map { TileKind(.bamboo, $0) }
            + [.init(.circles, 2), .init(.circles, 3), .init(.wind, 1)]
        let east = [eastFlower] + (try eastKinds.map(take))
        let south = try rack(with: [southFlower]), west = try rack(), north = try rack()
        let deal = (0..<16).flatMap { [east[$0], south[$0], west[$0], north[$0]] }
        let deck = [reserveFlower, eastReplacement, southReplacement] + unused + [dealerDraw] + deal.reversed()
        XCTAssertEqual(Set(deck.map(\.id)).count, 144)
        var match = FuzhouMatch(deck: deck, ruleset: .taiwanese16)
        let eastView = match.table(for: .east), southView = match.table(for: .south)
        XCTAssertEqual(eastView.players[Seat.east.id].exposedFlowers, [eastFlower, reserveFlower])
        XCTAssertEqual(southView.players[Seat.south.id].exposedFlowers, [southFlower])
        XCTAssertTrue(eastView.hand.contains(eastReplacement))
        XCTAssertTrue(southView.hand.contains(southReplacement))
        XCTAssertEqual(eastView.drawn, dealerDraw)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .east))
        XCTAssertTrue(match.result?.regional?.wins.first?.lines.contains(.init(.heavenlyWin, 16)) == true)
    }

    func testNondealerCanWinWithEightOpeningFlowersBeforeDealerActs() throws {
        var match = try openingEightFlowerMatch()
        let south = match.table(for: .south)
        let flowers = try XCTUnwrap(south.players[Seat.south.id].exposedFlowers)
        XCTAssertEqual(flowers.count, 8)
        XCTAssertEqual(south.step, .openingFlowerWin)
        XCTAssertEqual(south.moves, [.win, .pass])
        XCTAssertTrue(match.legalMoves(for: .east).isEmpty)
        XCTAssertFalse(match.apply(.win, by: .east))
        XCTAssertEqual(match.nextComputerMove(excluding: [.east])?.0, .south)
        XCTAssertEqual(match.nextComputerMove(excluding: [.east])?.1, .win)
        XCTAssertFalse(match.hasComputerMove(excluding: [.south]))

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .south), south)
        XCTAssertTrue(match.apply(.win, by: .south))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.winner, .south)
        XCTAssertEqual(win.lines, [.init(.eightFlowers, 8)])
        XCTAssertEqual(Set(win.winningHand), Set(flowers))
        XCTAssertEqual(match.scores, [28_400, 34_800, 28_400, 28_400])
        let settled = match.table(for: .east, revealsSettledHands: true)
        XCTAssertEqual(settled.result?.isEightFlowersOnly, true)
        XCTAssertEqual(settled.settledHands?[.east]?.count, 17)
        XCTAssertEqual(south.hand.count, 16)
        XCTAssertEqual(settled.settledHands?[.south], south.hand)
        XCTAssertNil(match.table(for: .east, revealsSettledHands: false).settledHands)
    }

    func testPassingOpeningFlowersResumesDealersHeavenlyWinAfterRestoring() throws {
        var match = try openingEightFlowerMatch()
        let dealerDraw = match.table(for: .east).drawn
        XCTAssertTrue(match.apply(.pass, by: .south))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east).step, .turn)
        XCTAssertEqual(match.table(for: .east).drawn, dealerDraw)
        XCTAssertTrue(match.legalMoves(for: .south).isEmpty)
        XCTAssertTrue(match.apply(.win, by: .east))
        XCTAssertTrue(match.result?.regional?.wins.first?.lines.contains(.init(.heavenlyWin, 16)) == true)
    }

    func testPassingOpeningEightFlowersDoesNotAwardAnUnrelatedDraw() throws {
        var match = try openingEightFlowerMatch()
        XCTAssertTrue(match.apply(.pass, by: .south))
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        let dealerDraw = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertTrue(match.apply(.discard(dealerDraw.id), by: .east))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let south = match.table(for: .south)
        XCTAssertEqual(south.current, .south)
        XCTAssertEqual(south.players[Seat.south.id].flowerCount, 8)
        XCTAssertEqual(south.lastDraw?.flowersReplaced, 0)
        XCTAssertFalse(south.moves.contains(.win))
        XCTAssertFalse(match.apply(.win, by: .south))
    }

    func testEightFlowersCombinesOnlyWithTheAcquiringReplacement() throws {
        for acquiresFlowerOnDraw in [false, true] {
            var unused = Tile.fullSet.filter { !$0.kind.suit.isBonus }
            func take(_ kind: TileKind) throws -> Tile {
                let index = try XCTUnwrap(unused.firstIndex { $0.kind == kind })
                return unused.remove(at: index)
            }
            let southKinds = (1...6).map { TileKind(.circles, $0) }
                + (1...6).map { TileKind(.bamboo, $0) }
                + (2...4).map { TileKind(.characters, $0) }
                + [.init(.wind, 2)]
            let southRack = try southKinds.map(take)
            let winningDraw = try take(.init(.wind, 2))
            let dealerDraw = try take(.init(.dragon, 1))
            let flowers = Tile.fullSet.filter { $0.kind.suit.isBonus }
            let initialFlowers = acquiresFlowerOnDraw ? 7 : 8
            let south = Array(southRack.dropLast(initialFlowers)) + flowers.prefix(initialFlowers)
            var reserve = Array(southRack.suffix(initialFlowers))
            if acquiresFlowerOnDraw { reserve.append(winningDraw) }
            let firstDraw = if acquiresFlowerOnDraw { try XCTUnwrap(flowers.last) } else { winningDraw }
            func fillRack() -> [Tile] { (0..<16).map { _ in unused.removeLast() } }
            let east = fillRack(), west = fillRack(), north = fillRack()
            let deal = (0..<16).flatMap { [east[$0], south[$0], west[$0], north[$0]] }
            let deck = reserve + unused + [firstDraw, dealerDraw] + deal.reversed()
            var match = FuzhouMatch(deck: deck, ruleset: .taiwanese16)
            if !acquiresFlowerOnDraw { XCTAssertTrue(match.apply(.pass, by: .south)) }
            XCTAssertTrue(match.apply(.discard(dealerDraw.id), by: .east))
            for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
                XCTAssertTrue(match.apply(.pass, by: seat))
            }
            XCTAssertEqual(match.table(for: .south).drawn, winningDraw)
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertTrue(match.apply(.win, by: .south))
            let win = try XCTUnwrap(match.result?.regional?.wins.first)
            XCTAssertFalse(win.groups.isEmpty)
            XCTAssertEqual(win.winningTile, winningDraw)
            XCTAssertEqual(win.lines.contains(.init(.eightFlowers, 8)), acquiresFlowerOnDraw)
        }
    }

    private func openingEightFlowerMatch() throws -> FuzhouMatch {
        var wall = Tile.fullSet.filter { !$0.kind.suit.isBonus }
        let eastKinds = (1...6).map { TileKind(.characters, $0) }
            + (1...6).map { TileKind(.circles, $0) }
            + (1...3).map { TileKind(.bamboo, $0) }
            + Array(repeating: TileKind(.dragon, 1), count: 2)
        let east = try eastKinds.map { kind in
            let index = try XCTUnwrap(wall.firstIndex { $0.kind == kind })
            return wall.remove(at: index)
        }
        let south = Tile.fullSet.filter { $0.kind.suit.isBonus } + Array(wall.prefix(8))
        wall.removeFirst(8)
        let west = Array(wall.prefix(16))
        wall.removeFirst(16)
        let north = Array(wall.prefix(16))
        wall.removeFirst(16)
        let deal = (0..<16).flatMap { [east[$0], south[$0], west[$0], north[$0]] }
        return FuzhouMatch(deck: wall + [east[16]] + deal.reversed(), ruleset: .taiwanese16)
    }

    func testEightFlowerAwardHasNoBasePayment() {
        XCTAssertEqual(TaiwaneseScoring.transfers(winner: .east, source: nil, dealer: .east, continuation: 2,
                                                  tai: nil, eightFlowers: true), [4_800, -1_600, -1_600, -1_600])
    }
}
