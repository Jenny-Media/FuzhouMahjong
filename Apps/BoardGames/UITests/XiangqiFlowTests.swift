import XCTest

@MainActor
final class XiangqiFlowTests: XCTestCase {
    private func open(_ mode: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let xiangqi = app.buttons["choose-xiangqi"]
        XCTAssertTrue(xiangqi.waitForExistence(timeout: 8))
        xiangqi.tap()
        XCTAssertTrue(app.staticTexts["中国象棋"].waitForExistence(timeout: 5))
        capture("xiangqi-home")
        app.buttons["mode-" + mode].tap()
        XCTAssertTrue(app.staticTexts["xiangqi-turn"].waitForExistence(timeout: 5))
        return app
    }

    private func soldier(_ app: XCUIApplication) {
        let pawn = app.buttons["xq-point-6-4"]
        XCTAssertTrue(pawn.isEnabled)
        pawn.tap()
        XCTAssertTrue(pawn.isSelected)
        let cell = app.buttons["xq-point-5-4"]
        XCTAssertTrue(cell.isEnabled)
        capture("xiangqi-preview")
        cell.tap()
    }

    func testConfirmCanCancelAndSwitchPieces() {
        let app = open("local")
        let pawn = app.buttons["xq-point-6-4"]
        let frame = pawn.frame
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        soldier(app)
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(pawn.frame, frame)
        capture("xiangqi-confirm")
        app.buttons["xq-point-6-2"].tap()
        XCTAssertFalse(confirm.isEnabled)
        app.buttons["xq-point-5-2"].tap()
        XCTAssertTrue(confirm.isEnabled)
        app.buttons["cancel-move"].tap()
        XCTAssertEqual(pawn.frame, frame)
        XCTAssertFalse(confirm.isEnabled)
        soldier(app)
        confirm.tap()
        XCTAssertFalse(pawn.isEnabled)
    }

    func testSharedTurnsReplayTakebackAndDraw() {
        let app = open("local")
        let first = app.buttons["xq-point-9-0"]
        let second = app.buttons["xq-point-0-0"]
        XCTAssertGreaterThan(first.frame.midY, second.frame.midY)
        soldier(app)
        XCTAssertGreaterThan(second.frame.midY, first.frame.midY)
        XCTAssertFalse(first.isEnabled)
        XCTAssertTrue(second.isEnabled)
        app.buttons["review-board"].tap()
        let previous = app.buttons["replay-previous"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertFalse(previous.isEnabled)
        app.buttons["replay-next"].tap()
        capture("xiangqi-replay")
        app.buttons["close-replay"].tap()
        app.buttons["request-undo"].tap()
        app.buttons["accept-undo"].tap()
        XCTAssertTrue(app.buttons["xq-point-6-4"].isEnabled)
        XCTAssertGreaterThan(first.frame.midY, second.frame.midY)
        app.buttons["offer-draw"].tap()
        app.buttons["accept-draw"].tap()
        XCTAssertTrue(app.staticTexts["xiangqi-outcome"].waitForExistence(timeout: 4))
        capture("xiangqi-draw")
        app.buttons["xiangqi-rematch"].tap()
        XCTAssertTrue(app.staticTexts["xiangqi-turn"].waitForExistence(timeout: 4))
        app.buttons["xiangqi-resign"].tap()
        let confirm = app.alerts.buttons.matching(identifier: "confirm-resign").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["xiangqi-outcome"].waitForExistence(timeout: 4))
    }

    func testPracticeResumeAndUndo() {
        let app = open("computer")
        let turn = app.staticTexts["xiangqi-turn"].label
        let pawn = app.buttons["xq-point-6-4"]
        let start = pawn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // A sideways move before crossing the river is illegal.
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: pawn.frame.width, dy: 0)))
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        XCTAssertTrue(pawn.isEnabled)
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -pawn.frame.height)))
        XCTAssertTrue(app.buttons["xq-point-5-4"].exists)
        let undo = app.buttons["undo-move"]
        let ready = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: undo)
        wait(for: [ready], timeout: 10)
        XCTAssertEqual(app.staticTexts["xiangqi-turn"].label, turn)
        capture("xiangqi-practice")
        app.buttons["match-leave"].tap()
        app.buttons["mode-computer"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertFalse(undo.isEnabled)
        XCTAssertTrue(app.buttons["xq-point-6-4"].isEnabled)
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}
