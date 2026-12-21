import XCTest

@MainActor
final class GomokuFlowTests: XCTestCase {
    func testHomePreferenceSurvivesRelaunchAndSwitchingModesClearsPreview() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launchEnvironment["BOARD_MODE_TEST"] = UUID().uuidString
        app.launch()
        let option = app.segmentedControls.buttons["确认落子"]
        XCTAssertTrue(option.waitForExistence(timeout: 8))
        if !option.isHittable { app.swipeUp() }
        option.tap()
        app.terminate()
        app.launch()
        let local = app.buttons["mode-local"]
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        local.tap()
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let center = app.buttons["point-7-7"]
        center.tap()
        XCTAssertTrue(confirm.isEnabled)
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-instant"].tap()
        XCTAssertFalse(confirm.exists)
        XCTAssertTrue(center.isEnabled)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        center.tap()
        XCTAssertFalse(center.isEnabled)
    }

    func testFirstLaunchBoardLanguagePersistsAndCanChange() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "--isolated-practice", "--test-language", UUID().uuidString]
        app.launch()
        let traditional = app.buttons["language-zh-Hant"]
        let simplified = app.buttons["language-zh-Hans"]
        let language = app.buttons["game-language"]
        let chess = app.buttons["choose-chess"]
        let nearby = app.buttons["mode-nearby"]
        XCTAssertTrue(traditional.waitForExistence(timeout: 8))
        XCTAssertTrue(simplified.exists)
        XCTAssertTrue(app.buttons["language-en"].exists)
        XCTAssertTrue(app.buttons["language-es"].exists)
        XCTAssertFalse(nearby.exists)
        capture("board-language")
        traditional.tap()
        XCTAssertTrue(chess.waitForExistence(timeout: 5))
        XCTAssertEqual(chess.label, "國際象棋")
        XCTAssertTrue(nearby.label.contains("附近對弈"))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-support").firstMatch.label, "說明與支援")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-privacy").firstMatch.label, "隱私權政策")
        capture("board-home-zh-Hant")
        nearby.tap()
        let host = app.buttons["nearby-host"]
        XCTAssertTrue(host.waitForExistence(timeout: 6))
        XCTAssertTrue(host.label.contains("建立棋局"), host.label)
        app.buttons["nearby-leave"].tap()

        app.terminate()
        app.launch()
        XCTAssertTrue(chess.waitForExistence(timeout: 8))
        XCTAssertFalse(traditional.exists)
        XCTAssertEqual(chess.label, "國際象棋")
        XCTAssertTrue(nearby.label.contains("附近對弈"))
        language.tap()
        XCTAssertTrue(simplified.waitForExistence(timeout: 5))
        XCTAssertTrue(traditional.isSelected)
        simplified.tap()
        XCTAssertTrue(simplified.waitForNonExistence(timeout: 5))
        XCTAssertEqual(chess.label, "国际象棋")
        XCTAssertTrue(nearby.label.contains("附近对弈"))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-privacy").firstMatch.label, "隐私政策")
        capture("board-home-zh-Hans")
        app.buttons["board-rules"].tap()
        XCTAssertTrue(app.buttons["关闭"].waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()
    }

    func testInstantAndConfirmPlacementKeepBoardStable() throws {
        let app = launch()
        app.buttons["mode-local"].tap()
        let center = app.buttons["point-7-7"]
        let other = app.buttons["point-7-8"]
        let turn = app.staticTexts["gomoku-turn"]
        let review = app.buttons["review-board"]
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        let frame = center.frame
        let black = try XCTUnwrap(turn.value as? String)
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(app.buttons["quick-undo"].exists)
        center.tap()
        XCTAssertTrue(review.isEnabled)
        XCTAssertNotEqual(turn.value as? String, black)
        XCTAssertEqual(playablePoints(in: app).count, 224)
        XCTAssertEqual(center.frame, frame)
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertFalse(confirm.isEnabled)
        let buttonFrame = confirm.frame
        let resign = app.buttons["gomoku-resign"]
        let actionFrame = resign.frame
        let white = try XCTUnwrap(turn.value as? String)
        other.doubleTap()
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(turn.value as? String, white)
        XCTAssertEqual(center.frame, frame)
        XCTAssertEqual(confirm.frame, buttonFrame)
        XCTAssertEqual(resign.frame, actionFrame)
        capture("gomoku-confirm")
        app.buttons["cancel-move"].tap()
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertTrue(other.isEnabled)
        other.tap()
        let replacement = app.buttons["point-8-8"]
        replacement.tap()
        XCTAssertTrue(replacement.isSelected)
        XCTAssertFalse(other.isSelected)
        XCTAssertEqual(center.frame, frame)
        confirm.tap()
        XCTAssertTrue(other.isEnabled)
        XCTAssertFalse(replacement.isEnabled)
        XCTAssertEqual(turn.value as? String, black)
        XCTAssertEqual(center.frame, frame)
        XCTAssertEqual(confirm.frame, buttonFrame)
        XCTAssertEqual(resign.frame, actionFrame)
        XCTAssertFalse(confirm.isEnabled)
    }

    func testMagnifierKeepsHoldDragAndCancellationInSync() {
        let app = launch()
        app.buttons["mode-local"].tap()
        let center = app.buttons["point-7-7"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        let frame = center.frame
        app.buttons["move-mode"].tap()
        app.buttons["move-mode-confirm"].tap()
        center.press(forDuration: 0.7)
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(center.frame, frame)
        XCTAssertTrue(center.isSelected)
        app.buttons["cancel-move"].tap()
        let corner = app.buttons["point-0-0"]
        center.press(forDuration: 0.55, thenDragTo: corner, withVelocity: .slow, thenHoldForDuration: 0.65)
        XCTAssertTrue(corner.isSelected)
        XCTAssertEqual(center.frame, frame)
        app.buttons["cancel-move"].tap()
        let outside = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1.3))
        center.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.4, thenDragTo: outside)
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertFalse(app.buttons["review-board"].isEnabled)
        app.buttons["match-leave"].tap()

        for (game, id) in [("chess", "chess-point-6-4"), ("xiangqi", "xq-point-6-4"),
                           ("star", "star-point--4-6"), ("junqi", "jq-point-30")] {
            let choice = app.buttons["choose-" + game]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            app.buttons["mode-local"].tap()
            let piece = app.buttons[id]
            XCTAssertTrue(piece.waitForExistence(timeout: 6), game)
            let initial = piece.frame
            piece.press(forDuration: 0.7)
            XCTAssertEqual(piece.frame, initial)
            XCTAssertTrue(piece.isSelected, game)
            XCTAssertFalse(app.buttons["review-board"].isEnabled)
            app.buttons["match-leave"].tap()
        }
    }

    func testMagnifierPreferenceSurvivesRelaunchAndDoesNotChangeInstantMoves() throws {
        let app = launch()
        let toggle = app.switches["board-loupe"]
        func change() {
            if !toggle.isHittable { app.swipeUp() }
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let initial = try XCTUnwrap(toggle.value as? String)
        defer {
            if toggle.exists && toggle.value as? String != initial { change() }
        }
        change()
        app.terminate()
        app.launch()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertNotEqual(toggle.value as? String, initial)
        app.buttons["mode-local"].tap()
        let center = app.buttons["point-7-7"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        center.press(forDuration: 0.6)
        XCTAssertFalse(center.isEnabled)
        XCTAssertFalse(app.buttons["confirm-move"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        change()
        XCTAssertEqual(toggle.value as? String, initial)
    }

    func testMoveSoundPreferenceSurvivesRelaunch() throws {
        let app = launch()
        let toggle = app.switches["board-sounds"]
        func changeSound() {
            if !toggle.isHittable { app.swipeUp() }
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let initial = try XCTUnwrap(toggle.value as? String)
        defer {
            if toggle.exists, toggle.value as? String != initial { changeSound() }
        }
        changeSound()
        let preference = try XCTUnwrap(toggle.value as? String)
        XCTAssertNotEqual(preference, initial)
        app.terminate()
        app.launch()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, preference)
        changeSound()
        XCTAssertEqual(toggle.value as? String, initial)
    }

    func testLocalWinRematchAndResignation() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["mode-nearby"].exists)
        XCTAssertTrue(app.buttons["mode-computer"].exists)
        capture("gomoku-home")
        app.buttons["mode-local"].tap()

        let turn = app.staticTexts["gomoku-turn"]
        let result = app.staticTexts["gomoku-outcome"]
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        let black = try XCTUnwrap(turn.value as? String)
        place(app.buttons["point-7-5"])
        let white = try XCTUnwrap(turn.value as? String)
        XCTAssertNotEqual(black, white)
        place(app.buttons["point-6-5"])

        for column in 6...8 {
            XCTAssertEqual(turn.value as? String, black)
            place(app.buttons["point-7-\(column)"])
            XCTAssertEqual(turn.value as? String, white)
            place(app.buttons["point-6-\(column)"])
        }
        XCTAssertEqual(turn.value as? String, black)
        XCTAssertEqual(app.buttons["point-7-5"].value as? String, black)
        XCTAssertEqual(app.buttons["point-6-5"].value as? String, white)
        XCTAssertFalse(result.exists)
        capture("gomoku-play")

        place(app.buttons["point-7-9"])
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.value as? String, black)
        let winningStone = try XCTUnwrap(app.buttons["point-7-5"].value as? String)
        XCTAssertNotEqual(winningStone, black)
        for column in 6...8 {
            XCTAssertEqual(app.buttons["point-7-\(column)"].value as? String, winningStone)
        }
        XCTAssertEqual(app.buttons["point-6-5"].value as? String, white)
        XCTAssertFalse(app.buttons["point-6-9"].isEnabled)
        capture("gomoku-win")

        app.buttons["gomoku-rematch"].tap()
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        XCTAssertFalse(result.exists)
        XCTAssertEqual(turn.value as? String, black)
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15)

        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        let center = app.buttons["point-7-7"]
        place(center)
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height },
                                    evaluatedWith: app)
        wait(for: [landscape], timeout: 5)
        XCTAssertFalse(center.isEnabled)
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15 - 1)
        place(app.buttons["point-6-7"])
        XCTAssertEqual(turn.value as? String, black)
        capture("gomoku-landscape")

        app.buttons["gomoku-resign"].tap()
        let confirm = app.alerts.buttons.matching(identifier: "confirm-resign").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.value as? String, white)
        XCTAssertFalse(app.buttons["point-8-7"].isEnabled)
        app.buttons["match-leave"].tap()
        XCTAssertTrue(app.buttons["mode-local"].waitForExistence(timeout: 5))
    }

    func testDragPlacesOnlyAtReleaseAndRejectsOccupiedOrOffBoardDrops() {
        let app = launch()
        app.buttons["mode-local"].tap()
        let source = app.buttons["point-7-7"]
        let corner = app.buttons["point-0-0"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        app.buttons["flip-board"].tap()
        let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let edge = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.82))
        start.press(forDuration: 0.2, thenDragTo: edge)
        XCTAssertFalse(corner.isEnabled)
        XCTAssertTrue(source.isEnabled)
        XCTAssertEqual(playablePoints(in: app).count, 224)
        start.press(forDuration: 0.2, thenDragTo: edge)
        XCTAssertEqual(playablePoints(in: app).count, 224)
        let outside = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.3))
        start.press(forDuration: 0.2, thenDragTo: outside)
        XCTAssertEqual(playablePoints(in: app).count, 224)
        XCTAssertFalse(source.isSelected)
    }

    func testComputerRepliesAndReturnsControl() throws {
        let app = launch()
        app.buttons["mode-computer"].tap()
        let turn = app.staticTexts["gomoku-turn"]
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        let human = try XCTUnwrap(turn.value as? String)
        let center = app.buttons["point-7-7"]
        let empty = try XCTUnwrap(center.value as? String)
        place(center)

        // Wait for a second stone, independent of which reply the computer chooses.
        let replies = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'point-' AND identifier != %@ AND value != %@",
            center.identifier, empty
        ))
        XCTAssertTrue(replies.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(replies.count, 1)
        XCTAssertFalse(replies.firstMatch.isEnabled)
        let available = playablePoints(in: app)
        XCTAssertTrue(available.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(available.count, 15 * 15 - 2)
        XCTAssertEqual(turn.value as? String, human)
        XCTAssertEqual(center.value as? String, human)
        XCTAssertFalse(center.isEnabled)
        app.buttons["match-leave"].tap()
        app.buttons["mode-computer"].tap()
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        XCTAssertEqual(center.value as? String, human)
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15 - 2)
        app.buttons["undo-move"].tap()
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15)
    }

    func testFlipReplayAndAgreedUndoDoNotMoveOtherStones() throws {
        let app = launch()
        app.buttons["mode-local"].tap()
        let first = app.buttons["point-4-3"]
        let second = app.buttons["point-5-7"]
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        let oldCenter = first.frame.midX
        place(first)
        let firstValue = try XCTUnwrap(first.value as? String)
        app.buttons["flip-board"].tap()
        XCTAssertGreaterThan(first.frame.midX, oldCenter)
        XCTAssertEqual(first.value as? String, firstValue)
        place(second)
        let lastValue = try XCTUnwrap(second.value as? String)
        app.buttons["review-board"].tap()
        let back = app.buttons["replay-previous"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.buttons["replay-next"].isEnabled)
        capture("gomoku-replay")
        app.buttons["close-replay"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertEqual(second.value as? String, lastValue)
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15 - 2)
        let anchor = app.buttons["point-7-7"]
        let frame = anchor.frame
        app.buttons["request-undo"].tap()
        XCTAssertEqual(anchor.frame, frame)
        app.buttons["decline-undo"].tap()
        XCTAssertEqual(anchor.frame, frame)
        XCTAssertEqual(second.value as? String, lastValue)
        app.buttons["request-undo"].tap()
        app.buttons["accept-undo"].tap()
        XCTAssertTrue(second.isEnabled)
        XCTAssertFalse(first.isEnabled)
        XCTAssertEqual(first.value as? String, firstValue)
    }

    func testAccessSheetCanBeClosedWithoutStartingAPurchase() {
        let app = launch()
        app.buttons["board-access"].tap()
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["purchase-restore"].exists)
        capture("board-access")
        close.tap()
        XCTAssertTrue(app.buttons["mode-nearby"].waitForExistence(timeout: 5))
    }

    func testNearbyLobbyShowsFreeJoiningBeforeTheHostOffer() {
        let app = launch()
        app.buttons["mode-nearby"].tap()
        let leave = app.buttons["nearby-leave"]
        XCTAssertTrue(leave.waitForExistence(timeout: 6))
        let join = app.buttons["nearby-code-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 4))
        XCTAssertTrue(app.textFields["nearby-name"].exists)
        XCTAssertTrue(app.textFields["nearby-code"].exists)
        XCTAssertTrue(app.buttons["nearby-scan"].exists)
        XCTAssertFalse(join.isEnabled)
        XCTAssertFalse(app.buttons["purchase-close"].exists)
        let host = app.buttons["nearby-host"]
        XCTAssertTrue(host.exists)
        XCTAssertLessThan(app.buttons["nearby-scan"].frame.minY, host.frame.minY)
        capture("gomoku-lobby")
        host.tap()
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(leave.waitForExistence(timeout: 5))
        leave.tap()
        XCTAssertTrue(app.buttons["mode-local"].waitForExistence(timeout: 5))
    }

    func testMissingInvitationKeepsBoardAndDismissesTheOfferForAGuest() throws {
        let app = launch()
        let prefix = "media.jenny.BoardGames.UITests"
        let bundle = try XCTUnwrap(Bundle(for: type(of: self)).bundleIdentifier)
        XCTAssertTrue(bundle.hasPrefix(prefix))
        let suffix = bundle.dropFirst(prefix.count)
        let url = try XCTUnwrap(URL(string: "board-games\(suffix)://join/\(UUID().uuidString)"))
        app.buttons["board-access"].tap()
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(url)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        XCTAssertFalse(close.exists)
        cancel.tap()
        app.buttons["nearby-leave"].tap()
        app.buttons["mode-local"].tap()
        let center = app.buttons["point-7-7"]
        place(center)
        let stone = try XCTUnwrap(center.value as? String)
        XCUIDevice.shared.system.open(url)
        let stay = app.buttons["stay-in-game"]
        XCTAssertTrue(stay.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["switch-invite"].exists)
        XCTAssertFalse(app.buttons["switch-invite"].isEnabled)
        stay.tap()
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        XCTAssertEqual(center.value as? String, stone)
        XCTAssertFalse(center.isEnabled)
    }

    func testFoldedBoardAndControlsStayOnSeparateSides() throws {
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
        app.buttons["mode-local"].tap()
        hinge.angle = .pi / 2
        for book in [true, false] {
            XCUIDevice.shared.orientation = book ? .portrait : .landscapeLeft
            let board = app.descendants(matching: .any).matching(identifier: "folded-board").firstMatch
            XCTAssertTrue(board.waitForExistence(timeout: 6))
            let first = app.buttons["point-0-0"]
            let last = app.buttons["point-14-14"]
            let control = app.buttons["flip-board"]
            let separated = expectation(for: NSPredicate { _, _ in
                guard first.exists, last.exists, control.exists else { return false }
                let grid = first.frame.union(last.frame)
                let tools = control.frame
                return book ? grid.maxX < tools.minX || grid.minX > tools.maxX
                            : grid.maxY < tools.minY || grid.minY > tools.maxY
            }, evaluatedWith: app)
            wait(for: [separated], timeout: 6)
            let move = app.buttons[book ? "point-7-7" : "point-6-6"]
            place(move)
            XCTAssertFalse(move.isEnabled)
            XCTAssertFalse(app.buttons["point-7-7"].isEnabled)
            capture(book ? "gomoku-book" : "gomoku-tabletop")
        }
        #else
        throw XCTSkip("Requires simulator hinge support")
        #endif
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        app.launch()
        let gomoku = app.buttons["choose-gomoku"]
        XCTAssertTrue(gomoku.waitForExistence(timeout: 8))
        if !app.staticTexts["五子棋"].exists { gomoku.tap() }
        XCTAssertTrue(app.staticTexts["五子棋"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mode-local"].exists)
        return app
    }

    private func playablePoints(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'point-' AND enabled == YES"))
    }

    private func place(_ point: XCUIElement) {
        XCTAssertTrue(point.isEnabled)
        point.tap()
        XCTAssertFalse(point.isEnabled)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
