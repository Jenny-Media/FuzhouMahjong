import Foundation
import XCTest
@testable import FuzhouCore

final class AmericanMahjongMatchTests: XCTestCase {
    func testCompactHandTemplateUsesLinkedSuitsDragonsAndRanks() throws {
        let data = Data("""
        {"edition":"nationalMahJonggLeague","printing":"Original template practice",
         "handTemplates":[{"handID":"Original run template","points":25,"requiresConcealed":false,
           "groups":[
             {"faces":["{suit}{low}","{suit}{low}","{suit}{low}"],"canExpose":true,"allowsJokers":true},
             {"faces":["{suit}{high}","{suit}{high}","{suit}{high}"],"canExpose":true,"allowsJokers":true},
             {"faces":["{dragon}","{dragon}","{dragon}"],"canExpose":true,"allowsJokers":true},
             {"faces":["B6","B6","B6"],"canExpose":true,"allowsJokers":true},
             {"faces":["D9","D9"],"canExpose":false,"allowsJokers":false}
           ],
           "variations":[[{"suit":"D","dragon":"WD"},{"suit":"C","dragon":"RD"}],
                         [{"low":"1","high":"2"},{"low":"3","high":"4"}]]
         }]}
        """.utf8)
        let list = try ListedMahjongHandList.read(data)
        XCTAssertEqual(list.hands.count, 4)
        XCTAssertTrue(list.hands.allSatisfy { $0.handID == "Original run template" })
        let compact = try JSONEncoder().encode(list)
        let savedDefinition = try XCTUnwrap(JSONSerialization.jsonObject(with: compact) as? [String: Any])
        XCTAssertNotNil(savedDefinition["handTemplates"])
        XCTAssertNil(savedDefinition["hands"])
        XCTAssertEqual(list, try ListedMahjongHandList.read(compact))

        let concrete = ListedMahjongHandList(edition: list.edition, printing: list.printing, hands: list.hands)
        let legacy = try JSONEncoder().encode(concrete)
        XCTAssertEqual(list, try JSONDecoder().decode(ListedMahjongHandList.self, from: legacy))

        let suited = [TileKind(.characters, 3), .init(.characters, 4), .init(.dragon, 1), .init(.bamboo, 6)]
        let pair = TileKind(.circles, 9)
        let deck = try openingDeck([.east: suited.flatMap { [$0, $0, $0] } + [pair]], extra: pair)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: list)
        let restored = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match, restored)
        let expandedMatch = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: concrete)
        let legacyMatch = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(expandedMatch))
        XCTAssertEqual(legacyMatch, restored)
        match = restored
        XCTAssertTrue(match.apply(.win, by: .east))
        XCTAssertEqual(match.result?.regional?.wins.first?.importedHandID, "Original run template")
        XCTAssertEqual(match.scores, [300, -100, -100, -100])

        let input = String(decoding: data, as: UTF8.self)
        let invalidCode = input.replacingOccurrences(of: "\"high\":\"4\"", with: "\"high\":\"X\"")
        XCTAssertThrowsError(try ListedMahjongHandList.read(Data(invalidCode.utf8))) { error in
            XCTAssertEqual(error as? ListedMahjongHandList.Invalid, .template(0))
        }
        let suitOptions = Array(repeating: "{\"suit\":\"D\",\"dragon\":\"WD\"}", count: 110).joined(separator: ",")
        let rankOptions = Array(repeating: "{\"low\":\"1\",\"high\":\"2\"}", count: 110).joined(separator: ",")
        let tooMany = input
            .replacingOccurrences(of: "{\"suit\":\"D\",\"dragon\":\"WD\"},{\"suit\":\"C\",\"dragon\":\"RD\"}", with: suitOptions)
            .replacingOccurrences(of: "{\"low\":\"1\",\"high\":\"2\"},{\"low\":\"3\",\"high\":\"4\"}", with: rankOptions)
        XCTAssertThrowsError(try ListedMahjongHandList.read(Data(tooMany.utf8))) { error in
            XCTAssertEqual(error as? ListedMahjongHandList.Invalid, .listSize)
        }
    }

    func testPrivateListValidationAndNaturalPairMatching() throws {
        let list = try sample()
        let joker = AmericanCharleston.joker
        let pair = TileKind(.bamboo, 9)
        let exact = list.hands[0].groups.flatMap(\.faces).compactMap { face -> TileKind? in
            if case .tile(let kind) = face { return kind }
            return nil
        }
        let complete = exact.enumerated().map { Tile(id: $0.offset, kind: $0.element) }
        XCTAssertEqual(ListedMahjongMatcher.best(complete, open: [], list: list, joker: joker)?.hand.handID, "Practice hand A")
        var broken = complete
        let last = try XCTUnwrap(broken.indices.last)
        XCTAssertEqual(broken[last].kind, pair)
        broken[last] = Tile(id: last, kind: joker)
        XCTAssertNil(ListedMahjongMatcher.best(broken, open: [], list: list, joker: joker))
        broken = complete
        broken[0] = Tile(id: 0, kind: joker)
        XCTAssertNotNil(ListedMahjongMatcher.best(broken, open: [], list: list, joker: joker))

        let raw = try JSONEncoder().encode(list)
        XCTAssertEqual(try ListedMahjongHandList.read(raw), list)
        let invalid = try XCTUnwrap(String(data: raw, encoding: .utf8)).replacingOccurrences(of: "B9", with: "B0")
        XCTAssertThrowsError(try ListedMahjongHandList.read(Data(invalid.utf8)))
    }

    func testBlindPassForwardsTilesWithoutChangingRackCounts() {
        let tiles = Array(Tile.fullSet.prefix(6))
        let sent: [Seat: [Tile]] = [.east: Array(tiles.prefix(3)), .west: Array(tiles[3...4]), .north: [tiles[5]]]
        let received = AmericanCharleston.exchanges(sent, stage: .firstLeft)
        XCTAssertEqual(received[.south, default: []], [])
        XCTAssertEqual(received[.east], [tiles[3], tiles[4], tiles[2]])
        XCTAssertEqual(received[.west], [tiles[5], tiles[1]])
        XCTAssertEqual(received[.north], [tiles[0]])
        XCTAssertEqual(Set(received.values.flatMap { $0 }), Set(tiles))
        let courtesy = AmericanCharleston.exchanges(sent, stage: .courtesy)
        XCTAssertEqual(courtesy[.east], Array(tiles[3...4]))
        XCTAssertEqual(courtesy[.west], Array(tiles.prefix(2)))
        XCTAssertEqual(courtesy[.north], [])
    }

    func testActualCharlestonSaveAndEarlyStopKeepBothTeamsCourtesyPass() throws {
        var match = FuzhouMatch(deck: makeDeck(), ruleset: .americanNMJL, handList: try sample())
        XCTAssertEqual(AmericanCharleston.tileSet.count, 152)
        XCTAssertEqual(match.table(for: .east).remaining, 99)
        XCTAssertEqual(match.table(for: .south).handListPrinting, "Private test printing")
        for stage in 1...3 {
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                XCTAssertEqual(table.americanCharlestonStage, stage)
                let ids = Set((table.hand + [table.drawn].compactMap { $0 }).filter { $0.kind == AmericanCharleston.joker }.map(\.id))
                let legal = table.moves.compactMap { move -> [Tile.ID]? in
                    if case .exchangeTiles(let tiles) = move { return tiles }
                    return nil
                }
                XCTAssertFalse(legal.contains { !Set($0).isDisjoint(with: ids) })
                let pass = try XCTUnwrap(legal.first { $0.count == (stage == 3 && seat != .north ? 0 : 3) })
                XCTAssertTrue(match.apply(.exchangeTiles(pass), by: seat))
                if seat == .south {
                    match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
                    XCTAssertFalse(match.legalMoves(for: .south).contains(.exchangeTiles(pass)))
                }
            }
        }
        XCTAssertTrue(match.apply(.americanContinueCharleston, by: .east))
        XCTAssertTrue(match.apply(.pass, by: .west))
        XCTAssertEqual(match.table(for: .east).americanCharlestonStage, 8)
        XCTAssertFalse(match.apply(.americanContinueCharleston, by: .north))
        for seat in Seat.allCases {
            XCTAssertTrue(match.apply(.exchangeTiles([]), by: seat))
        }
        XCTAssertEqual(match.table(for: .east).step, .turn)
        XCTAssertEqual(match.table(for: .east).players.map(\.rackCount), [14, 13, 13, 13])
    }

    func testEastCompletesBothBlindPassesWhenEveryoneNeedsAnUnseenTile() throws {
        continueAfterFailure = false
        var match = FuzhouMatch(deck: makeDeck(), ruleset: .americanNMJL, handList: try sample())
        for stage in [1, 2, 3, 5, 6, 7] {
            let blind = stage == 3 || stage == 7
            let before = Seat.allCases.map { match.table(for: $0) }
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                XCTAssertEqual(table.americanCharlestonStage, stage)
                let count = stage == 3 ? 0 : stage == 7 ? 2 : 3
                let pass = try XCTUnwrap(table.moves.first {
                    if case .exchangeTiles(let ids) = $0 { return ids.count == count }
                    return false
                })
                XCTAssertTrue(match.apply(pass, by: seat))
            }
            guard blind else { continue }

            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertEqual(match.table(for: .east).americanCharlestonStage, stage == 3 ? 9 : 10)
            for seat in Seat.allCases {
                let projected = match.table(for: seat)
                XCTAssertEqual(projected.hand, before[seat.id].hand)
                XCTAssertEqual(projected.drawn, before[seat.id].drawn)
                if seat == .east {
                    XCTAssertFalse(projected.moves.isEmpty)
                    for move in projected.moves {
                        guard case .exchangeTiles(let ids) = move else { return XCTFail("Expected the dealer's pass") }
                        XCTAssertEqual(ids.count, 3)
                    }
                } else {
                    XCTAssertTrue(projected.moves.isEmpty)
                }
            }
            XCTAssertFalse(match.apply(.exchangeTiles([]), by: .east))
            let (seat, pass) = try XCTUnwrap(match.nextComputerMove(excluding: []))
            XCTAssertEqual(seat, .east)
            XCTAssertTrue(match.apply(pass, by: seat))
            XCTAssertEqual(match.table(for: .east).players.map(\.rackCount), [14, 13, 13, 13])
            XCTAssertEqual(match.table(for: .east).americanCharlestonStage, stage == 3 ? 4 : 8)
            if stage == 3 {
                for voter in Seat.allCases { XCTAssertTrue(match.apply(.americanContinueCharleston, by: voter)) }
            }
        }
    }

    func testExposedAmericanGroupDoesNotDrawAndAnOpponentCanRedeemItsJoker() throws {
        let two = TileKind(.circles, 2)
        let joker = AmericanCharleston.joker
        let deck = try openingDeck([.south: [two, joker], .west: [two]], extra: two)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: try sample())
        for stage in 1...3 {
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                let keep = Set((table.hand + [table.drawn].compactMap { $0 }).filter {
                    $0.kind == two || $0.kind == joker
                }.map(\.id))
                let pass = try XCTUnwrap(table.moves.first {
                    guard case .exchangeTiles(let ids) = $0 else { return false }
                    return ids.count == (stage == 3 && seat != .north ? 0 : 3) && keep.isDisjoint(with: ids)
                })
                XCTAssertTrue(match.apply(pass, by: seat))
            }
        }
        XCTAssertTrue(match.apply(.pass, by: .east))
        for seat in Seat.allCases { XCTAssertTrue(match.apply(.exchangeTiles([]), by: seat)) }
        let before = match.table(for: .east).remaining
        let discard = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertEqual(discard.kind, two)
        XCTAssertTrue(match.apply(.discard(discard.id), by: .east))
        let call = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .substitutedMeld(.pung, _, _) = $0 { return true }
            return false
        })
        XCTAssertTrue(match.apply(call, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let table = match.table(for: .south)
        XCTAssertNil(table.drawn)
        XCTAssertEqual(table.remaining, before)
        let meld = try XCTUnwrap(table.players[Seat.south.id].melds.first)
        let claimedJoker = try XCTUnwrap(meld.tiles.first { $0.kind == joker })
        XCTAssertEqual(meld.wildcardRepresentations, [claimedJoker.id: two])
        let outgoing = try XCTUnwrap(table.hand.first { $0.kind != two })
        XCTAssertTrue(match.apply(.discard(outgoing.id), by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }
        let west = match.table(for: .west)
        let natural = try XCTUnwrap(west.hand.first { $0.kind == two })
        let redeem = Move.redeemJoker(claimedJoker.id, using: natural.id)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(redeem, by: .west))
        let redeemed = match.table(for: .west)
        XCTAssertEqual(redeemed.drawn, claimedJoker)
        XCTAssertEqual(redeemed.remaining, west.remaining)
        XCTAssertEqual(redeemed.players[Seat.south.id].melds.first?.tiles.map(\.kind), [two, two, two])
    }

    func testCalledExposureCanChangeUntilDiscardOrJokerExchangeAfterRestore() throws {
        let two = TileKind(.circles, 2)
        let joker = AmericanCharleston.joker
        let pung = try XCTUnwrap(sample().hands.first)
        let kong = ListedMahjongHand(handID: "Original kong hand", points: 25, groups: [
            .init(faces: Array(repeating: .tile(two), count: 4), canExpose: true, allowsJokers: true),
            .init(faces: [.tile(.init(.dragon, 1)), .tile(.init(.dragon, 1))], canExpose: false, allowsJokers: false)
        ] + pung.groups.dropFirst(2), requiresConcealed: false)
        let list = ListedMahjongHandList(edition: .nationalMahJonggLeague, printing: "Original exposure fixture", hands: [pung, kong])
        try list.validate()
        let deck = try openingDeck([.south: [two, two, joker]], extra: two)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: list)
        finishFirstCharleston(in: &match, keeping: [.east: [two], .south: [two, joker]])
        let called = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertTrue(match.apply(.discard(called.id), by: .east))
        let claim = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .substitutedMeld(.pung, _, _) = $0 { return true }
            return false
        })
        XCTAssertTrue(match.apply(claim, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(match.apply(.pass, by: seat))
        }

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        let guestPayload = try JSONEncoder().encode(match.table(for: .south))
        let before = try JSONDecoder().decode(TableState.self, from: guestPayload)
        let exposure = try XCTUnwrap(before.players[Seat.south.id].melds.first)
        XCTAssertEqual(exposure.id, called.id)
        let upgrade = try XCTUnwrap(before.moves.first {
            if case .substitutedMeld(.openKong, _, _) = $0 { return true }
            return false
        })
        var redeemed = match
        let natural = try XCTUnwrap(before.hand.first { $0.kind == two })
        let exposedJoker = try XCTUnwrap(exposure.tiles.first { $0.kind == joker })
        XCTAssertTrue(redeemed.apply(.redeemJoker(exposedJoker.id, using: natural.id), by: .south))
        XCTAssertFalse(redeemed.apply(upgrade, by: .south))

        var discarded = match
        XCTAssertTrue(discarded.apply(.discard(natural.id), by: .south))
        XCTAssertFalse(discarded.apply(upgrade, by: .south))

        XCTAssertTrue(match.apply(upgrade, by: .south))
        let updated = match.table(for: .south)
        let updatedExposure = try XCTUnwrap(updated.players[Seat.south.id].melds.first)
        XCTAssertEqual(updatedExposure.kind, .openKong)
        XCTAssertEqual(updatedExposure.from, .east)
        XCTAssertEqual(updatedExposure.id, called.id)
        XCTAssertEqual(Set(updatedExposure.tiles), Set(exposure.tiles + [natural]))
        XCTAssertEqual(updated.remaining, before.remaining)
        XCTAssertNil(updated.drawn)
        XCTAssertEqual(updated.hand.count, before.hand.count - 1)

        let downgrade = try XCTUnwrap(updated.moves.first {
            if case .meld(.pung, _) = $0 { return true }
            return false
        })
        XCTAssertTrue(match.apply(downgrade, by: .south))
        let naturalPung = match.table(for: .south)
        XCTAssertEqual(naturalPung.players[Seat.south.id].melds.first?.tiles.map(\.kind), [two, two, two])
        XCTAssertEqual(naturalPung.players[Seat.south.id].melds.first?.id, called.id)
        XCTAssertTrue(naturalPung.players[Seat.south.id].melds.first?.tiles.contains(called) == true)
        XCTAssertTrue(naturalPung.hand.contains(exposedJoker))
    }

    func testNaturalExposureLeavesTheOtherPungAvailableForJokersAfterRestore() throws {
        let two = TileKind(.circles, 2)
        let three = TileKind(.bamboo, 3)
        let red = TileKind(.dragon, 1)
        let eye = TileKind(.characters, 8)
        let joker = AmericanCharleston.joker
        let list = try ListedMahjongHandList.read(Data("""
        {"edition":"nationalMahJonggLeague","printing":"Original exposure test","hands":[
          {"handID":"Two compatible pungs","points":25,"requiresConcealed":false,"groups":[
            {"faces":["D2","D2","D2"],"canExpose":true,"allowsJokers":true},
            {"faces":["D2","D2","D2"],"canExpose":true,"allowsJokers":false},
            {"faces":["B3","B3","B3"],"canExpose":true,"allowsJokers":true},
            {"faces":["RD","RD","RD"],"canExpose":true,"allowsJokers":true},
            {"faces":["C8","C8"],"canExpose":false,"allowsJokers":false}
          ]}
        ]}
        """.utf8))
        let targets = Set([two, three, red, eye, joker])
        let deck = try openingDeck([.south: [two, two, two, joker, joker, three, three, three, eye],
                                    .west: [red, red, red, eye]], extra: two)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: list)
        for stage in 1...3 {
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                let sent = table.hand.filter { stage == 3 && seat == .west ? $0.kind == red : !targets.contains($0.kind) }
                XCTAssertEqual(sent.prefix(3).count, 3)
                XCTAssertTrue(match.apply(.exchangeTiles(sent.prefix(3).map(\.id).sorted()), by: seat))
            }
        }
        XCTAssertTrue(match.apply(.pass, by: .east))
        for seat in Seat.allCases { XCTAssertTrue(match.apply(.exchangeTiles([]), by: seat)) }

        let opening = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertEqual(opening.kind, two)
        XCTAssertTrue(match.apply(.discard(opening.id), by: .east))
        let pung = try XCTUnwrap(match.legalMoves(for: .south).first { if case .meld(.pung, _) = $0 { true } else { false } })
        XCTAssertTrue(match.apply(pung, by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        let south = match.table(for: .south)
        XCTAssertEqual(south.players[Seat.south.id].melds.first?.tiles.map(\.kind), [two, two, two])
        let extra = try XCTUnwrap(south.hand.first { !targets.contains($0.kind) })
        XCTAssertTrue(match.apply(.discard(extra.id), by: .south))
        for seat in Seat.allCases where match.legalMoves(for: seat).contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        let finish = try XCTUnwrap(match.table(for: .west).hand.first { $0.kind == eye })
        XCTAssertTrue(match.apply(.discard(finish.id), by: .west))

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertTrue(match.apply(.win, by: .south))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.importedHandID, list.hands[0].handID)
        XCTAssertEqual(win.total, 25)
        let substituted = try XCTUnwrap(win.groups.first { $0.wildcardRepresentations?.count == 2 })
        XCTAssertEqual(Set(try XCTUnwrap(substituted.wildcardRepresentations).values), [two])
    }

    func testComputerKeepsATileNeededForAListedPair() throws {
        let pair = TileKind(.bamboo, 9)
        let extras = (1...6).flatMap { rank in Array(repeating: TileKind(.characters, rank), count: 2) }
        let deck = try openingDeck([.east: [pair] + extras], extra: TileKind(.characters, 7))
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: try sample())
        let otherSeats: Set<Seat> = [.south, .west, .north]
        let needed = try XCTUnwrap(match.table(for: .east).hand.first { $0.kind == pair })
        let initial = try XCTUnwrap(match.nextComputerMove(excluding: otherSeats))
        guard case .exchangeTiles(let sent) = initial.1 else { return XCTFail("Expected a Charleston pass") }
        XCTAssertEqual(initial.0, .east)
        XCTAssertEqual(sent.count, 3)
        XCTAssertFalse(sent.contains(needed.id))

        finishFirstCharleston(in: &match, keeping: [.east: [pair]])
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        let play = try XCTUnwrap(match.nextComputerMove(excluding: otherSeats))
        guard case .discard(let id) = play.1 else { return XCTFail("Expected a discard") }
        XCTAssertEqual(play.0, .east)
        XCTAssertNotEqual(id, needed.id)
    }

    func testComputerCallsANonHonorPungThatAdvancesItsListedHand() throws {
        let two = TileKind(.circles, 2)
        let three = TileKind(.bamboo, 3)
        let nine = TileKind(.bamboo, 9)
        let rack = [two, two, three, three, nine, nine]
        let deck = try openingDeck([.south: rack], extra: two)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: try sample())
        finishFirstCharleston(in: &match, keeping: [.east: [two], .south: Set(rack)])

        let draw = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertEqual(draw.kind, two)
        XCTAssertTrue(match.apply(.discard(draw.id), by: .east))
        let called = try XCTUnwrap(match.nextComputerMove(excluding: [.east, .west, .north]))
        XCTAssertEqual(called.0, .south)
        guard case .meld(.pung, _) = called.1 else { return XCTFail("Expected the computer to call the listed pung") }
        XCTAssertTrue(match.apply(called.1, by: called.0))
    }

    func testAListedOpeningWinEndsTheHandWithoutAnExchange() throws {
        let list = try sample()
        let shapes = list.hands[0].groups.flatMap(\.faces).compactMap { face -> TileKind? in
            if case .tile(let kind) = face { return kind }
            return nil
        }
        let extra = try XCTUnwrap(shapes.last)
        let deck = try openingDeck([.east: Array(shapes.dropLast())], extra: extra)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: list)
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.importedHandID, "Practice hand A")
        XCTAssertEqual(win.total, 50)
        XCTAssertEqual(match.table(for: .east).players.map(\.score), [300, -100, -100, -100])
    }

    func testEastCanWinAfterTheFirstCharlestonBeforeTheOptionalPasses() throws {
        let twoDot = TileKind(.circles, 2)
        let threeBamboo = TileKind(.bamboo, 3)
        let redDragon = TileKind(.dragon, 1)
        let eightCharacter = TileKind(.characters, 8)
        let nineBamboo = TileKind(.bamboo, 9)
        let targets = Set([twoDot, threeBamboo, redDragon, eightCharacter, nineBamboo])
        let east = [threeBamboo, redDragon, eightCharacter].flatMap { [$0, $0, $0] } + [nineBamboo]
        let deck = try openingDeck([.east: east, .south: [twoDot, twoDot, twoDot]], extra: nineBamboo)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: try sample())

        for stage in 1...3 {
            XCTAssertFalse(match.legalMoves(for: .east).contains(.win))
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                XCTAssertEqual(table.americanCharlestonStage, stage)
                let passing = table.hand.filter { tile in
                    stage == 3 && seat == .south ? tile.kind == twoDot : !targets.contains(tile.kind)
                }
                XCTAssertEqual(passing.prefix(3).count, 3)
                XCTAssertTrue(match.apply(.exchangeTiles(passing.prefix(3).map(\.id).sorted()), by: seat))
            }
        }

        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        XCTAssertEqual(match.table(for: .east).americanCharlestonStage, 4)
        XCTAssertTrue(match.legalMoves(for: .east).contains(.win))
        XCTAssertFalse(match.legalMoves(for: .south).contains(.win))
        var courtesy = match
        XCTAssertTrue(courtesy.apply(.pass, by: .south))
        XCTAssertEqual(courtesy.table(for: .east).americanCharlestonStage, 8)

        for var table in [match, courtesy] {
            XCTAssertTrue(table.apply(.win, by: .east))
            XCTAssertEqual(table.result?.regional?.wins.first?.importedHandID, "Practice hand A")
            XCTAssertEqual(table.table(for: .east).players.map(\.score), [300, -100, -100, -100])
        }
    }

    func testSinglesAndPairsDoNotReceiveTheJokerlessBonus() throws {
        let faces = (1...7).map { TileKind(.bamboo, $0) }
        let pairs = faces.map { ListedMahjongHand.Group(faces: [.tile($0), .tile($0)],
                                                        canExpose: false, allowsJokers: false) }
        let hand = ListedMahjongHand(handID: "Original pairs test", points: 25, groups: pairs, requiresConcealed: true)
        let list = ListedMahjongHandList(edition: .nationalMahJonggLeague, printing: "Pairs fixture", hands: [hand])
        let tiles = faces.flatMap { [$0, $0] }
        let draw = try XCTUnwrap(tiles.last)
        let deck = try openingDeck([.east: Array(tiles.dropLast())], extra: draw)
        var match = FuzhouMatch(deck: deck, ruleset: .americanNMJL, handList: list)
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.total, 25)
        XCTAssertFalse(win.lines.contains { $0.pattern == .americanJokerless })
        XCTAssertEqual(match.table(for: .east).players.map(\.score), [150, -50, -50, -50])
    }

    func testListedSearchReservesNaturalFlowersAndCountsOnlyRackJokers() throws {
        let joker = AmericanCharleston.joker
        let flower = TileKind(.flower, 1)
        let season = TileKind(.season, 1)
        let two = TileKind(.circles, 2)
        let groups: [ListedMahjongHand.Group] = [
            .init(faces: [.anyFlower, .anyFlower, .anyFlower], canExpose: true, allowsJokers: true),
            .init(faces: Array(repeating: .tile(two), count: 3), canExpose: true, allowsJokers: true),
            .init(faces: Array(repeating: .tile(.init(.bamboo, 3)), count: 3), canExpose: true, allowsJokers: true),
            .init(faces: Array(repeating: .tile(.init(.dragon, 3)), count: 3), canExpose: true, allowsJokers: true),
            .init(faces: [.anyFlower, .anyFlower], canExpose: false, allowsJokers: false)
        ]
        let hand = ListedMahjongHand(handID: "Original flower pair", points: 25, groups: groups, requiresConcealed: false)
        let list = ListedMahjongHandList(edition: .nationalMahJonggLeague, printing: "Original search fixture", hands: [hand])
        try list.validate()
        let open = [ListedMahjongMatcher.OpenGroup(tiles: [Tile(id: 20, kind: .init(.flower, 2)),
            Tile(id: 21, kind: .init(.season, 2)), Tile(id: 22, kind: joker)], representations: [22: flower])]
        let kinds = [flower, season, two, two, joker] + Array(repeating: TileKind(.bamboo, 3), count: 3)
            + Array(repeating: TileKind(.dragon, 3), count: 3)
        var rack = kinds.enumerated().map { Tile(id: $0.offset, kind: $0.element) }
        let win = try XCTUnwrap(ListedMahjongMatcher.best(rack, open: open, list: list, joker: joker))
        XCTAssertEqual(win.groups.last?.map(\.kind), [flower, season])
        let complete = try XCTUnwrap(ListedMahjongMatcher.nearestHand(rack, open: open, list: list, joker: joker))
        XCTAssertEqual(complete.progress.kept, Set(rack.map(\.id)))
        XCTAssertEqual(complete.progress.missing, 0)

        rack[1] = Tile(id: rack[1].id, kind: joker)
        XCTAssertNil(ListedMahjongMatcher.best(rack, open: open, list: list, joker: joker))
        let incomplete = try XCTUnwrap(ListedMahjongMatcher.nearestHand(rack, open: open, list: list, joker: joker))
        XCTAssertEqual(incomplete.progress.missing, 1)
        XCTAssertEqual(incomplete.progress.missingNaturals, 1)
    }

    func testAmericanPayoutUsesListedPointsAndTurnSource() {
        XCTAssertEqual(AmericanMahjongSettlement.transfers(points: 25, winner: .south, source: .east, jokerlessBonus: false),
                       [-50, 100, -25, -25])
        XCTAssertEqual(AmericanMahjongSettlement.transfers(points: 25, winner: .south, source: nil, jokerlessBonus: true),
                       [-100, 300, -100, -100])
    }

    func testPrivateListRoundTripAndNetworkProjectionDoNotExposeCatalog() throws {
        let guest = UUID()
        var room = NearbyMatch(hostName: "Host", ruleset: .americanNMJL)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertFalse(room.start())

        room = NearbyMatch(hostName: "Host", ruleset: .americanNMJL, handList: try sample())
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        XCTAssertEqual(room.update(for: .south).handListPrinting, "Private test printing")
        XCTAssertTrue(room.start())
        let before = try XCTUnwrap(room.update(for: .south).table)
        room.disconnect(.south)
        XCTAssertEqual(room.join(key: guest, name: "Guest"), .south)
        let after = try XCTUnwrap(room.update(for: .south).table)
        XCTAssertEqual(after, before)
        let packet = String(decoding: try JSONEncoder().encode(room.update(for: .south)), as: UTF8.self)
        XCTAssertFalse(packet.contains("Practice hand A"))
    }

    private func finishFirstCharleston(in match: inout FuzhouMatch, keeping: [Seat: Set<TileKind>]) {
        for stage in 1...3 {
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                let kept = keeping[seat, default: []]
                let pass = table.hand.filter { !kept.contains($0.kind) && $0.kind != AmericanCharleston.joker }
                    .prefix(stage == 3 && seat != .north ? 0 : 3).map(\.id).sorted()
                XCTAssertTrue(match.apply(.exchangeTiles(pass), by: seat))
            }
        }
        XCTAssertTrue(match.apply(.pass, by: .west))
        for seat in Seat.allCases { XCTAssertTrue(match.apply(.exchangeTiles([]), by: seat)) }
    }

    private func openingDeck(_ opening: [Seat: [TileKind]], extra: TileKind) throws -> [Tile] {
        var pool = AmericanCharleston.tileSet
        func take(_ face: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == face })
            return pool.remove(at: index)
        }
        let draw = try take(extra)
        var racks = try Seat.allCases.map { try opening[$0, default: []].map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { $0.kind.suit == .wind || $0.kind.suit == .dragon
                    || $0.kind.suit == .characters })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return pool + [draw] + dealt.reversed()
    }

    private func makeDeck() -> [Tile] { AmericanCharleston.tileSet }

    private func sample() throws -> ListedMahjongHandList {
        let raw = """
        {"edition":"nationalMahJonggLeague","printing":"Private test printing","hands":[
          {"handID":"Practice hand A","points":25,"requiresConcealed":false,"groups":[
            {"faces":["D2","D2","D2"],"canExpose":true,"allowsJokers":true},
            {"faces":["B3","B3","B3"],"canExpose":true,"allowsJokers":true},
            {"faces":["RD","RD","RD"],"canExpose":true,"allowsJokers":true},
            {"faces":["C8","C8","C8"],"canExpose":true,"allowsJokers":true},
            {"faces":["B9","B9"],"canExpose":false,"allowsJokers":false}
          ]}
        ]}
        """
        return try ListedMahjongHandList.read(Data(raw.utf8))
    }
}
