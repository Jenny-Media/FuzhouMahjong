@testable import FuzhouCore
import StoreKitTest
import UIKit
import XCTest

@MainActor
final class TableFlowTests: XCTestCase {
    private var heldDragScreenshot: XCUIScreenshot?

    func testGroupedRulesetPickerSearchesAcrossLanguages() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let scenarios = [
            (language: "en", fuzhou: "Fuzhou Mahjong", firstGroup: "Hong Kong & Taiwan",
             sanma: "Sanma (three-player riichi)"),
            (language: "zh-Hans", fuzhou: "福州麻将", firstGroup: "香港与台湾",
             sanma: "日本三人立直麻将"),
        ]
        for scenario in scenarios {
            let app = XCUIApplication()
            app.launchArguments = [
                "-app.language", scenario.language, "-play-access.archive.v1", "",
                "-solo-match.v2", "", "-solo-match.second.v1", "", "-solo.ruleset", "pureSuit",
                "-table.defaultRuleset", "",
            ]
            app.launchForTesting()
            let start = app.buttons["practice-entry"]
            XCTAssertTrue(start.waitForExistence(timeout: 6))
            start.tap()
            let picker = element("variant-picker", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, scenario.fuzhou)
            picker.tap()

            let group = app.staticTexts["variant-group-hongKongTaiwan"]
            XCTAssertTrue(group.waitForExistence(timeout: 5))
            XCTAssertEqual(group.label, scenario.firstGroup)
            XCTAssertFalse(app.buttons["preferred-ruleset-choice"].exists)
            let mainland = app.staticTexts["variant-group-mainlandChina"]
            let fuzhou = app.buttons["choose-fuzhou-variant"]
            XCTAssertTrue(mainland.waitForExistence(timeout: 5))
            XCTAssertTrue(fuzhou.waitForExistence(timeout: 5))
            XCTAssertTrue(fuzhou.isSelected)
            XCTAssertGreaterThan(fuzhou.frame.minY, mainland.frame.minY)
            capture("grouped-rulesets-\(scenario.language)")

            let search = app.textFields["variant-search"]
            search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
            app.typeText("HK")
            let hongKongClassical = app.buttons["choose-\(FuzhouRuleset.hongKongClassical.rawValue)"]
            let hongKongModern = app.buttons["choose-\(FuzhouRuleset.hongKongModern16.rawValue)"]
            XCTAssertTrue(hongKongClassical.waitForExistence(timeout: 5))
            XCTAssertTrue(hongKongModern.waitForExistence(timeout: 5))
            XCTAssertFalse(fuzhou.exists)
            XCTAssertFalse(group.exists)
            capture("ruleset-alias-hk-\(scenario.language)")

            let clear = app.buttons["variant-search-clear"]
            XCTAssertTrue(clear.waitForExistence(timeout: 5))
            clear.tap()
            XCTAssertTrue(group.waitForExistence(timeout: 5))
            search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
            app.typeText("Riichi")
            let riichi = app.buttons["choose-\(FuzhouRuleset.riichi.rawValue)"]
            let sanma = app.buttons["choose-\(FuzhouRuleset.sanma.rawValue)"]
            XCTAssertTrue(riichi.waitForExistence(timeout: 5))
            XCTAssertTrue(sanma.waitForExistence(timeout: 5))
            capture("ruleset-search-\(scenario.language)")
            sanma.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, scenario.sanma)
            app.terminate()
        }
    }

    func testRegionalRulesPickerStartsEachVariant() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let catalog = FuzhouRuleset.regionalRulesets
        let selection = ProcessInfo.processInfo.environment["FUZHOU_QA_RULESETS"]
        let requested = Set(selection?.split(separator: ",").map(String.init) ?? [])
        let rulesets = requested.isEmpty ? catalog : catalog.filter { requested.contains($0.rawValue) }
        if !requested.isEmpty { XCTAssertEqual(Set(rulesets.map(\.rawValue)), requested) }
        for ruleset in rulesets {
            let app = XCUIApplication()
            app.launchArguments = [
                "-app.language", "en", "-play-access.archive.v1", "",
                "-solo-match.v2", "", "-solo.ruleset", "pureSuit", "--ui-test-manual-opening",
            ]
            app.launchForTesting()
            let startEntry = app.buttons["practice-entry"]
            XCTAssertTrue(startEntry.waitForExistence(timeout: 6))
            startEntry.tap()
            let variantPicker = element("variant-picker", in: app)
            XCTAssertTrue(variantPicker.waitForExistence(timeout: 5))
            variantPicker.tap()
            let catalogView = element("variant-catalog", in: app)
            XCTAssertTrue(catalogView.waitForExistence(timeout: 5))
            let choose = element("choose-\(ruleset.rawValue)", in: app)
            if ruleset == .sanma {
                let search = app.textFields["variant-search"]
                XCTAssertTrue(search.waitForExistence(timeout: 5))
                search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
                app.typeText("Sanma")
                XCTAssertEqual(search.value as? String, "Sanma")
                XCTAssertTrue(element("choose-fuzhou-variant", in: app).waitForNonExistence(timeout: 5))
                capture("variant-search-sanma")
            } else {
                for _ in 0..<12 {
                    if choose.isHittable { break }
                    catalogView.swipeUp()
                }
            }
            XCTAssertTrue(choose.waitForExistence(timeout: 5), ruleset.rawValue)
            choose.tap()

            let details = app.buttons["selected-ruleset-details"]
            XCTAssertTrue(details.waitForExistence(timeout: 5))
            details.tap()
            let guide = element("regional-rules-guide", in: app)
            XCTAssertTrue(guide.waitForExistence(timeout: 5), ruleset.rawValue)
            if ruleset == .vietnameseClassical {
                let khung = app.staticTexts.matching(NSPredicate(format: "label == %@", "Khung joker guide")).firstMatch
                for _ in 0..<4 where !khung.isHittable {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36)))
                }
                XCTAssertTrue(khung.isHittable, app.debugDescription)
                capture("vietnamese-khung-guide")
            }
            let done = app.buttons["close-ruleset-details"]
            if ruleset == .vietnameseClassical && !done.isHittable {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78)))
            }
            XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
            done.tap()

            app.buttons["start-solo-setup"].tap()
            let skip = app.buttons["skip-opening"]
            XCTAssertTrue(skip.waitForExistence(timeout: 6), ruleset.rawValue)
            skip.tap()
            XCTAssertTrue(skip.waitForNonExistence(timeout: 6))
            XCTAssertTrue(element("table-rack", in: app).exists)
            XCTAssertFalse(element("gold-indicator", in: app).exists)
            if ruleset == .hangzhou || ruleset == .tianjin {
                XCTAssertTrue(element("regional-wildcard-indicator", in: app).exists)
            }
            if ruleset == .filipinoManila {
                let indicator = element("regional-wildcard-indicator", in: app)
                XCTAssertTrue(indicator.exists || app.buttons["view-scorecard"].exists)
            }
            if ruleset == .malaysianKL || ruleset == .xiamen {
                let indicator = element("regional-wildcard-indicator", in: app)
                XCTAssertTrue(indicator.exists || app.buttons["view-scorecard"].exists)
            }
            if ruleset == .wuhan || ruleset == .ningbo {
                XCTAssertTrue(element("regional-wildcard-indicator", in: app).exists)
            }
            if ruleset == .nanchang {
                let indicator = element("regional-wildcard-indicator", in: app)
                XCTAssertTrue(indicator.exists)
                XCTAssertTrue(indicator.label.contains("Lower Jing"), indicator.label)
            }
            if ruleset == .australianWA {
                XCTAssertTrue(element("australian-current-sheet", in: app).exists)
            }
            if ruleset == .harbin {
                XCTAssertFalse(element("harbin-lucky-tile", in: app).exists)
            }
            if ruleset.usesRiichiRules {
                XCTAssertTrue(element("riichi-dora-indicators", in: app).exists)
            }
            if ruleset == .sanma || ruleset == .malaysianKL {
                XCTAssertFalse(element("seat-score-3", in: app).exists)
            }

            if ruleset == .sichuanBloodFlow {
                try exerciseBloodFlowExchange(in: app)
            }
            if ruleset.isSichuan {
                let missing = app.buttons["choose-missing-suit-0"]
                XCTAssertTrue(missing.waitForExistence(timeout: 5))
                missing.tap()
                XCTAssertTrue(element("missing-suit-status", in: app).waitForExistence(timeout: 5))
                XCTAssertTrue(missing.waitForNonExistence(timeout: 5))
            }
            capture("variant-\(ruleset.rawValue)")
            app.terminate()
        }
    }

    func testGuangdongHorseAppearsWhenTheHandSettles() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var random = FixtureRandom(seed: 170)
        var match = FuzhouMatch(using: &random, ruleset: .guangdongPushDown)
        for _ in 0..<220 {
            guard let (seat, move) = match.nextComputerMove(excluding: []) else { break }
            XCTAssertTrue(match.apply(move, by: seat))
        }
        XCTAssertNotNil(match.result?.regional?.guangdongHorse)
        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let score = app.buttons["view-scorecard"]
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertFalse(element("guangdong-horse-result", in: app).exists)
        score.tap()
        let horse = element("guangdong-horse-result", in: app)
        XCTAssertTrue(horse.waitForExistence(timeout: 5))
        for _ in 0..<3 where !horse.isHittable { app.swipeUp() }
        XCTAssertTrue(horse.isHittable)
        capture("guangdong-horse-settlement")
    }

    func testWuhanOffersASpecialKongFromTheRack() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var random = FixtureRandom(seed: 170)
        let player = FuzhouMatch.player
        func handOnPlayerTurn() throws -> FuzhouMatch {
            var match = FuzhouMatch(using: &random, ruleset: .wuhan)
            let draw = try XCTUnwrap(match.table(for: .east).drawn)
            XCTAssertTrue(match.apply(.discard(draw.id), by: .east))
            for seat in Seat.allCases where match.table(for: seat).step == .claim
                && match.legalMoves(for: seat).contains(.pass) {
                XCTAssertTrue(match.apply(.pass, by: seat))
            }
            XCTAssertEqual(match.current, player)
            return match
        }
        func redDragon(in match: FuzhouMatch) -> Tile? {
            let table = match.table(for: player)
            return table.hand.first { $0.kind == TileKind(.dragon, 1) && table.moves.contains(.replaceFlower($0.id)) }
        }
        var match = try handOnPlayerTurn()
        for _ in 0..<24 where redDragon(in: match) == nil {
            match = try handOnPlayerTurn()
        }
        let red = try XCTUnwrap(redDragon(in: match))
        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let tile = app.buttons["tile-\(red.id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let action = app.buttons["discard-action"]
        XCTAssertEqual(action.label, "Declare special kong")
        action.tap()
        XCTAssertTrue(tile.waitForNonExistence(timeout: 5))
        XCTAssertTrue(element("table-rack", in: app).exists)
        capture("wuhan-red-dragon-kong")
    }

    func testMCRShowsNewSeatWindsInTheSouthRound() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var random = FixtureRandom(seed: 53)
        var match = FuzhouMatch(using: &random, ruleset: .mcr)
        let firstDealer = match.dealer
        for _ in 0..<4 {
            for _ in 0..<230 where match.result == nil {
                try playFixtureMove(in: &match)
            }
            XCTAssertNotNil(match.result)
            match.nextRound()
        }
        let table = match.table(for: FuzhouMatch.player)
        XCTAssertEqual(table.wind, .south)
        XCTAssertEqual(table.dealer, firstDealer.advanced(1))
        XCTAssertEqual(table.wind(for: firstDealer), .south)
        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let seat = element("seat-score-\(firstDealer.id)", in: app)
        XCTAssertTrue(seat.waitForExistence(timeout: 5))
        XCTAssertTrue(seat.label.contains("South wind"), seat.label)
        capture("mcr-south-round-seating")
    }

    func testVietnameseBanksAKhungFromTheRack() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var random = FixtureRandom(seed: 127)
        let player = FuzhouMatch.player
        func eligible(in match: FuzhouMatch) -> Tile? {
            let table = match.table(for: player)
            return table.hand.first { $0.kind.suit == .khung && $0.kind.rank != 5
                && table.moves.contains(.replaceFlower($0.id)) }
        }
        var match = FuzhouMatch(using: &random, ruleset: .vietnameseClassical)
        for _ in 0..<80 where eligible(in: match) == nil {
            match = FuzhouMatch(using: &random, ruleset: .vietnameseClassical)
        }
        let khung = try XCTUnwrap(eligible(in: match))
        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let tile = app.buttons["tile-\(khung.id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertTrue(tile.label.contains("khung"), tile.label)
        tile.tap()
        let action = app.buttons["discard-action"]
        XCTAssertEqual(action.label, "Bank joker")
        action.tap()
        XCTAssertTrue(tile.waitForNonExistence(timeout: 5))
        capture("vietnamese-khung-banked")
    }

    func testBritishGoulashExchangesThreeTiles() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var random = FixtureRandom(seed: 127)
        let viewer = FuzhouMatch.player
        var match = FuzhouMatch(using: &random, ruleset: .britishClassical)
        for _ in 0..<300 where match.result == nil {
            if let pass = Seat.allCases.first(where: { match.legalMoves(for: $0).contains(.pass) }) {
                XCTAssertTrue(match.apply(.pass, by: pass))
            } else {
                let player = match.table(for: viewer).current
                let draw = try XCTUnwrap(match.table(for: player).drawn)
                XCTAssertTrue(match.apply(.discard(draw.id), by: player))
            }
        }
        XCTAssertNotNil(match.result)
        XCTAssertNil(match.result?.winner)
        match.nextRound()
        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let wild = element("regional-wildcard-indicator", in: app)
        XCTAssertTrue(wild.waitForExistence(timeout: 5))
        let confirm = app.buttons["confirm-tile-exchange"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
        var ids = Set<String>()
        for count in 1...3 {
            let tile = try XCTUnwrap(choices.allElementsBoundByIndex.first {
                $0.isEnabled && $0.isHittable && !ids.contains($0.identifier)
            })
            ids.insert(tile.identifier)
            tile.tap()
            XCTAssertEqual(app.staticTexts["exchange-selection-count"].label, "\(count)/3")
        }
        XCTAssertTrue(confirm.isEnabled)
        capture("british-goulash-pass-first")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["0/3"].waitForExistence(timeout: 8)
            || confirm.waitForNonExistence(timeout: 3))
    }

    func testHongKongModernHeavenlyTingAndDragBalance() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let viewer = FuzhouMatch.player
        let target = TileKind(.circles, 8)
        let waiting = [1, 2, 3].map { TileKind(.characters, $0) }
            + [4, 5, 6].map { TileKind(.circles, $0) }
            + [7, 8, 9].map { TileKind(.bamboo, $0) }
            + Array(repeating: TileKind(.dragon, 1), count: 3)
            + Array(repeating: TileKind(.dragon, 2), count: 3) + [target]
        var pool = Tile.fullSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let discard = try take(target)
        var racks = Array(repeating: [Tile](), count: 4)
        racks[viewer.id] = try waiting.map(take)
        for seat in Seat.allCases where seat != viewer {
            for _ in 0..<16 {
                let index = try XCTUnwrap(pool.firstIndex { !$0.kind.suit.isBonus })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = stride(from: 0, to: 16, by: 4).flatMap { index in
            racks.flatMap { $0[index..<(index + 4)] }
        }
        var saved = FuzhouMatch(deck: pool + [discard] + dealt.reversed(), ruleset: .hongKongModern16)
        for seat in Seat.allCases where seat != viewer && saved.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(saved.apply(.pass, by: seat))
        }
        let app = try launchSavedMatch(saved, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let ready = app.buttons["hong-kong-modern-heavenly-ting"]
        XCTAssertTrue(ready.waitForExistence(timeout: 6))
        capture("hong-kong-modern-heavenly-ting")
        ready.tap()
        XCTAssertTrue(ready.waitForNonExistence(timeout: 6))

        XCTAssertTrue(saved.apply(.revealOpeningBonuses, by: viewer))
        XCTAssertTrue(saved.apply(.discard(discard.id), by: .east))
        XCTAssertTrue(saved.apply(.win, by: viewer))
        for seat in Seat.allCases where saved.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(saved.apply(.pass, by: seat))
        }
        XCTAssertNotNil(saved.result)
        app.terminate()
        let settled = try launchSavedMatch(saved, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let balance = element("hong-kong-drag-balances", in: settled)
        let scorecard = settled.buttons["view-scorecard"]
        if scorecard.waitForExistence(timeout: 2), scorecard.isHittable { scorecard.tap() }
        XCTAssertTrue(settled.staticTexts["La/Tik balances"].waitForExistence(timeout: 5), settled.debugDescription)
        for _ in 0..<5 where !balance.isHittable {
            settled.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                .press(forDuration: 0.05, thenDragTo: settled.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)))
        }
        XCTAssertTrue(settled.staticTexts["La/Tik balances"].isHittable)
        capture("hong-kong-modern-drag-balance")
    }

    func testAmericanDealerCanWinBeforeTheSecondCharleston() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let viewer = FuzhouMatch.player
        let giver = viewer.advanced(1)
        let needed = TileKind(.circles, 2)
        let triples = [TileKind(.bamboo, 3), TileKind(.dragon, 1), TileKind(.characters, 8)]
        let eye = TileKind(.bamboo, 9)
        let targets = Set(triples + [needed, eye])
        let groups = (triples + [needed]).map { face in
            ListedMahjongHand.Group(faces: [.tile(face), .tile(face), .tile(face)], canExpose: true, allowsJokers: true)
        } + [.init(faces: [.tile(eye), .tile(eye)], canExpose: false, allowsJokers: false)]
        let hand = ListedMahjongHand(handID: "Original Charleston test", points: 25, groups: groups, requiresConcealed: false)
        let list = ListedMahjongHandList(edition: .nationalMahJonggLeague, printing: "Original test", hands: [hand])
        let opening = [viewer: triples.flatMap { [$0, $0, $0] } + [eye], giver: [needed, needed, needed]]
        var pool = AmericanCharleston.tileSet
        func take(_ kind: TileKind) throws -> Tile {
            let index = try XCTUnwrap(pool.firstIndex { $0.kind == kind })
            return pool.remove(at: index)
        }
        let first = try take(eye)
        var racks = try Seat.allCases.map { seat in try opening[seat, default: []].map(take) }
        for seat in Seat.allCases {
            while racks[seat.id].count < 13 {
                let index = try XCTUnwrap(pool.firstIndex { !targets.contains($0.kind) && $0.kind != AmericanCharleston.joker })
                racks[seat.id].append(pool.remove(at: index))
            }
        }
        let dealt = (0..<13).flatMap { index in Seat.allCases.indices.map { racks[viewer.advanced($0).id][index] } }
        var match = FuzhouMatch(deck: pool + [first] + dealt.reversed(), ruleset: .americanNMJL, dealer: viewer, handList: list)
        for stage in 1...3 {
            for seat in Seat.allCases {
                let rack = match.table(for: seat).hand
                let passing = rack.filter { stage == 3 && seat == giver ? $0.kind == needed : !targets.contains($0.kind) }
                XCTAssertTrue(match.apply(.exchangeTiles(passing.prefix(3).map(\.id).sorted()), by: seat))
            }
        }
        XCTAssertEqual(match.table(for: viewer).americanCharlestonStage, 4)

        let app = try launchSavedMatch(match, arguments: ["-app.language", "en"], resumeLabel: "Resume Solo Game")
        let win = app.buttons["declare-win"]
        XCTAssertTrue(win.waitForExistence(timeout: 6))
        XCTAssertTrue(win.isHittable)
        XCTAssertTrue(app.buttons["american-second-charleston"].isHittable)
        capture("american-charleston-dealer-win")
        win.tap()
        XCTAssertTrue(app.buttons["view-scorecard"].waitForExistence(timeout: 7))
    }

    func testNewSoloSetupOmitsDeferredRulesAndResetsRememberedChoice() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        for (ruleset, query) in [(FuzhouRuleset.americanNMJL, "American"), (.wrightPatterson, "Wright")] {
            let app = XCUIApplication()
            app.launchArguments = ["-app.language", "en", "-play-access.archive.v1", "",
                                   "-solo-match.v2", "", "-solo.ruleset", ruleset.rawValue]
            app.launchForTesting()
            let entry = app.buttons["practice-entry"]
            XCTAssertTrue(entry.waitForExistence(timeout: 6))
            entry.tap()
            let picker = element("variant-picker", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, "Fuzhou Mahjong")
            XCTAssertTrue(app.buttons["start-solo-setup"].isEnabled)
            picker.tap()
            let search = app.textFields["variant-search"]
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
            app.typeText(query)
            XCTAssertTrue(app.staticTexts["No matching rulesets"].waitForExistence(timeout: 5))
            XCTAssertFalse(element("choose-\(ruleset.rawValue)", in: app).exists)
            app.terminate()
        }
    }

    private func exerciseBloodFlowExchange(in app: XCUIApplication) throws {
        let confirm = app.buttons["confirm-tile-exchange"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertFalse(app.staticTexts["Waiting for the first discard"].exists)
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
        var selected: Set<String> = []
        for expectedCount in 1...3 {
            let tile = try XCTUnwrap(tiles.allElementsBoundByIndex.first {
                $0.isEnabled && $0.isHittable && !selected.contains($0.identifier)
            })
            selected.insert(tile.identifier)
            tile.tap()
            XCTAssertEqual(app.staticTexts["exchange-selection-count"].label, "\(expectedCount)/3")
            XCTAssertEqual(confirm.isEnabled, expectedCount == 3)
        }
        capture("sichuan-blood-flow-exchange")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 6))
    }

    func testGesturePracticeTeachesDiscardAndChowWithoutStartingAHand() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo.gesturePracticeSeen", "false",
            "-appearance.mode", "light", "-table.boardStyle", "snowWhite", "-table.tileStyle", "porcelain",
            "-ui-test-rack-reduce-motion", "false",
        ]
        app.launchForTesting()

        let allowance = app.buttons["solo-remaining"]
        XCTAssertTrue(allowance.waitForExistence(timeout: 5))
        let initialAllowance = allowance.label
        let solo = app.buttons["practice-entry"]
        XCTAssertTrue(app.buttons["home-gesture-practice"].isHittable)
        solo.tap()
        let offer = app.buttons["solo-gesture-practice"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        offer.tap()
        let basic = app.buttons["gesture-practice-lesson-basic"]
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        basic.tap()

        let step = app.staticTexts["gesture-practice-step"]
        let instruction = app.staticTexts["gesture-practice-instruction"]
        let action = app.buttons["gesture-practice-action"]
        func expectStep(_ title: String) {
            XCTAssertTrue(step.waitForExistence(timeout: 5))
            XCTAssertEqual(step.label, title)
        }
        func handTile(_ suit: Suit, _ rank: Int) throws -> XCUIElement {
            let id = try XCTUnwrap(Tile.fullSet.first { $0.kind == TileKind(suit, rank) }).id
            return app.buttons["tile-\(id)"]
        }
        func drag(_ tile: XCUIElement, rise: CGFloat) {
            let start = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -rise)),
                        withVelocity: .slow, thenHoldForDuration: 0.4)
        }

        expectStep("向上滑出一张牌")
        let seven = try handTile(.bamboo, 7)
        drag(seven, rise: 76)
        expectStep("出牌成功")
        XCTAssertFalse(seven.exists)
        action.tap()
        expectStep("先预览，再取消")
        let three = try handTile(.circles, 3)
        let four = try handTile(.circles, 4)
        drag(four, rise: 76)
        expectStep("先预览，再取消")
        XCTAssertTrue(instruction.label.contains("太远或太快"))
        XCTAssertTrue(three.exists && four.exists)

        let rack = element("gesture-practice-rack", in: app).frame
        let window = app.windows.firstMatch.frame
        let grabbed = four.frame
        let width = grabbed.width - 1.5
        let height = width * 268 / 192
        let centerY = rack.minY - 6 - height / 2
        let stride = width * 1.065
        let grabbedEdge = grabbed.midX - width / 2
        let start = four.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let during = try screenshotDuringDrag(from: start, displacement: CGVector(dx: 0, dy: -18))
        capture("practice-held-chow", screenshot: during)
        let heldImage = try uprightImage(from: during)
        expectStep("现在试试吃牌")
        XCTAssertTrue(instruction.label.contains("再向上滑远一些"))
        XCTAssertTrue(three.exists && four.exists)
        let releasedImage = try uprightImage(from: XCUIScreen.main.screenshot())

        let offeredEdge = CGPoint(x: grabbedEdge - 2 * stride, y: centerY)
        let offeredColor: UInt32 = 0x215D61
        let offeredStroke = try matchingStroke(at: offeredEdge, color: offeredColor, in: heldImage, window: window)
        XCTAssertGreaterThan(offeredStroke, 0.2, "The offered tile appears in the held preview")
        XCTAssertLessThan(offeredStroke, 0.85, "The offered tile has a dashed outline")
        XCTAssertLessThan(try matchingStroke(at: offeredEdge, color: offeredColor, in: releasedImage, window: window), 0.1)
        for x in [grabbedEdge - stride, grabbedEdge] {
            let edge = CGPoint(x: x, y: centerY)
            let color: UInt32 = 0x176F88
            XCTAssertGreaterThan(try matchingStroke(at: edge, color: color, in: heldImage, window: window), 0.85,
                                 "Each contributing tile appears in the held preview")
            XCTAssertLessThan(try matchingStroke(at: edge, color: color, in: releasedImage, window: window), 0.1,
                              "Each preview tile disappears when the drag is canceled")
        }

        drag(four, rise: 76)
        expectStep("吃牌成功")
        XCTAssertFalse(three.exists || four.exists)
        app.buttons["gesture-practice-restart"].tap()
        expectStep("向上滑出一张牌")
        XCTAssertTrue(seven.exists)
        app.buttons["gesture-practice-close"].tap()
        app.buttons["gesture-practice-picker-close"].tap()
        app.buttons["cancel-solo-setup"].tap()
        XCTAssertTrue(allowance.waitForExistence(timeout: 5))
        XCTAssertEqual(allowance.label, initialAllowance)
        XCTAssertTrue(solo.label.contains("开始新牌局"))

        app.buttons["home-more"].tap()
        app.buttons["rules-entry"].tap()
        app.buttons["rule-contents"].tap()
        app.buttons["rule-contents-gesture-practice"].tap()
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        basic.tap()
        expectStep("向上滑出一张牌")
        action.tap()
        expectStep("出牌成功")
        action.tap()
        expectStep("先预览，再取消")
        XCTAssertEqual(action.label, "预览牌组")
        action.tap()
        XCTAssertEqual(action.label, "取消预览")
        let tableTiles = element("gesture-practice-table-tiles", in: app)
        XCTAssertEqual(tableTiles.value as? String, "牌友打出的牌是二筒。手牌是三筒和四筒。")
        let tapFrame = tableTiles.frame
        let tapWidth: CGFloat = 32
        let tapStride = tapWidth + 2
        let tapCenterY = tapFrame.maxY - tapWidth * 268 / 192 / 2
        let tapScreenshot = XCUIScreen.main.screenshot()
        capture("practice-tap-chow", screenshot: tapScreenshot)
        let tapImage = try uprightImage(from: tapScreenshot)
        let tapOfferedEdge = CGPoint(x: tapFrame.midX - tapStride - tapWidth / 2, y: tapCenterY)
        let tapOfferedStroke = try matchingStroke(at: tapOfferedEdge, color: offeredColor, in: tapImage, window: window)
        XCTAssertGreaterThan(tapOfferedStroke, 0.2, "The tap preview marks the offered tile")
        XCTAssertLessThan(tapOfferedStroke, 0.85, "The tap preview uses a dashed outline")
        for offset in [tapWidth / 2, tapStride + tapWidth / 2] {
            let edge = CGPoint(x: tapFrame.midX + offset, y: tapCenterY)
            XCTAssertLessThan(try matchingStroke(at: edge, color: offeredColor, in: tapImage, window: window), 0.1,
                              "The tap preview leaves the hand tiles unmarked")
        }
        action.tap()
        expectStep("现在试试吃牌")
        XCTAssertTrue(three.exists && four.exists)
        XCTAssertEqual(tableTiles.value as? String, "二筒")
        three.tap()
        XCTAssertEqual(action.label, "确认吃牌")
        XCTAssertEqual(instruction.label, "点「确认吃牌」，把这组顺子摆到桌面上。")
        action.tap()
        expectStep("吃牌成功")
        action.tap()
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        app.buttons["gesture-practice-picker-close"].tap()
        XCTAssertTrue(app.staticTexts["rule-lesson-title"].waitForExistence(timeout: 5))
    }

    func testHomeGesturePracticeRemainsAvailableWithASavedGame() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let saved = try match(seed: 1, after: 1)
        let drawn = try XCTUnwrap(saved.table(for: .south).drawn)
        let app = XCUIApplication()
        app.launchArguments = try savedMatchArguments(saved) +
            ["-solo-match.second.v1", "", "-solo.gesturePracticeSeen", "true"]
        app.launchForTesting()

        let practice = app.buttons["home-gesture-practice"]
        let resume = app.buttons["practice-entry"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        XCTAssertTrue(practice.isHittable)
        XCTAssertTrue(resume.label.contains("继续单机"))
        XCTAssertGreaterThan(practice.frame.minY, app.buttons["new-solo-game"].frame.maxY)
        XCTAssertGreaterThan(practice.frame.minY, app.buttons["nearby-entry"].frame.maxY)
        let allowance = app.buttons["solo-remaining"].label

        practice.tap()
        let basic = app.buttons["gesture-practice-lesson-basic"]
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        basic.tap()
        let close = app.buttons["gesture-practice-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["gesture-practice-step"].label, "向上滑出一张牌")
        close.tap()
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        app.buttons["gesture-practice-picker-close"].tap()
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["solo-remaining"].label, allowance)
        resume.tap()
        XCTAssertTrue(app.buttons["tile-\(drawn.id)"].waitForExistence(timeout: 5))
    }

    func testGesturePracticeMultipleChowsAcceptsEitherSequence() throws {
        continueAfterFailure = false
        let app = openHomeGesturePractice()
        let lesson = app.buttons["gesture-practice-lesson-multipleChows"]
        let step = app.staticTexts["gesture-practice-step"]
        let action = app.buttons["gesture-practice-action"]
        let low = app.buttons["gesture-practice-choice-lowChow"]
        let high = app.buttons["gesture-practice-choice-highChow"]
        let tableTiles = element("gesture-practice-table-tiles", in: app)
        let four = try XCTUnwrap(Tile.fullSet.first { $0.kind == TileKind(.circles, 4) })
        let fourButton = app.buttons["tile-\(four.id)"]

        lesson.tap()
        XCTAssertTrue(fourButton.waitForExistence(timeout: 5))
        swipePracticeTile(fourButton)
        XCTAssertTrue(low.waitForExistence(timeout: 5))
        XCTAssertTrue(high.exists)
        XCTAssertFalse(action.isEnabled)
        app.buttons["gesture-practice-cancel-choice"].tap()
        XCTAssertTrue(low.waitForNonExistence(timeout: 5))
        XCTAssertTrue(fourButton.exists)
        action.tap()

        low.tap()
        XCTAssertTrue(low.isSelected)
        high.tap()
        XCTAssertTrue(high.isSelected)
        XCTAssertEqual(action.label, "确认吃牌")
        capture("practice-chow-choices")
        action.tap()
        XCTAssertEqual(step.label, "吃牌成功")
        XCTAssertEqual(tableTiles.value as? String, "四筒、五筒和六筒")
        XCTAssertFalse(fourButton.exists)
        action.tap()

        XCTAssertTrue(lesson.waitForExistence(timeout: 5))
        lesson.tap()
        action.tap()
        low.tap()
        action.tap()
        XCTAssertEqual(step.label, "吃牌成功")
        XCTAssertEqual(tableTiles.value as? String, "三筒、四筒和五筒")
    }

    func testGesturePracticeKongAutomaticallyDrawsAReplacementBeforeDiscard() throws {
        continueAfterFailure = false
        let app = openHomeGesturePractice()
        let lesson = app.buttons["gesture-practice-lesson-kong"]
        XCTAssertTrue(lesson.waitForExistence(timeout: 5))
        capture("gesture-practice-picker")
        lesson.tap()
        let step = app.staticTexts["gesture-practice-step"]
        let action = app.buttons["gesture-practice-action"]
        let pung = app.buttons["gesture-practice-choice-pung"]
        let kong = app.buttons["gesture-practice-choice-kong"]
        let tableTiles = element("gesture-practice-table-tiles", in: app)
        let fives = Tile.fullSet.filter { $0.kind == TileKind(.circles, 5) }
        let fiveButtons = fives.dropFirst().map { app.buttons["tile-\($0.id)"] }
        let seven = try XCTUnwrap(Tile.fullSet.first { $0.kind == TileKind(.bamboo, 7) })
        let replacement = app.buttons["tile-\(seven.id)"]

        XCTAssertTrue(fiveButtons[0].waitForExistence(timeout: 5))
        swipePracticeTile(fiveButtons[0])
        XCTAssertTrue(pung.waitForExistence(timeout: 5))
        XCTAssertTrue(kong.exists)
        XCTAssertFalse(action.isEnabled)
        pung.tap()
        XCTAssertEqual(action.label, "确认碰牌")
        action.tap()
        XCTAssertEqual(step.label, "碰牌成功")
        XCTAssertEqual(tableTiles.value as? String, "五筒、五筒和五筒")
        XCTAssertEqual(fiveButtons.filter(\.exists).count, 1)
        XCTAssertFalse(replacement.exists)

        XCTAssertEqual(action.label, "试试明杠")
        action.tap()
        XCTAssertTrue(fiveButtons.allSatisfy(\.exists))
        fiveButtons[0].tap()
        kong.tap()
        XCTAssertEqual(action.label, "确认明杠")
        action.tap()
        XCTAssertEqual(step.label, "明杠后补摸")
        XCTAssertEqual(tableTiles.value as? String, "五筒、五筒、五筒和五筒")
        XCTAssertTrue(fiveButtons.allSatisfy { !$0.exists })
        XCTAssertTrue(replacement.waitForExistence(timeout: 5))
        XCTAssertEqual(replacement.label, "杠后补摸，七条")
        capture("practice-kong-replacement")
        swipePracticeTile(replacement)
        XCTAssertEqual(step.label, "补摸后出牌成功")
        XCTAssertFalse(replacement.exists)
        XCTAssertEqual(element("gesture-practice-replacement-discard", in: app).value as? String, "七条")
        action.tap()
        XCTAssertTrue(lesson.waitForExistence(timeout: 5))
    }

    func testSpanishGesturePracticeAndGoldRuleReadNaturallyAtLargeTextSize() {
        continueAfterFailure = false
        let app = openHomeGesturePractice(arguments: [
            "-AppleLanguages", "(es)", "-AppleLocale", "es_MX",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let lesson = app.buttons["gesture-practice-lesson-kong"]
        XCTAssertTrue(lesson.waitForExistence(timeout: 5))
        XCTAssertTrue(lesson.label.contains("¿Pung o kong?"), lesson.label)
        lesson.tap()
        let action = app.buttons["gesture-practice-action"]
        XCTAssertTrue(action.isHittable)
        XCTAssertEqual(action.label, "Elegir grupo")
        action.tap()
        let kong = app.buttons["gesture-practice-choice-kong"]
        XCTAssertTrue(kong.waitForExistence(timeout: 5))
        XCTAssertEqual(kong.label, "Kong abierto")
        let kongDescription = kong.value as? String ?? ""
        XCTAssertTrue(kongDescription.localizedCaseInsensitiveContains("cinco de círculos"), kongDescription)
        kong.tap()
        XCTAssertEqual(action.label, "Confirmar kong abierto")
        XCTAssertTrue(action.isHittable)
        capture("localization-spanish-practice-large-text")
        action.tap()
        XCTAssertEqual(action.label, "Descartar")
        action.tap()
        XCTAssertEqual(action.label, "Listo")
        action.tap()
        app.buttons["gesture-practice-picker-close"].tap()

        app.buttons["home-more"].tap()
        app.buttons["rules-entry"].tap()
        let contents = app.buttons["rule-contents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 5))
        contents.tap()
        app.buttons["Las fichas de oro y cómo ganar con ellas"].tap()
        let diagram = element("rob-gold-diagram", in: app)
        let guide = app.scrollViews.firstMatch
        for _ in 0..<10 where !diagram.isHittable {
            guide.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(diagram.isHittable, "Gold example \(diagram.frame), guide \(guide.frame)")
        XCTAssertEqual(diagram.label, "Ejemplo con fichas")
        let diagramDescription = diagram.value as? String ?? ""
        XCTAssertTrue(diagramDescription.localizedCaseInsensitiveContains("nueve de bambú"), diagramDescription)
        capture("localization-spanish-gold-diagram-large-text")
    }

    private func openHomeGesturePractice(arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", ""] + arguments
        app.launchForTesting()
        let practice = app.buttons["home-gesture-practice"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        practice.tap()
        return app
    }

    private func swipePracticeTile(_ tile: XCUIElement) {
        let start = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -76)),
                    withVelocity: .slow, thenHoldForDuration: 0.4)
    }

    func testFaceAndMaterialCombinationsAtPlaySize() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let base = try savedMatchArguments(match(seed: 29, after: 0))
        let combinations = [
            (board: "jadeWalnut", material: "porcelain", face: "photoMatched"),
            (board: "jadeWalnut", material: "porcelain", face: "minimal"),
            (board: "redwoodSuede", material: "paleJade", face: "traditional"),
            (board: "bronzeLeather", material: "creamBakelite", face: "minimal"),
            (board: "redwoodSuede", material: "redwood", face: "photoMatched"),
            (board: "snowWhite", material: "redwood", face: "minimal"),
            (board: "jadeWalnut", material: "redwood", face: "traditional"),
            (board: "jadeWalnut", material: "frostedGlass", face: "photoMatched"),
            (board: "jadeWalnut", material: "bambooPorcelain", face: "photoMatched"),
            (board: "jadeWalnut", material: "blackLacquer", face: "photoMatched"),
        ]
        for combination in combinations {
            app.launchArguments = base + [
                "-appearance.mode", "dark", "-table.boardStyle", combination.board,
                "-table.tileStyle", combination.material, "-table.tileFaceStyle", combination.face,
            ]
            app.launchForTesting()
            let practice = app.buttons["practice-entry"]
            XCTAssertTrue(practice.waitForExistence(timeout: 5))
            practice.tap()
            XCTAssertTrue(element("table-rack", in: app).waitForExistence(timeout: 5))
            XCTAssertTrue(element("latest-discard", in: app).waitForExistence(timeout: 5))
            capture("play-\(combination.face)-\(combination.material)")
            app.terminate()
        }
    }

    func testAppearanceChoicesAreIndependentAcrossModesAndRelaunch() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let launchArguments = try savedMatchArguments(match(seed: 29, after: 0))
        app.launchArguments = launchArguments + [
            "-table.boardStyle", "charcoal", "-table.tileStyle", "modern", "-table.tileFaceStyle", "unknown",
        ]
        app.launchForTesting()

        func openSettings() {
            app.buttons["home-more"].tap()
            app.buttons["设置"].tap()
            XCTAssertTrue(element("table-appearance-preview", in: app).waitForExistence(timeout: 5))
        }

        func choose(_ option: String, using id: String) {
            let picker = element(id, in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            if picker.value as? String != option {
                reveal(picker, in: app)
                picker.tap()
                let selection = app.buttons[option]
                XCTAssertTrue(selection.waitForExistence(timeout: 5))
                selection.tap()
            }
            XCTAssertEqual(picker.value as? String, option)
        }

        func settingsBrightness(capturing name: String) throws -> Int {
            let bar = app.navigationBars["设置"].frame
            let screenshot = XCUIScreen.main.screenshot()
            capture(name, screenshot: screenshot)
            let image = try XCTUnwrap(screenshot.image.cgImage)
            let scale = CGFloat(image.width) / app.frame.width
            // Sample the empty area between the leading edge and the centered title.
            let blank = CGRect(x: bar.minX + bar.width * 0.2, y: bar.midY, width: 4, height: 4)
            let sample = try XCTUnwrap(image.cropping(to: blank.applying(CGAffineTransform(scaleX: scale, y: scale))))
            var pixel = [UInt8](repeating: 0, count: 4)
            try pixel.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                                    bitsPerComponent: 8, bytesPerRow: 4,
                                                    space: CGColorSpaceCreateDeviceRGB(),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return pixel.prefix(3).map(Int.init).reduce(0, +) / 3
        }

        let display = "appearance-picker"
        let board = "board-style-picker"
        let material = "tile-material-picker"
        let face = "tile-face-style-picker"
        openSettings()
        XCTAssertEqual(element(board, in: app).value as? String, "自动")
        XCTAssertEqual(element(material, in: app).value as? String, "白釉瓷")
        XCTAssertEqual(element(face, in: app).value as? String, "实物经典")
        app.terminate()
        app.launchArguments = launchArguments
        app.launchForTesting()

        openSettings()
        choose("跟随系统", using: display)
        choose("自动", using: board)
        choose("自动", using: material)
        choose("实物经典", using: face)
        let systemBrightness = try settingsBrightness(capturing: "appearance-system-settings")
        choose("浅色", using: display)
        XCTAssertGreaterThan(try settingsBrightness(capturing: "appearance-light-settings"), 150)
        choose("深色", using: display)
        XCTAssertLessThan(try settingsBrightness(capturing: "appearance-dark-settings"), 110,
                          "An open Settings sheet should switch to Dark immediately.")
        choose("跟随系统", using: display)
        XCTAssertEqual(try settingsBrightness(capturing: "appearance-restored-system-settings"),
                       systemBrightness, accuracy: 20)

        choose("深色", using: display)
        choose("碧玉胡桃木", using: board)
        choose("白釉瓷", using: material)
        capture("settings-photoMatched-porcelain")
        choose("极简", using: face)
        XCTAssertEqual(element(material, in: app).value as? String, "白釉瓷")
        XCTAssertEqual(element(board, in: app).value as? String, "碧玉胡桃木")
        capture("settings-minimal-porcelain")
        choose("传统雕花", using: face)
        capture("settings-traditional-porcelain")
        choose("青白玉", using: material)
        choose("紫檀 · 烟灰绒", using: board)
        XCTAssertEqual(element(face, in: app).value as? String, "传统雕花")
        capture("settings-traditional-paleJade")
        choose("紫檀", using: material)
        capture("settings-traditional-redwood")

        choose("浅色", using: display)
        XCTAssertEqual(element(board, in: app).value as? String, "紫檀 · 烟灰绒")
        XCTAssertEqual(element(material, in: app).value as? String, "紫檀")
        XCTAssertEqual(element(face, in: app).value as? String, "传统雕花")
        app.terminate()
        app.launchForTesting()
        openSettings()
        XCTAssertEqual(element(display, in: app).value as? String, "浅色")
        XCTAssertEqual(element(board, in: app).value as? String, "紫檀 · 烟灰绒")
        XCTAssertEqual(element(material, in: app).value as? String, "紫檀")
        XCTAssertEqual(element(face, in: app).value as? String, "传统雕花")
    }

    func testClassicPreviewDrawsLabelsOnItsTiles() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        typealias Preview = (image: CGImage, bounds: CGRect)
        func previews(labels: String) throws -> (classic: Preview, symbols: Preview) {
            app.launchArguments = [
                "-app.language", "", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-appearance.mode", "light", "-table.tileFaceStyle", "photoMatched",
                "-table.tileStyle", "porcelain", "-table.tileLabels", labels,
            ]
            app.launch()
            app.buttons["language-option-es"].tap()
            app.buttons["language-confirm"].tap()
            let classic = app.buttons["onboarding-tile-photoMatched"]
            let symbols = app.buttons["onboarding-tile-numbersAndSymbols"]
            XCTAssertTrue(classic.waitForExistence(timeout: 5))
            XCTAssertTrue(symbols.isHittable)
            func preview(_ card: XCUIElement) throws -> Preview {
                (try uprightImage(from: card.screenshot()), CGRect(origin: .zero, size: card.frame.size))
            }
            let result = try (preview(classic), preview(symbols))
            capture("tile-face-preview-labels-\(labels)-es")
            app.terminate()
            return result
        }

        let off = try previews(labels: "off")
        let on = try previews(labels: "on")
        XCTAssertEqual(off.classic.bounds, on.classic.bounds)
        XCTAssertEqual(off.symbols.bounds, on.symbols.bounds)
        // The tile row is centered inside each card. Its upper half excludes the title below.
        func tileRow(in card: CGRect) -> CGRect {
            let width = min(106, card.width - 24)
            return CGRect(x: card.midX - width / 2, y: 12, width: width, height: (width - 6) / 4)
        }
        let row = tileRow(in: off.classic.bounds)
        let tileWidth = (row.width - 6) / 2
        for x in [row.minX, row.maxX - tileWidth] {
            let corner = CGRect(x: x + 1, y: row.minY + 1, width: tileWidth / 2, height: row.height - 1)
            func labelInk(in image: CGImage) throws -> Int {
                let pixels = try screenshotPixels(in: corner, image: image, window: off.classic.bounds).bytes
                return stride(from: 0, to: pixels.count, by: 4).count {
                    matchesColor(0x25323C, in: pixels, at: $0, tolerance: 12)
                }
            }
            XCTAssertGreaterThan(try labelInk(in: on.classic.image) - labelInk(in: off.classic.image), 6)
        }
        let symbolsMatch = try artworkMatch(in: tileRow(in: off.symbols.bounds), before: off.symbols.image,
                                           held: on.symbols.image, window: off.symbols.bounds)
        XCTAssertGreaterThan(symbolsMatch, 0.995)
    }

    func testTileLabelsApplyToTheRackAndPersistAcrossLanguages() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 1, after: 1)
        let classicFace = ["-table.tileFaceStyle", "photoMatched"]
        let app = try launchSavedMatch(fixture, arguments: classicFace + [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-appearance.mode", "light", "-table.tileStyle", "porcelain",
            "-table.boardStyle", "snowWhite",
        ], resumeLabel: "Resume Solo Game")
        let rack = element("table-rack", in: app)
        let rackTile = try XCTUnwrap(fixture.table(for: .south).hand.first { $0.kind == TileKind(.characters, 2) })
        let rackTileButton = app.buttons["tile-\(rackTile.id)"]

        func openTileLabels(in app: XCUIApplication, revealOption name: String) -> XCUIElement {
            XCTAssertTrue(element("table-rack", in: app).waitForExistence(timeout: 5))
            let settings = app.buttons["table-settings"]
            if settings.isHittable {
                settings.tap()
            } else {
                app.buttons["TopOverflowBarButtonItem"].tap()
                let option = app.buttons.matching(NSPredicate(format: "label IN %@", ["Settings", "Ajustes"])).firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 5))
                option.tap()
            }
            let picker = app.segmentedControls.firstMatch
            let option = picker.buttons[name]
            let settingsList = app.collectionViews.firstMatch
            XCTAssertTrue(settingsList.waitForExistence(timeout: 5))
            for _ in 0..<5 where !option.isHittable { settingsList.swipeUp() }
            XCTAssertTrue(option.isHittable)
            return picker
        }

        func closeSettings() {
            let done = app.buttons["Done"]
            for _ in 0..<4 where !done.isHittable { app.collectionViews.firstMatch.swipeDown() }
            XCTAssertTrue(done.isHittable)
            done.tap()
        }

        func labelInk(in area: CGRect, screenshot: XCUIScreenshot) throws -> Int {
            let pixels = try screenshotPixels(in: area, image: uprightImage(from: screenshot),
                                              window: app.windows.firstMatch.frame).bytes
            return stride(from: 0, to: pixels.count, by: 4).filter {
                matchesColor(0x25323C, in: pixels, at: $0, tolerance: 12)
            }.count
        }

        var picker = openTileLabels(in: app, revealOption: "Automatic")
        picker.buttons["Automatic"].tap()
        let preview = element("tile-labels-preview", in: app)
        expectValue(of: preview, in: ["On"], timeout: 10)
        picker.buttons["On"].tap()
        XCTAssertTrue(picker.buttons["On"].isSelected)
        closeSettings()
        XCTAssertTrue(rack.waitForExistence(timeout: 5))
        XCTAssertTrue(rackTileButton.exists)
        let tile = rackTileButton.frame
        let rankArea = CGRect(x: tile.minX + 2, y: tile.minY + 1, width: tile.width * 0.38, height: 16)
        let windAreas = [Seat.north, .east, .west].map { seat in
            let flowers = element("seat-flowers-\(seat.id)", in: app)
            XCTAssertTrue(flowers.exists)
            let strip = flowers.frame
            return (seat, CGRect(x: strip.minX + 14, y: strip.minY, width: strip.width - 14, height: 10))
        }
        let labelsOn = XCUIScreen.main.screenshot()
        capture("tile-labels-rack-on", screenshot: labelsOn)

        picker = openTileLabels(in: app, revealOption: "Off")
        picker.buttons["Off"].tap()
        expectValue(of: preview, in: ["Off"], timeout: 10)
        closeSettings()
        XCTAssertTrue(rack.waitForExistence(timeout: 5))
        let labelsOff = XCUIScreen.main.screenshot()
        capture("tile-labels-rack-off", screenshot: labelsOff)
        XCTAssertGreaterThan(try labelInk(in: rankArea, screenshot: labelsOn)
                             - labelInk(in: rankArea, screenshot: labelsOff), 12,
                             "On should draw rank ink on the live rack.")
        let artworkArea = CGRect(x: tile.minX + tile.width / 4, y: tile.midY,
                                 width: tile.width / 2, height: tile.height / 4)
        let unchangedArtwork = try artworkMatch(in: artworkArea, before: uprightImage(from: labelsOff),
                                               held: uprightImage(from: labelsOn), window: app.windows.firstMatch.frame)
        XCTAssertEqual(unchangedArtwork, 1, accuracy: 0.001,
                       "Changing Tile Labels should keep the original tile markings in place.")
        for (seat, area) in windAreas {
            XCTAssertGreaterThan(try labelInk(in: area, screenshot: labelsOn)
                                 - labelInk(in: area, screenshot: labelsOff), 6,
                                 "On should draw wind initials in \(seat)'s flower strip.")
        }
        app.terminate()

        let spanish = try launchSavedMatch(fixture, arguments: classicFace + [
            "-AppleLanguages", "(es)", "-AppleLocale", "es_MX",
        ], resumeLabel: "Continuar partida individual")
        let spanishPicker = openTileLabels(in: spanish, revealOption: "Automático")
        let spanishPreview = element("tile-labels-preview", in: spanish)
        expectValue(of: spanishPreview, in: ["Ocultar"], timeout: 10)
        spanishPicker.buttons["Mostrar"].tap()
        expectValue(of: spanishPreview, in: ["Mostrar"], timeout: 10)
        spanishPicker.buttons["Automático"].tap()
        expectValue(of: spanishPreview, in: ["Mostrar"], timeout: 10)
        capture("tile-labels-settings-es")
    }

    func testNumbersAndSymbolsPickerAndLiveRack() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 1, after: 1)
        let state = fixture.table(for: .south)
        let gold = try XCTUnwrap(state.hand.first(where: state.isGold))
        let app = XCUIApplication()
        let base = try savedMatchArguments(fixture)
        app.launchArguments = base + ["-app.language", "en", "-table.tileStyle", "porcelain"]
        app.launchForTesting()

        func openSettings(_ title: String) {
            app.buttons["home-more"].tap()
            app.buttons[title].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        }

        func scrollTo(_ target: XCUIElement, upward: Bool = true) {
            let list = app.collectionViews.firstMatch
            for _ in 0..<5 where !target.exists || !target.isHittable {
                if upward { list.swipeUp() } else { list.swipeDown() }
            }
            XCTAssertTrue(target.isHittable, target.debugDescription)
        }

        let face = element("tile-face-style-picker", in: app)
        func chooseFace(_ name: String, upward: Bool = true) {
            scrollTo(face, upward: upward)
            if face.value as? String != name {
                face.tap()
                app.buttons[name].tap()
            }
            XCTAssertEqual(face.value as? String, name)
        }

        func playAndCapture(_ name: String) {
            app.buttons["practice-entry"].tap()
            let tile = app.buttons["tile-\(gold.id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            tile.tap()
            XCTAssertTrue(tile.isSelected)
            capture(name)
        }

        openSettings("Settings")
        chooseFace("Classic")
        let labels = app.segmentedControls.firstMatch
        scrollTo(labels.buttons["Off"])
        labels.buttons["Off"].tap()
        chooseFace("Numbers & Symbols", upward: false)
        scrollTo(element("tile-labels-built-in", in: app))
        XCTAssertFalse(app.buttons["Off"].exists)
        capture("numbers-symbols-picker-en")
        app.buttons["Done"].tap()
        playAndCapture("numbers-symbols-porcelain-en")

        app.terminate()
        app.launchArguments = base + ["-app.language", "es", "-table.tileStyle", "blackLacquer"]
        app.launchForTesting()
        openSettings("Ajustes")
        scrollTo(face)
        XCTAssertEqual(face.value as? String, "Números y símbolos")
        app.buttons["Listo"].tap()
        playAndCapture("numbers-symbols-lacquer-es")

        app.terminate()
        app.launchForTesting()
        openSettings("Ajustes")
        chooseFace("Clásico")
        scrollTo(labels.buttons["Ocultar"])
        XCTAssertTrue(labels.buttons["Ocultar"].isSelected)
        labels.buttons["Automático"].tap()
    }

    func testAppearanceRowsSupportSingleAndMultiChoiceSwipes() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchForTesting()
        app.buttons["home-more"].tap()
        app.buttons["设置"].tap()

        let preview = element("table-appearance-preview", in: app)
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(preview.frame.height, 150)
        capture("turntables-ready")

        let pickers = [
            (id: "appearance-picker", options: ["跟随系统", "浅色", "深色"]),
            (id: "board-style-picker", options: ["自动", "碧玉胡桃木", "雪白 · 白瓷", "墨蓝 · 枪灰金属",
                                                "紫檀 · 烟灰绒", "古铜 · 马鞍革"]),
            (id: "tile-material-picker", options: ["自动", "暖白", "白釉瓷", "牙白 · 紫檀拼", "紫檀", "青白玉",
                                                  "奶油电木", "冰蓝琉璃", "竹背瓷面", "缎面黑漆"]),
            (id: "tile-face-style-picker", options: ["实物经典", "极简", "传统雕花", "数字与图案"]),
        ]
        for (id, options) in pickers {
            let picker = element(id, in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            reveal(picker, in: app)
            if picker.value as? String != options[0] {
                picker.tap()
                app.buttons[options[0]].tap()
            }
            XCTAssertEqual(picker.value as? String, options[0])

            let hasArc = id != "appearance-picker"
            let swipeArea = element("\(id)-\(hasArc ? "arc" : "swipe")", in: app)
            reveal(swipeArea, in: app)
            let previewFrame = preview.frame
            let span: CGFloat = hasArc ? 0.24 : 0.28
            swipeChoice(swipeArea, forward: false, span: span, velocity: .slow)
            expectValue(of: picker, in: [options[options.count - 1]])
            swipeChoice(swipeArea, forward: true, span: span, velocity: .slow)
            expectValue(of: picker, in: [options[0]])
            swipeChoice(swipeArea, forward: true, span: span, velocity: .slow)
            expectValue(of: picker, in: [options[1]])
            swipeChoice(swipeArea, forward: false, span: 0.72, velocity: .fast)
            expectValue(of: picker, in: Array(options.dropFirst(2)))
            XCTAssertEqual(preview.frame, previewFrame, "Turning \(id) should keep the preview in place.")

            if hasArc {
                guard let current = options.firstIndex(of: picker.value as? String ?? "") else {
                    XCTFail("Unknown selection for \(id).")
                    return
                }
                XCTAssertFalse(app.buttons["\(id)-previous"].exists)
                XCTAssertFalse(app.buttons["\(id)-next"].exists)
                swipeArea.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
                expectValue(of: picker, in: [options[(current + 1) % options.count]])
            }
        }

        let faceArc = element("tile-face-style-picker-arc", in: app)
        capture("turntables-selected")
        let faceValue = faceArc.value as? String
        let startY = faceArc.frame.midY
        let start = faceArc.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)))
        XCTAssertLessThan(faceArc.frame.midY, startY - 30, "Vertical swipes should scroll settings.")
        XCTAssertEqual(faceArc.value as? String, faceValue)
    }

    func testChangeAppearanceWithoutLeavingTheTable() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 1, after: 1)
        let app = try launchSavedMatch(fixture)
        let settings = app.buttons["table-settings"]
        let table = element("table-surface", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        let discard = app.buttons["discard-action"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        let boardFrame = table.frame
        let handTile = try XCTUnwrap(fixture.table(for: .south).hand.first)

        settings.tap()
        let title = app.navigationBars["设置"]
        let face = element("tile-face-style-picker", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        reveal(face, in: app)
        let selection = face.value as? String == "极简" ? "传统雕花" : "极简"
        face.tap()
        app.buttons[selection].tap()
        expectValue(of: face, in: [selection])
        capture("settings-from-table")

        title.buttons["完成"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(table.exists)
        XCTAssertTrue(app.buttons["tile-\(handTile.id)"].exists)
        XCTAssertTrue(discard.isHittable)
        assertFrames([table.frame], match: [boardFrame], labels: ["board"])
        capture("table-after-settings")

        settings.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(face.value as? String, selection)
    }

    private func reveal(_ control: XCUIElement, in app: XCUIApplication) {
        let top = app.frame.minY + 95
        let bottom = app.frame.maxY - 40
        for _ in 0..<4 {
            let y = control.frame.midY
            if control.isHittable && (top...bottom).contains(y) { return }
            let below = y > (top + bottom) / 2
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: below ? 0.77 : 0.30))
            start.press(forDuration: 0.05,
                        thenDragTo: start.withOffset(CGVector(dx: 0, dy: below ? -120 : 120)),
                        withVelocity: .slow, thenHoldForDuration: 0)
        }
        XCTAssertTrue(control.isHittable && (top...bottom).contains(control.frame.midY))
    }

    private func expectValue(of picker: XCUIElement, in values: [String], timeout: TimeInterval = 3) {
        let selected = expectation(for: NSPredicate(format: "value IN %@", values), evaluatedWith: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: timeout), .completed,
                       "Expected \(picker.identifier) to select one of \(values), got \(picker.value ?? "none").")
    }

    private func swipeChoice(_ picker: XCUIElement, forward: Bool, span: CGFloat, velocity: XCUIGestureVelocity) {
        let left = picker.coordinate(withNormalizedOffset: CGVector(dx: (1 - span) / 2, dy: 0.5))
        let right = picker.coordinate(withNormalizedOffset: CGVector(dx: (1 + span) / 2, dy: 0.5))
        let (start, end) = forward ? (right, left) : (left, right)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: 0)
    }

    func testCustomRulesPreviewUpdatesForDraftChoices() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "-table.custom-rulesets.v1", "<5b5d>", "-solo.ruleset", "pureSuit"]
        app.launchForTesting()

        app.buttons["practice-entry"].tap()
        let menu = app.buttons["custom-rules-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["manage-custom-rules"].tap()
        app.buttons["add-custom-rules"].tap()

        let indicators = element("custom-gold-indicators", in: app)
        XCTAssertTrue(indicators.waitForExistence(timeout: 5))
        indicators.tap()
        app.buttons["万筒条与风牌"].tap()
        XCTAssertTrue(element("custom-gold-explanation", in: app).label.contains("东、南、西、北"))

        let payment = element("custom-discard-payment", in: app)
        XCTAssertTrue(payment.waitForExistence(timeout: 5))
        for _ in 0..<3 where !payment.isHittable { app.swipeUp() }
        payment.tap()
        app.buttons["其余三家各付分"].tap()
        XCTAssertTrue(element("custom-payment-example", in: app).label.contains("赢家得 60 分"))

        let flush = element("custom-flush-rule", in: app)
        for _ in 0..<3 where !flush.isHittable { app.swipeUp() }
        XCTAssertTrue(flush.isHittable)
        let initialEstimate = element("custom-flush-estimate", in: app).label
        flush.tap()
        app.buttons["金按牌面"].tap()
        XCTAssertNotEqual(element("custom-flush-estimate", in: app).label, initialEstimate)

        let stacking = app.switches["叠加特殊加分"]
        for _ in 0..<3 where !stacking.isHittable { app.swipeUp() }
        XCTAssertTrue(stacking.isHittable)
        stacking.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        capture("custom-rules-examples")
        let bonus = element("custom-bonus-example", in: app)
        let combined = expectation(for: NSPredicate(format: "label CONTAINS %@", "加 300 分"), evaluatedWith: bonus)
        XCTAssertEqual(XCTWaiter.wait(for: [combined], timeout: 4), .completed, bonus.label)
        let reference = app.buttons["custom-rules-reference"]
        for _ in 0..<3 where !reference.isHittable { app.swipeUp() }
        reference.tap()
        let title = app.staticTexts["ruleset-details-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "自定义规则预览")
        let method = app.staticTexts["rule-odds-method"]
        for _ in 0..<3 where !method.isHittable { app.swipeUp() }
        XCTAssertTrue(method.label.contains("17 张随机牌"))
        XCTAssertTrue(app.staticTexts["ruleset-gold-detail"].label.contains("东、南、西、北"))
        XCTAssertTrue(element("rule-odds-robGold", in: app).exists)
        XCTAssertTrue(element("rule-odds-pureSuit", in: app).exists)
        capture("custom-rules-odds")
    }

    func testCreateAndReuseTwoCustomRulesets() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let existing = (1...3).map { FuzhouHouseRules(name: "Existing \($0)") }
        let fixture = try JSONEncoder().encode(existing).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = ["-play-access.archive.v1", "", "-table.custom-rulesets.v1", "<\(fixture)>"]
        let suffix = UUID().uuidString.prefix(4)
        let family = "Family \(suffix)"
        let friends = "Friends \(suffix)"
        app.launchForTesting()

        app.buttons["practice-entry"].tap()
        let menu = app.buttons["custom-rules-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["manage-custom-rules"].tap()
        let add = app.buttons["add-custom-rules"]
        for name in [family, friends] {
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            let field = app.textFields["custom-rules-name"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(name)
            if name == family { app.switches["流局连庄"].tap() }
            app.buttons["save-custom-rules"].tap()
        }
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled)
        XCTAssertTrue(app.staticTexts["custom-rules-limit"].exists)
        app.buttons["完成"].tap()
        XCTAssertTrue(menu.label.contains(friends))
        let bonus = app.switches["pure-suit-bonus"]
        XCTAssertFalse(bonus.exists)
        menu.tap()
        app.buttons["use-standard-rules"].tap()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-play-access.archive.v1", ""]
        app.launchForTesting()
        app.buttons["practice-entry"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        XCTAssertTrue(app.buttons[friends].exists)
        app.buttons[family].tap()
        app.buttons["start-solo-setup"].tap()
        let skip = app.buttons["skip-opening"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        app.buttons["table-rules"].tap()
        let activeRules = app.staticTexts["active-ruleset"]
        XCTAssertTrue(activeRules.waitForExistence(timeout: 5))
        XCTAssertTrue(activeRules.label.contains(family))
    }

    func testNewSoloRulesetSelectionDoesNotChangeAnActiveMatch() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "-solo.customRulesetID", "",
                               "-solo.ruleset", "oldThree", "-solo-match.v2", "", "-solo-match.second.v1", ""]
        app.launchForTesting()

        XCTAssertTrue(app.buttons["practice-entry"].waitForExistence(timeout: 5))
        let bonus = app.switches["pure-suit-bonus"]
        XCTAssertFalse(bonus.exists)
        capture("home-new-player")
        app.buttons["practice-entry"].tap()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        let bonusSwitch = bonus.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        let start = app.buttons["start-solo-setup"]
        let rulesDetails = app.buttons["selected-ruleset-details"]
        let cancelSetup = app.buttons["cancel-solo-setup"]
        XCTAssertTrue(start.isHittable)
        XCTAssertGreaterThanOrEqual(start.frame.height, 50)
        XCTAssertLessThan(start.frame.minY - rulesDetails.frame.maxY, 36)
        XCTAssertGreaterThan(cancelSetup.frame.midY, app.frame.height * 0.35)
        if bonus.value as? String == "1" { bonusSwitch.tap() }
        XCTAssertEqual(bonus.value as? String, "0")
        capture("compact-solo-setup")
        rulesDetails.tap()
        let title = app.staticTexts["ruleset-details-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "清一色不加分")
        let details = app.staticTexts["ruleset-pattern-detail"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.label.contains("清一色按普通胡牌计分"))
        app.buttons["完成"].tap()
        start.tap()
        let skip = app.buttons["skip-opening"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        app.buttons["table-rules"].tap()
        let activeRules = app.staticTexts["active-ruleset"]
        XCTAssertTrue(activeRules.waitForExistence(timeout: 5))
        XCTAssertTrue(activeRules.label.contains("清一色不加分"))
        app.buttons["完成"].tap()
        app.buttons["BackButton"].tap()

        let newGame = app.buttons["new-solo-game"]
        XCTAssertTrue(newGame.waitForExistence(timeout: 5))
        for button in [app.buttons["practice-entry"], newGame, app.buttons["nearby-entry"]] {
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 60)
        }
        capture("home-saved-game")
        newGame.tap()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        XCTAssertEqual(bonus.value as? String, "0")
        bonusSwitch.tap()
        XCTAssertEqual(bonus.value as? String, "1")
        app.buttons["selected-ruleset-details"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "清一色加分")
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.label.contains("清一色有特殊加分"))
        app.buttons["完成"].tap()
        cancelSetup.tap()
        XCTAssertTrue(cancelSetup.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["practice-entry"].label.contains("清一色不加分"))
        app.buttons["practice-entry"].tap()
        app.buttons["table-rules"].tap()
        XCTAssertTrue(activeRules.waitForExistence(timeout: 5))
        XCTAssertTrue(activeRules.label.contains("清一色不加分"))
        app.buttons["rule-contents"].tap()
        app.buttons["tutorial-ruleset-details"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "清一色不加分")
    }

    func testAuditRegressionSavedTableRuleDetailsDistinguishNewGameRules() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(FuzhouMatch())) as? [String: Any])
        archive.removeValue(forKey: "resetsStreakOnPassingDraw")
        let older = try JSONDecoder().decode(FuzhouMatch.self, from: JSONSerialization.data(withJSONObject: archive))
        app.launchArguments = try savedMatchArguments(older) + ["-solo.ruleset", "pureSuit", "-solo.customRulesetID", ""]
        app.launchForTesting()

        let savedRules = app.buttons["saved-solo-rules"]
        XCTAssertTrue(savedRules.waitForExistence(timeout: 5))
        savedRules.tap()
        let oldText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "两种情况都把连庄次数加一")).firstMatch
        XCTAssertTrue(oldText.waitForExistence(timeout: 5))
        app.buttons["完成"].tap()

        app.buttons["new-solo-game"].tap()
        app.buttons["selected-ruleset-details"].tap()
        let newText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "流局换下家坐庄，连庄次数归零")).firstMatch
        XCTAssertTrue(newText.waitForExistence(timeout: 5))
    }

    func testLegacySaveResumesInSpanishAndNewTableOffersCurrentRules() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = try savedMatchArguments(FuzhouMatch(ruleset: .legacy)) +
            ["-solo.ruleset", "legacy", "-solo.customRulesetID", "", "-AppleLanguages", "(es)", "-AppleLocale", "es_MX"]
        app.launchForTesting()

        let practice = app.buttons["practice-entry"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        XCTAssertTrue(practice.label.contains("Continuar partida individual"))
        XCTAssertTrue(practice.label.contains("Reglas anteriores"))
        practice.tap()
        XCTAssertTrue(element("table-surface", in: app).waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        app.buttons["new-solo-game"].tap()
        let bonus = app.switches["pure-suit-bonus"]
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        XCTAssertEqual(bonus.value as? String, "1")
        let newDetails = app.buttons["selected-ruleset-details"]
        newDetails.tap()
        let title = app.staticTexts["ruleset-details-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Bonificación de un solo palo")
    }

    func testTwoSavedTablesRemainUntilThePlayerConfirmsWhichToKeep() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let first = FuzhouMatch(ruleset: .oldThree)
        let second = try olderSaveWithDecidedDiscard(houseRules: .init(name: "Family", discardPayment: .allOpponents))
        var settled = second
        XCTAssertTrue(settled.settleRestoredDiscard())
        let expectedScore = settled.scores[Seat.south.id]
        XCTAssertLessThan(expectedScore, 0)
        let secondSave = try JSONEncoder().encode(second).map { String(format: "%02x", $0) }.joined()
        app.launchArguments = try savedMatchArguments(first) + ["-solo-match.second.v1", "<\(secondSave)>"]
        app.launchForTesting()

        let keepFirst = app.buttons["keep-first-solo"]
        let keepSecond = app.buttons["keep-second-solo"]
        XCTAssertTrue(keepFirst.waitForExistence(timeout: 5))
        XCTAssertTrue(keepFirst.label.contains("清一色不加分"))
        XCTAssertTrue(keepSecond.label.contains("Family"))
        XCTAssertTrue(keepSecond.label.contains("\(expectedScore)分"))
        XCTAssertFalse(app.buttons["practice-entry"].exists)
        keepFirst.tap()
        let prompt = app.alerts["保留这张牌桌？"]
        let confirm = prompt.buttons["confirm-save-choice"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        prompt.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        XCTAssertTrue(keepFirst.exists && keepSecond.exists)
        keepSecond.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        let resume = app.buttons["practice-entry"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.label.contains("Family"))
        XCTAssertTrue(app.buttons["new-solo-game"].exists)
        XCTAssertFalse(keepFirst.exists || keepSecond.exists)
        resume.tap()
        XCTAssertTrue(app.buttons["view-scorecard"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["table-score-delta"].label, "本局积分变化 \(expectedScore)")
    }

    func testThrowKeepsRackInPlaceAndConfirmsGoldBeforeDiscarding() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 1, after: 1)
        let state = fixture.table(for: .south)
        let drawn = try XCTUnwrap(state.drawn)
        let heldGold = try XCTUnwrap(state.hand.dropFirst(8).first(where: state.isGold))
        let app = try launchSavedMatch(fixture)
        let table = element("table-surface", in: app)
        let rack = element("table-rack", in: app)
        let actions = element("table-actions", in: app)
        let dock = element("drawn-tile-dock", in: app)
        let discard = app.buttons["discard-action"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        let anchors = [table, rack] + Seat.allCases.map { element("seat-score-\($0.id)", in: app) }
        let frames = anchors.map(\.frame)
        let isSplit = element("table-region", in: app).exists
        let isIPadDockInRack = UIDevice.current.userInterfaceIdiom == .pad
            && rack.descendants(matching: .any).matching(identifier: "drawn-tile-dock").firstMatch.exists
        assertContains(table.frame, actions.frame)
        if isSplit {
            assertContains(app.windows.firstMatch.frame, dock.frame)
            XCTAssertFalse(table.frame.intersects(dock.frame))
        } else if isIPadDockInRack {
            assertContains(rack.frame, dock.frame)
        } else {
            assertContains(table.frame, dock.frame)
        }
        let handCenterX = isSplit || isIPadDockInRack ? rack.frame.midX : table.frame.midX
        XCTAssertGreaterThan(dock.frame.midX, handCenterX)
        if !isIPadDockInRack { XCTAssertLessThan(dock.frame.maxY, rack.frame.minY) }
        capture("turn-actions-and-drawn-dock")

        let drawnTile = app.buttons["tile-\(drawn.id)"]
        let drawnCenter = drawnTile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        drawnCenter.press(forDuration: 0.1, thenDragTo: drawnCenter.withOffset(CGVector(dx: 0, dy: -16)))
        XCTAssertTrue(drawnTile.exists)
        let horizontalSwipe = CGVector(dx: -100, dy: -10)
        drawnCenter.press(forDuration: 0.1, thenDragTo: drawnCenter.withOffset(horizontalSwipe))
        XCTAssertTrue(drawnTile.exists)
        XCTAssertTrue(discard.isHittable)

        let goldTile = app.buttons["tile-\(heldGold.id)"]
        let goldCenter = goldTile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        goldCenter.press(forDuration: 0.1, thenDragTo: goldCenter.withOffset(CGVector(dx: 0, dy: -142)))
        let confirm = app.alerts.buttons["confirm-gold-discard"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(goldTile.exists)

        let inward = handCenterX - drawnTile.frame.midX
        let inwardSwipe = CGVector(dx: inward, dy: -abs(inward) * 0.62)
        drawnCenter.press(forDuration: 0.1, thenDragTo: drawnCenter.withOffset(inwardSwipe),
                          withVelocity: .slow, thenHoldForDuration: 0.15)
        XCTAssertTrue(drawnTile.waitForNonExistence(timeout: 3))
        XCTAssertTrue(element("latest-discard", in: app).label.contains("你打出"))
        XCTAssertTrue(discard.waitForNonExistence(timeout: 3))
        assertFrames(anchors.map(\.frame), match: frames,
                     labels: ["board", "rack"] + Seat.allCases.map { "seat \($0.id)" })
    }

    func testTianjinWarnsBeforeDiscardingAWildcard() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let opening = (1...128).lazy.compactMap { seed -> (FuzhouMatch, Tile)? in
            var random = FixtureRandom(seed: UInt64(seed))
            let match = FuzhouMatch(using: &random, ruleset: .tianjin)
            let table = match.table(for: .south)
            guard table.current == .south,
                  let wildcard = (table.hand + [table.drawn].compactMap { $0 }).first(where: { tile in
                      table.wildcardKinds?.contains(tile.kind) == true
                  }) else { return nil }
            return (match, wildcard)
        }.first
        let (match, wildcard) = try XCTUnwrap(opening)
        let app = try launchSavedMatch(match, arguments: ["-app.language", "zh-Hans"])
        let tile = app.buttons["tile-\(wildcard.id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let discard = app.buttons["discard-action"]
        XCTAssertTrue(discard.isEnabled)
        discard.tap()
        let confirm = app.alerts.buttons.matching(identifier: "confirm-tianjin-wildcard-discard").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts["打出这张混儿后，本局不能和牌。"].exists)
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tile.exists)
        discard.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(tile.waitForNonExistence(timeout: 5))
    }

    func testKongPreviewLocksOrdinaryDiscardAndKeepsMeldSwipe() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 233662, after: 4)
        let table = fixture.table(for: .south)
        let drawn = try XCTUnwrap(table.drawn)
        let kongs = table.moves.compactMap { move -> [Tile.ID]? in
            if case .meld(.concealedKong, let ids) = move { return ids }
            return nil
        }
        XCTAssertEqual(kongs.count, 2)
        XCTAssertFalse(kongs.joined().contains(drawn.id))

        let app = try launchSavedMatch(fixture)
        let discard = app.buttons["discard-action"]
        let kong = app.buttons["table-move-kong"]
        let drawnTile = app.buttons["tile-\(drawn.id)"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        XCTAssertTrue(discard.isEnabled)
        kong.tap()
        XCTAssertTrue(!discard.exists || !discard.isEnabled)
        app.buttons["meld-option-1"].tap()
        XCTAssertTrue(!discard.exists || !discard.isEnabled)
        XCTAssertFalse(drawnTile.isEnabled)
        assertHighlighted(Set(kongs[1]), in: table.hand, app: app)

        let drawnCenter = drawnTile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        drawnCenter.press(forDuration: 0.08, thenDragTo: drawnCenter.withOffset(CGVector(dx: 0, dy: -90)))
        XCTAssertTrue(drawnTile.exists)
        XCTAssertTrue(app.buttons["confirm-meld"].isEnabled)
        app.buttons["cancel-meld-preview"].tap()
        XCTAssertTrue(discard.isEnabled)

        kong.tap()
        app.buttons["meld-option-1"].tap()
        let tile = app.buttons["tile-\(try XCTUnwrap(kongs[1].first))"]
        let tileCenter = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        tileCenter.press(forDuration: 0.08, thenDragTo: tileCenter.withOffset(CGVector(dx: 0, dy: -90)))
        let meldID = try XCTUnwrap(kongs[1].min())
        XCTAssertTrue(element("table-meld-\(meldID)", in: app).waitForExistence(timeout: 5))
    }

    func testMultipleClaimActionsLeaveTheDiscardVisibleInBothOrientations() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let fixture = try match(seed: 193, after: 1)
        let state = fixture.table(for: .south)
        let app = try launchSavedMatch(fixture)
        let table = element("table-surface", in: app)
        let actions = element("table-actions", in: app)
        let discard = element("latest-discard", in: app)
        let seatScores = Seat.allCases.map { element("seat-score-\($0.id)", in: app) }
        let pass = app.buttons["table-move-pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 5))

        // A folded Duo can present a wide window when the device is upright.
        let window = app.windows.firstMatch
        let portraitFrame = window.frame
        let portraitIsWide = portraitFrame.width > portraitFrame.height
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let landscape = orientation == .landscapeLeft
            let resized = NSPredicate { _, _ in
                let frame = window.frame
                return (frame.width > frame.height) == (landscape != portraitIsWide)
            }
            XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: resized, evaluatedWith: app)], timeout: 5), .completed)
            for label in ["chow", "pung", "kong", "pass"] {
                XCTAssertTrue(app.buttons["table-move-\(label)"].isHittable, label)
            }
            assertContains(table.frame, actions.frame)
            XCTAssertTrue(discard.exists)
            XCTAssertFalse(actions.frame.intersects(discard.frame))
            capture(landscape ? "multiple-claims-landscape" : "multiple-claims-portrait")

            let anchors = [table, element("table-rack", in: app), discard] + seatScores
            let labels = ["board", "rack", "discard"] + Seat.allCases.map { "seat \($0.id)" }
            let before = anchors.map(\.frame)
            app.buttons["table-move-pung"].tap()
            XCTAssertTrue(app.buttons["confirm-meld"].waitForExistence(timeout: 5))
            let picker = element("meld-picker-scroll", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertFalse(picker.frame.intersects(discard.frame))
            assertFrames([anchors[1].frame], match: [before[1]], labels: ["rack"])
            app.buttons["cancel-meld-preview"].tap()
            assertFrames(anchors.map(\.frame), match: before, labels: labels)
        }
        func rackIDs(for kind: MeldKind) throws -> [Tile.ID] {
            try XCTUnwrap(state.moves.compactMap { move -> [Tile.ID]? in
                if case .meld(let candidate, let ids) = move, candidate == kind { return ids }
                return nil
            }.first)
        }
        let pungIDs = try rackIDs(for: .pung)
        let kongIDs = try rackIDs(for: .openKong)
        for (label, ids, count) in [("pung", pungIDs, 2), ("kong", kongIDs, 3)] {
            XCTAssertEqual(ids.count, count)
            app.buttons["table-move-\(label)"].tap()
            let confirm = app.buttons["confirm-meld"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            let picker = element("meld-picker-scroll", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertFalse(picker.frame.intersects(discard.frame))
            XCTAssertTrue(pass.isHittable)
            assertHighlighted(Set(ids), in: state.hand, app: app)
            let chow = app.buttons["table-move-chow"]
            XCTAssertTrue(chow.isHittable)
            chow.tap()
            XCTAssertEqual(confirm.label, "确认吃牌")
            XCTAssertTrue(app.buttons["table-move-pung"].isHittable)
            app.buttons["cancel-meld-preview"].tap()
        }

        let third = try XCTUnwrap(kongIDs.first { !pungIDs.contains($0) })
        let duplicate = app.buttons["tile-\(third)"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        duplicate.press(forDuration: 0.08, thenDragTo: duplicate.withOffset(CGVector(dx: 0, dy: -80)))
        XCTAssertTrue(app.buttons["meld-option-0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm-meld"].isEnabled)
        let labels = ["meld-option-0", "meld-option-1"].map { app.buttons[$0].firstMatch.label }
        XCTAssertTrue(labels.contains { $0.hasPrefix("碰") }, "Options: \(labels)")
        XCTAssertTrue(labels.contains { $0.hasPrefix("明杠") }, "Options: \(labels)")
    }

    func testEitherIdenticalTileCanStartTheSameChow() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 1, after: 5)
        let state = fixture.table(for: .south)
        let threes = state.hand.filter { $0.kind == TileKind(.characters, 3) }
        XCTAssertEqual(threes.count, 2)
        let chow = try XCTUnwrap(state.moves.first { move in
            guard case .meld(.chow, let ids) = move else { return false }
            return threes.contains { ids.contains($0.id) }
        })
        guard case .meld(_, let ids) = chow else { return XCTFail("Expected the 3–4–5 Chow") }
        let canonical = try XCTUnwrap(threes.first { ids.contains($0.id) })
        let duplicate = try XCTUnwrap(threes.first { !ids.contains($0.id) })

        for tile in [duplicate, canonical] {
            let app = try launchSavedMatch(fixture)
            let button = app.buttons["tile-\(tile.id)"]
            XCTAssertTrue(button.isEnabled)
            button.tap()
            assertHighlighted(Set(ids), in: state.hand, app: app)
            app.buttons["cancel-meld-preview"].tap()
            let start = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -92)),
                        withVelocity: .default, thenHoldForDuration: 0.2)
            XCTAssertTrue(app.buttons["discard-action"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["tile-\(canonical.id)"].exists)
            XCTAssertTrue(app.buttons["tile-\(duplicate.id)"].exists)
            app.terminate()
        }
    }

    func testChoosingAnotherChowHighlightsExactlyItsTwoTiles() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 56, after: 47)
        let state = fixture.table(for: .south)
        let options = state.moves.compactMap { move -> [Tile.ID]? in
            if case .meld(.chow, let ids) = move { return ids }
            return nil
        }
        XCTAssertEqual(options.count, 3)
        let eligible = state.moves.flatMap { move -> [Tile.ID] in
            if case .meld(_, let ids) = move { return ids }
            return []
        }
        let app = try launchSavedMatch(fixture)
        assertHighlighted(Set(eligible), in: state.hand, app: app, includingIdenticalCopies: true)
        let pass = app.buttons["table-move-pass"]
        let passFrame = pass.frame
        app.buttons["table-move-chow"].tap()
        XCTAssertTrue(app.buttons["meld-option-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["meld-option-1"].isHittable)
        XCTAssertTrue(app.buttons["meld-option-2"].isHittable)
        XCTAssertFalse(app.buttons["confirm-meld"].isEnabled)
        app.buttons["cancel-meld-preview"].tap()
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        assertFrames([pass.frame], match: [passFrame], labels: ["restored pass control"])
        app.buttons["table-move-chow"].tap()
        assertHighlighted(Set(options.flatMap { $0 }), in: state.hand, app: app, includingIdenticalCopies: true)
        app.buttons["meld-option-2"].firstMatch.tap()
        assertHighlighted(Set(options[2]), in: state.hand, app: app)
        capture("selected-chow-tiles")
        app.buttons["confirm-meld"].tap()
        XCTAssertTrue(app.buttons["discard-action"].waitForExistence(timeout: 5))
        for id in options[2] { XCTAssertFalse(app.buttons["tile-\(id)"].exists) }
        var claimed = fixture
        XCTAssertTrue(claimed.apply(.meld(.chow, options[2]), by: .south))
        let meld = try XCTUnwrap(claimed.table(for: .south).players[Seat.south.id].melds.last)
        XCTAssertTrue(element("table-meld-\(meld.id)", in: app).exists)
    }

    func testThreeBambooChowChoicesShowSelectedRunAndClaimIt() throws {
        try checkThreeBambooChows(arguments: [
            "-app.language", "en", "-appearance.mode", "light", "-table.boardStyle", "snowWhite",
            "-table.tileStyle", "porcelain", "-table.tileFaceStyle", "photoMatched", "-table.tileLabels", "on",
        ], resumeLabel: "Resume Solo Game", choiceLabel: "Chow · 3 choices", screenshotSuffix: "")
    }

    func testSpanishThreeBambooChowChoicesWithNumbersAndSymbolsOnBlackLacquer() throws {
        try checkThreeBambooChows(arguments: [
            "-app.language", "es", "-appearance.mode", "dark", "-table.boardStyle", "jadeWalnut",
            "-table.tileStyle", "blackLacquer", "-table.tileFaceStyle", "numbersAndSymbols",
        ], resumeLabel: "Continuar partida individual", choiceLabel: "Chow · 3 opciones", screenshotSuffix: "-es-symbols-lacquer")
    }

    func testCompactLandscapeLargeTextCanChooseEachOfThreeBambooChows() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        try checkThreeBambooChows(arguments: [
            "-app.language", "en", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
        ], resumeLabel: "Resume Solo Game", choiceLabel: "Chow · 3 choices", screenshotSuffix: "-landscape-large",
           orientation: .landscapeLeft)
    }

    func testFoldedDuoKeepsChowPickerInHandPaneAcrossRotation() throws {
        continueAfterFailure = false
        try setUpFoldedDuo()
        let app = try launchSavedMatch(match(seed: 56, after: 47))
        let chow = app.buttons["table-move-chow"]
        XCTAssertTrue(chow.waitForExistence(timeout: 5))
        let rack = element("table-rack", in: app)
        XCTAssertTrue(rack.exists)
        chow.tap()
        for posture in [FoldedPosture.book, .tabletop] {
            XCUIDevice.shared.orientation = posture.orientation
            assertFoldedPickerPlacement(in: app, posture: posture)
            capture("folded-chow-" + posture.rawValue)
        }
        app.buttons["cancel-meld-preview"].tap()
        XCTAssertTrue(chow.waitForExistence(timeout: 5))
        XCTAssertTrue(rack.exists)
    }

    func testOneBambooKongShowsPungAndKongBeforeConfirming() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let (app, kongIDs, _) = try launchOneBambooKongHand()
        openOneBambooKongPreview(in: app)
        let picker = element("meld-picker-scroll", in: app)
        let rack = element("table-rack", in: app)
        let discard = element("latest-discard", in: app)
        XCTAssertTrue(picker.exists)
        XCTAssertTrue(discard.label.contains("一条"), discard.label)
        XCTAssertFalse(picker.frame.intersects(discard.frame))
        XCTAssertFalse(picker.frame.intersects(rack.frame))
        capture("one-bamboo-kong-iphone")
        try confirmOneBambooKong(in: app, kongIDs: kongIDs)
    }

    func testFoldedDuoKeepsOneBambooKongInHandPane() throws {
        continueAfterFailure = false
        try setUpFoldedDuo()
        let (app, kongIDs, startingMatch) = try launchOneBambooKongHand()
        let rack = element("table-rack", in: app)
        let postures: [FoldedPosture] = [.book, .tabletop]
        for posture in postures {
            XCUIDevice.shared.orientation = posture.orientation
            assertFoldedPickerPlacement(in: app, posture: posture, pickerID: "table-actions")
            XCTAssertTrue(app.buttons["table-move-kong"].isHittable)
            let rackFrame = rack.frame
            capture("duo-actions-\(posture.rawValue)")
            openOneBambooKongPreview(in: app)
            assertFoldedPickerPlacement(in: app, posture: posture, pickerID: "meld-picker-scroll")
            assertFrames([rack.frame], match: [rackFrame], labels: ["rack"])
            XCTAssertTrue(app.buttons["confirm-meld"].isHittable)
            capture("duo-picker-\(posture.rawValue)")
            if posture == .book { app.buttons["cancel-meld-preview"].tap() }
        }
        try confirmOneBambooKong(in: app, kongIDs: kongIDs)

        var afterKong = startingMatch
        XCTAssertTrue(afterKong.apply(.meld(.openKong, kongIDs), by: .south))
        for seat in Seat.allCases where afterKong.legalMoves(for: seat).contains(.pass) {
            XCTAssertTrue(afterKong.apply(.pass, by: seat))
        }
        let drawID = try XCTUnwrap(afterKong.table(for: .south).drawn).id
        let drawn = app.buttons["tile-\(drawID)"]
        let hand = element("hand-region", in: app)
        let board = element("table-region", in: app)
        let meldID = "table-meld-\(try XCTUnwrap(kongIDs.min()))"
        let flowerID = "seat-flowers-\(Seat.south.id)"
        let discardAction = app.buttons["discard-action"]
        let seat = board.descendants(matching: .any).matching(identifier: "seat-score-\(Seat.south.id)").firstMatch

        for posture in postures.reversed() {
            XCUIDevice.shared.orientation = posture.orientation
            let ready = NSPredicate { _, _ in
                guard drawn.isHittable, discardAction.isHittable, rack.exists, seat.exists else { return false }
                switch posture {
                case .book: return seat.frame.maxX < rack.frame.minX
                case .tabletop: return seat.frame.maxY < rack.frame.minY
                }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: app)], timeout: 5), .completed)
            XCTAssertTrue(hand.buttons["tile-\(drawID)"].exists)
            XCTAssertTrue(hand.buttons["discard-action"].exists)
            XCTAssertTrue(hand.descendants(matching: .any).matching(identifier: meldID).firstMatch.exists)
            XCTAssertFalse(board.descendants(matching: .any).matching(identifier: meldID).firstMatch.exists)
            XCTAssertTrue(hand.descendants(matching: .any).matching(identifier: flowerID).firstMatch.exists)
            XCTAssertFalse(board.descendants(matching: .any).matching(identifier: flowerID).firstMatch.exists)
            XCTAssertTrue(board.descendants(matching: .any).matching(identifier: "seat-score-\(Seat.south.id)").firstMatch.exists)
            capture("duo-replacement-\(posture.rawValue)")
        }
        discardAction.tap()
        XCTAssertTrue(drawn.waitForNonExistence(timeout: 5))
    }

    private func launchOneBambooKongHand() throws -> (XCUIApplication, [Tile.ID], FuzhouMatch) {
        var fixture = try match(seed: 106, after: 25)
        XCTAssertTrue(fixture.apply(.discard(75), by: .north))
        let table = fixture.table(for: .south)
        XCTAssertEqual(table.offeredTile?.kind, TileKind(.bamboo, 1))
        let kongIDs = try XCTUnwrap(table.moves.compactMap { move -> [Tile.ID]? in
            if case .meld(.openKong, let ids) = move { return ids }
            return nil
        }.first)
        let app = try launchSavedMatch(fixture, arguments: [
            "-app.language", "zh-Hans", "-appearance.mode", "light", "-table.boardStyle", "jadeWalnut",
            "-table.tileStyle", "porcelain", "-table.tileFaceStyle", "photoMatched", "-table.tileLabels", "off",
        ])
        return (app, kongIDs, fixture)
    }

    private func openOneBambooKongPreview(in app: XCUIApplication) {
        let kong = app.buttons["table-move-kong"]
        XCTAssertTrue(kong.waitForExistence(timeout: 5))
        kong.tap()
        let pungChoice = app.buttons["meld-option-0"]
        let kongChoice = app.buttons["meld-option-1"]
        let confirm = app.buttons["confirm-meld"]
        XCTAssertTrue(kongChoice.waitForExistence(timeout: 5))
        XCTAssertTrue(pungChoice.label.hasPrefix("碰"), pungChoice.label)
        XCTAssertTrue(kongChoice.label.hasPrefix("明杠"), kongChoice.label)
        XCTAssertGreaterThan(kongChoice.frame.height, 56)
        XCTAssertTrue(kongChoice.isSelected)
        XCTAssertEqual(confirm.label, "确认明杠")
        pungChoice.tap()
        XCTAssertEqual(confirm.label, "确认碰牌")
        kongChoice.tap()
        XCTAssertEqual(confirm.label, "确认明杠")
    }

    private func confirmOneBambooKong(in app: XCUIApplication, kongIDs: [Tile.ID]) throws {
        app.buttons["confirm-meld"].tap()
        let id = try XCTUnwrap(kongIDs.min())
        XCTAssertTrue(element("table-meld-\(id)", in: app).waitForExistence(timeout: 5))
        for id in kongIDs { XCTAssertFalse(app.buttons["tile-\(id)"].exists) }
    }

    private enum FoldedPosture: String {
        case book, tabletop

        var orientation: UIDeviceOrientation { self == .book ? .portrait : .landscapeLeft }
    }

    private func setUpFoldedDuo() throws {
        // XCUIHinge first ships with the Xcode 27.3 XCUIAutomation module.
        #if targetEnvironment(simulator) && canImport(XCUIAutomation, _version: 25511)
        guard #available(iOS 27.1, *) else { throw XCTSkip("Requires iOS fold regions") }
        let device = XCUIDevice.shared
        guard let hinge = device.hinge else { throw XCTSkip("Requires an iPhone Duo simulator") }
        let originalAngle = hinge.angle
        let originalOrientation = device.orientation
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.orientation = originalOrientation
            XCUIDevice.shared.hinge?.angle = originalAngle
        }
        hinge.angle = .pi / 2
        device.orientation = FoldedPosture.book.orientation
        #else
        throw XCTSkip("Requires simulator hinge control in Xcode 27.3 or later")
        #endif
    }

    private func assertFoldedPickerPlacement(in app: XCUIApplication, posture: FoldedPosture,
                                            pickerID: String = "chow-picker-scroll",
                                            file: StaticString = #filePath, line: UInt = #line) {
        // These containers exist only when SwiftUI reports an active interior division.
        let table = element("table-region", in: app)
        let hand = element("hand-region", in: app)
        let discard = table.descendants(matching: .any).matching(identifier: "latest-discard").firstMatch
        let rack = hand.descendants(matching: .any).matching(identifier: "table-rack").firstMatch
        let picker = hand.descendants(matching: .any).matching(identifier: pickerID).firstMatch

        // The table container can report an accessibility frame wider than its rendered pane.
        // Check where the discard and the controls players interact with actually sit.
        let split = NSPredicate { _, _ in
            guard discard.exists, picker.exists, rack.exists else { return false }
            let discardFrame = discard.frame
            let controls = picker.frame.union(rack.frame)
            guard !discardFrame.isEmpty, !controls.isEmpty else { return false }
            switch posture {
            case .book: return discardFrame.maxX < controls.minX
            case .tabletop: return discardFrame.maxY < controls.minY
            }
        }
        guard XCTWaiter.wait(for: [expectation(for: split, evaluatedWith: app)], timeout: 5) == .completed else {
            XCTFail("Expected the discard and hand controls in separate panes in \(posture.rawValue).",
                    file: file, line: line)
            return
        }

        let window = app.windows.firstMatch.frame
        for control in [discard, rack, picker] {
            XCTAssertFalse(control.frame.isEmpty, control.identifier, file: file, line: line)
            assertContains(window, control.frame, file: file, line: line)
        }
        assertContains(hand.frame, rack.frame, file: file, line: line)
        assertContains(hand.frame, picker.frame, file: file, line: line)
        XCTAssertLessThanOrEqual(picker.frame.maxY, rack.frame.minY, "Picker overlaps the rack", file: file, line: line)
    }

    private func checkThreeBambooChows(arguments: [String], resumeLabel: String, choiceLabel: String,
                                       screenshotSuffix: String, orientation: UIDeviceOrientation = .portrait) throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        var fixture = try match(seed: 2850, after: 0)
        let dealer = fixture.table(for: .east)
        let discard = try XCTUnwrap((dealer.hand + [dealer.drawn].compactMap { $0 }).first {
            $0.kind == TileKind(.bamboo, 5)
        })
        XCTAssertTrue(fixture.apply(.discard(discard.id), by: .east))
        let state = fixture.table(for: .south)
        let options = state.moves.compactMap { move -> [Tile.ID]? in
            guard case .meld(.chow, let ids) = move else { return nil }
            return ids
        }
        let rackRanks = options.map { ids in state.hand.filter { ids.contains($0.id) }.map(\.kind.rank).sorted() }
        XCTAssertEqual(rackRanks, [[3, 4], [4, 6], [6, 7]])

        let app = try launchSavedMatch(fixture, arguments: arguments, resumeLabel: resumeLabel)
        let window = app.windows.firstMatch.frame
        if orientation.isLandscape {
            try XCTSkipUnless(window.width > window.height && window.height < 500,
                              "Requires a compact-height iPhone in landscape")
        }
        let chow = app.buttons["table-move-chow"]
        XCTAssertTrue(chow.waitForExistence(timeout: 5))
        XCTAssertEqual(chow.label, choiceLabel)
        capture("chow-three-choices" + screenshotSuffix)
        chow.tap()

        let confirm = app.buttons["confirm-meld"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        if orientation.isLandscape { capture("chow-open" + screenshotSuffix) }
        let visibleAnchors = ["latest-discard", "table-rack"].map { identifier -> CGRect in
            let anchor = element(identifier, in: app)
            XCTAssertTrue(anchor.waitForExistence(timeout: 5), identifier)
            let frame = anchor.frame
            XCTAssertFalse(frame.isEmpty, identifier)
            assertContains(window, frame)
            return frame
        }
        // Check every choice, ending on 4–5–6. Compact accessibility layouts can scroll vertically.
        let picker = element("chow-picker-scroll", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let viewport = picker.frame.intersection(window)
        XCTAssertFalse(viewport.isEmpty)
        for frame in visibleAnchors {
            XCTAssertTrue(viewport.intersection(frame).isEmpty, "Viewport \(viewport) overlaps \(frame)")
        }
        func reveal(_ control: XCUIElement) {
            // Offscreen portions of a scrolled SwiftUI button still appear in its AX frame.
            func hasVisibleTarget() -> Bool {
                guard control.exists, control.isHittable else { return false }
                let visible = control.frame.intersection(viewport)
                return visible.width >= 43.5 && visible.height >= 43.5
            }
            if orientation.isLandscape, !hasVisibleTarget() {
                let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                let upper = origin.withOffset(CGVector(dx: viewport.midX - window.minX,
                                                       dy: viewport.minY + viewport.height * 0.25 - window.minY))
                let lower = upper.withOffset(CGVector(dx: 0, dy: viewport.height * 0.50))
                for _ in 0..<5 where !hasVisibleTarget() {
                    let scrollDown = control.frame.midY > viewport.midY
                    let start = scrollDown ? lower : upper
                    start.press(forDuration: 0.05, thenDragTo: scrollDown ? upper : lower,
                                withVelocity: .slow, thenHoldForDuration: 0)
                }
            }
            guard !hasVisibleTarget() else { return }
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "chow-unreachable-" + control.identifier + screenshotSuffix
            tree.lifetime = .keepAlways
            add(tree)
            capture("chow-unreachable-" + control.identifier + screenshotSuffix)
            XCTFail("Unreachable \(control.identifier) at \(control.frame) in \(viewport): \(app.debugDescription)")
        }
        for index in [0, 2, 1] {
            let card = app.buttons["meld-option-\(index)"]
            reveal(card)
            card.tap()
            XCTAssertTrue(card.isSelected)
        }
        XCTAssertTrue(confirm.isEnabled)
        for tile in state.hand where tile.kind.suit == .bamboo {
            XCTAssertEqual(app.buttons["tile-\(tile.id)"].isSelected, options[1].contains(tile.id))
        }
        capture("chow-selected-456" + screenshotSuffix)

        reveal(confirm)
        confirm.tap()
        XCTAssertTrue(app.buttons["discard-action"].waitForExistence(timeout: 5))
        XCTAssertTrue(fixture.apply(.meld(.chow, options[1]), by: .south))
        let claimed = fixture.table(for: .south)
        if orientation.isLandscape {
            // The compact seat summary shows a meld count instead of the group's individual tiles.
            let rack = element("table-rack", in: app)
            let rackButtons = rack.descendants(matching: .button).matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'"))
            let remaining = Set(rackButtons.allElementsBoundByIndex.map(\.identifier))
            XCTAssertEqual(remaining, Set(claimed.hand.map { "tile-\($0.id)" }))
        } else {
            let meld = try XCTUnwrap(claimed.players[Seat.south.id].melds.last)
            XCTAssertTrue(element("table-meld-\(meld.id)", in: app).exists)
            for id in options[1] { XCTAssertFalse(app.buttons["tile-\(id)"].exists) }
        }
    }

    func testOpponentMeldsAndRemainingRackCanBeInspectedInBothOrientations() throws {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let fixture = try match(seed: 35, after: 41)
        let table = fixture.table(for: .south)
        let player = try XCTUnwrap(table.players.first { $0.seat != .south && !$0.melds.isEmpty && $0.rackCount > 0 })
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let app = try launchSavedMatch(fixture)
            let rack = element("table-rack", in: app)
            let east = element("seat-score-\(Seat.east.id)", in: app)
            let west = element("seat-score-\(Seat.west.id)", in: app)
            // The Duo can expose the table while its navigation insets are still changing.
            let seatsHittable = NSPredicate { _, _ in east.isHittable && west.isHittable }
            let seatsReady = XCTWaiter.wait(for: [expectation(for: seatsHittable, evaluatedWith: app)], timeout: 5)
            capture("live-melds-\(orientation.rawValue)")
            XCTAssertEqual(seatsReady, .completed, "East: \(east.frame); west: \(west.frame)")
            XCTAssertLessThan(east.frame.midX, west.frame.midX)
            let original = rack.frame
            let backs = element("concealed-rack-\(player.seat.id)", in: app)
            XCTAssertEqual(backs.label, "手牌 \(player.rackCount) 张")
            let seat = element("seat-score-\(player.seat.id)", in: app)
            XCTAssertTrue(seat.isHittable)
            seat.tap()
            for meld in player.melds {
                let shown = element("inspected-meld-\(meld.id)", in: app)
                XCTAssertTrue(shown.waitForExistence(timeout: 5))
                XCTAssertGreaterThanOrEqual(shown.frame.width, CGFloat(meld.tiles.count * 40))
            }
            capture("seat-inspector-\(orientation.rawValue)")
            app.buttons["完成"].tap()
            assertFrames([rack.frame], match: [original], labels: ["rack"])
            XCTAssertTrue(app.buttons["declare-win"].isHittable)
            app.terminate()
        }
    }

    func testOpponentConcealedKongStaysHiddenOnTableAndInHistory() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = try launchSavedMatch(opponentConcealedKongMatch())
        let tableKong = element("table-meld-concealed-\(Seat.east.id)-0", in: app)
        XCTAssertTrue(tableKong.waitForExistence(timeout: 5))
        XCTAssertEqual(tableKong.label, "暗杠")

        element("seat-score-\(Seat.east.id)", in: app).tap()
        let inspectedKong = element("inspected-meld-concealed-0", in: app)
        XCTAssertTrue(inspectedKong.waitForExistence(timeout: 5))
        XCTAssertEqual(inspectedKong.label, "暗杠")
        XCTAssertGreaterThanOrEqual(inspectedKong.frame.width, 4 * 40)
        app.buttons["完成"].tap()

        app.buttons["table-history"].tap()
        let historyKong = element("history-meld-\(Seat.east.id)-0", in: app)
        XCTAssertTrue(historyKong.waitForExistence(timeout: 5))
        XCTAssertEqual(historyKong.label, "暗杠")
    }

    func testLargeTextTableAnnouncesConcealedKongInSeatSummary() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = try launchSavedMatch(opponentConcealedKongMatch(),
                                      arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let summary = element("seat-score-\(Seat.east.id)", in: app)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("暗杠"), summary.label)
        capture("large-text-concealed-kong")
    }

    func testOverriddenPungExplainsTheResultOnTheTable() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var match = try match(seed: 662, after: 24)
        let pung = try XCTUnwrap(match.legalMoves(for: .south).first {
            if case .meld(.pung, _) = $0 { true } else { false }
        })
        XCTAssertTrue(match.apply(pung, by: .south))
        for seat in Seat.allCases where seat != .south {
            let moves = match.legalMoves(for: seat)
            if moves.contains(.win) { XCTAssertTrue(match.apply(.win, by: seat)) }
            else if moves.contains(.pass) { XCTAssertTrue(match.apply(.pass, by: seat)) }
        }
        XCTAssertEqual(match.result?.kind, .discard)

        let app = try launchSavedMatch(match)
        let status = app.staticTexts["table-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "有人胡牌，这次没碰成")
        XCTAssertTrue(app.buttons["view-scorecard"].isHittable)
        capture("overridden-pung-feedback")
    }

    func testResumingAnOlderSaveSettlesTheDiscardWithoutAskingForPung() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let oldSave = try olderSaveWithDecidedDiscard()
        XCTAssertTrue(oldSave.legalMoves(for: .south).contains(.pass))
        XCTAssertFalse(oldSave.hasComputerMove(excluding: [.south]))

        let app = try launchSavedMatch(oldSave)
        XCTAssertTrue(app.buttons["view-scorecard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["table-move-pass"].exists)
    }

    func testClaimThenDiscardInBothOrientations() throws {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let fixture = try match(seed: 56, after: 47)
        let chows = fixture.legalMoves(for: .south).filter { if case .meld(.chow, _) = $0 { true } else { false } }
        var claimed = fixture
        XCTAssertTrue(claimed.apply(try XCTUnwrap(chows.last), by: .south))
        let table = claimed.table(for: .south)
        let meld = try XCTUnwrap(table.players[Seat.south.id].melds.last)
        let expectedDiscard = try XCTUnwrap(table.moves.compactMap { if case .discard(let id) = $0 { id } else { nil } }.first)
        XCTAssertFalse(table.hand.contains { $0.id == expectedDiscard && table.isGold($0) })

        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let app = try launchSavedMatch(fixture)
            app.buttons["table-move-chow"].tap()
            app.buttons["meld-option-\(chows.count - 1)"].tap()
            app.buttons["confirm-meld"].tap()
            app.buttons["discard-action"].tap()
            XCTAssertTrue(app.buttons["tile-\(expectedDiscard)"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(element("table-meld-\(meld.id)", in: app).exists)
            app.terminate()
        }
    }

    func testMarkedTilesPreviewAndSwipeToClaimAChow() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 56, after: 47)
        let state = fixture.table(for: .south)
        let groups = state.moves.compactMap { move -> [Tile.ID]? in
            if case .meld(_, let ids) = move { return ids }
            return nil
        }
        let chows = state.moves.compactMap { move -> [Tile.ID]? in
            if case .meld(.chow, let ids) = move { return ids }
            return nil
        }
        XCTAssertEqual(chows.count, 3)
        let target = chows[2]
        let shared = try XCTUnwrap(target.first { chows[1].contains($0) })
        let unique = try XCTUnwrap(target.first { id in groups.filter { $0.contains(id) }.count == 1 })
        let related = groups.filter { $0.contains(shared) }
        XCTAssertGreaterThan(related.count, 1)

        for startsWithSharedTile in [true, false] {
            let app = try launchSavedMatch(fixture)
            let confirm = app.buttons["confirm-meld"]
            let sharedTile = app.buttons["tile-\(shared)"]
            let uniqueTile = app.buttons["tile-\(unique)"]
            let swipe = CGVector(dx: 0, dy: -92)
            let center = CGVector(dx: 0.5, dy: 0.5)
            let start = (startsWithSharedTile ? sharedTile : uniqueTile).coordinate(withNormalizedOffset: center)
            if !startsWithSharedTile {
                XCTAssertTrue(app.buttons["table-move-pass"].waitForExistence(timeout: 5))
                let rack = element("table-rack", in: app)
                let rackFrame = rack.frame
                start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -18)),
                            withVelocity: .slow, thenHoldForDuration: 0.2)
                XCTAssertTrue(uniqueTile.exists)
                XCTAssertFalse(confirm.exists)
                assertFrames([rack.frame], match: [rackFrame], labels: ["rack"])
            }
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(swipe),
                        withVelocity: .default, thenHoldForDuration: 0.9)

            if startsWithSharedTile {
                XCTAssertTrue(app.buttons["meld-option-0"].waitForExistence(timeout: 5))
                XCTAssertFalse(confirm.isEnabled)
                assertHighlighted(Set(related.flatMap { $0 }), in: state.hand, app: app, includingIdenticalCopies: true)
                uniqueTile.tap()
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                assertHighlighted(Set(target), in: state.hand, app: app)
                let selected = sharedTile.coordinate(withNormalizedOffset: center)
                selected.press(forDuration: 0.08, thenDragTo: selected.withOffset(swipe),
                               withVelocity: .default, thenHoldForDuration: 0.9)
            }

            XCTAssertTrue(app.buttons["discard-action"].waitForExistence(timeout: 5))
            for id in target { XCTAssertFalse(app.buttons["tile-\(id)"].exists) }
            app.terminate()
        }
    }

    func testHeldChowRendersTheGroupAndKeepsItsHandTilesVisible() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 56, after: 47)
        let table = fixture.table(for: .south)
        let offered = try XCTUnwrap(table.offeredTile)
        let hand = try XCTUnwrap(table.moves.compactMap { move -> [Tile]? in
            guard case .meld(.chow, let ids) = move else { return nil }
            let tiles = table.hand.filter { ids.contains($0.id) }.sorted { $0.kind < $1.kind }
            return tiles.first.map { $0.kind.rank > offered.kind.rank } == true ? tiles : nil
        }.first)
        let partner = try XCTUnwrap(hand.first)
        let grabbed = try XCTUnwrap(hand.last)
        let firstID = try XCTUnwrap(table.hand.first?.id)
        let lastID = try XCTUnwrap(table.hand.last?.id)

        for reduceMotion in [true, false] {
            let arguments = [
                "-appearance.mode", "light", "-table.boardStyle", "snowWhite", "-table.tileStyle", "porcelain",
                "-ui-test-rack-reduce-motion", String(reduceMotion),
            ]
            let app = try launchSavedMatch(fixture, arguments: arguments)
            let pass = app.buttons["table-move-pass"]
            XCTAssertTrue(pass.waitForExistence(timeout: 5))
            let firstFrame = app.buttons["tile-\(firstID)"].frame
            let lastFrame = app.buttons["tile-\(lastID)"].frame
            let hasTwoRows = lastFrame.midY > firstFrame.maxY
            let grabbedSlot = hasTwoRows ? FuzhouMatch.rackSize / 2 + 3 : 4
            let arrange = app.buttons["rack-arrange"]
            func toggleArrangement(_ title: String) {
                if arrange.exists {
                    arrange.tap()
                } else {
                    app.buttons["TopOverflowBarButtonItem"].tap()
                    app.buttons[title].tap()
                }
            }
            toggleArrangement("理牌")
            var order = table.hand.map(\.id)
            for (tile, destination) in [(grabbed, grabbedSlot), (partner, 3)] {
                let source = try XCTUnwrap(order.firstIndex(of: tile.id))
                guard source != destination else { continue }
                app.buttons["tile-\(tile.id)"].tap()
                app.buttons["tile-\(order[destination])"].tap()
                order.remove(at: source)
                order.insert(tile.id, at: destination)
            }
            toggleArrangement("完成")
            XCTAssertTrue(pass.waitForExistence(timeout: 5))
            let rack = element("table-rack", in: app).frame
            let window = app.windows.firstMatch.frame
            let partnerFrame = app.buttons["tile-\(partner.id)"].frame
            let grabbedTile = app.buttons["tile-\(grabbed.id)"]
            let grabbedFrame = grabbedTile.frame
            if hasTwoRows {
                XCTAssertEqual(partnerFrame.midX, grabbedFrame.midX, accuracy: 1)
                XCTAssertGreaterThan(grabbedFrame.midY, partnerFrame.maxY)
            } else {
                XCTAssertEqual(partnerFrame.midY, grabbedFrame.midY, accuracy: 1)
                XCTAssertGreaterThan(grabbedFrame.midX, partnerFrame.midX)
            }

            let start = grabbedTile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            // Move sideways far enough to distinguish the motion modes at the rack's vertical limit.
            let displacement = CGVector(dx: 12, dy: reduceMotion ? -18 : -60)
            let width = grabbedFrame.width - 1.5
            let height = width * 268 / 192
            let centerAboveRack = rack.minY - 6 - height / 2
            let centerY = reduceMotion ? centerAboveRack : min(centerAboveRack, grabbedFrame.midY + displacement.dy)
            let grabbedEdge = grabbedFrame.midX - width / 2 + (reduceMotion ? 0 : displacement.dx)
            let stride = width * 1.065
            let candidateColor: UInt32 = 0x22614D
            let rackColor: UInt32 = 0x215D61
            let previewColor: UInt32 = 0x176F88
            let before = try uprightImage(from: XCUIScreen.main.screenshot())
            let during = try screenshotDuringDrag(from: start, displacement: displacement)
            capture(reduceMotion ? "held-chow-reduce-motion" : "held-chow", screenshot: during)
            let heldImage = try uprightImage(from: during)
            func edge(_ x: CGFloat, y: CGFloat, color: UInt32, in image: CGImage = heldImage) throws -> Double {
                try matchingStroke(at: CGPoint(x: x, y: y), color: color, in: image, window: window)
            }

            let discardEdge = grabbedEdge - 2 * stride
            let discardStroke = try edge(discardEdge, y: centerY, color: rackColor)
            XCTAssertGreaterThan(discardStroke, 0.2, "Expected a dashed claim outline at (\(discardEdge), \(centerY))")
            XCTAssertLessThan(discardStroke, 0.85, "The claimed tile outline has gaps")
            for tileEdge in [grabbedEdge - stride, grabbedEdge] {
                XCTAssertGreaterThan(try edge(tileEdge, y: centerY, color: previewColor), 0.85,
                                     "Each hand tile has a solid outline in the preview")
            }
            for frame in [partnerFrame, grabbedFrame] {
                XCTAssertGreaterThan(try edge(frame.midX - width / 2, y: frame.midY, color: rackColor), 0.85,
                                     "The contributing tile remains highlighted in the rack")
                let topBand = CGRect(x: frame.midX - 6, y: frame.midY - height / 2 - 5, width: 12, height: 10)
                let tileTop = try firstStrokeRow(candidateColor, in: topBand, image: before, window: window)
                let highlightTop = try firstStrokeRow(rackColor, in: topBand, image: heldImage, window: window)
                XCTAssertEqual(Double(highlightTop), Double(tileTop), accuracy: 3,
                               "The highlight follows the actual top edge of the contributing tile")
                let interior = CGRect(x: frame.midX - width * 0.3, y: frame.midY - height * 0.32,
                                      width: width * 0.6, height: height * 0.64)
                XCTAssertGreaterThan(try artworkMatch(in: interior, before: before, held: heldImage, window: window), 0.9,
                                     "The original tile artwork remains visible in the rack")
            }
            if reduceMotion {
                let canceled = pass.waitForExistence(timeout: 5)
                let afterRelease = XCUIScreen.main.screenshot()
                if !canceled { capture("short-chow-after-release", screenshot: afterRelease) }
                XCTAssertTrue(canceled, "The short drag cancels")
                XCTAssertTrue(grabbedTile.exists)
                let afterCancel = try uprightImage(from: afterRelease)
                XCTAssertLessThan(try edge(grabbedEdge, y: centerY, color: previewColor, in: afterCancel), 0.1)
            } else {
                XCTAssertTrue(grabbedTile.waitForNonExistence(timeout: 5), "The full swipe commits the chow")
            }
            app.terminate()
        }
    }

    @objc private func captureHeldDrag(_ timer: Timer) {
        heldDragScreenshot = XCUIScreen.main.screenshot()
    }

    private func screenshotDuringDrag(from start: XCUICoordinate, displacement: CGVector) throws -> XCUIScreenshot {
        heldDragScreenshot = nil
        // XCTest pumps the main run loop while it holds the synthesized touch down.
        let timer = Timer(timeInterval: 1.5, target: self, selector: #selector(captureHeldDrag(_:)),
                          userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        start.press(forDuration: 0.08, thenDragTo: start.withOffset(displacement),
                    withVelocity: .default, thenHoldForDuration: 2.5)
        return try XCTUnwrap(heldDragScreenshot, "Expected a screenshot while the drag was held")
    }

    private func uprightImage(from screenshot: XCUIScreenshot) throws -> CGImage {
        let image = screenshot.image
        if image.imageOrientation == .up { return try XCTUnwrap(image.cgImage) }
        // The folded Duo can return portrait pixels with landscape orientation metadata.
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        format.preferredRange = .standard
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return try XCTUnwrap(upright.cgImage)
    }

    private func matchingStroke(at point: CGPoint, color: UInt32, in image: CGImage, window: CGRect) throws -> Double {
        let area = CGRect(x: point.x - 3, y: point.y - 9, width: 6, height: 18)
        let sample = try screenshotPixels(in: area, image: image, window: window)
        let rows = (0..<sample.height).filter { y in
            (0..<sample.width).contains { x in
                matchesColor(color, in: sample.bytes, at: (y * sample.width + x) * 4)
            }
        }
        return Double(rows.count) / Double(sample.height)
    }

    private func firstStrokeRow(_ color: UInt32, in area: CGRect, image: CGImage, window: CGRect) throws -> Int {
        let sample = try screenshotPixels(in: area, image: image, window: window)
        // The preview's shadow can darken the stroke where it approaches the rack.
        let row = (0..<sample.height).first { y in
            let hits = (0..<sample.width).filter { x in
                matchesColor(color, in: sample.bytes, at: (y * sample.width + x) * 4, tolerance: 16)
            }
            return hits.count * 4 >= sample.width * 3
        }
        return try XCTUnwrap(row, "Expected a stroke in \(area)")
    }

    private func artworkMatch(in area: CGRect, before: CGImage, held: CGImage, window: CGRect) throws -> Double {
        let baseline = try screenshotPixels(in: area, image: before, window: window)
        let during = try screenshotPixels(in: area, image: held, window: window)
        guard baseline.width == during.width, baseline.height == during.height else { return 0 }
        let matches = stride(from: 0, to: baseline.bytes.count, by: 4).filter { index in
            (0..<3).allSatisfy { channel in
                abs(Int(baseline.bytes[index + channel]) - Int(during.bytes[index + channel])) <= 24
            }
        }
        return Double(matches.count) / Double(baseline.width * baseline.height)
    }

    private func matchesColor(_ color: UInt32, in pixels: [UInt8], at index: Int, tolerance: Int = 8) -> Bool {
        let red = Int((color >> 16) & 255)
        let green = Int((color >> 8) & 255)
        let blue = Int(color & 255)
        return abs(Int(pixels[index]) - red) <= tolerance
            && abs(Int(pixels[index + 1]) - green) <= tolerance
            && abs(Int(pixels[index + 2]) - blue) <= tolerance
    }

    private func screenshotPixels(in area: CGRect, image: CGImage, window: CGRect)
        throws -> (bytes: [UInt8], width: Int, height: Int) {
        let scale = CGFloat(image.width) / window.width
        let crop = try XCTUnwrap(image.cropping(to: area.applying(CGAffineTransform(scaleX: scale, y: scale)).integral))
        let stride = crop.width * 4
        var pixels = [UInt8](repeating: 0, count: stride * crop.height)
        try pixels.withUnsafeMutableBytes { bytes in
            let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: crop.width, height: crop.height,
                                                bitsPerComponent: 8, bytesPerRow: stride, space: space,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        }
        return (pixels, crop.width, crop.height)
    }

    func testDrawnWindJoinsTheVisibleFlowersAndTheReplacementReachesTheRack() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 12, after: 12)
        let before = fixture.table(for: .south)
        var resolved = fixture
        XCTAssertTrue(resolved.apply(.pass, by: .south))
        let after = resolved.table(for: .south)
        let tile = try XCTUnwrap(after.drawn)
        XCTAssertEqual(after.lastDraw?.flowersReplaced, 1)
        XCTAssertEqual(after.players[Seat.south.id].exposedFlowers?.last?.kind, TileKind(.wind, 3))

        let app = try launchSavedMatch(fixture)
        let flowers = element("seat-flowers-\(Seat.south.id)", in: app)
        XCTAssertTrue(flowers.waitForExistence(timeout: 5))
        XCTAssertTrue(flowers.label.contains("花牌 \(before.players[Seat.south.id].flowerCount) 张"))
        let pass = app.buttons["table-move-pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 3))
        pass.tap()

        let received = app.buttons["tile-\(tile.id)"]
        XCTAssertTrue(received.waitForExistence(timeout: 5))
        XCTAssertTrue(received.isHittable)
        XCTAssertTrue(flowers.label.contains("花牌 \(after.players[Seat.south.id].flowerCount) 张"))
        XCTAssertTrue(flowers.label.hasSuffix("、西"))
        capture("flowers-after-draw")

        element("seat-score-\(Seat.south.id)", in: app).tap()
        let inspected = element("inspected-flowers-\(Seat.south.id)", in: app)
        XCTAssertTrue(inspected.waitForExistence(timeout: 5))
        XCTAssertTrue(inspected.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "西")).firstMatch.exists)
        capture("flowers-inspector")
    }

    func testOpeningAndSkippingKeepTheBoardAndRackInPlace() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", ""]
        defer { XCUIDevice.shared.orientation = .portrait }

        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            app.launchForTesting()
            openFreshSoloGame(app)
            let skip = app.buttons["skip-opening"]
            XCTAssertTrue(skip.waitForExistence(timeout: 5))
            let table = element("table-surface", in: app)
            let rack = element("table-rack", in: app)
            let actions = element("table-actions", in: app)
            let overviewHistory = app.buttons["overview-open-history"]
            let openingFrames = [table.frame, rack.frame]
            XCTAssertFalse(actions.exists)
            if overviewHistory.exists { XCTAssertFalse(overviewHistory.isEnabled) }
            XCTAssertTrue(openingFrames.allSatisfy { $0.width > 0 && $0.height > 0 })
            capture("opening-\(orientation.rawValue)")

            skip.tap()
            XCTAssertTrue(skip.waitForNonExistence(timeout: 3))
            if overviewHistory.exists { XCTAssertTrue(overviewHistory.isEnabled) }
            capture("settled-\(orientation.rawValue)")
            assertFrames([table.frame, rack.frame], match: openingFrames, labels: ["board", "rack"])
            if let actionFrame = try? actions.snapshot().frame {
                assertContains(table.frame, actionFrame)
            }
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
                .firstMatch.waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    func testOpeningFeltSkipsBeforeReleaseAndCancelsWhenLeavingEarly() {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "--ui-test-manual-opening"]

        // Use exposed felt away from the shuffle pile in both layouts.
        let layouts: [(UIDeviceOrientation, CGVector)] = [
            (.portrait, CGVector(dx: 0.16, dy: 0.23)),
            (.landscapeLeft, CGVector(dx: 0.24, dy: 0.86)),
        ]
        for (orientation, point) in layouts {
            XCUIDevice.shared.orientation = orientation
            app.launchForTesting()
            openFreshSoloGame(app)

            let skip = app.buttons["skip-opening"]
            XCTAssertTrue(skip.waitForExistence(timeout: 5))
            let table = element("table-surface", in: app)
            let isIPad = UIDevice.current.userInterfaceIdiom == .pad
            let felt = table.coordinate(withNormalizedOffset: point)
            // Keep the iPad drags short enough to cross the boundary before the skip timer fires.
            let edgeFelt = isIPad
                ? table.coordinate(withNormalizedOffset: CGVector(dx: 0.035, dy: point.dy))
                : felt
            let outside = table.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: point.dy))
                .withOffset(CGVector(dx: isIPad ? -20 : 0, dy: 0))
            let seat = element("seat-score-\(Seat.north.id)", in: app)
            XCTAssertTrue(seat.exists)
            let seatCenter = seat.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let seatFelt = isIPad ? seatCenter.withOffset(CGVector(dx: 0, dy: 55)) : felt
            let earlyHold = isIPad ? 0.08 : 0.15
            felt.tap()
            XCTAssertTrue(skip.exists)
            felt.press(forDuration: 0.25)
            XCTAssertTrue(skip.exists)

            edgeFelt.press(forDuration: earlyHold, thenDragTo: outside, withVelocity: .fast, thenHoldForDuration: 1)
            XCTAssertTrue(skip.exists, "Leaving the board early should cancel the hold.")
            seatFelt.press(forDuration: earlyHold, thenDragTo: seatCenter, withVelocity: .fast, thenHoldForDuration: 1)
            XCTAssertTrue(skip.exists, "Entering a seat early should cancel the hold.")

            seat.tap()
            let closeInspector = app.buttons["完成"]
            XCTAssertTrue(closeInspector.waitForExistence(timeout: 3))
            closeInspector.tap()
            XCTAssertTrue(closeInspector.waitForNonExistence(timeout: 3))

            felt.tap()
            seatFelt.press(forDuration: 0.6, thenDragTo: outside, withVelocity: .fast, thenHoldForDuration: 0.2)
            XCTAssertTrue(skip.waitForNonExistence(timeout: 2))
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
                .firstMatch.waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    func testTableBackSwipeStartsOnlyAtScreenEdge() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Content-area Back swipes require iOS 26.") }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = try savedMatchArguments(match(seed: 29, after: 0))
        app.launchForTesting()
        let table = element("table-surface", in: app)
        let resume = app.buttons["practice-entry"]
        let back = app.buttons["BackButton"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        let inside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 8, dy: 0))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))

        func tryRulesContentSwipe() -> Bool {
            app.buttons["home-more"].tap()
            app.buttons["rules-entry"].tap()
            let lesson = app.staticTexts["rule-lesson-title"]
            XCTAssertTrue(lesson.waitForExistence(timeout: 5))
            inside.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            if resume.waitForExistence(timeout: 2) { return true }
            XCTAssertTrue(lesson.exists)
            back.tap()
            XCTAssertTrue(resume.waitForExistence(timeout: 5))
            return false
        }

        let rulesContentSwipePops = tryRulesContentSwipe()
        resume.tap()
        XCTAssertTrue(table.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)

        inside.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(table.exists, "A swipe inside the table should keep the game open.")

        edge.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(table.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))

        XCTAssertEqual(tryRulesContentSwipe(), rulesContentSwipePops)
    }

    func testRotationDuringTheDealSettlesOnTheCurrentTable() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", ""]
        app.launchForTesting()
        openFreshSoloGame(app)
        let skip = app.buttons["skip-opening"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        let status = app.staticTexts["table-status"]
        let dealing = NSPredicate(format: "label == %@", "正在发牌")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: dealing, evaluatedWith: status)], timeout: 6), .completed)
        XCTAssertFalse(app.buttons["gold-rules"].exists)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(skip.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["gold-rules"].waitForExistence(timeout: 3))
        let board = element("table-surface", in: app)
        XCTAssertGreaterThan(board.frame.width, board.frame.height)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
            .firstMatch.waitForExistence(timeout: 3))
        app.terminate()
    }

    func testLandscapeIPadShowsScoresAndRecentDiscardsBesideTheLiveTable() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let game = try match(seed: 35, after: 41)
        let table = game.table(for: .south)
        let latest = try XCTUnwrap(table.latestDiscard)
        let app = try launchSavedMatch(game)
        let overview = element("table-overview", in: app)
        let discard = element("latest-discard", in: app)
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        XCTAssertFalse(overview.exists)
        capture("tablet-portrait-table")

        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let landscape = NSPredicate { _, _ in window.frame.width > window.frame.height }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: landscape, evaluatedWith: app)], timeout: 5), .completed)
        try XCTSkipUnless(window.frame.width >= 1_050, "This window has room for the table only.")
        XCTAssertTrue(overview.waitForExistence(timeout: 5))

        for player in table.players {
            XCTAssertTrue(element("overview-score-\(player.seat.id)", in: app).label.contains("\(player.score)分"))
        }
        let previous = try XCTUnwrap(table.discardTimeline).filter { $0.id != latest.id }.suffix(6)
        XCTAssertFalse(previous.isEmpty)
        for item in previous {
            XCTAssertTrue(element("overview-discard-\(item.id)", in: app).exists)
        }
        XCTAssertFalse(element("overview-discard-\(latest.id)", in: app).exists)
        let surface = element("table-surface", in: app)
        let rack = element("table-rack", in: app)
        let actions = element("table-actions", in: app)
        let before = [surface.frame, rack.frame, discard.frame, actions.frame]
        XCTAssertFalse(surface.frame.intersects(overview.frame))
        XCTAssertEqual(surface.frame.midX, rack.frame.midX, accuracy: 1)
        // Accessibility may report the table content inside the 10-point felt inset.
        XCTAssertEqual(surface.frame.width, rack.frame.width, accuracy: 22)
        XCTAssertFalse(discard.frame.intersects(actions.frame))
        capture("tablet-landscape-overview")

        app.buttons["overview-open-history"].tap()
        XCTAssertTrue(app.navigationBars["出牌与亮牌记录"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        assertFrames([surface.frame, rack.frame, discard.frame, actions.frame], match: before,
                     labels: ["board", "rack", "latest discard", "actions"])
    }

    func testLandscapeIPadGivesClaimedDiscardsASeparateCaptionLine() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let game = try match(seed: 193, after: 7)
        let timeline = try XCTUnwrap(game.table(for: .south).discardTimeline)
        let claimedDiscard = try XCTUnwrap(timeline.first)
        let ordinaryDiscard = try XCTUnwrap(timeline.dropFirst().first)
        let app = try launchSavedMatch(game, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        try XCTSkipUnless(app.windows.firstMatch.frame.width >= 1_050, "This window has room for the table only.")

        let claimed = element("overview-discard-\(claimedDiscard.id)", in: app)
        let ordinary = element("overview-discard-\(ordinaryDiscard.id)", in: app)
        XCTAssertTrue(claimed.waitForExistence(timeout: 5))
        XCTAssertTrue(ordinary.exists)
        XCTAssertTrue(claimed.label.hasPrefix("电脑甲打出六万，"), claimed.label)
        XCTAssertGreaterThan(claimed.frame.height, ordinary.frame.height)
        capture("tablet-landscape-claimed-discard")
    }

    func testRoomInvitationWhileReviewingAScorecardKeepsTheHostedTable() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var game = try match(seed: 35, after: 41)
        while game.result == nil { try playFixtureMove(in: &game) }
        let app = XCUIApplication()
        app.launchArguments = try savedMatchArguments(game)
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()

        app.buttons["host-create"].tap()
        XCTAssertTrue(app.buttons["host-start"].waitForExistence(timeout: 5))
        app.buttons["BackButton"].tap()
        app.buttons["practice-entry"].tap()
        app.buttons["view-scorecard"].tap()
        XCTAssertTrue(app.buttons["return-to-table"].waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(try roomInvitationURL())
        let stay = app.buttons["invite-stay"]
        XCTAssertTrue(stay.waitForExistence(timeout: 5))
        XCTAssertTrue(stay.isHittable)
        stay.tap()
        XCTAssertTrue(app.buttons["host-start"].exists)
    }

    func testSettledHistoryKeepsClaimedAndWinningDiscardsInOrder() throws {
        var game = try match(seed: 35, after: 41)
        while game.result == nil { try playFixtureMove(in: &game) }
        let table = game.table(for: .south)
        let timeline = try XCTUnwrap(table.discardTimeline)
        let claimed = try XCTUnwrap(timeline.first { discard in table.players.contains { player in
            player.melds.contains { $0.from == discard.seat && $0.tiles.contains(discard.tile) }
        } })
        let winning = try XCTUnwrap(game.result?.winningTile)
        XCTAssertEqual(claimed.id, timeline.first?.id)
        XCTAssertEqual(winning.id, timeline.last?.id)
        let app = try launchSavedMatch(game)
        app.buttons["view-scorecard"].tap()
        app.buttons["return-to-table"].tap()
        app.buttons["table-history"].tap()
        XCTAssertTrue(app.navigationBars["出牌与亮牌记录"].waitForExistence(timeout: 5))
        let history = app.scrollViews["table-history-scroll"]
        let first = element("history-discard-\(claimed.id)", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertTrue(history.frame.intersects(first.frame))
        XCTAssertTrue(first.label.contains("打出"))
        XCTAssertTrue(["吃", "碰", "杠"].contains { first.label.contains($0) })
        let last = visibleDiscard(winning.id, in: history)
        XCTAssertTrue(last.label.contains("打出"))
        XCTAssertTrue(last.label.contains("胡"))
    }

    func testOlderSaveDisplaysDiscardsMissingFromItsTimeline() throws {
        let isIPad = UIDevice.current.userInterfaceIdiom == .pad
        if isIPad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if isIPad { XCUIDevice.shared.orientation = .portrait } }
        var game = try match(seed: 35, after: 41)
        while game.result == nil { try playFixtureMove(in: &game) }
        let data = try JSONEncoder().encode(game)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "discardTimeline")
        let saved = try JSONDecoder().decode(FuzhouMatch.self, from: JSONSerialization.data(withJSONObject: old))
        let app = try launchSavedMatch(saved)
        if isIPad && app.windows.firstMatch.frame.width >= 1_050 {
            let overviewHistory = app.buttons["overview-open-history"]
            XCTAssertTrue(overviewHistory.waitForExistence(timeout: 5))
            XCTAssertTrue(overviewHistory.label.contains("出牌与亮牌记录"))
            overviewHistory.tap()
        } else {
            app.buttons["table-history"].tap()
        }
        XCTAssertTrue(app.staticTexts["早前打出的牌（按座位）"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["按出牌顺序"].exists)
        XCTAssertFalse(app.staticTexts["本局还没有出牌"].exists)
        let winning = try XCTUnwrap(saved.result?.winningTile)
        let history = app.scrollViews["table-history-scroll"]
        let row = visibleDiscard(winning.id, in: history)
        XCTAssertTrue(row.label.contains("你胡"))
    }

    private func visibleDiscard(_ id: Tile.ID, in history: XCUIElement) -> XCUIElement {
        let row = history.descendants(matching: .any).matching(identifier: "history-discard-\(id)").firstMatch
        let viewport = history.frame
        for _ in 0..<12 {
            if row.exists, viewport.intersects(row.frame) { return row }
            history.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.exists && viewport.intersects(row.frame), "Discard \(id) should be visible in history")
        return row
    }

    func testLargeTextClaimShowsTheDiscardAndOpensTheChowChoice() throws {
        let game = try match(seed: 193, after: 1)
        let app = try launchSavedMatch(game, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let discard = element("latest-discard", in: app)
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        XCTAssertTrue(discard.label.contains("六万"))
        let seat = element("seat-score-\(game.current.id)", in: app)
        XCTAssertTrue(seat.exists)
        XCTAssertTrue(seat.label.contains("手牌"))
        let chow = app.buttons["table-move-chow"]
        XCTAssertFalse(discard.frame.intersects(chow.frame))
        capture("largest-text-claim")
        chow.tap()
        XCTAssertTrue(app.buttons["confirm-meld"].waitForExistence(timeout: 5))
    }

    func testAuditRegressionLargeDrawKeepsItsInwardDiscardGesture() throws {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let game = try match(seed: 10, after: 31)
        let table = game.table(for: .south)
        let tile = try XCTUnwrap(table.drawn)
        XCTAssertFalse(table.isGold(tile))
        XCTAssertTrue(table.moves.contains(.win))
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let app = try launchSavedMatch(game, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
            let drawn = app.buttons["tile-\(tile.id)"]
            let ready = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: drawn)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, app.debugDescription)
            XCTAssertGreaterThan(drawn.frame.midX, app.frame.midX)
            XCTAssertTrue(drawn.label.contains("刚摸到"))
            capture(orientation == .portrait ? "large-draw-portrait" : "large-draw-landscape")
            let start = drawn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -70, dy: -54)))
            XCTAssertTrue(drawn.waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    func testAuditRegressionLargeTextOpponentWinKeepsRackAndShowsWideGroups() throws {
        XCUIDevice.shared.orientation = .portrait
        var game = try match(seed: 14, after: 29)
        while game.result == nil { try playFixtureMove(in: &game) }
        XCTAssertEqual(game.result?.winner, .west)
        let app = try launchSavedMatch(game, arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let reveal = app.scrollViews["winning-hand-scroll"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        let board = element("table-surface", in: app)
        XCTAssertGreaterThan(reveal.frame.width, board.frame.width * 0.85)
        XCTAssertGreaterThan(reveal.frame.height, 44)
        XCTAssertTrue(element("table-rack", in: app).exists)
        XCTAssertTrue(element("winning-hand-reveal", in: app).label.contains("自摸"))
        capture("large-text-opponent-win")
    }

    func testAuditRegressionOpponentTileCountAppearsAfterOpening() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "--ui-test-manual-opening"]
        app.launchForTesting()
        openFreshSoloGame(app)

        let skip = app.buttons["skip-opening"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        let seat = element("seat-score-\(Seat.north.id)", in: app)
        let backs = element("concealed-rack-\(Seat.north.id)", in: app)
        let count = app.staticTexts["inspected-rack-count"]
        XCTAssertTrue(["正在洗牌", "正在摆牌", "正在发牌", "正在补花", "开金"].contains(backs.label), backs.label)
        seat.tap()
        let close = app.buttons["完成"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        XCTAssertFalse(count.exists)
        close.tap()
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))
        XCTAssertTrue(backs.label.hasPrefix("手牌 "))
        seat.tap()
        XCTAssertTrue(count.waitForExistence(timeout: 3))
    }

    func testSettledHandsCanBeInspectedAfterAWinOrDraw() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixtures: [(seed: UInt64, moves: Int, winner: Seat?)] = [(14, 29, .west), (0, 36, nil)]
        for fixture in fixtures {
            var completed = try match(seed: fixture.seed, after: fixture.moves)
            while completed.result == nil { try playFixtureMove(in: &completed) }
            let result = try XCTUnwrap(completed.result)
            XCTAssertEqual(result.winner, fixture.winner)
            let app = try launchSavedMatch(completed)
            let scorecard = app.buttons["view-scorecard"]
            XCTAssertTrue(scorecard.waitForExistence(timeout: 5))
            if let winner = result.winner {
                XCTAssertEqual(element("winning-gain", in: app).label, "+\(result.delta(for: winner)) 分")
            }
            scorecard.tap()
            let review = element("review-settled-hands", in: app)
            XCTAssertTrue(review.waitForExistence(timeout: 5))
            review.tap()
            XCTAssertTrue(app.navigationBars["四家手牌"].exists)

            let selected = result.winner ?? .south
            XCTAssertTrue(element("settled-hand-\(selected.id)", in: app).waitForExistence(timeout: 5))
            if result.winner != nil { capture("settled-hand-review-win") }
            let other = selected.advanced(1)
            let wind = ["东", "南", "西", "北"][completed.table(for: .south).wind(for: other).id]
            let picker = app.segmentedControls["settled-seat-picker"]
            let nextSeat = picker.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", wind)).firstMatch
            XCTAssertTrue(nextSeat.exists)
            nextSeat.tap()
            XCTAssertTrue(element("settled-hand-\(other.id)", in: app).waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testTranslatedMeldButtonsStillOfferEveryLegalAction() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let fixture = try match(seed: 193, after: 1)
        let app = try launchSavedMatch(fixture, arguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"],
                                       resumeLabel: "Resume Solo Game")
        for (identifier, label) in [("chow", "Chow"), ("pung", "Pung"), ("kong", "Kong"), ("pass", "Pass")] {
            let button = app.buttons["table-move-\(identifier)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5), identifier)
            XCTAssertEqual(button.label, label)
            XCTAssertTrue(button.isHittable, identifier)
        }
        app.buttons["table-move-kong"].tap()
        XCTAssertTrue(app.buttons["confirm-meld"].waitForExistence(timeout: 5))
    }

    func testChangingLanguageKeepsTheCurrentHandAndRelocalizesTheScorecard() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let opening = try match(seed: 53518, after: 0)
        let app = try launchSavedMatch(opening, arguments: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"],
                                       resumeLabel: "Resume Solo Game")
        let win = app.buttons["declare-win"]
        XCTAssertTrue(win.waitForExistence(timeout: 5))
        XCTAssertEqual(win.label, "Rob the Gold")

        app.buttons["table-settings"].tap()
        let row = app.buttons["app-language-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["language-option-es"].tap()
        app.buttons["language-confirm"].tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
        app.buttons["Listo"].tap()
        XCTAssertTrue(win.waitForExistence(timeout: 5))
        XCTAssertEqual(win.label, "Ganar con la ficha de oro")
        win.tap()

        let scorecard = app.buttons["view-scorecard"]
        XCTAssertTrue(scorecard.waitForExistence(timeout: 8))
        scorecard.tap()
        let total = element("score-total", in: app)
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.contains("Total por pago"), total.label)
        let basePoints = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Puntos base")).firstMatch
        XCTAssertTrue(basePoints.exists)
    }

    func testScorecardAddressesThePlayerWhoPaysForTheirDiscard() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let completed = try match(seed: 336, after: 39)
        let result = try XCTUnwrap(completed.result)
        XCTAssertEqual(result.source, .south)
        XCTAssertEqual(result.winner, .east)
        XCTAssertTrue(completed.table(for: .south).players[Seat.east.id].melds.contains { $0.kind == .concealedKong })

        for (language, region, resume, payment) in [
            ("en", "en_US", "Resume Solo Game", "You pay \(result.points) points"),
            ("es", "es_MX", "Continuar partida individual", "Pagas \(result.points) puntos"),
        ] {
            let app = try launchSavedMatch(completed, arguments: ["-AppleLanguages", "(\(language))", "-AppleLocale", region],
                                           resumeLabel: resume)
            app.buttons["view-scorecard"].tap()
            let banner = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", payment)).firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 5), payment)
            capture("review-discard-scorecard-\(language)")
            app.terminate()
        }
    }

    func testDoubleLengthClaimControlsStayClearOfTheDiscard() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let fixture = try match(seed: 193, after: 1)
        let app = try launchSavedMatch(fixture, arguments: [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-NSDoubleLocalizedStrings", "YES",
        ], resumeLabel: "Resume Solo Game")
        let discard = element("latest-discard", in: app)
        let kong = app.buttons["table-move-kong"]
        XCTAssertTrue(kong.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(kong.label.count, "Kong".count, kong.label)

        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let window = app.windows.firstMatch
            let rotated = NSPredicate { _, _ in
                orientation.isPortrait ? window.frame.height > window.frame.width : window.frame.width > window.frame.height
            }
            XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: rotated, evaluatedWith: app)], timeout: 5), .completed)
            XCTAssertTrue(kong.isHittable)
            XCTAssertTrue(discard.exists)
            XCTAssertFalse(kong.frame.intersects(discard.frame))
            capture("double-length-claim-\(orientation.rawValue)")
        }
        kong.tap()
        XCTAssertTrue(app.buttons["confirm-meld"].waitForExistence(timeout: 5))
    }

    func testIPadSpanishClaimAndHistoryAtLargeTextSize() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let fixture = try match(seed: 193, after: 1)
        let app = try launchSavedMatch(fixture, arguments: [
            "-AppleLanguages", "(es)", "-AppleLocale", "es_MX",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ], resumeLabel: "Continuar partida individual")
        let chow = app.buttons["table-move-chow"]
        let discard = element("latest-discard", in: app)
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        XCTAssertTrue(discard.label.localizedCaseInsensitiveContains("seis de caracteres"), discard.label)
        XCTAssertTrue(chow.isHittable)
        XCTAssertFalse(chow.frame.intersects(discard.frame))
        capture("localized-ipad-large-spanish-claim")
        chow.tap()
        XCTAssertTrue(app.buttons["confirm-meld"].waitForExistence(timeout: 5))
        app.buttons["cancel-meld-preview"].tap()
        app.buttons["table-history"].tap()
        XCTAssertTrue(app.navigationBars["Descartes y fichas expuestas"].waitForExistence(timeout: 5))
        capture("localized-ipad-large-spanish-history")
    }

    func testOpeningHandThroughScorecardInEachLanguage() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let opening = try match(seed: 53518, after: 0)
        XCTAssertEqual(opening.table(for: .south).step, .opening)
        XCTAssertTrue(opening.legalMoves(for: .south).contains(.win))
        var completed = opening
        while completed.result == nil { try playFixtureMove(in: &completed) }
        let points = try XCTUnwrap(completed.result).points
        let languages = [
            (id: "en", region: "en_US", resume: "Resume Solo Game", action: "Rob the Gold",
             result: "Rob the Gold", total: "Total per Payment"),
            (id: "zh-Hans", region: "zh_CN", resume: "继续单机", action: "抢金",
             result: "抢金", total: "每份合计"),
            (id: "zh-Hant", region: "zh_TW", resume: "繼續單人牌局", action: "搶金",
             result: "搶金", total: "每份合計"),
            (id: "es", region: "es_MX", resume: "Continuar partida individual", action: "Ganar con la ficha de oro",
             result: "Victoria con la ficha de oro", total: "Total por pago"),
        ]
        for language in languages {
            let app = try launchSavedMatch(opening, arguments: ["-AppleLanguages", "(\(language.id))", "-AppleLocale", language.region],
                                           resumeLabel: language.resume)
            let win = app.buttons["declare-win"]
            XCTAssertTrue(win.waitForExistence(timeout: 6), language.id)
            XCTAssertEqual(win.label, language.action)
            XCTAssertTrue(win.isHittable, language.id)
            capture("localized-opening-hand-\(language.id)")
            win.tap()

            let reveal = element("winning-hand-reveal", in: app)
            XCTAssertTrue(reveal.waitForExistence(timeout: 8), language.id)
            XCTAssertTrue(reveal.label.contains(language.result), reveal.label)
            XCTAssertTrue(element("winning-pair", in: app).exists)
            app.buttons["view-scorecard"].tap()
            let total = element("score-total", in: app)
            XCTAssertTrue(total.waitForExistence(timeout: 6), language.id)
            XCTAssertTrue(total.label.contains(language.total) && total.label.contains("\(points)"), total.label)
            capture("localized-completed-scorecard-\(language.id)")
            app.buttons["return-to-table"].tap()
            XCTAssertTrue(app.buttons["table-next-hand"].isHittable, language.id)
            app.terminate()
        }
    }

    func testSavedGoldWinScorecardUsesThePlayersLanguage() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        var completed = try match(seed: 53518, after: 0)
        while completed.result == nil { try playFixtureMove(in: &completed) }
        let result = try XCTUnwrap(completed.result)
        XCTAssertEqual(result.kind, .robGold)

        let languages = [
            (id: "en", region: "en_US", resume: "Resume Solo Game", win: "Rob the Gold", base: "Base points",
             total: "Total per Payment"),
            (id: "es", region: "es_MX", resume: "Continuar partida individual", win: "Victoria con la ficha de oro",
             base: "Puntos base", total: "Total por pago"),
        ]
        for language in languages {
            let app = try launchSavedMatch(completed, arguments: ["-AppleLanguages", "(\(language.id))", "-AppleLocale", language.region],
                                           resumeLabel: language.resume)
            let reveal = element("winning-hand-reveal", in: app)
            XCTAssertTrue(reveal.waitForExistence(timeout: 8), language.id)
            XCTAssertTrue(reveal.label.contains(language.win), reveal.label)

            app.buttons["view-scorecard"].tap()
            let total = element("score-total", in: app)
            XCTAssertTrue(total.waitForExistence(timeout: 6), language.id)
            XCTAssertTrue(total.label.contains(language.total), total.label)
            XCTAssertTrue(total.label.contains("\(result.points)"), total.label)
            let base = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", language.base)).firstMatch
            XCTAssertTrue(base.exists, language.id)
            capture("localized-scorecard-\(language.id)")
            app.terminate()
        }
    }

    func testWinRevealAndScorecardFollowTheSameHand() async throws {
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let cases: [(seed: UInt64, moves: Int, kind: WinKind?, winner: Seat?, label: String)] = [
            (35, 41, .discard, .south, "胡"),     // Player claims a discard after two melds.
            (14, 29, .selfDraw, .west, "自摸"),   // AI wins from its draw after two melds.
            (53518, 0, .robGold, .south, "抢金"),
            (0, 36, nil, nil, "流局"),
        ]

        for (index, fixture) in cases.enumerated() {
            let landscape = index == 1
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            let before = try match(seed: fixture.seed, after: fixture.moves)
            var completed = before
            while completed.result == nil { try playFixtureMove(in: &completed) }
            let result = try XCTUnwrap(completed.result)
            XCTAssertEqual(result.kind, fixture.kind)
            XCTAssertEqual(result.winner, fixture.winner)
            let app = try launchSavedMatch(before)
            XCTAssertFalse(app.buttons["skip-opening"].exists)
            let comparesNextHand = index == 0 || index == cases.count - 1
            let rack = element("table-rack", in: app)
            let liveRackSlot = comparesNextHand ? try await settledRackSlot(in: rack) : nil
            let liveBoardTop = element("table-surface", in: app).frame.minY

            if before.result == nil, fixture.winner == .south {
                let board = element("table-surface", in: app)
                let actions = element("table-actions", in: app)
                XCTAssertTrue(actions.waitForExistence(timeout: 5))
                assertContains(board.frame, actions.frame)
                if fixture.kind == .discard {
                    XCTAssertTrue(element("latest-discard", in: app).exists)
                    XCTAssertFalse(actions.frame.intersects(element("latest-discard", in: app).frame))
                    capture("claim-actions")
                }
                let win = app.buttons["declare-win"]
                let pass = app.buttons["table-move-pass"]
                XCTAssertGreaterThan(win.frame.width, pass.frame.width)
                XCTAssertGreaterThan(win.frame.height, pass.frame.height)
                win.tap()
            }

            let scorecard = app.buttons["view-scorecard"]
            XCTAssertTrue(scorecard.waitForExistence(timeout: 8))
            let board = element("table-surface", in: app)
            let settledFrame = board.frame
            let outcome = result.winner == nil ? "drawn-hand" : "winning-hand-reveal"
            capture("completed-\(index)")
            XCTAssertTrue(element(outcome, in: app).exists)
            XCTAssertTrue(element(outcome, in: app).label.contains(fixture.label))
            XCTAssertFalse(app.buttons["next-hand"].exists)
            let tableNext = app.buttons["table-next-hand"]
            XCTAssertTrue(tableNext.isHittable)
            XCTAssertTrue(element("table-score-delta", in: app).label.contains("\(result.delta(for: .south))"))
            if let winner = result.winner {
                let reveal = app.scrollViews["winning-hand-scroll"]
                XCTAssertTrue(reveal.exists)
                if winner == .south {
                    XCTAssertFalse(element("table-rack", in: app).exists)
                    if element("table-region", in: app).exists {
                        XCTAssertFalse(board.frame.intersects(reveal.frame))
                        assertContains(app.windows.firstMatch.frame, reveal.frame)
                    } else {
                        XCTAssertGreaterThan(reveal.frame.width, settledFrame.width * 0.85)
                        XCTAssertTrue(board.frame.contains(reveal.frame))
                    }
                    XCTAssertFalse(reveal.frame.intersects(scorecard.frame))
                } else if landscape {
                    XCTAssertTrue(element("table-rack", in: app).exists)
                    if element("table-region", in: app).exists || UIDevice.current.userInterfaceIdiom == .pad {
                        // The reveal can share the felt with the seats or with inline controls.
                        assertContains(settledFrame, reveal.frame)
                        XCTAssertFalse(reveal.frame.intersects(scorecard.frame))
                        XCTAssertTrue(reveal.isHittable)
                    } else {
                        XCTAssertEqual(reveal.frame.minY, settledFrame.minY, accuracy: 2)
                        XCTAssertEqual(reveal.frame.maxY, settledFrame.maxY, accuracy: 2)
                    }
                    element("seat-score-\(winner.id)", in: app).tap()
                    let count = app.staticTexts["inspected-rack-count"]
                    XCTAssertTrue(count.waitForExistence(timeout: 5))
                    XCTAssertEqual(count.label, "手牌 \(result.winningHand.count) 张")
                    app.buttons["完成"].tap()
                    XCTAssertTrue(count.waitForNonExistence(timeout: 5))
                }
                XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "revealed-winning-tile").count, 1)
                XCTAssertTrue(element("winning-pair", in: app).exists)
                for meld in completed.table(for: .south).players[winner.id].melds {
                    XCTAssertTrue(element("revealed-meld-\(meld.id)", in: app).exists)
                }
            }

            if fixture.kind == .robGold {
                XCUIDevice.shared.orientation = .landscapeLeft
                XCTAssertTrue(element(outcome, in: app).exists)
                XCTAssertTrue(scorecard.isHittable)
                XCUIDevice.shared.orientation = .portrait
            }

            scorecard.tap()
            let returnButton = app.buttons["return-to-table"]
            XCTAssertTrue(returnButton.waitForExistence(timeout: 5))
            XCTAssertTrue(app.navigationBars["本局结算"].exists)
            XCTAssertTrue(returnButton.isHittable)
            if result.winner != nil {
                XCTAssertTrue(element("winning-pair", in: app).exists)
                XCTAssertTrue(element("score-total", in: app).label.contains("\(result.points)"))
                capture("grouped-scorecard-\(index)")
            }
            XCTAssertFalse(scorecard.isHittable)
            returnButton.tap()
            XCTAssertTrue(element(outcome, in: app).waitForExistence(timeout: 5))
            assertFrames([board.frame], match: [settledFrame])

            if let liveRackSlot {
                if index == 0 {
                    scorecard.tap()
                    app.buttons["next-hand"].tap()
                } else {
                    tableNext.tap()
                }
                let skip = app.buttons["skip-opening"]
                XCTAssertTrue(skip.waitForExistence(timeout: 5))
                XCTAssertFalse(returnButton.exists)
                skip.tap()
                XCTAssertTrue(skip.waitForNonExistence(timeout: 3))
                XCTAssertFalse(scorecard.exists)
                // The accessibility container can grow to include a draw or claim. Check the
                // top of the board and the first physical rack slot across the new deal.
                XCTAssertEqual(board.frame.minY, liveBoardTop, accuracy: 1)
                let nextRackSlot = try await settledRackSlot(in: rack)
                assertFrames([nextRackSlot], match: [liveRackSlot], labels: ["first rack tile"])
            }
            app.terminate()
        }
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func rackTileFrames(in element: any XCUIElementSnapshot) -> [CGRect] {
        // The separate draw slot can come before the hand in accessibility order.
        if element.identifier == "drawn-tile-dock" { return [] }
        if element.elementType == .button, element.identifier.hasPrefix("tile-"), !element.frame.isEmpty {
            return [element.frame]
        }
        return element.children.flatMap { rackTileFrames(in: $0) }
    }

    private func settledRackSlot(in rack: XCUIElement) async throws -> CGRect {
        // The Duo can expose the incoming rack while navigation still changes the bottom inset.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        var previous = CGRect.null
        var unchangedSince = clock.now
        while clock.now < deadline {
            let frames = rack.exists ? try rackTileFrames(in: rack.snapshot()) : []
            let frame = frames.min { ($0.minY, $0.minX) < ($1.minY, $1.minX) } ?? .null
            if frame != previous {
                previous = frame
                unchangedSince = clock.now
            } else if !frame.isEmpty, unchangedSince.duration(to: clock.now) >= .milliseconds(650) {
                return frame
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTFail("The first rack slot did not settle at a visible position. Last frame: \(previous)")
        return previous
    }

    private func openFreshSoloGame(_ app: XCUIApplication) {
        app.buttons["practice-entry"].tap()
        let start = app.buttons["start-solo-setup"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
    }

    private func assertHighlighted(_ ids: Set<Tile.ID>, in hand: [Tile], app: XCUIApplication,
                                   includingIdenticalCopies: Bool = false,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let kinds = Set(hand.filter { ids.contains($0.id) }.map(\.kind))
        for tile in hand {
            let highlighted = app.buttons["tile-\(tile.id)"].value as? String == "牌组候选"
            XCTAssertEqual(highlighted, includingIdenticalCopies ? kinds.contains(tile.kind) : ids.contains(tile.id),
                           "Tile \(tile.id)", file: file, line: line)
        }
    }

    private func assertContains(_ outer: CGRect, _ inner: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        // Accessibility can round a shared parent/child edge to different fractions of a point.
        XCTAssertTrue(outer.insetBy(dx: -0.25, dy: -0.25).contains(inner),
                      "Expected \(outer) to contain \(inner)", file: file, line: line)
    }

    private func assertFrames(_ frames: [CGRect], match expected: [CGRect],
                              labels: [String] = ["board"],
                              file: StaticString = #filePath, line: UInt = #line) {
        guard frames.count == expected.count, frames.count == labels.count else {
            XCTFail("Every frame comparison needs an expected frame and a label", file: file, line: line)
            return
        }
        for (label, (actual, original)) in zip(labels, zip(frames, expected)) {
            let difference = "\(label) moved from \(original) to \(actual)"
            XCTAssertEqual(actual.minX, original.minX, accuracy: 1, difference, file: file, line: line)
            XCTAssertEqual(actual.minY, original.minY, accuracy: 1, difference, file: file, line: line)
            XCTAssertEqual(actual.width, original.width, accuracy: 1, difference, file: file, line: line)
            XCTAssertEqual(actual.height, original.height, accuracy: 1, difference, file: file, line: line)
        }
    }

    private func capture(_ name: String, screenshot: XCUIScreenshot = XCUIScreen.main.screenshot()) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func savedMatchArguments(_ match: FuzhouMatch) throws -> [String] {
        let save = try JSONEncoder().encode(match).map { String(format: "%02x", $0) }.joined()
        // Foundation reads OpenStep data literals in the launch argument domain.
        return ["-play-access.archive.v1", "", "-solo-match.v2", "<\(save)>"]
    }

    private func launchSavedMatch(_ match: FuzhouMatch, arguments: [String] = [], resumeLabel: String = "继续单机") throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = try savedMatchArguments(match) + arguments
        app.launchForTesting()
        let practice = app.buttons["practice-entry"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        XCTAssertTrue(practice.label.contains(resumeLabel), practice.label)
        practice.tap()
        return app
    }

    private func olderSaveWithDecidedDiscard(houseRules: FuzhouHouseRules? = nil) throws -> FuzhouMatch {
        let match = try match(seed: 662, after: 24, houseRules: houseRules)
        XCTAssertTrue(match.legalMoves(for: .north).contains(.win))
        let data = try JSONEncoder().encode(match)
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // Earlier versions saved the computer's Hu while still waiting for the player's Pung or Pass.
        saved["responses"] = [
            ["pending": ["_0": Seat.south.rawValue]],
            ["chose": ["_0": Seat.north.rawValue, "_1": ["win": [String: String]()]]],
        ]
        return try JSONDecoder().decode(FuzhouMatch.self, from: JSONSerialization.data(withJSONObject: saved))
    }

    private func opponentConcealedKongMatch() throws -> FuzhouMatch {
        var game = try match(seed: 76, after: 0)
        let kong = try XCTUnwrap(game.legalMoves(for: .east).first {
            if case .meld(.concealedKong, _) = $0 { return true }
            return false
        })
        XCTAssertTrue(game.apply(kong, by: .east))
        XCTAssertTrue(game.apply(.discard(25), by: .east))
        XCTAssertEqual(game.table(for: .south).step, .claim)
        XCTAssertTrue(game.legalMoves(for: .south).contains(.pass))
        return game
    }

    private func match(seed: UInt64, after moves: Int, houseRules: FuzhouHouseRules? = nil) throws -> FuzhouMatch {
        var random = FixtureRandom(seed: seed)
        var match = FuzhouMatch(using: &random, ruleset: .pureSuit, houseRules: houseRules)
        for _ in 0..<moves { try playFixtureMove(in: &match) }
        return match
    }

    private func playFixtureMove(in match: inout FuzhouMatch) throws {
        let seat = try XCTUnwrap(Seat.allCases.first { !match.legalMoves(for: $0).isEmpty })
        let moves = match.legalMoves(for: seat)
        let meld = moves.first { if case .meld = $0 { true } else { false } }
        let move: Move = moves.contains(.win) ? .win : meld ?? (moves.contains(.pass) ? .pass : moves[0])
        XCTAssertTrue(match.apply(move, by: seat))
    }
}

private struct FixtureRandom: RandomNumberGenerator {
    var seed: UInt64

    mutating func next() -> UInt64 {
        seed &+= 0x9E3779B97F4A7C15
        var result = seed
        result = (result ^ (result >> 30)) &* 0xBF58476D1CE4E5B9
        result = (result ^ (result >> 27)) &* 0x94D049BB133111EB
        return result ^ (result >> 31)
    }
}
