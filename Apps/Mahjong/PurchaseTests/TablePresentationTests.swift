@testable import FuzhouCore
import FuzhouAccess
import SwiftUI
import XCTest
@testable import FuzhouMahjong

@MainActor
final class TablePresentationTests: XCTestCase {
    func testRoomInviteKeepsTheFuzhouRouteAndSeparatesRegionalQRs() throws {
        let id = UUID()
        let fuzhou = RoomInvite.url(for: id, usesRegionalRules: false)
        let regional = RoomInvite.url(for: id, usesRegionalRules: true)

        XCTAssertEqual(fuzhou, "fuzhou-mahjong://join/\(id.uuidString)")
        XCTAssertEqual(regional, "fuzhou-mahjong://join-regional/\(id.uuidString)")
        XCTAssertEqual(RoomInvite.id(from: try XCTUnwrap(URL(string: fuzhou))), id)
        XCTAssertEqual(RoomInvite.id(from: try XCTUnwrap(URL(string: regional))), id)
        let invalid = try XCTUnwrap(URL(string: "fuzhou-mahjong://join-regional/\(id.uuidString)/extra"))
        XCTAssertNil(RoomInvite.id(from: invalid))
        for scheme in ["board-games", "board-games.PurchaseQA19"] {
            let boardInvite = try XCTUnwrap(URL(string: "\(scheme)://join/\(id.uuidString)"))
            XCTAssertNil(RoomInvite.id(from: boardInvite))
        }
    }

    func testAutomaticTileLabelsFollowLanguageAndManualChoicesOverrideIt() {
        for language in [GameLanguage.english, .spanish, .simplifiedChinese, .traditionalChinese] {
            XCTAssertEqual(TileLabels.automatic.isVisible(for: language), language == .english || language == .spanish)
            XCTAssertTrue(TileLabels.on.isVisible(for: language))
            XCTAssertFalse(TileLabels.off.isVisible(for: language))
        }
        let english = Locale(identifier: "en_US")
        let spanish = Locale(identifier: "es_MX")
        XCTAssertEqual(TileKind(.bamboo, 1).faceLabel(in: english), "1")
        XCTAssertEqual(TileKind(.circles, 9).faceLabel(in: spanish), "9")
        XCTAssertEqual(TileKind(.wind, 3).faceLabel(in: english), "W")
        XCTAssertEqual(TileKind(.wind, 3).faceLabel(in: spanish), "O")
        XCTAssertEqual(TileKind(.wind, 3).faceLabel(in: Locale(identifier: "zh-Hant")), "西")
        XCTAssertNil(TileKind(.dragon, 1).faceLabel(in: english))
    }

    func testRobGoldLessonMatchesTheDealersOpeningHand() {
        let discard = localizedString("庄家要先选一张牌打出，再用翻出的牌补上。闲家直接加上翻出的牌。")
        let legacy = RuleLesson.gold.detail(for: .legacy, houseRules: nil)
        XCTAssertTrue(legacy.contains(localizedString("庄家和闲家都把翻出的牌直接加进手牌。")))
        XCTAssertFalse(legacy.contains(discard))
        for ruleset in [FuzhouRuleset.oldThree, .pureSuit] {
            XCTAssertTrue(RuleLesson.gold.detail(for: ruleset, houseRules: nil).contains(discard))
        }
    }

    func testAnOpeningConcealedKongDoesNotImplyADiscard() {
        var table = FuzhouMatch().table(for: .east)
        table.discardTimeline = nil
        let tiles = Array(Tile.fullSet.prefix(4))
        table.players[0].melds = [Meld(kind: .concealedKong, tiles: tiles, from: nil)]
        XCTAssertFalse(table.hasKnownDiscard)
        table.players[0].melds = [Meld(kind: .openKong, tiles: tiles, from: .south)]
        XCTAssertTrue(table.hasKnownDiscard)
    }

    func testPurchaseAndSettingsPresentWithoutAnInheritedAccessManager() async throws {
        let suite = "MahjongSheetTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = GameAccess(defaults: defaults, keychainService: nil)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)

        func present<Content: View>(_ sheet: Content) async throws {
            let window = UIWindow(windowScene: scene)
            var appeared = false
            let root = Color.clear.sheet(isPresented: .constant(true)) {
                sheet.onAppear { appeared = true }
            }
            .environment(GameLanguagePreference.shared)
            let controller = UIHostingController(rootView: root)
            window.rootViewController = controller
            window.isHidden = false
            defer {
                controller.dismiss(animated: false)
                window.isHidden = true
            }
            try await waitFor { appeared }
        }

        XCTAssertFalse(access.canHost)
        try await present(PurchaseSheet(reason: .hosting, access: access))
        try await present(SettingsView(access: access).mahjongPresentationLanguage())
    }

