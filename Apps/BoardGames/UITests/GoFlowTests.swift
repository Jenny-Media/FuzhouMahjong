import XCTest

@MainActor
final class GoFlowTests: XCTestCase {
    private func open(_ size: String = "9×9", mode: String = "local") -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let go = app.buttons["choose-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 8))
        go.tap()
        app.segmentedControls.buttons[size].tap()
        app.startBoardGame(mode)
        XCTAssertTrue(app.buttons["go-point-0-0"].waitForExistence(timeout: 6))
        return app
    }

    func testLocalCaptureScoringResumeAndRematch() {
        let app = open()
        let corner = app.buttons["go-point-0-0"]
        let frame = corner.frame
        app.buttons["go-point-1-0"].tap()
        corner.tap()
        XCTAssertFalse(corner.isEnabled)
        app.buttons["go-point-0-1"].tap()
        XCTAssertEqual(corner.value as? String, "空位")
        for _ in 0..<2 { app.buttons["go-pass"].tap() }
        XCTAssertTrue(app.buttons["go-accept"].waitForExistence(timeout: 3))
        XCTAssertEqual(corner.frame, frame)
        app.buttons["go-accept"].tap()
        let stone = app.buttons["go-point-1-0"]
        stone.tap()
        XCTAssertTrue(stone.isSelected)
        capture("go-mark-dead")
        app.buttons["go-accept"].tap()
        XCTAssertTrue(app.buttons["go-resume"].exists)
        app.buttons["go-resume"].tap()
        XCTAssertFalse(stone.isSelected)
        for _ in 0..<2 { app.buttons["go-pass"].tap() }
        for _ in 0..<2 { app.buttons["go-accept"].tap() }
        XCTAssertTrue(app.staticTexts["go-outcome"].waitForExistence(timeout: 4))
        capture("go-result")
        app.buttons["review-board"].tap()
        app.buttons["close-replay"].tap()
        app.buttons["go-rematch"].tap()
        XCTAssertTrue(app.buttons["go-pass"].waitForExistence(timeout: 4))
        XCTAssertTrue(stone.isEnabled)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
    }

    func testTwoCornersAndTwoPassesShowKomiAndWhiteWin() {
        let app = open()
        app.buttons["go-point-0-0"].tap()
        app.buttons["go-point-8-8"].tap()
        for _ in 0..<2 { app.buttons["go-pass"].tap() }
        let score = app.staticTexts["go-score"]
        XCTAssertTrue(score.waitForExistence(timeout: 3))
        XCTAssertTrue(score.label.contains("1") && score.label.contains("8.5"), score.label)
        app.buttons["go-accept"].tap()
        XCTAssertFalse(app.staticTexts["go-outcome"].exists)
        app.buttons["go-accept"].tap()
        let outcome = app.staticTexts["go-outcome"]
        XCTAssertTrue(outcome.waitForExistence(timeout: 4))
        XCTAssertTrue(outcome.label.contains("白"), outcome.label)
    }

    func testScoringAccessibilityDistinguishesColorsAndNeutralPoints() {
        let app = open()
        let black = app.buttons["go-point-0-1"]
        let white = app.buttons["go-point-8-7"]
        black.tap()
        white.tap()
        app.buttons["go-point-1-0"].tap()
        app.buttons["go-point-7-8"].tap()
        for _ in 0..<2 { app.buttons["go-pass"].tap() }
        XCTAssertTrue(app.buttons["go-accept"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["go-point-0-0"].value as? String, "黑方领地")
        XCTAssertEqual(app.buttons["go-point-8-8"].value as? String, "白方领地")
        XCTAssertEqual(app.buttons["go-point-4-4"].value as? String, "空位")
        black.tap()
        white.tap()
        XCTAssertEqual(black.value as? String, "黑方死子")
        XCTAssertEqual(white.value as? String, "白方死子")
        white.tap()
        XCTAssertEqual(white.value as? String, "白子")
    }

    func testLargeBoardDragAndConfirmation() {
        let app = open("19×19")
        let start = app.buttons["go-point-18-18"]
        let center = app.buttons["go-point-9-9"]
        let frame = center.frame
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        start.press(forDuration: 0.45, thenDragTo: center, withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertTrue(center.isSelected)
        XCTAssertEqual(center.value as? String, "准备落黑子")
        XCTAssertEqual(frame, center.frame)
        XCTAssertFalse(app.buttons["go-pass"].isEnabled)
        capture("go-19-preview")
        app.buttons["confirm-move"].tap()
        XCTAssertTrue(start.isEnabled)
        XCTAssertFalse(center.isEnabled)
        XCTAssertEqual(frame, center.frame)
    }

    func testPracticeResumeUndoAndCount() {
        let app = open("13×13", mode: "computer")
        let point = app.buttons["go-point-6-6"]
        point.tap()
        let undo = app.buttons["undo-move"]
        XCTAssertTrue(undo.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        app.buttons["match-leave"].tap()
        app.tapBoardAction("continue-practice")
        XCTAssertTrue(undo.waitForExistence(timeout: 6))
        XCTAssertFalse(point.isEnabled)
        capture("go-practice")
        undo.tap()
        XCTAssertTrue(point.isEnabled)
        app.buttons["go-pass"].tap()
        let accept = app.buttons["go-accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 6))
        accept.tap()
        XCTAssertTrue(app.staticTexts["go-outcome"].waitForExistence(timeout: 6))
    }

    func testLocalizedShelfAndGoRules() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        for (language, region, name) in [("zh-Hans","zh_CN","围棋"), ("zh-Hant","zh_TW","圍棋"),
                                        ("en","en_US","Go"), ("es","es_ES","Go")] {
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region,
                                   "--isolated-practice", "-go.size", "9", "-go.difficulty", "medium",
                                   "-board.nickname", language.hasPrefix("zh") ? "小夏" : "Alex"]
            app.launchEnvironment["BOARD_HOST_TEST"] = UUID().uuidString
            app.launch()
            let go = app.buttons["choose-go"]
            XCTAssertTrue(go.waitForExistence(timeout: 8))
            XCTAssertEqual(go.label, name)
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            XCTAssertTrue(app.buttons["board-create"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["board-join"].isHittable)
            let home = XCTAttachment(screenshot: app.screenshot())
            home.name = "six-home-" + language
            home.lifetime = .keepAlways
            add(home)
            go.tap()
            XCTAssertTrue(app.segmentedControls.buttons["9×9"].isSelected)
            capture("go-setup-" + language)
            app.buttons["board-rules"].tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 4))
            capture("go-rules-" + language)
            app.navigationBars.buttons.firstMatch.tap()
            app.startBoardGame("local")
            let pass = app.buttons["go-pass"]
            XCTAssertTrue(pass.waitForExistence(timeout: 5))
            capture("go-layout-" + language)
            pass.tap()
            pass.tap()
            XCTAssertTrue(app.buttons["go-accept"].waitForExistence(timeout: 4))
            capture("go-count-" + language)
            app.terminate()
        }
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}
