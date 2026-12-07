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

    private func openingDeck(_ opening: [Seat: [TileKind]], extra: TileKind) throws -> [Tile] {
        var pool = Tile.fullSet
        func take(_ face: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == face })
            return pool.remove(at: index)
        }
        let first = try take(extra)
        var racks = try Seat.allCases.map { try opening[$0, default: []].map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = (0..<13).flatMap { index in racks.map { $0[index] } }
        return pool + [first] + dealt.reversed()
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