    func testLargeMacWindowExpandsTableAndRackWithoutChangingIPadMetrics() {
        let size = CGSize(width: 1_920, height: 1_200)
        let mac = TableLayout(size: size, onMac: true)
        let pad = TableLayout(size: size, onMac: false)
        XCTAssertEqual(pad.width, 1_280)
        XCTAssertEqual(pad.height, 842)
        XCTAssertEqual(pad.overviewWidth, 264)
        XCTAssertEqual(pad.maximumCellWidth, 56)
        XCTAssertEqual(mac.width, size.width - 2 * TeaTheme.tableGutter)
        XCTAssertEqual(mac.height, size.height - 8)
        XCTAssertGreaterThan(mac.tableWidth, pad.tableWidth)
        XCTAssertGreaterThan(mac.maximumCellWidth, pad.maximumCellWidth)
        XCTAssertTrue(mac.showsOverview)
        XCTAssertLessThanOrEqual(mac.tableWidth + mac.overviewWidth + 12, mac.width)

        let portrait = CGSize(width: 1_100, height: 1_200)
        XCTAssertFalse(TableLayout(size: portrait, onMac: false).showsOverview)
        XCTAssertTrue(TableLayout(size: portrait, onMac: true).showsOverview)
        for width in [680, 800, 1_049, 1_050] {
            let narrow = TableLayout(size: CGSize(width: width, height: 620), onMac: true)
            XCTAssertEqual(narrow.showsOverview, width >= 1_050)
            XCTAssertLessThanOrEqual(narrow.width, CGFloat(width) - 2 * TeaTheme.tableGutter)
            XCTAssertEqual(narrow.maximumCellWidth, 56)
            if narrow.showsOverview { XCTAssertTrue(RackTile.singleRowFits(in: narrow.tableWidth)) }
        }
    }

    func testIPadRackKeepsTwoRowsUntilAllTilesAndTheDrawSlotFit() {
        let gutters = 2 * TeaTheme.tableGutter
        XCTAssertFalse(RackTile.singleRowFits(in: 599 - gutters))
        XCTAssertFalse(RackTile.singleRowFits(in: 600 - gutters))
        XCTAssertFalse(RackTile.singleRowFits(in: 500 - gutters))
        XCTAssertFalse(RackTile.singleRowFits(in: 793))
        XCTAssertTrue(RackTile.singleRowFits(in: 794))
    }

    func testAddedKongKeepsTheOriginalPungInRecentDiscards() throws {
        var table = FuzhouMatch().table(for: .east)
        let tiles = Array(Tile.fullSet.prefix(4))
        let discard = TableDiscard(seat: .south, tile: tiles[0])
        table.players[Seat.east.id].melds = [Meld(kind: .pung, tiles: Array(tiles.prefix(3)), from: .south)]
        XCTAssertEqual(table.claim(of: discard)?.compactAction, localizedString("碰"))

        table.players[Seat.east.id].melds = [Meld(kind: .addedKong, tiles: tiles, from: .south)]
        let claim = try XCTUnwrap(table.claim(of: discard))
        XCTAssertEqual(claim.compactAction, localizedString("碰"))
        XCTAssertEqual(claim.action, localizedString("碰（后加杠）"))
    }

    func testOpeningStagesShowOnlyWhatHasHappenedUnderTheHouseRules() {
        for indicators in FuzhouHouseRules.GoldIndicators.allCases {
            let rules = FuzhouHouseRules(name: "测试", goldIndicators: indicators)
            var table = FuzhouMatch(houseRules: rules).table(for: .east)
            table.openingIndicatorFlowerIDs = []
            for index in table.players.indices { table.players[index].flowerCount = 0 }
            table.players[0].flowerCount = 1
            let stages = OpeningDeal.Stage.afterDeal(at: table)
            if indicators == .suitedOnly {
                XCTAssertEqual(stages, [.flowers(goldRevealed: false), .revealGold(flowersShown: true)])
                XCTAssertFalse(stages[0].showsGold)
            } else {
                XCTAssertEqual(stages, [.revealGold(flowersShown: false), .flowers(goldRevealed: true)])
                XCTAssertFalse(stages[0].showsFlowers)
            }
            XCTAssertTrue(stages[1].showsGold)
            XCTAssertTrue(stages[1].showsFlowers)
            for index in table.players.indices { table.players[index].flowerCount = 0 }
            XCTAssertEqual(OpeningDeal.Stage.afterDeal(at: table), [.revealGold(flowersShown: false)])
        }
    }

