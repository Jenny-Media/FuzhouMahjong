import XCTest

@MainActor
final class ChessFlowTests: XCTestCase {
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
        f3.tap()
        capture("chess-preview")
        f3.tap()
        play(app, "1-4", "3-4")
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
        for (language, locale, name) in [("en", "en_US", "Chinese Checkers"), ("es", "es_ES", "Ajedrez chino")] {
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale, "--isolated-practice"]
            app.launch()
            let picker = app.buttons["board-picker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 8))
            picker.tap()
            let game = app.buttons[name]
            XCTAssertTrue(game.waitForExistence(timeout: 5))
            capture("chess-picker-" + language)
            game.tap()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testPracticeDifficultyResumeAndUndo() {
        let app = open()
        let easy = app.segmentedControls.buttons["入门"]
        easy.tap()
        XCTAssertTrue(easy.isSelected)
        app.buttons["mode-computer"].tap()
        XCTAssertTrue(app.staticTexts["chess-turn"].waitForExistence(timeout: 6))
        play(app, "6-4", "4-4")
        let undo = app.buttons["undo-move"]
        let ready = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: undo)
        wait(for: [ready], timeout: 12)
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
        target.tap()
        target.tap()
    }

    private func open() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let title = app.segmentedControls.buttons["国际象棋"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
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
