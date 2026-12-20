import XCTest

@MainActor
final class StarFlowTests: XCTestCase {
    private func open(_ mode: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let select = app.segmentedControls.buttons["跳棋"]
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        select.tap()
        let four = app.segmentedControls.buttons["4 人"]
        XCTAssertTrue(four.waitForExistence(timeout: 5))
        four.tap()
        capture("star-home")
        app.buttons["mode-" + mode].tap()
        return app
    }

    func testFourPlayersCorrectAndSubmitOneRoute() {
        let app = open("local")
        let count = app.staticTexts["star-move-count"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        let origin = app.buttons["star-point--4-6"]
        let destination = app.buttons["star-point--4-4"]
        let confirm = app.buttons["star-confirm"]
        let before = count.label
        XCTAssertTrue(origin.isEnabled)
        origin.tap()
        destination.tap()
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(count.label, before)
        capture("star-preview")
        app.buttons["star-step-back"].tap()
        XCTAssertTrue(origin.isSelected)
        XCTAssertFalse(confirm.isEnabled)
        destination.tap()
        confirm.tap()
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

    func testPracticeWaitsForThreeComputerMovesAndCanUndo() {
        let app = open("computer")
        let origin = app.buttons["star-point--4-6"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        let count = app.staticTexts["star-move-count"]
        let opening = count.label
        origin.tap()
        app.buttons["star-point--4-4"].tap()
        app.buttons["star-confirm"].tap()
        let undo = app.buttons["undo-move"]
        let ready = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: undo)
        wait(for: [ready], timeout: 12)
        XCTAssertTrue(count.label.contains("4"))
        capture("star-computer")
        app.buttons["match-leave"].tap()
        let two = app.segmentedControls.buttons["2 人"]
        XCTAssertTrue(two.waitForExistence(timeout: 5))
        two.tap()
        let resume = app.buttons["mode-computer"]
        XCTAssertTrue(resume.label.contains("继续上次的 4 人棋局"))
        capture("star-resume")
        resume.tap()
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