    func testIndicatorCreditsAreShownAtTheGoldReveal() throws {
        let flower = try XCTUnwrap(Tile.fullSet.first { $0.kind.isFlower })
        let flip = try XCTUnwrap(Tile.fullSet.last { $0.kind.isFlower && $0.id != flower.id })
        for indicators in [FuzhouHouseRules.GoldIndicators.suitedOnly, .includeHonors] {
            let rules = FuzhouHouseRules(name: "测试", goldIndicators: indicators)
            var table = FuzhouMatch(houseRules: rules).table(for: .east)
            for index in table.players.indices {
                table.players[index].exposedFlowers = []
                table.players[index].flowerCount = 0
            }
            table.openingIndicatorFlowerIDs = [flip.id]
            table.players[0].exposedFlowers = [flip]
            table.players[0].flowerCount = 1
            let onlyGold = OpeningDeal.Stage.afterDeal(at: table)
            XCTAssertEqual(onlyGold, [.revealGold(flowersShown: false)])
            XCTAssertEqual(table.presentedPlayer(.east, opening: onlyGold.first)?.exposedFlowers, [flip])
            table.players[0].exposedFlowers = [flower, flip]
            table.players[0].flowerCount = 2
            let shuffle = try XCTUnwrap(table.presentedPlayer(.east, opening: .shuffle(nil)))
            XCTAssertEqual(shuffle.exposedFlowers, [])
            XCTAssertEqual(shuffle.flowerCount, 0)
            let stages = OpeningDeal.Stage.afterDeal(at: table)
            let visible = stages.map { table.presentedPlayer(.east, opening: $0)?.exposedFlowers ?? [] }
            XCTAssertEqual(visible, [indicators.revealsBeforeFlowers ? [flip] : [flower], [flower, flip]])
            XCTAssertEqual(table.presentedPlayer(.east, opening: nil)?.exposedFlowers, [flower, flip])
        }
    }

    func testOldHostDefersDealerFlowersWithUnknownOrigins() throws {
        let flower = try XCTUnwrap(Tile.fullSet.first { $0.kind.suit == .season })
        let suitedGold = try XCTUnwrap(Tile.fullSet.first { $0.kind.suit == .circles })
        let wind = try XCTUnwrap(Tile.fullSet.first { $0.kind.suit == .wind })
        let dragon = try XCTUnwrap(Tile.fullSet.first { $0.kind.suit == .dragon })
        for indicators in FuzhouHouseRules.GoldIndicators.allCases {
            let rules = FuzhouHouseRules(name: "测试", goldIndicators: indicators)
            var table = FuzhouMatch(houseRules: rules).table(for: .south)
            table.openingIndicatorFlowerIDs = nil
            table.lastDraw = nil
            table.gold = suitedGold
            for i in table.players.indices {
                table.players[i].exposedFlowers = []
                table.players[i].flowerCount = 0
            }
            table.players[table.dealer.id].flowerCount = 1
            table.players[table.dealer.id].exposedFlowers = [flower]
            let dealer = table.players[table.dealer.id]
            let stages = OpeningDeal.Stage.afterDeal(at: table)
            XCTAssertEqual(stages, [.revealGold(flowersShown: false)])
            let creditIDs = table.openingIndicatorCredits(for: dealer.seat)
            XCTAssertNil(creditIDs)
            let atReveal = try XCTUnwrap(stages.first?.presenting(dealer, indicatorFlowers: creditIDs))
            XCTAssertEqual(atReveal.flowerCount, 0)
            XCTAssertEqual(atReveal.exposedFlowers, [])
            XCTAssertEqual(dealer.flowerCount, 1)

            for (honor, eligible) in [(wind, indicators.includesWinds), (dragon, indicators.includesDragons)] {
                table.players[table.dealer.id].exposedFlowers = [honor]
                let stages = OpeningDeal.Stage.afterDeal(at: table)
                let gold: OpeningDeal.Stage = .revealGold(flowersShown: false)
                XCTAssertEqual(stages, eligible ? [gold, .flowers(goldRevealed: true)] : [gold])
                let projection = stages.map { $0.presenting(table.players[table.dealer.id], indicatorFlowers: nil) }
                XCTAssertEqual(projection.map { $0.exposedFlowers ?? [] }, eligible ? [[], [honor]] : [[]])
            }
            table.players[table.dealer.id].exposedFlowers = [flower]
            table.players[Seat.south.id].flowerCount = 1
            let guest = table.players[Seat.south.id]
            XCTAssertEqual(table.openingIndicatorCredits(for: guest.seat), [])
            XCTAssertTrue(OpeningDeal.Stage.afterDeal(at: table).contains(.flowers(goldRevealed: indicators.revealsBeforeFlowers)))

            table.openingIndicatorFlowerIDs = []
            table.players[Seat.south.id].flowerCount = 0
            XCTAssertTrue(OpeningDeal.Stage.afterDeal(at: table).contains(.flowers(goldRevealed: indicators.revealsBeforeFlowers)))
        }
    }

