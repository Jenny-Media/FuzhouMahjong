import XCTest

@MainActor
final class CardFlowTests: XCTestCase {
    func testRulesAndFreeJoining() {
        let app = launch()
        capture("cards-home")
        app.buttons["card-rules"].tap()
        app.buttons["card-close-rules"].tap()
        app.buttons["card-nearby"].tap()
        let leave = app.buttons["card-leave-lobby"]
        XCTAssertTrue(leave.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["nearby-code-join"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["nearby-scan"].exists)
        capture("cards-lobby")
        app.buttons["card-lobby-rules"].tap()
        app.buttons["card-close-rules"].tap()
        leave.tap()
        XCTAssertTrue(app.buttons["card-practice"].waitForExistence(timeout: 5))
    }

    func testInvitationDismissesPurchaseAndPreservesAnActiveDeal() throws {
        let app = launch()
        let prefix = "media.jenny.CardGames.UITests"
        let bundle = try XCTUnwrap(Bundle(for: type(of: self)).bundleIdentifier)
        XCTAssertTrue(bundle.hasPrefix(prefix))
        let suffix = bundle.dropFirst(prefix.count)
        let link = try XCTUnwrap(URL(string: "card-games\(suffix)://join/\(UUID().uuidString)"))
        app.buttons["card-access"].tap()
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(link)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        XCTAssertFalse(close.exists)
        cancel.tap()
        app.buttons["card-leave-lobby"].tap()
        app.buttons["card-practice"].tap()
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bigtwo-card-'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 6))
        let initial = Set(cards.allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(initial.count, 13)
        XCUIDevice.shared.system.open(link)
        let stay = app.buttons["stay-in-game"]
        XCTAssertTrue(stay.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["switch-invite"].exists)
        XCTAssertFalse(app.buttons["switch-invite"].isEnabled)
        stay.tap()
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(Set(cards.allElementsBoundByIndex.map(\.identifier)), initial)
    }

    func testLocalizedHome() {
        for (language, label) in [("en", "Nearby games"), ("es", "Partidas cercanas"), ("zh-Hant", "附近牌局")] {
            let app = launch(language)
            XCTAssertTrue(app.buttons["card-nearby"].label.contains(label))
            capture("cards-home-\(language)")
            app.terminate()
        }
    }

    func testFirstLaunchAndCardLanguageChange() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "--isolated-practice", "--test-language", UUID().uuidString]
        app.launch()
        let traditional = app.buttons["language-zh-Hant"]
        XCTAssertTrue(traditional.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["language-en"].exists)
        XCTAssertTrue(app.buttons["language-es"].exists)
        XCTAssertFalse(app.buttons["card-practice"].exists)
        capture("cards-language")
        traditional.tap()
        XCTAssertTrue(app.staticTexts["同桌紙牌"].waitForExistence(timeout: 5))
        app.buttons["card-nearby"].tap()
        let scan = app.buttons["nearby-scan"]
        XCTAssertTrue(scan.waitForExistence(timeout: 6))
        XCTAssertTrue(scan.label.contains("掃描邀請"), scan.label)
        let host = app.buttons["nearby-host"]
        // The host section is created lazily below the join controls.
        if !host.exists { app.swipeUp() }
        XCTAssertTrue(host.waitForExistence(timeout: 6))
        XCTAssertTrue(host.label.contains("建立牌局"), host.label)
        app.buttons["card-leave-lobby"].tap()
        app.buttons["card-practice"].tap()
        let opponent = app.descendants(matching: .any).matching(identifier: "bigtwo-seat-1").firstMatch
        XCTAssertTrue(opponent.waitForExistence(timeout: 6))
        XCTAssertTrue(opponent.label.contains("電腦 1"), opponent.label)
        app.buttons["card-leave"].tap()
        app.buttons["game-language"].tap()
        let simplified = app.buttons["language-zh-Hans"]
        XCTAssertTrue(simplified.waitForExistence(timeout: 5))
        XCTAssertTrue(traditional.isSelected)
        simplified.tap()
        XCTAssertTrue(app.staticTexts["同桌纸牌"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["同桌纸牌"].waitForExistence(timeout: 8))
        XCTAssertFalse(simplified.exists)
    }

    func testDragOpeningCardUndoAndDropSelectedPair() {
        let app = launch(arguments: ["--opening-pair"])
        app.buttons["card-practice"].tap()
        let drop = app.staticTexts["bigtwo-drop-zone"]
        XCTAssertTrue(drop.waitForExistence(timeout: 8))
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bigtwo-card-'"))
        let initial = cards.allElementsBoundByIndex.map(\.identifier)
        XCTAssertEqual(initial.count, 13)
        let diamond = app.buttons["bigtwo-card-2"]
        let club = app.buttons["bigtwo-card-15"]
        let undo = app.buttons["quick-undo"]
        let play = app.buttons["bigtwo-play"]
        app.buttons["bigtwo-card-3"].press(forDuration: 0.25, thenDragTo: drop)
        XCTAssertFalse(undo.exists)
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), initial)
        XCTAssertFalse(play.isEnabled)
        diamond.press(forDuration: 0.25, thenDragTo: drop)
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        undo.tap()
        XCTAssertTrue(drop.waitForExistence(timeout: 5))
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), initial)
        XCTAssertFalse(play.isEnabled)

        diamond.tap()
        club.tap()
        XCTAssertTrue(diamond.isSelected && club.isSelected)
        XCTAssertTrue(play.isEnabled)
        capture("cards-selected-pair")
        club.press(forDuration: 0.25, thenDragTo: drop)
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        capture("cards-quick-undo")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 6))
        XCTAssertTrue(diamond.waitForNonExistence(timeout: 5))
        let remaining = initial.filter { $0 != "bigtwo-card-2" && $0 != "bigtwo-card-15" }
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), remaining)
    }

    func testFoldSeparatesTheTrickFromThePrivateHand() throws {
        #if targetEnvironment(simulator) && canImport(XCUIAutomation, _version: 25511)
        guard #available(iOS 27.1, *), let hinge = XCUIDevice.shared.hinge else {
            throw XCTSkip("Requires an iPhone Duo simulator")
        }
        let angle = hinge.angle
        let orientation = XCUIDevice.shared.orientation
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.orientation = orientation
            XCUIDevice.shared.hinge?.angle = angle
        }
        let app = launch(arguments: ["--opening-pair"])
        app.buttons["card-practice"].tap()
        hinge.angle = .pi / 2
        for book in [true, false] {
            XCUIDevice.shared.orientation = book ? .portrait : .landscapeLeft
            let turn = app.staticTexts["bigtwo-turn"]
            let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bigtwo-card-'")).firstMatch
            let separated = expectation(for: NSPredicate { _, _ in
                guard turn.exists, card.exists else { return false }
                let table = turn.frame
                let hand = card.frame
                let mid = app.frame
                return book ? table.maxX < mid.midX && hand.minX > mid.midX
                            : table.maxY < mid.midY && hand.minY > mid.midY
            }, evaluatedWith: app)
            wait(for: [separated], timeout: 8)
            capture(book ? "cards-book" : "cards-tabletop")
            if !book {
                let drop = app.staticTexts["bigtwo-drop-zone"]
                let diamond = app.buttons["bigtwo-card-2"]
                let pending = app.staticTexts["bigtwo-pending"]
                let midY = app.frame.midY
                XCTAssertTrue(drop.isHittable)
                diamond.press(forDuration: 0.25, thenDragTo: drop)
                XCTAssertTrue(pending.exists)
                XCTAssertGreaterThan(pending.frame.minY, midY)
                capture("cards-tabletop-pending")
                XCTAssertTrue(diamond.waitForNonExistence(timeout: 6))
            }
        }
        #else
        throw XCTSkip("Requires simulator hinge support")
        #endif
    }

    func testPracticePlaysAndResumesWithoutAnotherDeal() {
        let app = launch()
        let practice = app.buttons["card-practice"]
        practice.tap()
        let hint = app.buttons["bigtwo-hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 8))
        let enabled = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: hint)
        wait(for: [enabled], timeout: 12)
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bigtwo-card-'"))
        let original = Set(cards.allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(original.count, 13)
        capture("cards-table")
        hint.tap()
        let play = app.buttons["bigtwo-play"]
        let pass = app.buttons["bigtwo-pass"]
        let selected = Set(cards.allElementsBoundByIndex.filter(\.isSelected).map(\.identifier))
        if play.isEnabled {
            XCTAssertFalse(selected.isEmpty)
            play.tap()
        } else {
            XCTAssertTrue(pass.isEnabled)
            XCTAssertTrue(selected.isEmpty)
            pass.tap()
        }
        let after = original.subtracting(selected)
        let settled = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: hint)
        wait(for: [settled], timeout: 12)
        XCTAssertEqual(Set(cards.allElementsBoundByIndex.map(\.identifier)), after)
        app.buttons["card-leave"].tap()
        XCTAssertTrue(practice.waitForExistence(timeout: 4))
        XCTAssertTrue(practice.label.contains("继续"))
        practice.tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 6))
        XCTAssertEqual(Set(cards.allElementsBoundByIndex.map(\.identifier)), after)
        capture("cards-resume")
    }

    private func launch(_ language: String = "zh-Hans", arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", "zh_CN",
                               "--isolated-practice"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["card-nearby"].waitForExistence(timeout: 8))
        return app
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
