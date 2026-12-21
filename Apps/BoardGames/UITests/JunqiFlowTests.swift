import XCTest

@MainActor
final class JunqiFlowTests: XCTestCase {
    func testSharedFlipReplayAndRematch() {
        let app = launch()
        app.startBoardGame("local")
        let first = app.buttons["jq-point-30"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isEnabled)
        let next = app.descendants(matching: .any).matching(identifier: "junqi-turn").firstMatch
        let original = next.label
        let hidden = first.value as? String
        let frame = first.frame
        first.tap()
        XCTAssertEqual(next.label, original)
        XCTAssertEqual(first.value as? String, hidden)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        first.press(forDuration: 0.48, thenDragTo: app.buttons["jq-point-31"])
        XCTAssertEqual(next.label, original)
        XCTAssertEqual(first.value as? String, hidden)
        XCTAssertEqual(first.frame, frame)
        first.press(forDuration: 0.52)
        let changed = expectation(for: NSPredicate(format: "label != %@", original), evaluatedWith: next)
        wait(for: [changed], timeout: 9)
        XCTAssertFalse(app.buttons["quick-undo"].exists)
        XCTAssertNotEqual(first.value as? String, hidden)
        capture("junqi-flip")
        let startedOnLeft = first.frame.midX < app.frame.midX
        app.buttons["flip-board"].tap()
        let flippedToLeft = first.frame.midX < app.frame.midX
        XCTAssertNotEqual(flippedToLeft, startedOnLeft)
        app.buttons["review-board"].tap()
        let previous = app.buttons["replay-previous"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        let replay = app.otherElements["junqi-replay-board"]
        let replayPiece = replay.buttons["jq-point-30"]
        XCTAssertTrue(replayPiece.waitForExistence(timeout: 5))
        XCTAssertEqual(replayPiece.frame.midX < replay.frame.midX, flippedToLeft)
        previous.tap()
        XCTAssertFalse(previous.isEnabled)
        capture("junqi-replay")
        app.buttons["close-replay"].tap()
        let resign = app.buttons["junqi-resign"]
        if !resign.isHittable { app.swipeUp() }
        resign.tap()
        app.alerts.buttons.matching(identifier: "confirm-resign").firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "junqi-outcome").firstMatch.waitForExistence(timeout: 6))
        app.buttons["junqi-rematch"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        XCTAssertNotEqual(next.label, original)
    }

    func testConfirmFlipNeverRevealsOnHoldOrDoubleTap() {
        let app = launch()
        app.startBoardGame("local")
        let first = app.buttons["jq-point-30"]
        let second = app.buttons["jq-point-31"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let frame = first.frame
        let hidden = first.value as? String
        app.buttons["move-mode"].tap()
        XCTAssertTrue(app.buttons["move-mode-confirm"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["board-loupe"].exists)
        app.buttons["move-mode-confirm"].tap()
        let confirm = app.buttons["confirm-move"]
        let buttonFrame = confirm.frame
        first.press(forDuration: 0.55)
        first.doubleTap()
        XCTAssertTrue(first.isSelected)
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(first.frame, frame)
        XCTAssertEqual(confirm.frame, buttonFrame)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        capture("junqi-confirm")
        second.tap()
        XCTAssertFalse(first.isSelected)
        XCTAssertEqual(first.value as? String, hidden)
        XCTAssertTrue(second.isSelected)
        XCTAssertEqual(first.frame, frame)
        confirm.tap()
        XCTAssertTrue(app.buttons["review-board"].isEnabled)
        XCTAssertFalse(confirm.isEnabled)
    }

    func testPrivatePracticeDeploymentAndResume() {
        let app = launch()
        app.buttons["junqi-variant"].tap()
        app.buttons["军棋 · 暗棋"].tap()
        app.tapBoardAction("mode-local")
        app.assertLocalJunqiSetup()
        app.tapBoardAction("mode-computer")
        XCTAssertTrue(app.staticTexts["两人各自布阵，敌方军衔保密。交战时自动裁定。"].waitForExistence(timeout: 4))
        app.tapBoardAction("setup-start")
        let deploy = app.buttons["jq-deploy"]
        XCTAssertTrue(deploy.waitForExistence(timeout: 8))
        let row = (30...34).map { app.buttons["jq-point-\($0)"] }
        let before = row.map { $0.value as? String }
        let other = row.indices.dropFirst().first { before[$0] != before[0] }
        guard let other else { return XCTFail("The front line must contain distinct ranks") }
        row[0].press(forDuration: 0.2, thenDragTo: row[other])
        XCTAssertEqual(row[0].value as? String, before[other])
        XCTAssertEqual(row[other].value as? String, before[0])
        XCTAssertTrue(deploy.isEnabled)
        row[0].tap()
        row[other].tap()
        XCTAssertEqual(row.map { $0.value as? String }, before)
        row[0].press(forDuration: 0.2, thenDragTo: row[other])
        XCTAssertEqual(row[0].value as? String, before[other])
        let arranged = row.map { $0.value as? String }
        XCTAssertTrue(arranged.allSatisfy { $0 != nil })
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(row[0].waitForExistence(timeout: 6))
        XCTAssertEqual(row.map { $0.value as? String }, arranged)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(row[0].waitForExistence(timeout: 6))
        XCTAssertEqual(row.map { $0.value as? String }, arranged)
        capture("junqi-setup")
        if !deploy.isHittable { app.swipeUp() }
        app.buttons["jq-shuffle"].tap()
        deploy.tap()
        XCTAssertTrue(deploy.waitForNonExistence(timeout: 5))
        let resign = app.buttons["junqi-resign"]
        let ready = expectation(for: NSPredicate(format: "enabled == YES"), evaluatedWith: resign)
        wait(for: [ready], timeout: 10)
        capture("junqi-hidden")
        app.buttons["match-leave"].tap()
        app.tapBoardAction("continue-practice")
        XCTAssertTrue(resign.waitForExistence(timeout: 5))
        XCTAssertFalse(deploy.exists)
        XCTAssertFalse(app.buttons["undo-move"].exists)

        // The two front corners are joined by a rail. Both armies have
        // mobile pieces here and the defender's rank is still hidden.
        let from = app.buttons["jq-point-30"]
        let target = app.buttons["jq-point-25"]
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        let undo = app.buttons["cancel-move"]
        let hidden = target.value as? String
        from.press(forDuration: 0.2, thenDragTo: target)
        undo.tap()
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(target.value as? String, hidden)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        XCTAssertTrue(from.isEnabled)
        from.tap()
        target.tap()
        undo.tap()
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(target.value as? String, hidden)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        XCTAssertTrue(from.isEnabled)
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let junqi = app.buttons["choose-junqi"]
        XCTAssertTrue(junqi.waitForExistence(timeout: 8))
        junqi.tap()
        XCTAssertTrue(app.staticTexts["军棋"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["board-loupe"].exists)
        capture("junqi-home")
        return app
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}
