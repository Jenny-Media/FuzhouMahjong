import XCTest

@MainActor
final class ChessFlowTests: XCTestCase {
    func testSlideFromHighlightedDestination() {
        let app = open()
        app.startBoardGame("local")
        let pawn = app.buttons["chess-point-6-4"]
        XCTAssertTrue(pawn.waitForExistence(timeout: 6))
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        pawn.tap()
        let e3 = app.buttons["chess-point-5-4"]
        let e4 = app.buttons["chess-point-4-4"]
        e3.press(forDuration: 0.45, thenDragTo: e4, withVelocity: .slow, thenHoldForDuration: 0.55)
        capture("slide-e3-e4")
        XCTAssertTrue(e4.isSelected)
        XCTAssertTrue(app.buttons["confirm-move"].isEnabled)
    }

    func testDifficultyFollowsTheSelectedGame() {
        let app = open()
        app.segmentedControls.buttons["入门"].tap()
        for game in ["gomoku", "xiangqi", "junqi", "star", "go"] {
            app.buttons["choose-" + game].tap()
            let hard = app.segmentedControls.buttons["进阶"]
            XCTAssertTrue(hard.waitForExistence(timeout: 3))
            hard.tap()
            XCTAssertTrue(hard.isSelected)
        }
        app.buttons["choose-chess"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["入门"].isSelected)
        app.buttons["choose-gomoku"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["进阶"].isSelected)
        capture("practice-difficulty")
        app.startBoardGame("computer")
        app.buttons["move-mode"].tap()
        XCTAssertTrue(app.buttons["陪练难度"].waitForExistence(timeout: 4))
    }

    func testSpecialMovePreviews() {
        let app = open()
        app.startBoardGame("local")
        XCTAssertTrue(app.buttons["chess-point-6-4"].waitForExistence(timeout: 5))
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        func move(_ from: String, _ to: String) {
            play(app, from, to)
            app.buttons["confirm-move"].tap()
        }
        move("6-4", "4-4")
        move("1-0", "2-0")
        move("4-4", "3-4")
        move("1-3", "3-3")
        play(app, "3-4", "2-3")
        capture("en-passant-preview")
        app.buttons["confirm-move"].tap()
        move("2-0", "3-0")
        move("7-6", "5-5")
        move("1-1", "2-1")
        move("7-5", "6-4")
        move("2-1", "3-1")
        play(app, "7-4", "7-6")
        capture("castle-preview")
        app.buttons["confirm-move"].tap()
        capture("castle-after")
    }

    func testConfirmCanChangePawnDestination() {
        let app = open()
        app.startBoardGame("local")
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
        app.startBoardGame("local")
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
            for title in ["gomoku", "chess", "xiangqi", "junqi", "star", "go"] {
                XCTAssertTrue(app.buttons["choose-" + title].isHittable, title)
            }
            XCTAssertEqual(game.label, name)
            capture("board-home-" + language)
            game.tap()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
            capture("board-setup-" + language)
            app.terminate()
        }
    }

    func testPracticeDifficultyResumeAndUndo() {
        let app = open()
        let easy = app.segmentedControls.buttons["入门"]
        easy.tap()
        XCTAssertTrue(easy.isSelected)
        app.startBoardGame("computer")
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
        app.openBoardSetup("chess")
        XCTAssertTrue(easy.isSelected)
        app.tapBoardAction("setup-resume")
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
