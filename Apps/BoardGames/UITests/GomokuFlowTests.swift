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
        app.tapBoardAction("board-settings")
        let option = app.segmentedControls.buttons["确认落子"]
        XCTAssertTrue(option.waitForExistence(timeout: 8))
        if !option.isHittable { app.swipeUp() }
        option.tap()
        app.terminate()
        app.launch()
        app.openBoardSetup("gomoku")
        app.startBoardGame("local")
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
        XCTAssertFalse(app.buttons["board-create"].exists)
        XCTAssertFalse(app.buttons["board-join"].exists)
        XCTAssertFalse(app.buttons["board-nickname"].exists)
        capture("board-language")
        traditional.tap()
        XCTAssertTrue(chess.waitForExistence(timeout: 5))
        XCTAssertEqual(chess.label, "國際象棋")
        XCTAssertTrue(app.buttons["board-create"].label.contains("建立房間"))
        capture("board-home-zh-Hant")
        app.tapBoardAction("board-settings")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-support").firstMatch.label, "說明與支援")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-privacy").firstMatch.label, "隱私權政策")
        app.tapBoardAction("settings-close")
        app.openBoardSetup("chess")
        XCTAssertTrue(nearby.label.contains("附近對弈"))
        nearby.tap()
        let host = app.buttons["setup-start"]
        XCTAssertTrue(host.waitForExistence(timeout: 6))
        XCTAssertTrue(host.label.contains("建立房間"), host.label)
        app.tapBoardAction("setup-cancel")

        app.terminate()
        app.launch()
        XCTAssertTrue(chess.waitForExistence(timeout: 8))
        XCTAssertFalse(traditional.exists)
        XCTAssertEqual(chess.label, "國際象棋")
        app.openBoardSetup("chess")
        XCTAssertTrue(nearby.label.contains("附近對弈"))
        app.tapBoardAction("setup-cancel")
        language.tap()
        XCTAssertTrue(simplified.waitForExistence(timeout: 5))
        XCTAssertTrue(traditional.isSelected)
        simplified.tap()
        XCTAssertTrue(simplified.waitForNonExistence(timeout: 5))
        XCTAssertEqual(chess.label, "国际象棋")
        capture("board-home-zh-Hans")
        app.tapBoardAction("board-settings")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-privacy").firstMatch.label, "隐私政策")
        app.tapBoardAction("settings-close")
        app.openBoardSetup("chess")
        XCTAssertTrue(nearby.label.contains("附近对弈"))
        app.buttons["board-rules"].tap()
        XCTAssertTrue(app.buttons["关闭"].waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()
    }

    func testNicknameSavePersistsAndCancelKeepsItWhenJoining() throws {
        let app = launch(setup: false)
        let nickname = app.buttons["board-nickname"]
        let original = try XCTUnwrap(nickname.value as? String)
        XCTAssertFalse(original.isEmpty)
        let choice = original == "伯伯" ? "伯母" : "伯伯"
        app.tapBoardAction("board-nickname")
        let field = app.textFields["board-nickname-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, original)
        app.tapBoardAction("board-nickname-family-next")
        app.tapBoardAction("board-nickname-family-" + choice)
        app.tapBoardAction("board-nickname-random")
        XCTAssertEqual(field.value as? String, choice)
        capture("board-nickname-edit")
        app.tapBoardAction("board-nickname-save")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, choice)

        app.terminate()
        app.launch()
        XCTAssertTrue(nickname.waitForExistence(timeout: 8))
        XCTAssertEqual(nickname.value as? String, choice)
        app.tapBoardAction("board-join")
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, choice)
        app.tapBoardAction("board-nickname")
        app.tapBoardAction("board-nickname-family-妈妈")
        XCTAssertEqual(field.value as? String, "妈妈")
        app.tapBoardAction("board-nickname-cancel")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, choice)
        app.tapBoardAction("nearby-leave")
        app.openBoardSetup("gomoku")
        app.tapBoardAction("mode-nearby")
        XCTAssertEqual(nickname.value as? String, choice)
    }

    func testChangingGamesAfterLocalResultKeepsSameDeviceRules() {
        let app = launch()
        app.startBoardGame("local")
        app.tapBoardAction("point-7-7")
        app.tapBoardAction("gomoku-resign")
        app.alerts.buttons.matching(identifier: "confirm-resign").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["gomoku-outcome"].waitForExistence(timeout: 5))
        app.tapBoardAction("change-game")
        app.tapBoardAction("choose-junqi")
        app.assertLocalJunqiSetup()
        XCTAssertFalse(app.buttons["mode-computer"].exists)
        app.tapBoardAction("choose-go")
        app.segmentedControls.buttons["9×9"].tap()
        app.tapBoardAction("setup-start")
        app.tapBoardAction("go-point-0-0")
        app.tapBoardAction("go-point-8-8")
        XCTAssertFalse(app.buttons["go-point-0-0"].isEnabled)
        XCTAssertFalse(app.buttons["go-point-8-8"].isEnabled)
    }

    func testInstantAndConfirmPlacementKeepBoardStable() throws {
        let app = launch()
        app.startBoardGame("local")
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
        app.startBoardGame("local")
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
            app.startBoardGame("local")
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
        let app = launch(setup: false)
        app.tapBoardAction("board-settings")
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
        app.tapBoardAction("board-settings")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertNotEqual(toggle.value as? String, initial)
        app.tapBoardAction("settings-close")
        app.openBoardSetup("gomoku")
        app.startBoardGame("local")
        let center = app.buttons["point-7-7"]
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        center.press(forDuration: 0.6)
        XCTAssertFalse(center.isEnabled)
        XCTAssertFalse(app.buttons["confirm-move"].exists)
        app.terminate()
        app.launch()
        app.tapBoardAction("board-settings")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        change()
        XCTAssertEqual(toggle.value as? String, initial)
    }

    func testMoveSoundPreferenceSurvivesRelaunch() throws {
        let app = launch(setup: false)
        app.tapBoardAction("board-settings")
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
        app.tapBoardAction("board-settings")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, preference)
        changeSound()
        XCTAssertEqual(toggle.value as? String, initial)
    }

    func testLocalWinRematchAndResignation() throws {
        let app = launch(setup: false)
        capture("gomoku-home")
        app.openBoardSetup("gomoku")
        XCTAssertTrue(app.buttons["mode-nearby"].exists)
        XCTAssertTrue(app.buttons["mode-computer"].exists)
        capture("gomoku-setup")
        app.startBoardGame("local")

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
        app.openBoardSetup("gomoku")
        XCTAssertTrue(app.buttons["mode-local"].isSelected)
    }

    func testDragPlacesOnlyAtReleaseAndRejectsOccupiedOrOffBoardDrops() {
        let app = launch()
        app.startBoardGame("local")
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
        app.startBoardGame("computer")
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
        app.tapBoardAction("continue-practice")
        XCTAssertTrue(center.waitForExistence(timeout: 5))
        XCTAssertEqual(center.value as? String, human)
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15 - 2)
        app.buttons["undo-move"].tap()
        XCTAssertEqual(playablePoints(in: app).count, 15 * 15)
    }

    func testFlipReplayAndAgreedUndoDoNotMoveOtherStones() throws {
        let app = launch()
        app.startBoardGame("local")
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
        let app = launch(setup: false)
        app.tapBoardAction("board-settings")
        app.tapBoardAction("board-access")
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["purchase-restore"].exists)
        capture("board-access")
        close.tap()
        XCTAssertTrue(app.buttons["board-join"].waitForExistence(timeout: 5))
        app.openBoardSetup("gomoku")
        XCTAssertTrue(app.buttons["mode-nearby"].exists)
    }

    func testHomeCreateCancelAfterBrowsingRestoresPriorMode() {
        let app = launch(setup: false)
        app.openBoardSetup("go")
        app.tapBoardAction("mode-local")
        app.tapBoardAction("setup-cancel")
        app.tapBoardAction("board-create")
        app.tapBoardAction("purchase-close")
        app.tapBoardAction("board-join")
        app.tapBoardAction("nearby-leave")
        app.openBoardSetup("chess")
        capture("after-browsing-cancel")
        XCTAssertTrue(app.buttons["mode-local"].isSelected)
    }

    func testHomeCreateChecksAccessWithoutOpeningGameSetup() {
        let app = launch(setup: false, standardText: true)
        let create = app.buttons["board-create"]
        let join = app.buttons["board-join"]
        XCTAssertTrue(create.isHittable && join.isHittable)
        XCTAssertLessThanOrEqual(create.frame.maxX, join.frame.minX)
        XCTAssertEqual(create.frame.width, join.frame.width, accuracy: 1)
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["purchase-close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mode-nearby"].exists)
        XCTAssertFalse(app.buttons["setup-join"].exists)
    }

    func testOneTapHostCanChangeGamesAndRecoverWithoutMixingInJoin() throws {
        try requireHostFixture()
        let app = launch(setup: false, host: true)
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["room-change-game"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["room-players"].exists)
        XCTAssertFalse(app.buttons["room-start"].exists)
        XCTAssertFalse(app.buttons["mode-nearby"].exists)
        XCTAssertTrue(app.buttons["room-share"].exists)
        capture("waiting-for-friends")
        app.tapBoardAction("room-change-game")
        app.tapBoardAction("choose-go")
        app.segmentedControls.buttons["13×13"].tap()
        app.tapBoardAction("lobby-apply")
        XCTAssertTrue(app.buttons["room-change-game"].waitForExistence(timeout: 5))
        let title = app.navigationBars.firstMatch.identifier
        app.terminate()
        app.launch()
        let resume = app.buttons["home-resume-room"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        XCTAssertTrue(resume.label.contains("13×13"), resume.label)
        capture("saved-room")
        app.tapBoardAction("board-join")
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["resume-host"].exists)
        XCTAssertFalse(app.buttons["discard-host"].exists)
        app.tapBoardAction("nearby-leave")
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["resume-host"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discard-host"].exists)
        capture("resume-or-replace")
        app.tapBoardAction("cancel-host-recovery")
        app.tapBoardAction("home-resume-room")
        XCTAssertTrue(app.buttons["room-change-game"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.navigationBars.firstMatch.identifier, title)
        app.tapBoardAction("nearby-leave")
        app.alerts.buttons.matching(identifier: "confirm-end-room").firstMatch.tap()
        XCTAssertTrue(app.buttons["board-create"].waitForExistence(timeout: 5))
        XCTAssertFalse(resume.exists)
    }

    func testFreeHostCanDiscardOnlyAfterConfirmationWithoutBuyingAccess() throws {
        try requireHostFixture()
        let app = launch(setup: false, host: true)
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["room-change-game"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-test-host" }
        app.launch()
        app.tapBoardAction("home-room-options")
        app.tapBoardAction("home-discard-room")
        app.alerts.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home-resume-room"].exists)
        app.tapBoardAction("home-room-options")
        app.tapBoardAction("home-discard-room")
        app.alerts.buttons.matching(identifier: "confirm-discard-room").firstMatch.tap()
        XCTAssertTrue(app.buttons["home-resume-room"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["purchase-close"].exists)
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["purchase-close"].waitForExistence(timeout: 5))
    }

    func testHomeCreateUsesHostedTitleAndStacksWithLargeText() throws {
        try requireHostFixture()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["BOARD_HOST_TEST"] = run
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--isolated-practice",
                               "--ui-test-host", "-board.lastHostedTitle.test.\(run)", "chess", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let create = app.buttons["board-create"]
        let join = app.buttons["board-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 8))
        XCTAssertTrue(create.label.contains("Create Room"))
        XCTAssertLessThanOrEqual(create.frame.maxY, join.frame.minY)
        app.tapBoardAction("board-create")
        app.tapBoardAction("room-change-game")
        XCTAssertTrue(app.buttons["choose-chess"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choose-chess"].isSelected)
        app.tapBoardAction("lineup-cancel")
        app.tapBoardAction("nearby-leave")
        app.alerts.buttons.matching(identifier: "confirm-end-room").firstMatch.tap()
    }

    func testSpanishNearbyActionsAndJunqiTurn() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_ES", "--isolated-practice"]
        app.launch()
        let homeJoin = app.buttons["board-join"]
        let homeCreate = app.buttons["board-create"]
        XCTAssertTrue(homeJoin.waitForExistence(timeout: 8))
        XCTAssertTrue(homeCreate.label.contains("Crear sala"))
        XCTAssertTrue(homeJoin.label.contains("Unirse a una sala"))
        XCTAssertFalse(homeCreate.frame.intersects(homeJoin.frame))
        if app.frame.width <= 402 {
            XCTAssertLessThanOrEqual(homeCreate.frame.maxY, homeJoin.frame.minY)
        }
        app.openBoardSetup("gomoku")
        app.tapBoardAction("mode-nearby")
        let create = app.buttons["setup-start"]
        let join = app.buttons["setup-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        XCTAssertTrue(join.label.contains("Unirse a una sala"))
        XCTAssertFalse(create.frame.intersects(join.frame))
        if app.frame.width <= 402 {
            XCTAssertLessThanOrEqual(create.frame.maxY, join.frame.minY)
        }
        capture("es-nearby-actions")
        app.tapBoardAction("setup-join")
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 5))
        app.tapBoardAction("nearby-leave")
        app.tapBoardAction("choose-junqi")
        app.startBoardGame("computer")
        let turn = app.descendants(matching: .any).matching(identifier: "junqi-turn").firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 6))
        XCTAssertTrue(turn.label.contains("Te toca"), turn.label)
        capture("es-junqi-turn")
    }

    func testNearbyLobbyShowsFreeJoiningBeforeTheHostOffer() {
        let app = launch(setup: false)
        app.tapBoardAction("board-join")
        let leave = app.buttons["nearby-leave"]
        XCTAssertTrue(leave.waitForExistence(timeout: 6))
        let join = app.buttons["nearby-code-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["board-nickname"].exists)
        XCTAssertTrue(app.textFields["nearby-code"].exists)
        XCTAssertTrue(app.buttons["nearby-scan"].exists)
        XCTAssertFalse(join.isEnabled)
        XCTAssertFalse(app.buttons["purchase-close"].exists)
        XCTAssertFalse(app.buttons["nearby-host"].exists)
        XCTAssertFalse(app.buttons["setup-start"].exists)
        capture("gomoku-lobby")
        leave.tap()
        app.openBoardSetup("gomoku")
        app.tapBoardAction("mode-nearby")
        XCTAssertTrue(app.buttons["board-nickname"].exists)
        XCTAssertTrue(app.buttons["setup-start"].label.contains("创建房间"))
        app.tapBoardAction("setup-join")
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["nearby-code"].exists)
        XCTAssertFalse(app.buttons["purchase-close"].exists)
        app.tapBoardAction("nearby-leave")
        XCTAssertTrue(app.buttons["setup-join"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choose-gomoku"].isSelected)
        XCTAssertTrue(app.buttons["mode-nearby"].isSelected)
        app.tapBoardAction("setup-start")
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mode-nearby"].isSelected)
        XCTAssertTrue(app.buttons["mode-local"].exists)
        app.tapBoardAction("setup-cancel")
        XCTAssertTrue(app.buttons["board-join"].waitForExistence(timeout: 5))
    }

    func testHomeCreateInterruptedByInvitationRestoresPriorMode() throws {
        let app = launch(setup: false)
        app.openBoardSetup("go")
        app.tapBoardAction("mode-local")
        app.tapBoardAction("setup-cancel")
        app.tapBoardAction("board-create")
        XCTAssertTrue(app.buttons["purchase-close"].waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(try missingInvitationURL())
        app.tapBoardAction("cancel-invite-search")
        app.tapBoardAction("nearby-leave")
        app.openBoardSetup("chess")
        capture("after-invitation-cancel")
        XCTAssertTrue(app.buttons["mode-local"].isSelected)
    }

    private func missingInvitationURL() throws -> URL {
        let prefix = "media.jenny.BoardGames.UITests"
        let bundle = try XCTUnwrap(Bundle(for: type(of: self)).bundleIdentifier)
        XCTAssertTrue(bundle.hasPrefix(prefix))
        let suffix = bundle.dropFirst(prefix.count)
        return try XCTUnwrap(URL(string: "board-games\(suffix)://join/\(UUID().uuidString)"))
    }

    func testMissingInvitationKeepsBoardAndDismissesTheOfferForAGuest() throws {
        let app = launch(setup: false)
        let url = try missingInvitationURL()
        app.tapBoardAction("board-settings")
        app.tapBoardAction("board-access")
        let close = app.buttons["purchase-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(url)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        XCTAssertFalse(close.exists)
        cancel.tap()
        app.buttons["nearby-leave"].tap()
        app.openBoardSetup("gomoku")
        app.startBoardGame("local")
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

    func testFoldedGameSetupJoinAndAllSixBoards() throws {
        try requireHostFixture()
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
        hinge.angle = .pi
        let app = launch(setup: false, host: true)
        hinge.angle = .pi * 0.56
        func check(_ stage: String, _ left: XCUIElement, _ right: XCUIElement, playing: Bool = false) {
            for book in [true, false] {
                XCUIDevice.shared.orientation = book ? .portrait : .landscapeLeft
                let separated = expectation(for: NSPredicate { _, _ in
                    guard left.exists, right.exists else { return false }
                    if book { return left.frame.maxX < right.frame.minX }
                    return playing ? left.frame.minY > right.frame.maxY : left.frame.maxY < right.frame.minY
                }, evaluatedWith: app)
                wait(for: [separated], timeout: 6)
                capture(stage + (book ? "-book" : "-tabletop"))
            }
        }
        check("home", app.buttons["choose-junqi"], app.buttons["board-join"])
        XCTAssertTrue(app.buttons["nearby-scan"].isHittable)
        app.tapBoardAction("nearby-enter-code")
        let code = app.textFields["nearby-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.typeText("K1B2")
        capture("invitation-tabletop")
        app.tapBoardAction("nearby-code-join")
        XCTAssertTrue(app.buttons["nearby-leave"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["nearby-enter-code"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["nearby-enter-code"].label.contains("K1B2"))
        capture("filtered-tabletop")
        app.tapBoardAction("nearby-clear-code")
        XCTAssertTrue(app.buttons["nearby-clear-code"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nearby-enter-code"].label.contains("K1B2"))
        app.tapBoardAction("nearby-leave")
        app.tapBoardAction("board-create")
        check("waiting-room", app.buttons["room-change-game"], app.buttons["room-share"])
        app.tapBoardAction("room-change-game")
        app.tapBoardAction("choose-go")
        app.tapBoardAction("lobby-apply")
        XCTAssertTrue(app.buttons["room-change-game"].waitForExistence(timeout: 5))
        app.tapBoardAction("nearby-leave")
        app.alerts.buttons.matching(identifier: "confirm-end-room").firstMatch.tap()
        app.openBoardSetup("go")
        app.tapBoardAction("mode-nearby")
        app.segmentedControls.buttons["13×13"].tap()
        check("setup", app.buttons["choose-junqi"], app.buttons["setup-join"])
        app.tapBoardAction("setup-join")
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 5))
        capture("join-tabletop")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.textFields["nearby-code"].isHittable)
        capture("join-book")
        app.tapBoardAction("nearby-leave")
        XCTAssertTrue(app.buttons["setup-join"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choose-go"].isSelected)
        XCTAssertTrue(app.segmentedControls.buttons["13×13"].isSelected)
        app.segmentedControls.buttons["9×9"].tap()
        app.tapBoardAction("setup-cancel")
        for (title, point) in [("go", "go-point-0-0"), ("xiangqi", "xq-point-9-0"),
                               ("chess", "chess-point-7-0"), ("junqi", "jq-point-30"),
                               ("star", "star-point--4-6"), ("gomoku", "point-0-0")] {
            app.openBoardSetup(title)
            app.startBoardGame("local")
            check(title, app.buttons[point], app.buttons["flip-board"], playing: true)
            if title != "gomoku" { app.tapBoardAction("match-leave") }
        }
        app.tapBoardAction("move-mode")
        app.tapBoardAction("move-mode-confirm")
        let stone = app.buttons["point-7-7"]
        let confirm = app.buttons["confirm-move"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        let initial = confirm.frame
        stone.tap()
        XCTAssertTrue(stone.isSelected)
        XCTAssertEqual(initial, confirm.frame)
        XCTAssertGreaterThan(confirm.frame.minX, app.buttons["point-14-14"].frame.maxX)
        capture("confirm-tabletop")
        app.tapBoardAction("tabletop-placement")
        app.tapBoardAction("tabletop-above")
        XCTAssertTrue(stone.isSelected)
        XCTAssertLessThan(stone.frame.maxY, app.buttons["flip-board"].frame.minY)
        capture("override-tabletop")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(stone.isSelected)
        XCTAssertFalse(app.buttons["tabletop-placement"].exists)
        let controlsOnRight = expectation(for: NSPredicate { _, _ in
            stone.frame.maxX < confirm.frame.minX && confirm.isHittable
        }, evaluatedWith: app)
        wait(for: [controlsOnRight], timeout: 5)
        capture("confirm-book")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertLessThan(stone.frame.maxY, app.buttons["flip-board"].frame.minY)
        app.tapBoardAction("tabletop-placement")
        app.tapBoardAction("tabletop-automatic")
        XCTAssertGreaterThan(stone.frame.minY, app.buttons["flip-board"].frame.maxY)
        XCTAssertTrue(stone.isSelected)
        app.tapBoardAction("confirm-move")
        XCTAssertFalse(stone.isEnabled)
        XCTAssertFalse(confirm.isEnabled)
        #else
        throw XCTSkip("Requires an iPhone Duo simulator")
        #endif
    }

    func testQueuedMovesSurviveRotationWithBoardAbove() throws {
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
        hinge.angle = .pi
        let app = launch(setup: false)
        hinge.angle = .pi * 0.56
        let moves = [
            ("xiangqi", ["xq-point-6-4", "xq-point-5-4"]),
            ("chess", ["chess-point-6-4", "chess-point-5-4"]),
            ("star", ["star-point--4-6", "star-point--4-4"]),
            ("go", ["go-point-0-0"]),
            ("junqi", ["jq-point-30"])
        ]
        XCTAssertTrue(app.buttons["nearby-scan"].waitForExistence(timeout: 6))
        for (title, points) in moves {
            app.openBoardSetup(title)
            if title == "star" { app.segmentedControls.buttons["4 人"].tap() }
            app.startBoardGame("local")
            XCUIDevice.shared.orientation = .landscapeLeft
            let menu = app.buttons["tabletop-placement"]
            XCTAssertTrue(menu.waitForExistence(timeout: 6))
            if title == "xiangqi" {
                app.tapBoardAction("tabletop-placement")
                app.tapBoardAction("tabletop-above")
                app.tapBoardAction("move-mode")
                app.tapBoardAction("move-mode-confirm")
            }
            let confirm = app.buttons["confirm-move"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 4))
            for point in points { app.tapBoardAction(point) }
            XCTAssertTrue(confirm.isEnabled, title)
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
            XCTAssertTrue(confirm.isEnabled, title)
            let controlsOnRight = expectation(for: NSPredicate { _, _ in
                app.buttons[points[0]].frame.maxX < confirm.frame.minX && confirm.isHittable
            }, evaluatedWith: app)
            wait(for: [controlsOnRight], timeout: 5)
            capture(title + "-pending-book")
            XCUIDevice.shared.orientation = .landscapeRight
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            XCTAssertTrue(confirm.isEnabled, title)
            let controlsBelow = expectation(for: NSPredicate { _, _ in
                app.buttons[points[0]].frame.maxY < app.buttons["flip-board"].frame.minY && confirm.isHittable
            }, evaluatedWith: app)
            wait(for: [controlsBelow], timeout: 5)
            capture(title + "-pending-above")
            app.tapBoardAction("cancel-move")
            XCTAssertFalse(confirm.isEnabled)
            app.tapBoardAction("match-leave")
        }
        #else
        throw XCTSkip("Requires an iPhone Duo simulator")
        #endif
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
        hinge.angle = .pi
        let app = launch()
        app.startBoardGame("local")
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
                return book ? grid.maxX < tools.minX : grid.minY > tools.maxY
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

    private func requireHostFixture() throws {
        #if !DEBUG || !targetEnvironment(simulator)
        throw XCTSkip("The isolated hosting entitlement is only available on Debug simulators.")
        #endif
    }

    private func launch(setup: Bool = true, standardText: Bool = false, host: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--isolated-practice"]
        if host { app.launchArguments.append("--ui-test-host") }
        if standardText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        }
        app.launchEnvironment["BOARD_HOST_TEST"] = UUID().uuidString
        app.launch()
        let gomoku = app.buttons["choose-gomoku"]
        XCTAssertTrue(gomoku.waitForExistence(timeout: 8))
        if setup {
            gomoku.tap()
            XCTAssertTrue(app.staticTexts["五子棋"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["mode-local"].exists)
        }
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

@MainActor
extension XCUIApplication {
    func tapBoardAction(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        if !button.isHittable {
            if button.frame.midY < frame.midY { swipeDown() } else { swipeUp() }
        }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    func assertLocalJunqiSetup(file: StaticString = #filePath, line: UInt = #line) {
        // LabeledContent can expose its text separately or as the row's accessibility value.
        let flipOnly = descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value == %@", "仅支持翻棋", "仅支持翻棋")
        ).firstMatch
        XCTAssertTrue(flipOnly.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertFalse(buttons["junqi-variant"].exists, file: file, line: line)
    }

    func openBoardSetup(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        tapBoardAction("choose-" + title, file: file, line: line)
        XCTAssertTrue(buttons["setup-start"].waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(buttons["choose-" + title].isSelected, title, file: file, line: line)
    }

    func startBoardGame(_ mode: String, file: StaticString = #filePath, line: UInt = #line) {
        tapBoardAction("mode-" + mode, file: file, line: line)
        XCTAssertTrue(buttons["mode-" + mode].isSelected, mode, file: file, line: line)
        tapBoardAction("setup-start", file: file, line: line)
    }
}