    func testRackEndSwipeKeepsTrackingWhenItCurvesInward() {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            for edge in [HorizontalEdge.leading, .trailing] {
                let inward: CGFloat = (edge == .leading) == (direction == .leftToRight) ? 1 : -1
                var swipe = RackTile.DiscardSwipe()
                let start = CGSize(width: inward * 12, height: -8)
                swipe.track(start, edge: edge, direction: direction)
                XCTAssertTrue(swipe.isTracking)
                XCTAssertFalse(swipe.canReleaseDiscard(start))

                let curveEnd = CGSize(width: inward * 92, height: -50)
                swipe.track(curveEnd, edge: edge, direction: direction)
                XCTAssertTrue(swipe.canReleaseDiscard(curveEnd))
                XCTAssertFalse(swipe.canReleaseDiscard(CGSize(width: inward * 20, height: -14)))
            }
        }
    }

    func testPartialRackRowEndsUseThePaneCenter() {
        let edge = RackTile.DiscardSwipe.rackEdge
        XCTAssertEqual(edge(8, 10, 8, 8), .leading)
        XCTAssertEqual(edge(9, 10, 8, 8), .leading)
        XCTAssertEqual(edge(12, 13, 8, 8), .trailing)
        XCTAssertNil(edge(9, 13, 8, 8))
        XCTAssertEqual(edge(7, 10, 8, 8), .trailing)

        // The draw slot shares the center of the pane with a single-row rack.
        XCTAssertEqual(edge(6, 7, 16, 17), .leading)
        XCTAssertNil(edge(8, 9, 16, 17))
        XCTAssertEqual(edge(9, 10, 16, 17), .trailing)
    }

    func testRackDiscardSwipeRequiresAnUpwardStartAndEnoughRise() {
        let rejected: [(HorizontalEdge?, CGSize)] = [
            (.leading, CGSize(width: 100, height: -10)),
            (.trailing, CGSize(width: 62, height: -62)),
            (nil, CGSize(width: 62, height: -62))
        ]
        for (edge, translation) in rejected {
            var swipe = RackTile.DiscardSwipe()
            swipe.track(translation, edge: edge, direction: .leftToRight)
            XCTAssertFalse(swipe.isTracking)
            XCTAssertFalse(swipe.canReleaseDiscard(translation))
        }

        var swipe = RackTile.DiscardSwipe()
        let short = CGSize(width: 4, height: -16)
        swipe.track(short, edge: .leading, direction: .leftToRight)
        XCTAssertTrue(swipe.isTracking)
        XCTAssertFalse(swipe.canReleaseDiscard(short))
        let flick = CGSize(width: 10, height: -24)
        XCTAssertFalse(swipe.canReleaseDiscard(flick))

        XCTAssertTrue(swipe.canReleaseDiscard(CGSize(width: 10, height: -48)))
        XCTAssertFalse(swipe.canReleaseDiscard(CGSize(width: 10, height: -47.9)))
    }

    func testHeldMeldSwipeKeepsCheckingTheUpwardAngle() {
        let swipe = RackTile.MeldSwipe(isDrawn: false, direction: .leftToRight)
        let upward = CGSize(width: 0, height: -62)
        XCTAssertTrue(swipe.isUpward(upward))
        XCTAssertTrue(swipe.canRelease(upward, predictedEnd: upward))

        let diagonal = CGSize(width: 62, height: -62)
        XCTAssertFalse(swipe.isUpward(diagonal))
        XCTAssertFalse(swipe.canRelease(diagonal, predictedEnd: diagonal))

        let sideways = CGSize(width: 140, height: -50)
        XCTAssertFalse(swipe.isUpward(sideways))
        XCTAssertFalse(swipe.canRelease(sideways, predictedEnd: sideways))
    }

    func testMeldSwipeKeepsDrawnTileAllowanceAndFlickThreshold() {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let swipe = RackTile.MeldSwipe(isDrawn: true, direction: direction)
            let horizontal: CGFloat = direction == .leftToRight ? -62 : 62
            let inward = CGSize(width: horizontal, height: -62)
            let outward = CGSize(width: -horizontal, height: -62)
            XCTAssertTrue(swipe.canRelease(inward, predictedEnd: inward))
            XCTAssertFalse(swipe.canRelease(outward, predictedEnd: outward))
        }

        let swipe = RackTile.MeldSwipe(isDrawn: false, direction: .leftToRight)
        let flick = CGSize(width: 10, height: -24)
        XCTAssertTrue(swipe.canRelease(flick, predictedEnd: CGSize(width: 16, height: -80)))
        XCTAssertFalse(swipe.canRelease(flick, predictedEnd: flick))
        XCTAssertFalse(swipe.canRelease(CGSize(width: 0, height: -21), predictedEnd: CGSize(width: 0, height: -80)))
    }

    func testMeldDragPreviewShowsOneLegalGroupAndMarksItsSourceTiles() throws {
        let fourths = Tile.fullSet.filter { $0.kind == TileKind(.characters, 4) }
        let left = try XCTUnwrap(Tile.fullSet.first { $0.kind == TileKind(.characters, 3) })
        let right = try XCTUnwrap(Tile.fullSet.first { $0.kind == TileKind(.characters, 5) })
        let offered = fourths[3]
        var table = FuzhouMatch().table(for: .south)
        table.hand = [right, left] + fourths.prefix(3)
        table.drawn = nil
        table.gold = nil
        table.offeredTile = offered
        table.step = .claim

        let chow = Move.meld(.chow, [left.id, right.id])
        let pung = Move.meld(.pung, fourths.prefix(2).map(\.id))
        let openKong = Move.meld(.openKong, fourths.prefix(3).map(\.id))
        XCTAssertNil(RackDragPreview.meldFaces(for: [chow, pung], table: table, showsGold: true))
        for (move, count) in [(chow, 3), (pung, 3), (openKong, 4)] {
            let faces = try XCTUnwrap(RackDragPreview.meldFaces(for: [move], table: table, showsGold: true))
            XCTAssertEqual(faces.count, count)
            XCTAssertEqual(faces.filter { !$0.fromRack }.map(\.id), [offered.id])
        }
        let chowFaces = try XCTUnwrap(RackDragPreview.meldFaces(for: [chow], table: table, showsGold: true))
        XCTAssertEqual(chowFaces.map(\.id), [left.id, offered.id, right.id])
        let duplicate = try XCTUnwrap(Tile.fullSet.first { $0.kind == left.kind && $0.id != left.id })
        table.hand.append(duplicate)
        let held = try XCTUnwrap(RackDragPreview.meldFaces(for: [chow], table: table, showsGold: true, grabbed: duplicate))
        XCTAssertEqual(held.map(\.id), [duplicate.id, offered.id, right.id])
        XCTAssertEqual(held.filter(\.fromRack).map(\.id), [duplicate.id, right.id])
    }

    func testKongDragPreviewUsesRackAndPreviouslyExposedTiles() throws {
        let tiles = Tile.fullSet.filter { $0.kind == TileKind(.characters, 4) }
        var table = FuzhouMatch().table(for: .south)
        table.hand = Array(tiles.prefix(3))
        table.drawn = tiles[3]
        table.step = .turn
        let concealed = Move.meld(.concealedKong, tiles.map(\.id))
        let concealedFaces = try XCTUnwrap(RackDragPreview.meldFaces(for: [concealed], table: table, showsGold: true))
        XCTAssertEqual(concealedFaces.map(\.id), tiles.map(\.id))
        XCTAssertTrue(concealedFaces.allSatisfy(\.fromRack))

        let player = try XCTUnwrap(table.players.firstIndex { $0.seat == table.viewer })
        table.players[player].melds = [Meld(kind: .pung, tiles: table.hand, from: .east)]
        table.hand = []
        let added = Move.meld(.addedKong, [tiles[3].id])
        let addedFaces = try XCTUnwrap(RackDragPreview.meldFaces(for: [added], table: table, showsGold: true))
        XCTAssertEqual(addedFaces.map(\.id), tiles.map(\.id))
        XCTAssertEqual(addedFaces.filter(\.fromRack).map(\.id), [tiles[3].id])
    }

    func testMeldDragLayoutKeepsTheWholeGroupInTheGrabbedTilePane() {
        let size = CGSize(width: 420, height: 600)
        let divider = CGRect(x: 180, y: 0, width: 20, height: 600)
        let source = CGRect(x: 124, y: 420, width: 40, height: 56)
        let bounds = FoldRegions.contentFrame(in: size, avoiding: [divider],
                                             containing: CGPoint(x: source.midX, y: source.midY))
        XCTAssertEqual(bounds.maxX, divider.minX)
        let layout = RackDragPreview.Layout(source: source, translation: CGSize(width: 14, height: -80),
                                            count: 4, grabbedIndex: 0, bounds: bounds)
        XCTAssertEqual(layout.frame.maxX, divider.minX, accuracy: 0.001)
        XCTAssertEqual(layout.frame.midY, source.midY - 80, accuracy: 0.001)
        XCTAssertEqual(layout.frame.width, 4 * layout.tileSize.width + 3 * layout.spacing, accuracy: 0.001)
    }

    func testStationaryMeldPreviewFitsAboveTheRackWithinTheHandPane() {
        let pane = CGRect(x: 220, y: 155, width: 240, height: 250)
        let source = CGRect(x: 320, y: 273, width: 40, height: 56)
        let rackTop: CGFloat = 200
        let layout = RackDragPreview.Layout(source: source, translation: CGSize(width: 90, height: -20),
                                            count: 3, grabbedIndex: 1, bounds: pane, rackTop: rackTop, stationary: true)
        XCTAssertEqual(layout.frame.minY, pane.minY, accuracy: 0.001)
        XCTAssertEqual(layout.frame.maxY, rackTop - 6, accuracy: 0.001)
        XCTAssertEqual(layout.frame.midX, source.midX, accuracy: 0.001)
        XCTAssertTrue(pane.insetBy(dx: -0.001, dy: -0.001).contains(layout.frame))
    }

    func testMovingMeldPreviewClearsTheWholeRackBeforeFollowingTheFingerUp() {
        let pane = CGRect(x: 0, y: 0, width: 390, height: 700)
        let source = CGRect(x: 160, y: 569, width: 43, height: 60)
        let rackTop: CGFloat = 500
        for rise: CGFloat in [18, 64, 157] {
            let layout = RackDragPreview.Layout(source: source, translation: CGSize(width: 8, height: -rise),
                                                count: 3, grabbedIndex: 1, bounds: pane, rackTop: rackTop)
            XCTAssertEqual(layout.frame.maxY, min(rackTop - 6, source.maxY - rise), accuracy: 0.001)
            XCTAssertEqual(layout.frame.midX, source.midX + 8, accuracy: 0.001)
            XCTAssertEqual(layout.tileSize, source.size)
        }
    }

    func testFoldAtAWindowEdgeKeepsTheTableAndRackInOnePane() {
        let size = CGSize(width: 350, height: 600)
        let examples: [(CGRect, CGRect)] = [
            (CGRect(x: -14, y: -30, width: 28, height: 660), CGRect(x: 14, y: 0, width: 336, height: 600)),
            (CGRect(x: 336, y: -30, width: 28, height: 660), CGRect(x: 0, y: 0, width: 336, height: 600)),
            (CGRect(x: 1, y: -30, width: 16, height: 660), CGRect(x: 17, y: 0, width: 333, height: 600)),
            (CGRect(x: -30, y: 586, width: 410, height: 28), CGRect(x: 0, y: 0, width: 350, height: 586)),
            (CGRect(x: -28, y: -30, width: 28, height: 660), CGRect(origin: .zero, size: size))
        ]
        for (division, expectedFrame) in examples {
            XCTAssertFalse(FoldRegions.hasInteriorDivision(in: size, divisions: [division]))
            XCTAssertEqual(FoldRegions.contentFrame(in: size, avoiding: [division]), expectedFrame)
        }
    }

    func testFoldAcrossTheWindowPreservesBookAndTabletopPanes() {
        let book = CGSize(width: 660, height: 600)
        let vertical = CGRect(x: 321, y: -28, width: 18, height: 656)
        XCTAssertTrue(FoldRegions.hasInteriorDivision(in: book, divisions: [vertical]))

        let tabletop = CGSize(width: 660, height: 660)
        let horizontal = CGRect(x: -28, y: 321, width: 716, height: 18)
        XCTAssertTrue(FoldRegions.hasInteriorDivision(in: tabletop, divisions: [horizontal]))
    }

    func testConsecutiveFlowerRevealsKeepTheirOwnExpiry() throws {
        let start = ContinuousClock.now
        let flowers = Array(Tile.fullSet.lazy.filter { $0.kind.isFlower }.prefix(10))
        let west = TableState.Player(seat: .west, rackCount: 16, flowerCount: flowers.count,
                                     discards: [], melds: [], score: 0, exposedFlowers: flowers)
        let first = Set(flowers.suffix(4).map(\.id))
        let next: Set<Tile.ID> = [try XCTUnwrap(Tile.fullSet.last).id]
        var highlights = FlowerHighlights()
        highlights.reveal(first, at: start)
        highlights.reveal(next, at: start + .milliseconds(200))

        XCTAssertEqual(highlights.nextExpiry, start + .milliseconds(900))
        let row = FlowerStripLayout(west, highlighted: highlights.tiles, width: 75, height: 19)
        XCTAssertTrue(first.isSubset(of: Set(row.tiles.map(\.id))))
        XCTAssertEqual(highlights.tiles, first.union(next))

        highlights.expire(at: start + .milliseconds(900))
        XCTAssertEqual(highlights.tiles, next)
        XCTAssertEqual(highlights.nextExpiry, start + .milliseconds(1_100))
        highlights.expire(at: start + .milliseconds(1_100))
        XCTAssertTrue(highlights.tiles.isEmpty)
        XCTAssertNil(highlights.nextExpiry)
    }

    func testCompactFlowerRowKeepsTheFullReplacementChainVisible() {
        let flowers = Array(Tile.fullSet.lazy.filter { $0.kind.isFlower }.prefix(10))
        let player = TableState.Player(seat: .west, rackCount: 16, flowerCount: flowers.count,
                                       discards: [], melds: [], score: 0, exposedFlowers: flowers)
        let newlyRevealed = flowers.suffix(3)
        for width in [CGFloat(38), 75] {
            let cue = Set(newlyRevealed.map(\.id))
            let highlighted = FlowerStripLayout(player, highlighted: cue, width: width, height: 19)
            XCTAssertTrue(cue.isSubset(of: Set(highlighted.tiles.map(\.id))))
            XCTAssertGreaterThan(highlighted.tileWidth, 0)
            XCTAssertEqual(highlighted.hiddenCount + highlighted.tiles.count, flowers.count)

            let settled = FlowerStripLayout(player, highlighted: [], width: width, height: 19)
            XCTAssertEqual(settled.tiles.last, flowers.last)
            XCTAssertLessThan(settled.tiles.count, flowers.count)
        }
    }

    func testOpponentDrawAppearsInTheRackOnlyWhenItLands() {
        var table = FuzhouMatch().table(for: .south)
        table.step = .turn
        table.current = .east
        var player = table.players[Seat.east.id]
        for (total, melds) in [(17, 0), (14, 1)] {
            if melds > 0 {
                player.melds = [Meld(kind: .openKong, tiles: Array(Tile.fullSet.prefix(4)), from: .south)]
            }
            player.rackCount = total
            let flying = OpponentRackCounts(player, at: table, pendingDraw: .east, reduceMotion: false)
            XCTAssertEqual(flying.total, total)
            XCTAssertEqual(flying.landed, total - 1)
            XCTAssertEqual(OpponentRackCounts(player, at: table, pendingDraw: nil, reduceMotion: false).landed, total)
            XCTAssertEqual(OpponentRackCounts(player, at: table, pendingDraw: .east, reduceMotion: true).landed, total)
        }
        table.step = .claim
        XCTAssertEqual(OpponentRackCounts(player, at: table, pendingDraw: .east, reduceMotion: false).landed, 14)
    }

    func testRenderedOpponentRackGainsOneBackAtLandingWithAndWithoutAMeld() throws {
        var table = FuzhouMatch().table(for: .south)
        table.step = .turn
        table.current = .east
        let actor = Seat.east.id
        let size = CGSize(width: 600, height: 240)
        func render(pending: Seat?) throws -> Data {
            let board = LiveTable(table: table, names: [:], latest: nil, opening: nil, drawingFromReserve: nil,
                                  pendingDraw: pending, paused: false, size: size, showsDrawDock: false,
                                  flyingDiscard: nil, flyingClaim: nil, inspectedSeat: .constant(nil),
                                  onOfferedTileFrame: { _, _ in }) { EmptyView() } drawDock: { EmptyView() }
            return try XCTUnwrap(ImageRenderer(content: board).uiImage?.pngData())
        }

        for total in [17, 14] {
            if total == 14 {
                table.players[actor].melds = [Meld(kind: .openKong, tiles: Array(Tile.fullSet.prefix(4)), from: .south)]
            }
            table.players[actor].rackCount = total - 1
            let before = try render(pending: nil)
            table.players[actor].rackCount = total
            let inFlight = try render(pending: .east)
            let landed = try render(pending: nil)
            XCTAssertTrue(before == inFlight, "The stationary rack gained a back during flight (\(total) tiles)")
            XCTAssertTrue(inFlight != landed, "The rack did not gain a visible back on landing (\(total) tiles)")
        }
    }

    func testGuestSeatInspectorDismissesWhenHostDealsAgain() async throws {
        var game = FuzhouMatch()
        while game.result == nil, let (seat, move) = game.nextComputerMove(excluding: []) {
            XCTAssertTrue(game.apply(move, by: seat))
        }
        XCTAssertNotNil(game.result)
        let model = InspectorFixture(table: game.table(for: .south))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: InspectorBoard(model: model))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        controller.view.layoutIfNeeded()
        model.selection = .east
        try await waitFor { controller.presentedViewController != nil }
        game.nextRound()
        model.table = game.table(for: .south)
        try await waitFor { model.selection == nil && controller.presentedViewController == nil }
    }

    private func waitFor(_ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }
}

