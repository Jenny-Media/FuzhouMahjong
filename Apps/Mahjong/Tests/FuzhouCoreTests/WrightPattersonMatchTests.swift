import Foundation
import XCTest
@testable import FuzhouCore

final class WrightPattersonMatchTests: XCTestCase {
    func testSourceFileRequiresSpecificPointTableAndRejectsJokers() throws {
        let list = try source()
        XCTAssertEqual(list.printing, "Original Wright-Patterson test")
        XCTAssertEqual(list.edition, .wrightPatterson)
        let data = try JSONEncoder().encode(list)
        XCTAssertEqual(try ListedMahjongHandList.read(data), list)

        var invalid = list
        invalid.wrightPattersonPoints = nil
        let bad = try JSONEncoder().encode(invalid)
        XCTAssertThrowsError(try ListedMahjongHandList.read(bad))
        let handsWithJoker = """
        {"edition":"wrightPatterson","printing":"Bad","hands":[
          {"handID":"Sample","points":0,"requiresConcealed":false,"groups":[
             {"faces":["D2","D2","D2"],"canExpose":true,"allowsJokers":true}
          ]}
        ]}
        """
        XCTAssertThrowsError(try ListedMahjongHandList.read(Data(handsWithJoker.utf8)))
    }

    func testImportedNamedDoublesApplyToExposedAndConcealedWins() throws {
        let sixDots = TileKind(.circles, 6)
        let white = TileKind(.dragon, 3)
        let eye = TileKind(.circles, 8)
        let chows = [[1, 2, 3].map { TileKind(.characters, $0) }, [3, 4, 5].map { TileKind(.bamboo, $0) }]
        let faces = chows + [[sixDots, sixDots, sixDots], [white, white, white], [eye, eye]]
        let groups = faces.enumerated().map { index, tiles in
            ListedMahjongHand.Group(faces: tiles.map(ListedMahjongHand.Face.tile), canExpose: index == 2, allowsJokers: false)
        }
        let hand = ListedMahjongHand(handID: "Original named doubles example", points: 0,
                                     groups: groups, requiresConcealed: false)
        let encoder = JSONEncoder()
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(source())) as? [String: Any])
        var row = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(hand)) as? [String: Any])
        row["wrightPattersonDoubles"] = ["exposed": 1, "concealed": 2]
        file["hands"] = [row]
        let list = try ListedMahjongHandList.read(JSONSerialization.data(withJSONObject: file))
        let points = try XCTUnwrap(list.wrightPattersonPoints)
        XCTAssertEqual(try ListedMahjongHandList.read(encoder.encode(list)), list)

        var inconsistent = row
        inconsistent["wrightPattersonDoubles"] = ["exposed": 1, "concealed": 3]
        file["hands"] = [row, inconsistent]
        XCTAssertThrowsError(try ListedMahjongHandList.read(JSONSerialization.data(withJSONObject: file))) { error in
            XCTAssertEqual(error as? ListedMahjongHandList.Invalid, .conflictingPoints(hand.handID))
        }
        row["wrightPattersonDoubles"] = ["exposed": -1, "concealed": 2]
        file["hands"] = [row]
        XCTAssertThrowsError(try ListedMahjongHandList.read(JSONSerialization.data(withJSONObject: file)))

        let concealed = Array(faces.flatMap { $0 }.dropLast())
        let deck = try openingDeck([.east: concealed], extra: eye)
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: list)
        match = try JSONDecoder().decode(FuzhouMatch.self, from: encoder.encode(match))
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.lines, [.init(.wrightBase, 34), .init(.wrightDoubles, 3)])
        XCTAssertEqual(win.total, 272)

        let open = (0..<3).map { Tile(id: $0, kind: sixDots) }
        let shown = Meld(kind: .pung, tiles: open, from: .south)
        let rack = faces.flatMap { $0 }.filter { $0 != sixDots }.enumerated().map { Tile(id: $0.offset + 3, kind: $0.element) }
        let winningTile = try XCTUnwrap(rack.last)
        let matched = try XCTUnwrap(ListedMahjongMatcher.best(rack, open: [.init(tiles: open, representations: [:])],
                                                              list: list, joker: nil))
        let context = RegionalWinContext(winningTile: winningTile.kind, source: nil, seatWind: .east, prevailingWind: .east)
        let value = WrightPattersonScoring.winningValue(matched, melds: [shown], flowers: [], points: points,
                                                        tile: winningTile, context: context)
        XCTAssertEqual(value.base, 32)
        XCTAssertEqual(value.doubles, 2)
        XCTAssertEqual(value.total, 128)
    }

    func testCompactWrightPattersonTemplateAndConcreteHandsShareTheSamePointTable() throws {
        let encoder = JSONEncoder()
        var file = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(source())) as? [String: Any])
        let templates = Data("""
        [{"handID":"Original mixed chows template","points":0,"requiresConcealed":false,
          "wrightPattersonDoubles":{"exposed":1,"concealed":2},
          "groups":[
            {"faces":["{a}1","{a}2","{a}3"],"canExpose":true,"allowsJokers":false},
            {"faces":["{b}3","{b}4","{b}5"],"canExpose":true,"allowsJokers":false},
            {"faces":["D6","D6","D6"],"canExpose":true,"allowsJokers":false},
            {"faces":["WD","WD","WD"],"canExpose":true,"allowsJokers":false},
            {"faces":["D8","D8"],"canExpose":false,"allowsJokers":false}
          ],
          "variations":[[{"a":"B","b":"C"},{"a":"C","b":"B"}]]}]
        """.utf8)
        file["handTemplates"] = try JSONSerialization.jsonObject(with: templates)
        let list = try ListedMahjongHandList.read(JSONSerialization.data(withJSONObject: file))
        XCTAssertEqual(list.hands.count, 3)
        let compact = try encoder.encode(list)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: compact) as? [String: Any])
        XCTAssertEqual((encoded["hands"] as? [Any])?.count, 1)
        XCTAssertEqual((encoded["handTemplates"] as? [Any])?.count, 1)
        XCTAssertEqual(list, try ListedMahjongHandList.read(compact))

        let faces = (1...3).map { TileKind(.characters, $0) } + (3...5).map { TileKind(.bamboo, $0) }
            + Array(repeating: TileKind(.circles, 6), count: 3) + Array(repeating: TileKind(.dragon, 3), count: 3)
        let pair = TileKind(.circles, 8)
        let deck = try openingDeck([.east: faces + [pair]], extra: pair)
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: list)
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.importedHandID, "Original mixed chows template")
        XCTAssertEqual(win.total, 272)
    }

    func testSingleCharlestonAndReserveWithNoJokersSurviveSave() throws {
        let list = try source()
        let flowers = [TileKind(.flower, 1), TileKind(.season, 2)]
        let deck = try openingDeck([.east: flowers], extra: TileKind(.circles, 8))
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: list)
        let initial = match.table(for: .east)
        XCTAssertEqual(FuzhouRuleset.wrightPatterson.tileSet.count, 144)
        XCTAssertEqual(initial.players[0].exposedFlowers?.map(\.kind), flowers)
        XCTAssertEqual(initial.remaining, 77)
        XCTAssertEqual(initial.hand.count, 13)
        for stage in 1...3 {
            for seat in Seat.allCases {
                let table = match.table(for: seat)
                XCTAssertEqual(table.americanCharlestonStage, stage)
                XCTAssertFalse(table.hand.contains { $0.kind == AmericanCharleston.joker })
                let pass = try XCTUnwrap(table.moves.first {
                    if case .exchangeTiles = $0 { return true }
                    return false
                })
                XCTAssertTrue(match.apply(pass, by: seat))
            }
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        }
        XCTAssertEqual(match.table(for: .east).step, .turn)
        XCTAssertNil(match.table(for: .east).americanCharlestonStage)
        XCTAssertEqual(match.table(for: .east).handListPrinting, list.printing)
    }

    func testConcealedHandCannotWinFromADiscard() throws {
        let list = try source()
        let faces = [TileKind(.circles, 3), .init(.bamboo, 4), .init(.characters, 5), .init(.circles, 6)]
        let eye = TileKind(.bamboo, 7)
        let tiles = (faces.flatMap { Array(repeating: $0, count: 3) } + [eye, eye]).enumerated()
            .map { Tile(id: $0.offset, kind: $0.element) }
        XCTAssertNil(ListedMahjongMatcher.best(tiles, open: [], list: list, joker: nil, selfDraw: false))
        XCTAssertNotNil(ListedMahjongMatcher.best(tiles, open: [], list: list, joker: nil, selfDraw: true))
        let table = try XCTUnwrap(list.wrightPattersonPoints)
        let sets = faces.map { WrightPattersonScoring.Set(face: $0, count: 3, concealed: true) }
            + [.init(face: eye, count: 2, concealed: true)]
        let score = table.handValue(sets: sets, flowers: [], wind: .south, prevailing: .east,
                                    win: true, selfDraw: true, namedLimit: nil)
        XCTAssertEqual(score.base, 38)
        XCTAssertEqual(score.doubles, 1)
        XCTAssertEqual(score.total, 76)
    }

    func testListedHandPaysAndOtherPlayersSettleAllHandValues() throws {
        let list = try source()
        let faces = [TileKind(.circles, 3), .init(.bamboo, 4), .init(.characters, 5), .init(.circles, 6)]
        let eye = TileKind(.bamboo, 7)
        let waiting = faces.flatMap { Array(repeating: $0, count: 3) } + [eye]
        let deck = try openingDeck([.east: waiting], extra: eye)
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: list)
        XCTAssertTrue(match.legalMoves(for: .east).contains(.win))
        XCTAssertTrue(match.apply(.win, by: .east))
        let result = try XCTUnwrap(match.result?.regional)
        XCTAssertEqual(result.wins.first?.total, 500)
        XCTAssertEqual(result.handValues?[.east], 500)
        XCTAssertEqual(result.handValues?.keys.count, 4)
        let scores = match.table(for: .south).players.map(\.score)
        XCTAssertEqual(scores[0], 3_000)
        XCTAssertEqual(scores.reduce(0, +), 0)
    }

    func testChoosesTheHigherScoringInterpretationOfTheSameRack() throws {
        let chow = (1...3).map { TileKind(.characters, $0) }
        let dot = TileKind(.circles, 5)
        let eye = TileKind(.bamboo, 7)
        func group(_ faces: [TileKind]) -> ListedMahjongHand.Group {
            .init(faces: faces.map(ListedMahjongHand.Face.tile), canExpose: false, allowsJokers: false)
        }
        let shared = [group([dot, dot, dot]), group([eye, eye])]
        let lower = ListedMahjongHand(handID: "Original chows test", points: 0,
                                      groups: Array(repeating: group(chow), count: 3) + shared,
                                      requiresConcealed: true, declaredLimit: 35)
        let higher = ListedMahjongHand(handID: "Original pungs test", points: 0,
                                       groups: chow.map { group([$0, $0, $0]) } + shared, requiresConcealed: true)
        let points = try XCTUnwrap(source().wrightPattersonPoints)
        let list = ListedMahjongHandList(edition: .wrightPatterson, printing: "Interpretation fixture",
                                        hands: [lower, higher], wrightPattersonPoints: points)
        let waiting = chow.flatMap { [$0, $0, $0] } + [dot, dot, dot, eye]
        let deck = try openingDeck([.east: waiting], extra: eye)
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: list)
        XCTAssertTrue(match.apply(.win, by: .east))
        let win = try XCTUnwrap(match.result?.regional?.wins.first)
        XCTAssertEqual(win.importedHandID, higher.handID)
        XCTAssertEqual(win.total, 84)
    }

    func testDiscardWinScoresAndRevealsTheBestGroupForTheWinningTileAfterRestore() throws {
        let twoDot = TileKind(.circles, 2)
        let chow = (2...4).map { TileKind(.circles, $0) }
        let red = TileKind(.dragon, 1)
        let nineBamboo = TileKind(.bamboo, 9)
        let eye = TileKind(.characters, 8)
        let arrangement = [chow, [twoDot, twoDot, twoDot], [red, red, red],
                           [nineBamboo, nineBamboo, nineBamboo], [eye, eye]]
        let hand = ListedMahjongHand(handID: "Original discard assignment", points: 0,
            groups: arrangement.map { .init(faces: $0.map(ListedMahjongHand.Face.tile), canExpose: false, allowsJokers: false) },
            requiresConcealed: false)
        let list = ListedMahjongHandList(edition: .wrightPatterson, printing: "Original assignment fixture",
                                        hands: [hand], wrightPattersonPoints: try source().wrightPattersonPoints)
        let imported = try ListedMahjongHandList.read(JSONEncoder().encode(list))
        let targets = Set(arrangement.flatMap { $0 })

        for (winningFace, total) in [(twoDot, 80), (nineBamboo, 72)] {
            var waiting = arrangement.flatMap { $0 }.filter { $0 != red }
            waiting.remove(at: try XCTUnwrap(waiting.lastIndex(of: winningFace)))
            let deck = try openingDeck([.south: waiting, .west: [red, red, red]], extra: winningFace)
            var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: imported)
            for stage in 1...3 {
                for seat in Seat.allCases {
                    let table = match.table(for: seat)
                    let sent = table.hand.filter { stage == 3 && seat == .west ? $0.kind == red : !targets.contains($0.kind) }
                    XCTAssertEqual(sent.prefix(3).count, 3)
                    XCTAssertTrue(match.apply(.exchangeTiles(sent.prefix(3).map(\.id).sorted()), by: seat))
                }
            }
            let discard = try XCTUnwrap(match.table(for: .east).drawn)
            XCTAssertEqual(discard.kind, winningFace)
            XCTAssertTrue(match.apply(.discard(discard.id), by: .east))
            let previous = match.table(for: .south)
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertEqual(match.table(for: .south), previous)
            XCTAssertTrue(match.apply(.win, by: .south))

            let win = try XCTUnwrap(match.result?.regional?.wins.first)
            XCTAssertEqual(win.source, .east)
            XCTAssertEqual(win.total, total)
            let completed = try XCTUnwrap(win.groups.first { $0.tiles.contains(win.winningTile) })
            if winningFace == twoDot {
                XCTAssertEqual(completed.kind, .sequence)
            } else {
                XCTAssertEqual(completed.kind, .triplet)
            }
        }
    }

    func testOnlyAnImportedReplacementKongCanBeDeclaredAndWinAfterRestore() throws {
        let twoDot = TileKind(.circles, 2)
        let threeBamboo = TileKind(.bamboo, 3)
        let sevenBamboo = TileKind(.bamboo, 7)
        let red = TileKind(.dragon, 1)
        let eye = TileKind(.characters, 8)
        let otherPair = TileKind(.characters, 9)
        let opening = Array(repeating: twoDot, count: 4) + [threeBamboo, sevenBamboo].flatMap { [$0, $0, $0] }
        let deck = try openingDeck([.east: opening, .south: [red, red, red]], extra: eye, replacement: eye)
        let targets = Set([twoDot, threeBamboo, sevenBamboo, red, eye])
        for replacement in [false, true] {
            let kong = ListedMahjongHand.Group(faces: Array(repeating: .tile(twoDot), count: 4),
                canExpose: !replacement, allowsJokers: false, replacementKong: replacement)
            let requirements = replacement ? [threeBamboo, red, sevenBamboo] : [threeBamboo, red]
            let pungs = requirements.map { face in
                ListedMahjongHand.Group(faces: Array(repeating: .tile(face), count: 3), canExpose: false, allowsJokers: false)
            }
            let pairs = (replacement ? [eye] : [eye, otherPair]).map { face in
                ListedMahjongHand.Group(faces: [.tile(face), .tile(face)], canExpose: false, allowsJokers: false)
            }
            let hand = ListedMahjongHand(handID: "Original kong test", points: 0, groups: [kong] + pungs + pairs,
                                         requiresConcealed: replacement)
            let list = ListedMahjongHandList(edition: .wrightPatterson, printing: "Original kong fixture",
                                            hands: [hand], wrightPattersonPoints: try source().wrightPattersonPoints)
            let imported = try ListedMahjongHandList.read(JSONEncoder().encode(list))
            var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: imported)
            for stage in 1...3 {
                for seat in Seat.allCases {
                    let table = match.table(for: seat)
                    let sent = table.hand.filter { stage == 3 && seat == .south ? $0.kind == red : !targets.contains($0.kind) }
                    XCTAssertEqual(sent.prefix(3).count, 3)
                    XCTAssertTrue(match.apply(.exchangeTiles(sent.prefix(3).map(\.id).sorted()), by: seat))
                }
            }
            let opening = match.table(for: .east)
            let ids = opening.hand.filter { $0.kind == twoDot }.map(\.id).sorted()
            XCTAssertEqual(ids.count, 4)
            let declare = Move.meld(.concealedKong, ids)
            XCTAssertEqual(opening.moves.contains(declare), replacement)
            XCTAssertEqual(match.apply(declare, by: .east), replacement)
            guard replacement else { continue }
            let afterKong = match.table(for: .east)
            XCTAssertEqual(afterKong.remaining, opening.remaining)
            XCTAssertEqual(afterKong.players[Seat.east.id].melds.first?.kind, .concealedKong)
            XCTAssertEqual(afterKong.drawn?.kind, eye)
            match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
            XCTAssertEqual(match.table(for: .east), afterKong)
            XCTAssertTrue(match.apply(.win, by: .east))
            XCTAssertEqual(match.result?.regional?.wins.first?.importedHandID, hand.handID)
            XCTAssertEqual(match.result?.regional?.wins.first?.total, 216)
        }
    }

    func testComputerKeepsATileNeededByAnImportedPairAfterRestore() throws {
        let eye = TileKind(.bamboo, 9)
        let extras = (1...6).flatMap { rank in Array(repeating: TileKind(.characters, rank), count: 2) }
        let deck = try openingDeck([.east: [eye] + extras], extra: TileKind(.characters, 7))
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: try computerHandList())
        let otherSeats: Set<Seat> = [.south, .west, .north]
        let needed = try XCTUnwrap(match.table(for: .east).hand.first { $0.kind == eye })
        let initial = try XCTUnwrap(match.nextComputerMove(excluding: otherSeats))
        guard case .exchangeTiles(let sent) = initial.1 else { return XCTFail("Expected a Charleston pass") }
        XCTAssertEqual(initial.0, .east)
        XCTAssertEqual(sent.count, 3)
        XCTAssertFalse(sent.contains(needed.id))

        finishCharleston(in: &match, keeping: [.east: [eye]])
        match = try JSONDecoder().decode(FuzhouMatch.self, from: JSONEncoder().encode(match))
        let play = try XCTUnwrap(match.nextComputerMove(excluding: otherSeats))
        guard case .discard(let id) = play.1 else { return XCTFail("Expected a discard") }
        XCTAssertEqual(play.0, .east)
        XCTAssertNotEqual(id, needed.id)
    }

    func testComputerCallsAChowThatAdvancesAnImportedHand() throws {
        let chow = (2...4).map { TileKind(.circles, $0) }
        let three = TileKind(.bamboo, 3)
        let eye = TileKind(.bamboo, 9)
        let red = TileKind(.dragon, 1)
        let rack = [chow[0], chow[1], three, three, eye, eye, red]
        let deck = try openingDeck([.south: rack], extra: chow[2])
        var match = FuzhouMatch(deck: deck, ruleset: .wrightPatterson, handList: try computerHandList())
        finishCharleston(in: &match, keeping: [.south: Set(rack)])

        let draw = try XCTUnwrap(match.table(for: .east).drawn)
        XCTAssertEqual(draw.kind, chow[2])
        XCTAssertTrue(match.apply(.discard(draw.id), by: .east))
        let chosen = try XCTUnwrap(match.nextComputerMove(excluding: [.east, .west, .north]))
        XCTAssertEqual(chosen.0, .south)
        guard case .meld(.chow, _) = chosen.1 else { return XCTFail("Expected the computer to call the listed chow") }
        XCTAssertTrue(match.apply(chosen.1, by: chosen.0))
    }

    func testNearbyRequiresSourceAndRetainsThePrinting() throws {
        let list = try source()
        let guest = UUID()
        var match = NearbyMatch(hostName: "Host", ruleset: .wrightPatterson, handList: list)
        XCTAssertEqual(match.join(key: guest, name: "Guest"), .south)
        XCTAssertTrue(match.start())
        let before = match.update(for: .south)
        XCTAssertEqual(before.handListPrinting, list.printing)
        match.disconnect(.south)
        XCTAssertEqual(match.join(key: guest, name: "Guest"), .south)
        XCTAssertEqual(match.update(for: .south).table?.hand, before.table?.hand)
    }

    private func finishCharleston(in match: inout FuzhouMatch, keeping: [Seat: Set<TileKind>]) {
        for stage in 1...3 {
            for seat in Seat.allCases {
                let allowed = match.table(for: seat).hand.filter { !keeping[seat, default: []].contains($0.kind) }
                let pass = Move.exchangeTiles(allowed.prefix(stage == 3 ? 0 : 3).map(\.id).sorted())
                XCTAssertTrue(match.apply(pass, by: seat))
            }
        }
    }

    private func computerHandList() throws -> ListedMahjongHandList {
        let chow = (2...4).map { TileKind(.circles, $0) }
        let pungs = [TileKind(.bamboo, 3), TileKind(.dragon, 1), TileKind(.characters, 8)]
        let eye = TileKind(.bamboo, 9)
        let groups = ([chow] + pungs.map { [$0, $0, $0] } + [[eye, eye]]).map { group in
            ListedMahjongHand.Group(faces: group.map(ListedMahjongHand.Face.tile), canExpose: group.count == 3, allowsJokers: false)
        }
        let hand = ListedMahjongHand(handID: "Original computer practice", points: 0, groups: groups, requiresConcealed: false)
        let list = ListedMahjongHandList(edition: .wrightPatterson, printing: "Original computer fixture",
                                        hands: [hand], wrightPattersonPoints: try source().wrightPattersonPoints)
        return try ListedMahjongHandList.read(JSONEncoder().encode(list))
    }

    private func openingDeck(_ opening: [Seat: [TileKind]], extra: TileKind, replacement: TileKind? = nil) throws -> [Tile] {
        var pool = Tile.fullSet
        func take(_ face: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == face })
            return pool.remove(at: index)
        }
        let first = try take(extra)
        let reserve = try replacement.map(take)
        var racks = try Seat.allCases.map { try opening[$0, default: []].map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return [reserve].compactMap { $0 } + pool + [first] + dealt.reversed()
    }

    private func source() throws -> ListedMahjongHandList {
        // Original test inputs, not the publisher's hand list or scoring table.
        try ListedMahjongHandList.read(Data("""
        {
          "edition":"wrightPatterson",
          "printing":"Original Wright-Patterson test",
          "wrightPattersonPoints":{
            "pung":[2,4,4,8],"kong":[8,16,16,32],
            "out":20,"selfDraw":2,"dragonPair":2,"seatPair":2,"prevailingPair":2,
            "flower":4,"seatFlowerDoubles":1,"dragonDoubles":1,"seatWindDoubles":1,
            "prevailingWindDoubles":1,"reserve":14,"maximumOrdinaryHand":500,
            "keepsDealerOnWin":true,"keepsDealerOnDraw":false,"drawsPrevailingWind":false
          },
          "hands":[
            {"handID":"Original concealed practice hand","points":0,"declaredLimit":500,
             "shape":"concealedPungs","requiresConcealed":true,"groups":[]}
          ]
        }
        """.utf8))
    }
}
