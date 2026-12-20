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
        let app = launch()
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

    private func launch(_ language: String = "zh-Hans") -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", "zh_CN", "--isolated-practice"]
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