@MainActor
final class NearbyNicknameTests: XCTestCase {
    func testReplacementLabelsDistinguishGuestsWithTheSameName() throws {
        var room = NearbyMatch(hostName: "Host")
        let south = try XCTUnwrap(room.join(key: UUID(), name: "Alex"))
        let west = try XCTUnwrap(room.join(key: UUID(), name: "Alex"))
        XCTAssertTrue(room.start())
        room.disconnect(south)
        room.disconnect(west)
        let table = try XCTUnwrap(room.update(for: .east).table)
        let roomID = UUID()
        let choices = room.players.filter { !$0.connected }.map { player in
            NearbySeatReplacement(roomID: roomID, player: player, wind: table.wind(for: player.seat))
        }
        XCTAssertEqual(Set(choices.map(\.seatLabel)).count, 2)
        for choice in choices {
            XCTAssertTrue(choice.seatLabel.contains("Alex"))
            XCTAssertTrue(choice.seatLabel.contains(choice.wind.localizedWindName))
        }
    }

    func testGeneratedNicknamePersistsAndExistingNicknameIsPreserved() throws {
        let domain = "NearbyNicknameTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        NearbyNickname.prepareStoredName(in: defaults)
        let generated = try XCTUnwrap(defaults.string(forKey: NearbyNickname.storageKey))
        XCTAssertTrue((1...12).contains(generated.count))
        XCTAssertTrue(generated.allSatisfy(\.isLetter))
        NearbyNickname.prepareStoredName(in: defaults)
        XCTAssertEqual(defaults.string(forKey: NearbyNickname.storageKey), generated)

        defaults.set("  牌友  ", forKey: NearbyNickname.storageKey)
        NearbyNickname.prepareStoredName(in: defaults)
        XCTAssertEqual(defaults.string(forKey: NearbyNickname.storageKey), "  牌友  ")

        defaults.set("ABCDEFGHIJKLMN", forKey: NearbyNickname.storageKey)
        NearbyNickname.prepareStoredName(in: defaults)
        XCTAssertEqual(defaults.string(forKey: NearbyNickname.storageKey), "ABCDEFGHIJKLMN")

        for unusable in [" \n\t", "\u{2060}"] {
            defaults.set(unusable, forKey: NearbyNickname.storageKey)
            NearbyNickname.prepareStoredName(in: defaults)
            let replacement = try XCTUnwrap(defaults.string(forKey: NearbyNickname.storageKey))
            XCTAssertTrue((1...12).contains(replacement.count))
            XCTAssertNotEqual(replacement, "牌友")
        }
    }
}

@MainActor @Observable
private final class InspectorFixture {
    var table: TableState
    var selection: Seat?
    init(table: TableState) { self.table = table }
}

private struct InspectorBoard: View {
    @Bindable var model: InspectorFixture

    var body: some View {
        GeometryReader { geometry in
            LiveTable(table: model.table, names: [:], latest: nil, opening: nil, drawingFromReserve: nil,
                      paused: false, size: geometry.size, showsDrawDock: false, flyingDiscard: nil, flyingClaim: nil,
                      inspectedSeat: $model.selection, onOfferedTileFrame: { _, _ in }) {
                EmptyView()
            } drawDock: { EmptyView() }
        }
    }
}
