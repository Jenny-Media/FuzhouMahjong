import XCTest

@MainActor
final class ChessFlowTests: XCTestCase {
    func testConfirmCanChangePawnDestination() {
        let app = open()
        app.buttons["mode-local"].tap()
        let pawn = app.buttons["chess-point-6-4"]
        XCTAssertTrue(pawn.waitForExistence(timeout: 5))
        let frame = pawn.frame
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        pawn.tap()
        app.buttons["chess-point-5-4"].tap()
        XCTAssertEqual(pawn.frame, frame)
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(confirm.isEnabled)
        let e4 = app.buttons["chess-point-4-4"]
        e4.tap()
        XCTAssertTrue(e4.isSelected)
        XCTAssertEqual(pawn.frame, frame)
        capture("chess-confirm")
        confirm.tap()
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertTrue(e4.exists)
        XCTAssertTrue(app.buttons["chess-point-1-4"].isEnabled)
    }

    func testCheckmateReplayAndColorSwap() {
        let app = open()
        app.buttons["mode-local"].tap()
        let turn = app.staticTexts["chess-turn"]
        XCTAssertTrue(turn.waitForExistence(timeout: 6))
        let pawn = app.buttons["chess-point-6-5"]
        let initial = pawn.frame.midY
        let frame = app.descendants(matching: .any).matching(identifier: "chess-board").firstMatch.frame
        let opposite = app.buttons["chess-point-1-2"].frame
        XCTAssertEqual((pawn.frame.midX + opposite.midX) / 2, frame.midX, accuracy: 1)
        XCTAssertEqual((initial + opposite.midY) / 2, frame.midY, accuracy: 1)
        pawn.tap()
        let f3 = app.buttons["chess-point-5-5"]
        XCTAssertTrue(f3.isEnabled)
        capture("chess-preview")
        f3.tap()
        XCTAssertFalse(f3.isEnabled)
        // The black side is now at the bottom. Drag e7 to e5 without a selection tap.
        let e7 = app.buttons["chess-point-1-4"]
        XCTAssertTrue(e7.isEnabled)
        let start = e7.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -2 * e7.frame.height)))
        XCTAssertTrue(app.buttons["chess-point-3-4"].exists)
        XCTAssertTrue(app.buttons["chess-point-6-6"].isEnabled)
        play(app, "6-6", "4-6")
        play(app, "0-3", "4-7")
        XCTAssertTrue(app.staticTexts["chess-outcome"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["chess-reason"].label, "将死")
        capture("chess-mate")
        app.buttons["review-board"].tap()
        let previous = app.buttons["replay-previous"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertTrue(app.buttons["replay-next"].isEnabled)
        app.buttons["close-replay"].tap()
        app.buttons["chess-rematch"].tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        XCTAssertTrue(pawn.isEnabled)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        XCTAssertEqual(pawn.frame.midY, initial, accuracy: 4)
    }

    func testGameNamesInEnglishAndSpanish() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        for (language, locale, key, name) in [("en", "en_US", "star", "Chinese Checkers"),
                                               ("es", "es_ES", "xiangqi", "Ajedrez chino")] {
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale, "--isolated-practice"]
            app.launch()
            let game = app.buttons["choose-" + key]
            XCTAssertTrue(game.waitForExistence(timeout: 8))
            for title in ["gomoku", "chess", "xiangqi", "junqi", "star"] {
                XCTAssertTrue(app.buttons["choose-" + title].isHittable, title)
            }
            XCTAssertEqual(game.label, name)
            game.tap()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
            capture("board-home-" + language)
            app.terminate()
        }
    }

    func testPracticeDifficultyResumeAndUndo() {
        let app = open()
        let easy = app.segmentedControls.buttons["入门"]
        easy.tap()
        XCTAssertTrue(easy.isSelected)
        app.buttons["mode-computer"].tap()
        let turn = app.staticTexts["chess-turn"]
        XCTAssertTrue(turn.waitForExistence(timeout: 6))
        let human = turn.label
        play(app, "6-4", "4-4")
        let undo = app.buttons["undo-move"]
        let ready = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: undo)
        wait(for: [ready], timeout: 12)
        XCTAssertEqual(turn.label, human)
        XCTAssertTrue(app.buttons["chess-point-4-4"].isEnabled)
        app.buttons["match-leave"].tap()
        XCTAssertTrue(easy.isSelected)
        app.buttons["mode-computer"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertTrue(app.buttons["chess-point-6-4"].isEnabled)
        XCTAssertFalse(undo.isEnabled)
    }

    private func play(_ app: XCUIApplication, _ from: String, _ to: String) {
        app.buttons["chess-point-" + from].tap()
        let target = app.buttons["chess-point-" + to]
        XCTAssertTrue(target.isEnabled)
        target.tap()
    }

    private func open() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let title = app.buttons["choose-chess"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        XCTAssertTrue(app.staticTexts["国际象棋"].waitForExistence(timeout: 5))
        capture("chess-home")
        return app
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}
