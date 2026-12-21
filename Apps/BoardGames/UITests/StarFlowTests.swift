import XCTest

@MainActor
final class StarFlowTests: XCTestCase {
    private func open(_ mode: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let select = app.buttons["choose-star"]
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        select.tap()
        XCTAssertTrue(app.staticTexts["跳棋"].waitForExistence(timeout: 5))
        let four = app.segmentedControls.buttons["4 人"]
        XCTAssertTrue(four.waitForExistence(timeout: 5))
        four.tap()
        capture("star-home")
        app.startBoardGame(mode)
        return app
    }

    func testConfirmKeepsRoutePrivateAndLocalUndoRestoresIt() {
        let app = open("local")
        let origin = app.buttons["star-point--4-6"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        let frame = origin.frame
        let count = app.staticTexts["star-move-count"]
        let before = count.label
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        origin.tap()
        app.buttons["star-point--4-4"].tap()
        XCTAssertEqual(count.label, before)
        XCTAssertEqual(origin.frame, frame)
        capture("star-confirm")
        app.buttons["confirm-move"].tap()
        XCTAssertNotEqual(count.label, before)
        app.buttons["undo-move"].tap()
        XCTAssertEqual(count.label, before)
        XCTAssertEqual(origin.frame, frame)
        XCTAssertTrue(origin.isEnabled)
    }

    func testFourPlayersCorrectAndSubmitOneRoute() {
        let app = open("local")
        let count = app.staticTexts["star-move-count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        let origin = app.buttons["star-point--4-6"]
        let destination = app.buttons["star-point--4-4"]
        let before = count.label
        XCTAssertTrue(origin.isEnabled)
        origin.tap()
        XCTAssertTrue(origin.isSelected)
        XCTAssertTrue(destination.isEnabled)
        XCTAssertFalse(app.buttons["star-confirm"].exists)
        XCTAssertEqual(count.label, before)
        capture("star-preview")
        origin.tap()
        XCTAssertFalse(origin.isSelected)
        XCTAssertFalse(destination.exists)
        origin.tap()
        destination.tap()
        XCTAssertNotEqual(count.label, before)
        XCTAssertFalse(destination.isEnabled)
        capture("star-turn")
        app.buttons["review-board"].tap()
        let previous = app.buttons["replay-previous"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertFalse(previous.isEnabled)
        app.buttons["replay-next"].tap()
        capture("star-replay")
    }

    func testDragWithoutSelectingSubmitsOnlyOnLegalDrop() {
        let app = open("local")
        let origin = app.buttons["star-point--4-6"]
        let neighbor = app.buttons["star-point--4-5"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        let count = app.staticTexts["star-move-count"]
        let opening = count.label
        origin.press(forDuration: 0.2, thenDragTo: neighbor)
        XCTAssertEqual(count.label, opening)
        let center = origin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // The empty destination has no button until a piece is selected.
        let delta = CGVector(dx: neighbor.frame.midX - origin.frame.midX,
                             dy: neighbor.frame.midY - origin.frame.midY)
        center.press(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: delta.dx * 2, dy: delta.dy * 2)))
        XCTAssertNotEqual(count.label, opening)
        XCTAssertTrue(app.buttons["star-point--4-4"].exists)
        XCTAssertTrue(count.label.contains("1"))
    }

    func testPracticeWaitsForThreeComputerMovesAndCanUndo() {
        let app = open("computer")
        let origin = app.buttons["star-point--4-6"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        let count = app.staticTexts["star-move-count"]
        let opening = count.label
        origin.tap()
        app.buttons["star-point--4-4"].tap()
        let undo = app.buttons["undo-move"]
        let ready = expectation(for: NSPredicate(format: "label CONTAINS '4'"), evaluatedWith: count)
        wait(for: [ready], timeout: 12)
        XCTAssertTrue(undo.isEnabled)
        capture("star-computer")
        app.buttons["match-leave"].tap()
        app.openBoardSetup("star")
        let two = app.segmentedControls.buttons["2 人"]
        XCTAssertTrue(two.waitForExistence(timeout: 5))
        two.tap()
        let resume = app.buttons["setup-resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.label.contains("继续 4 人局"), resume.label)
        let start = app.buttons["setup-start"]
        XCTAssertTrue(start.label.contains("新开 2 人局"), start.label)
        capture("star-resume")
        app.tapBoardAction("setup-start")
        XCTAssertTrue(app.alerts.buttons["setup-replace"].waitForExistence(timeout: 5))
        app.alerts.buttons["保留原存档"].tap()
        XCTAssertTrue(two.isSelected)
        app.tapBoardAction("setup-resume")
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("4"))
        undo.tap()
        XCTAssertEqual(count.label, opening)
        XCTAssertTrue(origin.isEnabled)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
