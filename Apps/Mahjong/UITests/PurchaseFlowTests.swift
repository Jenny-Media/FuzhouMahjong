import FuzhouCore
import Network
import StoreKitTest
import XCTest

@MainActor
final class PurchaseFlowTests: XCTestCase {
    func testEnteringAnotherInviteCodeCancelsTheCurrentSearch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchForTesting()
        let invitation = try XCTUnwrap(URL(string: "fuzhou-mahjong://join/\(UUID().uuidString)"))
        app.open(invitation)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let code = app.textFields["4 位邀请码"]
        reveal(code, in: app)
        code.tap()
        code.typeText("ABCD")
        XCTAssertEqual(code.value as? String, "ABCD")
        XCTAssertFalse(cancel.exists)
    }

    func testNearbyNicknameCanBeEditedAndSurvivesRelaunch() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchForTesting()
        app.buttons["nearby-entry"].tap()
        let nickname = app.buttons["nearby-nickname"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        let original = try XCTUnwrap(nickname.value as? String)
        XCTAssertFalse(original.isEmpty)
        XCTAssertLessThan(nickname.frame.maxY, app.buttons["scan-invite"].frame.minY)
        capture("nearby-nickname-lobby")

        nickname.tap()
        let field = app.textFields["nearby-nickname-input"]
        let roll = app.buttons["nearby-nickname-random"]
        let save = app.buttons["nearby-nickname-save"]
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "nearby-nickname-suggestion-"))
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let draft = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(NearbyMatch.normalizedName(draft), original)
        XCTAssertTrue(app.staticTexts["昵称"].exists)
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5))
        let firstBatch = Set(choices.allElementsBoundByIndex.map(\.label))
        XCTAssertEqual(firstBatch.count, 6)
        XCTAssertFalse(firstBatch.contains(original))
        XCTAssertTrue(firstBatch.allSatisfy { $0.count == 2 && $0.allSatisfy(\.isLetter) })
        let choice = choices.firstMatch
        let chosenName = choice.label
        choice.tap()
        XCTAssertEqual(field.value as? String, chosenName)
        XCTAssertTrue(choice.isSelected)
        capture("nearby-nickname-selection")

        roll.tap()
        let secondBatch = Set(choices.allElementsBoundByIndex.map(\.label))
        XCTAssertEqual(secondBatch.count, 6)
        XCTAssertTrue(firstBatch.isDisjoint(with: secondBatch))
        XCTAssertEqual(field.value as? String, chosenName)
        capture("nearby-nickname-editor")
        try replaceNickname(in: field, with: "RiverSeat")
        XCTAssertEqual(field.value as? String, "RiverSeat")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, "RiverSeat")

        app.terminate()
        app.launchForTesting()
        app.buttons["nearby-entry"].tap()
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, "RiverSeat")
    }

    func testSpanishNearbyInviteAndNicknamePersistWhenLanguageChanges() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"]
        app.launchForTesting()
        let invitation = try XCTUnwrap(URL(string: "fuzhou-mahjong://join/\(UUID().uuidString)"))
        app.open(invitation)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertEqual(cancel.label, "Cancelar búsqueda")
        cancel.tap()
        let code = app.textFields["nearby-invite-code"]
        XCTAssertEqual(code.placeholderValue, "Código de 4 caracteres")

        let nickname = app.buttons["nearby-nickname"]
        nickname.tap()
        let save = app.buttons["nearby-nickname-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let familyTitle = app.buttons["nearby-nickname-family-Mamá"]
        reveal(familyTitle, in: app)
        familyTitle.tap()
        XCTAssertEqual(app.textFields["nearby-nickname-input"].value as? String, "Mamá")
        save.tap()
        XCTAssertEqual(nickname.value as? String, "Mamá")
        capture("localization-spanish-nearby")

        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchForTesting()
        app.buttons["nearby-entry"].tap()
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        XCTAssertEqual(nickname.label, "My Nickname")
        XCTAssertEqual(nickname.value as? String, "Mamá")
    }

    func testSettingsCanSaveFamilyTitleAndGenericNearbyNickname() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchForTesting()
        app.buttons["home-more"].tap()
        app.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let nickname = app.buttons["nearby-nickname"]
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.86))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.40))
        for _ in 0..<4 where !nickname.isHittable {
            dragStart.press(forDuration: 0.02, thenDragTo: dragEnd)
        }
        XCTAssertTrue(nickname.isHittable)
        nickname.tap()
        let field = app.textFields["nearby-nickname-input"]
        let save = app.buttons["nearby-nickname-save"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let familyTitle = app.buttons["nearby-nickname-family-妈妈"]
        reveal(familyTitle, in: app)
        familyTitle.tap()
        XCTAssertEqual(field.value as? String, "妈妈")
        XCTAssertTrue(familyTitle.isSelected)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, "妈妈")

        nickname.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "妈妈")
        try replaceNickname(in: field, with: "牌友")
        XCTAssertEqual(field.value as? String, "牌友")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, "牌友")

        app.terminate()
        app.launchForTesting()
        app.buttons["nearby-entry"].tap()
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        XCTAssertEqual(nickname.value as? String, "牌友")
    }

    func testFirstRulesetChoiceIsRememberedWhenATableStarts() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let hostName = "QA \(UUID().uuidString.prefix(6))"
        let baseArguments = [
            "-app.language", "en", "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", "",
            "-solo.ruleset", "", "-nearby.ruleset", "", "-solo.customRulesetID", "", "-nearby.customRulesetID", "",
            "-nearby.nickname", hostName, "-table.defaultRuleset", "",
        ]
        let newGame = app.buttons["practice-entry"]
        let prompt = app.staticTexts["first-ruleset-prompt"]
        let picker = app.buttons["variant-picker"]

        // Make this attempt write a different choice even when the simulator retains earlier preferences.
        app.launchArguments = baseArguments
        app.launch()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        let taiwaneseTitle = "Taiwanese 16-tile Mahjong"
        let previousTitle: String?
        if picker.waitForExistence(timeout: 3) {
            previousTitle = try XCTUnwrap(picker.value as? String)
        } else {
            XCTAssertTrue(prompt.exists)
            previousTitle = nil
        }
        let choice: (ruleset: FuzhouRuleset, title: String, search: String)
        if previousTitle == taiwaneseTitle {
            choice = (.sichuanBloodBattle, "Sichuan Blood Battle", "Sichuan")
        } else {
            choice = (.taiwanese16, taiwaneseTitle, "Taiwan")
        }
        app.terminate()

        app.launchArguments = baseArguments + ["-table.preferredRuleset", ""]
        app.launchForTesting()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertEqual(prompt.label, "Which Mahjong do you play?")
        XCTAssertFalse(app.buttons["start-solo-setup"].exists)
        capture("first-ruleset-solo")

        let beginner = app.buttons["recommend-first-ruleset"]
        reveal(beginner, in: app)
        beginner.tap()
        let recommendation = app.alerts["Hong Kong Classical Mahjong"]
        XCTAssertTrue(recommendation.waitForExistence(timeout: 5))
        XCTAssertTrue(recommendation.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "three-faan")).firstMatch.exists)
        capture("first-ruleset-recommendation")
        recommendation.buttons["Use these rules"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, "Hong Kong Classical Mahjong")
        app.buttons["cancel-solo-setup"].tap()
        newGame.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        app.buttons["cancel-solo-setup"].tap()

        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        app.buttons["nearby-entry"].tap()
        XCTAssertTrue(app.buttons["scan-invite"].waitForExistence(timeout: 5))
        XCTAssertFalse(prompt.exists)
        XCTAssertFalse(app.buttons["host-create"].exists)
        app.buttons["BackButton"].tap()
        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm-host-create"].exists)
        capture("first-ruleset-host")

        let browse = app.buttons["browse-first-rulesets"]
        reveal(browse, in: app)
        browse.tap()
        let search = app.textFields["variant-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
        app.typeText(choice.search)
        let regionalRules = app.buttons["choose-\(choice.ruleset.rawValue)"]
        XCTAssertTrue(regionalRules.waitForExistence(timeout: 5))
        regionalRules.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, choice.title)

        let advertised = DispatchSemaphore(value: 0)
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_fuzhou._tcp", domain: nil), using: parameters)
        defer { browser.cancel() }
        browser.browseResultsChangedHandler = { results, _ in
            if results.contains(where: {
                guard case .bonjour(let txt) = $0.metadata else { return false }
                return txt["name"] == hostName && txt["rules"] == choice.ruleset.rawValue
            }) { advertised.signal() }
        }
        browser.start(queue: .global(qos: .userInteractive))

        let confirm = app.buttons["confirm-host-create"]
        reveal(confirm, in: app)
        confirm.tap()
        let roomRules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        XCTAssertTrue(roomRules.waitForExistence(timeout: 5))
        XCTAssertTrue(roomRules.label.contains(choice.title))
        XCTAssertEqual(advertised.wait(timeout: .now() + 12), .success, "The host must advertise before relaunch.")

        let back = app.buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))

        // Read the saved choice after removing the temporary first-launch override.
        app.terminate()
        app.launchArguments = baseArguments
        app.launch()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertFalse(prompt.exists)
        XCTAssertEqual(picker.value as? String, choice.title)
        XCTAssertTrue(app.buttons["start-solo-setup"].exists)
    }

    func testPinnedDefaultPrefillsBothModesAndCanReturnToLastUsed() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let baseArguments = [
            "-app.language", "en", "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", "",
            "-nearby.ruleset", FuzhouRuleset.hongKongClassical.rawValue, "-solo.customRulesetID", "", "-nearby.customRulesetID", "",
            "-nearby.nickname", "QA \(UUID().uuidString.prefix(6))",
        ]
        let taiwaneseTitle = "Taiwanese 16-tile Mahjong"
        let sichuanTitle = "Sichuan Blood Battle"
        let hongKongTitle = "Hong Kong Classical Mahjong"
        let newGame = app.buttons["practice-entry"]
        let picker = app.buttons["variant-picker"]
        let setting = app.buttons["default-ruleset-setting"]
        let lastUsed = app.buttons["default-ruleset-last-used"]
        let done = app.buttons["Done"]

        func openSettings() {
            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
            reveal(setting, in: app.collectionViews.firstMatch)
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
        }

        app.launchArguments = baseArguments + ["-solo.ruleset", "pureSuit"]
        app.launchForTesting(preservingDefaultRuleset: true)
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        openSettings()
        setting.tap()
        XCTAssertTrue(lastUsed.waitForExistence(timeout: 5))
        chooseRuleset(.taiwanese16, searching: "Taiwan", in: app)
        XCTAssertEqual(setting.value as? String, taiwaneseTitle)
        capture("default-ruleset-setting")
        done.tap()

        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")

        newGame.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, taiwaneseTitle)
        picker.tap()
        let pinned = app.buttons["preferred-ruleset-choice"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 5))
        XCTAssertEqual(pinned.label, taiwaneseTitle)
        XCTAssertTrue(pinned.isSelected)
        capture("default-ruleset-pinned")
        chooseRuleset(.sichuanBloodBattle, searching: "Sichuan", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, sichuanTitle)
        app.buttons["start-solo-setup"].tap()
        XCTAssertTrue(app.buttons["skip-opening"].waitForExistence(timeout: 6))

        // An ordinary fixture must use its solo rules even while the user's pin is saved.
        app.terminate()
        app.launchArguments = baseArguments
        app.launchForTesting()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, sichuanTitle)

        app.terminate()
        app.launchArguments = baseArguments
        app.launchForTesting(preservingDefaultRuleset: true)
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, taiwaneseTitle)
        app.buttons["cancel-solo-setup"].tap()

        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        XCTAssertTrue(app.buttons["host-edit"].waitForExistence(timeout: 6))
        app.buttons["host-edit"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, taiwaneseTitle)
        app.buttons["cancel-host-setup"].tap()
        endHostedTable(app)

        openSettings()
        setting.tap()
        XCTAssertTrue(lastUsed.waitForExistence(timeout: 5))
        XCTAssertFalse(lastUsed.isSelected)
        lastUsed.tap()
        XCTAssertEqual(setting.value as? String, "Last Used")
        done.tap()

        newGame.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, sichuanTitle)
        app.buttons["cancel-solo-setup"].tap()

        reveal(create, in: app)
        create.tap()
        XCTAssertTrue(app.buttons["host-edit"].waitForExistence(timeout: 6))
        app.buttons["host-edit"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, hongKongTitle)
    }

    func testRegionalPinKeepsFuzhouScoringAfterOneOffGames() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let hostName = "QA \(UUID().uuidString.prefix(6))"
        let baseArguments = [
            "-app.language", "en", "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", "",
            "-solo.customRulesetID", "", "-nearby.customRulesetID", "", "-nearby.nickname", hostName,
            "-table.defaultRuleset", FuzhouRuleset.taiwanese16.rawValue,
        ]
        let newGame = app.buttons["practice-entry"]
        let picker = app.buttons["variant-picker"]
        let bonus = app.switches["pure-suit-bonus"]
        let back = app.buttons["BackButton"]

        func openHostSetup() {
            let create = app.buttons["host-create"]
            reveal(create, in: app)
            create.tap()
            XCTAssertTrue(app.buttons["host-edit"].waitForExistence(timeout: 6))
            app.buttons["host-edit"].tap()
        }

        func assertRememberedFuzhouScoring() {
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, "Taiwanese 16-tile Mahjong")
            picker.tap()
            chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, "Fuzhou Mahjong")
            XCTAssertTrue(bonus.waitForExistence(timeout: 5))
            XCTAssertEqual(bonus.value as? String, "0")
        }

        app.launchArguments = baseArguments + [
            "-solo.ruleset", "oldThree", "-nearby.ruleset", "oldThree",
            "-solo.fuzhouScoring", "", "-nearby.fuzhouScoring", "",
        ]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")

        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        assertRememberedFuzhouScoring()
        picker.tap()
        chooseRuleset(.sichuanBloodBattle, searching: "Sichuan", in: app)
        app.buttons["start-solo-setup"].tap()
        XCTAssertTrue(app.buttons["skip-opening"].waitForExistence(timeout: 6))
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        back.tap()

        openHostSetup()
        assertRememberedFuzhouScoring()
        picker.tap()
        chooseRuleset(.sichuanBloodBattle, searching: "Sichuan", in: app)
        let advertised = DispatchSemaphore(value: 0)
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_fuzhou._tcp", domain: nil), using: parameters)
        defer { browser.cancel() }
        browser.browseResultsChangedHandler = { results, _ in
            if results.contains(where: {
                guard case .bonjour(let txt) = $0.metadata else { return false }
                return txt["name"] == hostName && txt["rules"] == FuzhouRuleset.sichuanBloodBattle.rawValue
            }) { advertised.signal() }
        }
        browser.start(queue: .global(qos: .userInteractive))
        let confirm = app.buttons["confirm-host-edit"]
        reveal(confirm, in: app)
        confirm.tap()
        let roomRules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        XCTAssertTrue(roomRules.waitForExistence(timeout: 5))
        XCTAssertTrue(roomRules.label.contains("Sichuan Blood Battle"))
        XCTAssertEqual(advertised.wait(timeout: .now() + 12), .success)
        endHostedTable(app)

        app.terminate()
        app.launchArguments = baseArguments
        app.launchForTesting()
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        assertRememberedFuzhouScoring()
        capture("pinned-fuzhou-solo-scoring")
        app.buttons["cancel-solo-setup"].tap()
        openHostSetup()
        assertRememberedFuzhouScoring()
        capture("pinned-fuzhou-host-scoring")
    }

    func testExplicitFuzhouPinKeepsItsBonusAfterAOneOffOverride() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let preset = FuzhouHouseRules(name: "Family rules", flush: .wildcard)
        let data = try JSONEncoder().encode([preset]).map { String(format: "%02x", $0) }.joined()
        let arguments = [
            "-app.language", "en", "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", "",
            "-solo.ruleset", "pureSuit", "-nearby.ruleset", "pureSuit", "-table.custom-rulesets.v1", "<\(data)>",
            "-solo.customRulesetID", preset.id.uuidString, "-nearby.customRulesetID", preset.id.uuidString,
        ]
        let setting = app.buttons["default-ruleset-setting"]
        let picker = app.buttons["variant-picker"]
        let bonus = app.switches["pure-suit-bonus"]
        let newGame = app.buttons["practice-entry"]
        let bonusOff = "Pure Suit Bonus off"
        let bonusOn = "Pure Suit Bonus on"
        let pinTitle = "Fuzhou Mahjong · \(bonusOff)"

        func openDefaultSetting() {
            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
            setting.tap()
        }

        func assertBonus(_ value: String) {
            XCTAssertTrue(bonus.waitForExistence(timeout: 5))
            XCTAssertEqual(bonus.value as? String, value)
        }

        app.launchArguments = arguments
        app.launchForTesting(preservingDefaultRuleset: true)
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        openDefaultSetting()
        chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
        let optOut = app.buttons[bonusOff]
        XCTAssertTrue(optOut.waitForExistence(timeout: 5))
        capture("default-fuzhou-bonus-options")
        optOut.tap()
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, pinTitle)
        app.buttons["Done"].tap()

        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")

        func roundTripThroughSichuan() {
            picker.tap()
            chooseRuleset(.sichuanBloodBattle, searching: "Sichuan", in: app)
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertEqual(picker.value as? String, "Sichuan Blood Battle")
            picker.tap()
            chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
        }

        newGame.tap()
        assertBonus("0")
        roundTripThroughSichuan()
        assertBonus("1")
        bonus.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        assertBonus("0")
        roundTripThroughSichuan()
        assertBonus("0")
        bonus.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        assertBonus("1")
        picker.tap()
        let pinned = app.buttons["preferred-ruleset-choice"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 5))
        XCTAssertEqual(pinned.label, pinTitle)
        XCTAssertFalse(pinned.isSelected)
        capture("default-fuzhou-off-with-one-off-on")
        pinned.tap()
        assertBonus("0")
        roundTripThroughSichuan()
        assertBonus("0")
        bonus.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        assertBonus("1")
        app.buttons["start-solo-setup"].tap()
        XCTAssertTrue(app.buttons["skip-opening"].waitForExistence(timeout: 6))

        app.terminate()
        app.launchForTesting(preservingDefaultRuleset: true)
        XCTAssertTrue(newGame.waitForExistence(timeout: 6))
        newGame.tap()
        assertBonus("0")
        app.buttons["cancel-solo-setup"].tap()

        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        let edit = app.buttons["host-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        assertBonus("0")
        app.buttons["cancel-host-setup"].tap()
        app.buttons["BackButton"].tap()

        openDefaultSetting()
        chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
        let optIn = app.buttons[bonusOn]
        XCTAssertTrue(optIn.waitForExistence(timeout: 5))
        optIn.tap()
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, "Fuzhou Mahjong · \(bonusOn)")
        setting.tap()
        let useLast = app.buttons["default-ruleset-last-used"]
        XCTAssertTrue(useLast.waitForExistence(timeout: 5))
        useLast.tap()
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, "Last Used")
    }

    func testRegionalStartPreservesRememberedSoloFuzhouPreset() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let preset = FuzhouHouseRules(name: "Family Rules", flush: .wildcard)
        let data = try JSONEncoder().encode([preset]).map { String(format: "%02x", $0) }.joined()
        let arguments = [
            "-app.language", "en", "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", "",
            "-table.custom-rulesets.v1", "<\(data)>",
        ]
        let newGame = app.buttons["practice-entry"]
        let menu = app.buttons["custom-rules-menu"]
        let picker = app.buttons["variant-picker"]
        let bonus = app.switches["pure-suit-bonus"]

        func openSetup() {
            XCTAssertTrue(newGame.waitForExistence(timeout: 6))
            newGame.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
        }

        func startGame() {
            let start = app.buttons["start-solo-setup"]
            reveal(start, in: app)
            start.tap()
            XCTAssertTrue(app.buttons["skip-opening"].waitForExistence(timeout: 6))
        }

        app.launchArguments = arguments + ["-solo.ruleset", "pureSuit"]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")

        openSetup()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["select-custom-\(preset.id.uuidString)"].tap()
        XCTAssertTrue(menu.label.contains(preset.name))
        startGame()

        app.terminate()
        app.launchArguments = arguments + ["-table.defaultRuleset", "oldThree"]
        app.launchForTesting()
        openSetup()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        XCTAssertEqual(bonus.value as? String, "0")
        picker.tap()
        chooseRuleset(.sichuanBloodBattle, searching: "Sichuan", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, "Sichuan Blood Battle")
        startGame()

        app.terminate()
        app.launchArguments = arguments
        app.launchForTesting()
        openSetup()
        XCTAssertEqual(picker.value as? String, "Sichuan Blood Battle")
        picker.tap()
        chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.label.contains(preset.name))
        capture("fuzhou-solo-preset-retained")

        menu.tap()
        app.buttons["use-standard-rules"].tap()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        startGame()

        app.terminate()
        app.launchArguments = arguments
        app.launchForTesting()
        openSetup()
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        XCTAssertFalse(menu.label.contains(preset.name))
    }

    private func chooseRuleset(_ ruleset: FuzhouRuleset, searching keyword: String, in app: XCUIApplication) {
        let search = app.textFields["variant-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5)).tap()
        app.typeText(keyword)
        let option = app.buttons[ruleset.isFuzhou ? "choose-fuzhou-variant" : "choose-\(ruleset.rawValue)"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
    }

    private func endHostedTable(_ app: XCUIApplication) {
        let leave = app.buttons["leave-table"]
        reveal(leave, in: app)
        leave.tap()
        let confirm = app.buttons["confirm-leave-table"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["host-create"].waitForExistence(timeout: 6))
    }

    func testHostCanResumeOrExplicitlyReplacePreviousTable() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-app.language", "zh-Hans", "-nearby.ruleset", "pureSuit", "-nearby.customRulesetID", ""]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        let create = app.buttons["host-create"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["nearby-entry"].isHittable)
        capture("home-host-join")
        create.tap()
        let code = app.staticTexts["room-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 6))
        let original = code.label
        XCTAssertFalse(app.buttons["confirm-host-create"].exists)
        XCTAssertTrue(app.buttons["host-edit"].isHittable)
        capture("room-first")
        app.terminate()
        app.launchForTesting(resumeHost: true)
        let resume = app.buttons["resume-host"]
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
        capture("resume-host")
        create.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["取消"].tap()
        resume.tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(code.label, original)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["nearby-return"].waitForExistence(timeout: 5))
        XCTAssertFalse(create.exists)
        app.terminate()
        app.launchForTesting(resumeHost: true)
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
        create.tap()
        app.alerts.buttons["replace-host"].firstMatch.tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertFalse(resume.exists)
        endHostedTable(app)
        app.terminate()
        app.launchForTesting(resumeHost: true)
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        XCTAssertFalse(resume.exists)
    }

    func testGuestsSeeJoiningFirstAndHostingHasItsOwnSetup() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-nearby.nickname", "测试房主", "-nearby.ruleset", "pureSuit", "-nearby.customRulesetID", ""]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        let join = app.buttons["nearby-entry"]
        let joinLabel = join.label
        join.tap()
        let scan = app.buttons["scan-invite"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        XCTAssertTrue(scan.isHittable)
        XCTAssertTrue(app.textFields["4 位邀请码"].isHittable)
        XCTAssertFalse(app.switches["pure-suit-bonus"].exists)
        capture("guest-first-lobby")
        XCTAssertFalse(app.buttons["host-create"].exists)
        app.buttons["BackButton"].tap()
        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        XCTAssertTrue(app.buttons["host-start"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["host-start"].isEnabled)
        let code = app.staticTexts["room-code"].label
        capture("host-waiting-room")
        let edit = app.buttons["host-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let bonus = app.switches["pure-suit-bonus"]
        XCTAssertTrue(bonus.waitForExistence(timeout: 5))
        let desiredTitle = bonus.value as? String == "1" ? "清一色不加分" : "清一色加分"
        bonus.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let handReview = app.switches["room-reveal-hands-toggle"]
        XCTAssertTrue(handReview.waitForExistence(timeout: 5))
        XCTAssertEqual(handReview.value as? String, "0")
        let reviewNote = app.staticTexts["room-hand-review-setup-note"].label
        XCTAssertTrue(reviewNote.contains("玩法规定保密时除外"))
        XCTAssertTrue(reviewNote.contains("按规则亮出的手牌仍然可见"))
        XCTAssertTrue(reviewNote.contains("只接受支持此功能的版本"))
        reveal(handReview, in: app)
        handReview.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(handReview.value as? String, "1")
        let confirm = app.buttons["confirm-host-edit"]
        reveal(confirm, in: app)
        confirm.tap()
        let rules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["room-code"].label, code)
        XCTAssertTrue(rules.label.contains(desiredTitle))
        let handReviewRule = app.descendants(matching: .any).matching(identifier: "room-reveal-hands-rule").firstMatch
        XCTAssertTrue(handReviewRule.label.contains("开启"))
        XCTAssertTrue(app.staticTexts["room-version-note"].label.contains("只接受支持此功能的版本"))
        XCTAssertTrue(app.staticTexts["测试房主"].exists)
        let invitation = try roomInvitationURL()
        app.buttons["分享邀请"].tap()
        XCTAssertTrue(app.navigationBars["邀请牌友"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", joinLabel)).firstMatch.exists)
        capture("invite-join-instructions")
        XCUIDevice.shared.system.open(invitation)
        let stay = app.buttons["invite-stay"]
        XCTAssertTrue(stay.waitForExistence(timeout: 5))
        XCTAssertTrue(stay.isHittable)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "对所有人关闭")).firstMatch.exists)
        app.buttons["selected-ruleset-details"].tap()
        let rulesTitle = app.staticTexts["ruleset-details-title"]
        XCTAssertTrue(rulesTitle.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(invitation)
        XCTAssertTrue(rulesTitle.waitForNonExistence(timeout: 5), "Reopening an unanswered invite should dismiss rule details")
        XCTAssertTrue(stay.isHittable)
        app.buttons["分享邀请"].tap()
        let shareTitle = app.navigationBars["邀请牌友"]
        XCTAssertTrue(shareTitle.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(invitation)
        XCTAssertTrue(shareTitle.waitForNonExistence(timeout: 5), "Reopening an unanswered invite should dismiss sharing")
        XCTAssertTrue(stay.isHittable)
        stay.tap()
        XCTAssertTrue(stay.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["host-start"].exists)

        // The host cannot switch until the destination's rules are available to preview.
        XCUIDevice.shared.system.open(invitation)
        let switchTables = app.buttons["invite-switch"]
        XCTAssertTrue(switchTables.waitForExistence(timeout: 5))
        XCTAssertFalse(switchTables.isEnabled)
        let cancel = app.buttons["cancel-invite-search"]
        XCTAssertFalse(cancel.exists)
        XCTAssertTrue(app.buttons["host-start"].exists)
        stay.tap()
        XCTAssertTrue(stay.waitForNonExistence(timeout: 5))
        XCTAssertTrue(rules.label.contains(desiredTitle))
        XCTAssertTrue(handReviewRule.label.contains("开启"))
        XCTAssertTrue(app.staticTexts["测试房主"].exists)
        XCTAssertTrue(app.buttons["host-start"].exists)

        // Lobby searches can be cancelled after the host explicitly leaves.
        endHostedTable(app)
        app.buttons["nearby-entry"].tap()
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(invitation)
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["host-start"].exists)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(scan.isHittable)
    }

    func testIncomingInviteDismissesHostingSheetsInTheLobby() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-play-access.archive.v1", "", "-table.preferredRuleset", "",
                               "-solo.ruleset", "", "-nearby.ruleset", "",
                               "-solo.customRulesetID", "", "-nearby.customRulesetID", "",
                               "-solo-match.v2", "", "-solo-match.second.v1", ""]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        let invitation = try roomInvitationURL()

        func openInviteOverHostSheet(_ sheetControl: XCUIElement) {
            app.terminate()
            app.launchForTesting()
            let create = app.buttons["host-create"]
            reveal(create, in: app)
            create.tap()
            XCTAssertTrue(sheetControl.waitForExistence(timeout: 5))
            XCUIDevice.shared.system.open(invitation)
            XCTAssertTrue(sheetControl.waitForNonExistence(timeout: 5), "An incoming link should reveal the invited room search.")
            XCTAssertTrue(app.buttons["cancel-invite-search"].waitForExistence(timeout: 5))
        }

        openInviteOverHostSheet(app.buttons["lifetime-buy"])
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        openInviteOverHostSheet(app.staticTexts["first-ruleset-prompt"])

        app.buttons["cancel-invite-search"].tap()
        let nickname = app.buttons["nearby-nickname"]
        reveal(nickname, in: app)
        nickname.tap()
        let save = app.buttons["nearby-nickname-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(invitation)
        XCTAssertTrue(save.isHittable, "Players can finish editing their nickname before joining.")
        save.tap()
        XCTAssertTrue(app.buttons["cancel-invite-search"].waitForExistence(timeout: 5))
    }

    func testRegionalHostCanReturnToSavedFuzhouPreset() async throws {
        continueAfterFailure = false
        let preset = FuzhouHouseRules(name: "Family Rules", flush: .wildcard)
        let data = try JSONEncoder().encode([preset]).map { String(format: "%02x", $0) }.joined()
        let app = XCUIApplication()
        app.launchArguments = ["-app.language", "en", "-table.custom-rulesets.v1", "<\(data)>",
                               "-nearby.ruleset", FuzhouRuleset.taiwanese16.rawValue,
                               "-nearby.customRulesetID", preset.id.uuidString]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        app.buttons["host-create"].tap()
        app.buttons["host-edit"].tap()
        let picker = app.buttons["variant-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.value as? String, "Taiwanese 16-tile Mahjong")
        picker.tap()
        chooseRuleset(.pureSuit, searching: "Fuzhou", in: app)
        let menu = app.buttons["custom-rules-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.label.contains(preset.name))
        app.buttons["confirm-host-edit"].tap()
        let rules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 5))
        XCTAssertTrue(rules.label.contains(preset.name))
        endHostedTable(app)
    }

    func testHostSetupHonorsSavedCustomRules() async throws {
        continueAfterFailure = false
        let preset = FuzhouHouseRules(name: "同桌家规")
        let data = try JSONEncoder().encode([preset]).map { String(format: "%02x", $0) }.joined()
        let app = XCUIApplication()
        app.launchArguments = ["-table.custom-rulesets.v1", "<\(data)>", "-nearby.ruleset", "pureSuit",
                               "-nearby.customRulesetID", preset.id.uuidString]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        let edit = app.buttons["host-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let menu = app.buttons["custom-rules-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.label.contains(preset.name))
        XCTAssertFalse(app.switches["pure-suit-bonus"].exists)
        app.buttons["confirm-host-edit"].tap()
        let rules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 5))
        XCTAssertTrue(rules.label.contains(preset.name))
        endHostedTable(app)
    }

    func testUnappliedHostPresetUsesLatestPaymentRule() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let preset = FuzhouHouseRules(name: "同桌家规", discardPayment: .discarder)
        let data = try JSONEncoder().encode([preset]).map { String(format: "%02x", $0) }.joined()
        let app = XCUIApplication()
        app.launchArguments = ["-table.custom-rulesets.v1", "<\(data)>", "-app.language", "zh-Hans",
                               "-nearby.ruleset", "pureSuit", "-nearby.customRulesetID", ""]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        app.launchForTesting()
        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        let edit = app.buttons["host-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let menu = app.buttons["custom-rules-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["select-custom-\(preset.id.uuidString)"].tap()
        menu.tap()
        app.buttons["manage-custom-rules"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@",
                                                   preset.name, "流局换庄")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let payment = app.descendants(matching: .any).matching(identifier: "custom-discard-payment").firstMatch
        XCTAssertTrue(payment.waitForExistence(timeout: 5))
        reveal(payment, in: app)
        payment.tap()
        app.buttons["其余三家各付分"].tap()
        app.buttons["save-custom-rules"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("其余三家各付分"))
        capture("host-preset-library")
        app.buttons["完成"].tap()
        let confirm = app.buttons["confirm-host-edit"]
        reveal(confirm, in: app)
        confirm.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        capture("host-preset-applied")
        app.buttons["selected-ruleset-details"].tap()
        let description = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "接炮胡时其余三家各付分"))
        XCTAssertTrue(description.firstMatch.waitForExistence(timeout: 5))
        app.buttons["close-ruleset-details"].tap()
        endHostedTable(app)
    }

    func testDisclosureEditPreservesTableRulesUntilAnotherPresetIsSelected() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let preset = FuzhouHouseRules(name: "同桌家规", discardPayment: .allOpponents)
        var edited = preset
        edited.name = "新版家规"
        edited.discardPayment = .discarder

        func launch(with library: [FuzhouHouseRules], resume: Bool) throws {
            let data = try JSONEncoder().encode(library).map { String(format: "%02x", $0) }.joined()
            app.launchArguments = ["-app.language", "zh-Hans", "-nearby.nickname", "测试房主",
                                   "-nearby.ruleset", "pureSuit", "-nearby.customRulesetID", preset.id.uuidString,
                                   "-table.custom-rulesets.v1", "<\(data)>"]
            app.launchForTesting(resumeHost: resume)
        }
        try launch(with: [preset], resume: false)
        let store = try configureStore()
        defer { store.clearTransactions() }
        _ = try await store.buyProduct(identifier: "media.jenny.FuzhouMahjong.lifetime")
        app.terminate()
        try launch(with: [preset], resume: false)
        let create = app.buttons["host-create"]
        reveal(create, in: app)
        create.tap()
        let rules = app.descendants(matching: .any).matching(identifier: "room-ruleset").firstMatch
        let status = app.descendants(matching: .any).matching(identifier: "room-reveal-hands-rule").firstMatch
        let menu = app.buttons["custom-rules-menu"]
        let confirm = app.buttons["confirm-host-edit"]
        XCTAssertTrue(rules.waitForExistence(timeout: 6))
        XCTAssertTrue(rules.label.contains(preset.name))

        for library in [[], [edited]] {
            app.terminate()
            try launch(with: library, resume: true)
            let resume = app.buttons["resume-host"]
            XCTAssertTrue(resume.waitForExistence(timeout: 8))
            resume.tap()
            XCTAssertTrue(rules.waitForExistence(timeout: 6))
            XCTAssertTrue(rules.label.contains(preset.name))
            app.buttons["host-edit"].tap()
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            XCTAssertTrue(menu.label.contains(preset.name))
            XCTAssertFalse(app.switches["pure-suit-bonus"].exists)
            let toggle = app.switches["room-reveal-hands-toggle"].firstMatch
            reveal(toggle, in: app)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            reveal(confirm, in: app)
            confirm.tap()
            XCTAssertTrue(rules.waitForExistence(timeout: 6))
            XCTAssertTrue(rules.label.contains(preset.name))
            XCTAssertTrue(status.label.contains(library.isEmpty ? "开启" : "关闭"))
        }

        app.buttons["host-edit"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["select-custom-\(edited.id.uuidString)"].tap()
        reveal(confirm, in: app)
        confirm.tap()
        XCTAssertTrue(rules.waitForExistence(timeout: 6))
        XCTAssertTrue(rules.label.contains(edited.name))
        endHostedTable(app)
    }

    func testDeclinedAskToBuyCanRetryAndReceiveLateApproval() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-play-access.archive.v1", "",
                               "--ui-test-pending-lifetime"]
        app.launchForTesting()
        let store = try configureStore()
        defer { store.askToBuyEnabled = false; store.clearTransactions() }
        store.askToBuyEnabled = true
        app.terminate()
        app.launchForTesting()
        let buy = app.buttons["lifetime-buy"]
        let open = app.buttons["solo-remaining"]
        func openOffer() {
            XCTAssertTrue(open.waitForExistence(timeout: 8))
            open.tap()
            XCTAssertTrue(buy.waitForExistence(timeout: 5))
            XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", "4.99"),
                                                            evaluatedWith: buy)], timeout: 10), .completed)
        }
        openOffer()
        app.buttons["Done"].tap()
        openOffer()
        XCTAssertTrue(buy.isEnabled, "A declined request must allow a new purchase attempt in the same process.")
        XCTAssertTrue(buy.label.contains("Try Again"))
        reveal(buy, in: app)
        buy.tap()
        let pendingLifetimeRequest = { @Sendable in
            store.allTransactions().first { $0.productIdentifier == "media.jenny.FuzhouMahjong.lifetime" && $0.pendingAskToBuyConfirmation }
        }
        let recorded = NSPredicate { _, _ in pendingLifetimeRequest() != nil }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: recorded, evaluatedWith: nil)], timeout: 10),
                       .completed, "StoreKit did not record a pending lifetime purchase.")
        let request = try XCTUnwrap(pendingLifetimeRequest())
        XCTAssertFalse(app.descendants(matching: .any)["lifetime-owned"].exists)
        try store.approveAskToBuyTransaction(identifier: request.identifier)
        XCTAssertTrue(app.descendants(matching: .any)["lifetime-owned"].waitForExistence(timeout: 8))
    }

    func testFreeAllowanceHostOfferTrialAndLifetimeInPortrait() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Foundation's argument domain supplies a fresh UI fixture on each launch.
        // Native integration tests separately cover saving and relaunching the archive.
        app.launchArguments += ["-play-access.archive.v1", ""]
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        addUIInterruptionMonitor(withDescription: "Local network access") { alert in
            for name in ["允许", "Allow", "好", "OK"] where alert.buttons[name].exists {
                alert.buttons[name].tap(); return true
            }
            return false
        }
        app.launchForTesting()
        let store = try configureStore()
        app.terminate(); app.launchForTesting()
        defer { store.clearTransactions() }
        XCTAssertTrue(app.buttons["practice-entry"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("2"))
        let host = app.buttons["host-create"]
        reveal(host, in: app)
        capture("nearby-lobby")
        host.tap()
        let buy = app.buttons["lifetime-buy"]
        reveal(buy, in: app)
        XCTAssertTrue(buy.waitForExistence(timeout: 8))
        let priceLoaded = expectation(for: NSPredicate(format: "label CONTAINS %@", "4.99"), evaluatedWith: buy)
        let priceResult = XCTWaiter.wait(for: [priceLoaded], timeout: 10)
        XCTAssertEqual(priceResult, .completed)
        capture("purchase-portrait")
        app.buttons["完成"].tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["practice-entry"].tap()
        startSetup(app)
        skipOpening(app)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("1"))
        app.buttons["practice-entry"].tap()
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("1"), "Resuming does not charge another hand")
        let newGame = app.buttons["new-solo-game"]
        reveal(newGame, in: app)
        newGame.tap()
        startSetup(app)
        let prompt = app.alerts["开始新的单机牌局？"]
        let confirm = prompt.buttons["confirm-new-solo-game"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        prompt.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        let cancelSetup = app.buttons["cancel-solo-setup"]
        cancelSetup.tap()
        XCTAssertTrue(cancelSetup.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["practice-entry"].label.contains("继续单机"))
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("1"))
        newGame.tap()
        startSetup(app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        skipOpening(app)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("0"))
        reveal(newGame, in: app)
        newGame.tap()
        startSetup(app)
        XCTAssertTrue(app.staticTexts["access-status"].waitForExistence(timeout: 5))
        let trial = app.buttons["trial-start"]
        reveal(trial, in: app); trial.tap()
        let status = app.staticTexts["access-status"]
        let trialActivated = expectation(for: NSPredicate(format: "label CONTAINS %@", "体验中"), evaluatedWith: status)
        let trialResult = XCTWaiter.wait(for: [trialActivated], timeout: 10)
        XCTAssertEqual(trialResult, .completed)
        reveal(buy, in: app); buy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["lifetime-owned"].waitForExistence(timeout: 10))
        capture("purchase-lifetime-owned")
        XCTAssertFalse(app.buttons["lifetime-buy"].exists)
        XCUIDevice.shared.orientation = .portrait
    }
    func testHomeSetupSettingsAndPurchaseUseSelectedAppLanguage() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // Register a fresh QA bundle with the local store before clearing its transactions.
        app.launchForTesting()
        let store = try configureStore()
        defer { store.clearTransactions() }
        app.terminate()
        let languages = [
            (id: "en", region: "en_US", brand: "Mahjong · Play Together", start: "Start Game",
             done: "Done", language: "Language", allowance: "2 more solo hands", purchase: "Free & Full Game"),
            (id: "es", region: "es_MX", brand: "Mahjong en compañía", start: "Empezar",
             done: "Listo", language: "Idioma", allowance: "2 manos más", purchase: "Versiones gratuita y completa"),
            (id: "zh-Hant", region: "zh_TW", brand: "同桌麻將", start: "開局",
             done: "完成", language: "語言", allowance: "2 局單人牌局", purchase: "免費版與完整版"),
            (id: "zh-Hans", region: "zh_CN", brand: "同桌麻将", start: "开局",
             done: "完成", language: "语言", allowance: "2 局单机", purchase: "免费版与完整版"),
        ]

        for language in languages {
            app.launchArguments = ["-AppleLanguages", "(\(language.id))", "-AppleLocale", language.region,
                                   "-play-access.archive.v1", "", "-solo-match.v2", "", "-solo-match.second.v1", ""]
            app.launchForTesting()
            XCTAssertTrue(app.staticTexts[language.brand].waitForExistence(timeout: 8), language.id)
            // The previous launch's cached license may appear until StoreKit finishes refreshing.
            let allowance = app.buttons["solo-remaining"]
            let freeTier = expectation(for: NSPredicate(format: "label CONTAINS %@", language.allowance),
                                       evaluatedWith: allowance)
            XCTAssertEqual(XCTWaiter.wait(for: [freeTier], timeout: 10), .completed,
                           "\(language.id) expected \(language.allowance), saw \(allowance.label)")
            capture("localized-home-\(language.id)")

            app.buttons["practice-entry"].tap()
            let start = app.buttons["start-solo-setup"]
            XCTAssertTrue(start.waitForExistence(timeout: 5), language.id)
            XCTAssertEqual(start.label, language.start, language.id)
            app.buttons["cancel-solo-setup"].tap()

            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
            let languageRow = app.buttons["app-language-settings"]
            XCTAssertTrue(languageRow.waitForExistence(timeout: 5), language.id)
            XCTAssertTrue(languageRow.label.contains(language.language), languageRow.label)
            app.buttons[language.done].tap()

            allowance.tap()
            XCTAssertTrue(app.staticTexts[language.purchase].waitForExistence(timeout: 5), language.id)
            let catalog = expectation(for: NSPredicate(format: "enabled == true"),
                                      evaluatedWith: app.buttons["lifetime-buy"])
            XCTAssertEqual(XCTWaiter.wait(for: [catalog], timeout: 10), .completed, language.id)
            capture("localized-purchase-\(language.id)")
            app.terminate()
        }
    }

    func testLanguageOnboardingPersistsAndCanReturnToTheDeviceLanguage() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let base = ["-AppleLanguages", "(en)", "-AppleLocale", "zh_CN", "-play-access.archive.v1", "", "-solo-match.v2", ""]
        app.launchArguments = base + ["-app.language", "", "-table.tileLabels", "on"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Choose Your Language"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Your choice applies to menus, rules, and scores."].exists)
        let deviceLanguage = app.buttons["language-option-device"]
        XCTAssertTrue(deviceLanguage.isSelected)
        XCTAssertTrue(deviceLanguage.label.contains("English"), deviceLanguage.label)
        for code in ["zh-Hans", "zh-Hant", "en", "es"] {
            XCTAssertTrue(app.buttons["language-option-\(code)"].exists)
        }
        capture("language-onboarding-en")
        app.buttons["language-option-es"].tap()
        XCTAssertEqual(app.staticTexts["language-preview"].label,
                       "Los menús, las reglas y la puntuación aparecerán en el idioma que elijas.")
        XCTAssertTrue(app.staticTexts["Choose Your Language"].exists)
        XCTAssertEqual(app.buttons["language-confirm"].label, "Continue")
        capture("language-onboarding-spanish-preview")
        app.buttons["language-confirm"].tap()
        let classic = app.buttons["onboarding-tile-photoMatched"]
        let symbols = app.buttons["onboarding-tile-numbersAndSymbols"]
        XCTAssertTrue(classic.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["onboarding-tile-title"].label, "Elige el diseño de las fichas")
        XCTAssertTrue(classic.label.contains("Clásico"), classic.label)
        XCTAssertTrue(symbols.label.contains("Números y símbolos"), symbols.label)
        assertClassicPreview(classic, hasWindLabel: "O")
        symbols.tap()
        XCTAssertTrue(symbols.isSelected)
        capture("tile-face-onboarding-es")
        app.buttons["onboarding-tile-back"].tap()
        XCTAssertTrue(app.buttons["language-option-es"].isSelected)
        app.buttons["language-confirm"].tap()
        XCTAssertTrue(symbols.isSelected)
        app.buttons["onboarding-tile-confirm"].tap()
        XCTAssertTrue(app.staticTexts["Mahjong en compañía"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("2 manos más"))

        app.terminate()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(app.staticTexts["Mahjong en compañía"].waitForExistence(timeout: 8))
        app.buttons["home-more"].tap()
        app.buttons["home-settings-entry"].tap()
        let row = app.buttons["app-language-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Idioma") && row.label.contains("Español"), row.label)
        row.tap()
        XCTAssertTrue(app.buttons["language-option-es"].isSelected)
        capture("language-chooser-es")
        app.buttons["language-option-zh-Hant"].tap()
        app.buttons["language-cancel"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Español"), row.label)
        row.tap()
        app.buttons["language-option-zh-Hant"].tap()
        app.buttons["language-confirm"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        XCTAssertTrue(app.staticTexts["同桌麻將"].waitForExistence(timeout: 5))

        app.buttons["home-language"].tap()
        app.buttons["language-option-device"].tap()
        app.buttons["language-confirm"].tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["solo-remaining"].label.contains("2 more solo hands"))
        app.buttons["home-more"].tap()
        app.buttons["home-settings-entry"].tap()
        let face = app.buttons["tile-face-style-picker"]
        reveal(face, in: app.collectionViews.firstMatch)
        XCTAssertEqual(face.value as? String, "Numbers & Symbols")
        face.tap()
        app.buttons["Classic"].tap()
        XCTAssertEqual(face.value as? String, "Classic")
    }

    func testInitialDeviceLanguageAndChineseTileFaceChoices() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        for (device, region, choice, home, symbols) in [
            ("en", "en_US", "zh-Hans", "同桌麻将", "数字与图案"),
            ("es", "es_MX", "zh-Hant", "同桌麻將", "數字與圖案"),
        ] {
            app.launchArguments = ["-app.language", "", "-AppleLanguages", "(\(device))", "-AppleLocale", region,
                                   "-table.tileFaceStyle", "photoMatched", "-table.tileLabels", "automatic"]
            app.launch()
            let confirm = app.buttons["language-confirm"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["language-option-device"].isSelected)
            confirm.tap()
            let classic = app.buttons["onboarding-tile-photoMatched"]
            XCTAssertTrue(classic.waitForExistence(timeout: 5))
            XCTAssertTrue(classic.isSelected)
            assertClassicPreview(classic, hasWindLabel: device == "en" ? "W" : "O")
            if device == "en" {
                XCTAssertEqual(app.staticTexts["onboarding-tile-title"].label, "Choose a tile face")
                capture("tile-face-onboarding-en")
            }
            let numbers = app.buttons["onboarding-tile-numbersAndSymbols"]
            numbers.tap()
            XCTAssertTrue(numbers.isSelected)
            app.buttons["onboarding-tile-back"].tap()
            app.buttons["language-option-\(choice)"].tap()
            confirm.tap()
            XCTAssertTrue(app.staticTexts[home].waitForExistence(timeout: 5))
            app.terminate()
            app.launchArguments = ["-AppleLanguages", "(\(device))", "-AppleLocale", region]
            app.launch()
            XCTAssertTrue(app.staticTexts[home].waitForExistence(timeout: 8))
            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
            let face = app.buttons["tile-face-style-picker"]
            reveal(face, in: app.collectionViews.firstMatch)
            face.tap()
            XCTAssertTrue(app.buttons[symbols].waitForExistence(timeout: 5))
            app.buttons[symbols].tap()
            XCTAssertEqual(face.value as? String, symbols)
            app.terminate()
        }
    }

    func testLanguageOnboardingCanKeepSavedTileFace() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let device = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let picker = app.buttons["tile-face-style-picker"]
        func openFacePicker() {
            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
            reveal(picker, in: app.collectionViews.firstMatch)
        }

        // Older installations can have a saved face before they have a game language.
        app.launchArguments = device + ["-app.language", "en"]
        app.launch()
        openFacePicker()
        picker.tap()
        app.buttons["Traditional Carved"].tap()
        app.terminate()
        app.launchArguments = device + ["-app.language", "", "-table.tileLabels", "off"]
        app.launch()
        app.buttons["language-confirm"].tap()

        let keep = app.buttons["language-tile-current"]
        let classic = app.buttons["onboarding-tile-photoMatched"]
        let numbers = app.buttons["onboarding-tile-numbersAndSymbols"]
        let finish = app.buttons["onboarding-tile-confirm"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertTrue(keep.label.contains("Traditional Carved"), keep.label)
        XCTAssertTrue(keep.isSelected)
        XCTAssertEqual(classic.value as? String, "The eight of characters and the west wind are written in Chinese.")
        XCTAssertEqual(numbers.value as? String, "The eight of characters shows an 8. A compass needle points west on the wind tile.")
        reveal(numbers, in: app.scrollViews.firstMatch, above: finish)
        numbers.tap()
        XCTAssertFalse(keep.isSelected)
        app.buttons["onboarding-tile-back"].tap()
        app.buttons["language-confirm"].tap()
        XCTAssertTrue(numbers.isSelected)
        reveal(keep, in: app.scrollViews.firstMatch, above: finish)
        keep.tap()
        XCTAssertTrue(keep.isSelected)
        XCTAssertFalse(classic.isSelected)
        XCTAssertFalse(numbers.isSelected)
        capture("tile-face-onboarding-keep-traditional-en")
        finish.tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = device
        app.launch()
        openFacePicker()
        XCTAssertEqual(picker.value as? String, "Traditional Carved")
    }

    func testLanguageUpdatesCanCompareSaveOrCancelTileFaces() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let device = ["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"]
        app.launchArguments = device + ["-app.language", "zh-Hans", "-table.tileLabels", "automatic"]
        app.launch()

        let face = app.buttons["tile-face-style-picker"]
        let globe = app.buttons["home-language"]
        let save = app.buttons["language-confirm"]
        let heading = app.staticTexts["language-tile-heading"]
        let current = app.buttons["language-tile-current"]
        let classic = app.buttons["onboarding-tile-photoMatched"]
        let numbers = app.buttons["onboarding-tile-numbersAndSymbols"]
        let scroll = app.scrollViews.firstMatch
        func openSettings() {
            app.buttons["home-more"].tap()
            app.buttons["home-settings-entry"].tap()
        }

        openSettings()
        reveal(face, in: app.collectionViews.firstMatch)
        face.tap()
        app.buttons["极简"].tap()
        app.buttons["完成"].tap()

        globe.tap()
        XCTAssertFalse(heading.exists)
        app.buttons["language-option-en"].tap()
        XCTAssertTrue(heading.exists)
        XCTAssertTrue(current.label.contains("Minimal"), current.label)
        XCTAssertTrue(current.isSelected)
        assertClassicPreview(classic, hasWindLabel: "W")
        XCTAssertFalse(classic.isSelected)
        XCTAssertFalse(numbers.isSelected)
        reveal(numbers, in: scroll, above: save)
        numbers.tap()
        XCTAssertFalse(current.isSelected)
        reveal(current, in: scroll, above: save)
        current.tap()
        XCTAssertTrue(current.isSelected)
        XCTAssertFalse(numbers.isSelected)
        save.tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))
        openSettings()
        reveal(face, in: app.collectionViews.firstMatch)
        XCTAssertEqual(face.value as? String, "Minimal")
        app.buttons["Done"].tap()

        globe.tap()
        app.buttons["language-option-es"].tap()
        reveal(classic, in: scroll, above: save)
        XCTAssertEqual(heading.label, "Diseño de las fichas (opcional)")
        XCTAssertTrue(current.label.contains("Minimalista"), current.label)
        XCTAssertEqual(classic.label, "Clásico")
        assertClassicPreview(classic, hasWindLabel: "O")
        XCTAssertEqual(numbers.label, "Números y símbolos")
        capture("language-update-inline-es")
        classic.tap()
        XCTAssertTrue(classic.isSelected)
        XCTAssertFalse(current.isSelected)
        app.buttons["language-cancel"].tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))

        openSettings()
        app.buttons["app-language-settings"].tap()
        app.buttons["language-option-device"].tap()
        reveal(classic, in: scroll, above: save)
        XCTAssertTrue(current.label.contains("Minimalista"), current.label)
        XCTAssertFalse(classic.isSelected)
        XCTAssertFalse(numbers.isSelected)
        classic.tap()
        let chinese = app.buttons["language-option-zh-Hant"]
        for _ in 0..<4 where !chinese.isHittable { scroll.swipeDown() }
        chinese.tap()
        XCTAssertFalse(heading.exists)
        XCTAssertFalse(numbers.exists)
        app.buttons["language-option-es"].tap()
        reveal(numbers, in: scroll, above: save)
        XCTAssertTrue(current.label.contains("Minimalista"), current.label)
        XCTAssertFalse(classic.isSelected)
        numbers.tap()
        XCTAssertTrue(numbers.isSelected)
        XCTAssertFalse(current.isSelected)
        capture("language-update-inline-selected-es")
        save.tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = device
        app.launch()
        XCTAssertTrue(app.staticTexts["Mahjong en compañía"].waitForExistence(timeout: 8))
        openSettings()
        reveal(face, in: app.collectionViews.firstMatch)
        XCTAssertEqual(face.value as? String, "Números y símbolos")
    }

    func testInlineTileFacesStackAtLargestTextSize() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-app.language", "en", "-table.tileFaceStyle", "photoMatched",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        app.buttons["home-language"].tap()

        let save = app.buttons["language-confirm"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let footerY = save.frame.minY
        let scroll = app.scrollViews.firstMatch
        let classic = app.buttons["onboarding-tile-photoMatched"]
        let numbers = app.buttons["onboarding-tile-numbersAndSymbols"]
        reveal(classic, in: scroll, above: save)
        XCTAssertTrue(classic.isSelected)
        let classicFrame = classic.frame
        reveal(numbers, in: scroll, above: save)
        let numbersFrame = numbers.frame
        XCTAssertEqual(classicFrame.minX, numbersFrame.minX, accuracy: 1)
        XCTAssertEqual(classicFrame.width, numbersFrame.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(numbersFrame.minY, classic.frame.maxY - 1)
        XCTAssertGreaterThanOrEqual(numbersFrame.minX, scroll.frame.minX - 1)
        XCTAssertLessThanOrEqual(numbersFrame.maxX, scroll.frame.maxX + 1)
        numbers.tap()
        XCTAssertTrue(numbers.isSelected)
        XCTAssertTrue(save.isHittable)
        XCTAssertEqual(save.frame.minY, footerY, accuracy: 1)
        capture("language-update-inline-large-en")
        save.tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))
    }

    func testFirstLaunchInviteWaitsForLanguageSelection() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-app.language", "", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Choose Your Language"].waitForExistence(timeout: 8))
        app.open(try roomInvitationURL())
        XCTAssertFalse(app.buttons["cancel-invite-search"].exists)
        app.buttons["language-option-es"].tap()
        app.buttons["language-confirm"].tap()
        let cancel = app.buttons["cancel-invite-search"]
        let finish = app.buttons["onboarding-tile-confirm"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertFalse(cancel.exists)
        finish.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertEqual(cancel.label, "Cancelar búsqueda")
    }

    func testLanguageChooserKeepsContinueReachableAtLargestTextSize() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-app.language", "", "-AppleLanguages", "(es)", "-AppleLocale", "es_MX",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        let confirm = app.buttons["language-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(confirm.isHittable)
        let english = app.buttons["language-option-en"]
        reveal(english, in: app.scrollViews.firstMatch, above: confirm)
        english.tap()
        XCTAssertTrue(english.isSelected)
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        let finish = app.buttons["onboarding-tile-confirm"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertTrue(finish.isHittable)
        let classic = app.buttons["onboarding-tile-photoMatched"]
        reveal(classic, in: app.scrollViews.firstMatch, above: finish)
        classic.tap()
        XCTAssertTrue(classic.isSelected)
        let symbols = app.buttons["onboarding-tile-numbersAndSymbols"]
        reveal(symbols, in: app.scrollViews.firstMatch, above: finish)
        symbols.tap()
        XCTAssertTrue(symbols.isSelected)
        XCTAssertTrue(finish.isHittable)
        capture("tile-face-onboarding-en-large")
        finish.tap()
        XCTAssertTrue(app.staticTexts["Mahjong · Play Together"].waitForExistence(timeout: 5))
    }

    func testLandscapePurchaseControlsRemainReachable() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments += ["-play-access.archive.v1", ""]
        app.launchForTesting()
        let store = try configureStore()
        app.terminate(); app.launchForTesting()
        defer { store.clearTransactions() }
        XCTAssertTrue(app.buttons["solo-remaining"].waitForExistence(timeout: 8))
        app.buttons["solo-remaining"].tap()
        let buy = app.buttons["lifetime-buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 8))
        reveal(buy, in: app)
        XCTAssertTrue(buy.label.contains("4.99"))
        capture("purchase-landscape")
        reveal(app.buttons["purchase-restore"], in: app)
        XCTAssertTrue(app.buttons["完成"].isHittable)
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["solo-remaining"].waitForExistence(timeout: 5))
    }

    func testTableControlsRemainReachableAfterRotation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-play-access.archive.v1", ""]
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchForTesting()

        let play = app.buttons["practice-entry"]
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        capture("home-portrait")
        play.tap()
        startSetup(app)
        skipOpening(app)

        let gold = app.buttons["gold-rules"]
        let arrange = app.buttons["rack-arrange"]
        let handTiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-"))
        XCTAssertTrue(gold.waitForExistence(timeout: 8))
        XCTAssertTrue(gold.isHittable)
        XCTAssertTrue(handTiles.firstMatch.isHittable)
        capture("live-table-portrait")

        let table = app.otherElements["table-surface"]
        let rack = app.otherElements["table-rack"]
        let actions = app.otherElements["table-actions"]
        XCTAssertTrue(table.exists && rack.exists)
        let tableFrame = table.frame
        let rackFrame = rack.frame

        let pass = app.buttons["过"]
        let discard = app.buttons["discard-action"]
        let canAct = NSPredicate { _, _ in (pass.exists && pass.isEnabled) || (discard.exists && discard.isEnabled) }
        for _ in 0..<4 {
            wait(for: [expectation(for: canAct, evaluatedWith: app)], timeout: 15)
            if pass.exists && pass.isEnabled { pass.tap() } else { break }
        }
        XCTAssertTrue(discard.exists && discard.isEnabled)
        XCTAssertTrue(table.frame.contains(actions.frame))
        discard.tap()
        let confirmGold = app.alerts.buttons["confirm-gold-discard"]
        if confirmGold.waitForExistence(timeout: 1) { confirmGold.tap() }
        table.swipeUp()
        XCTAssertFalse(app.scrollViews["table-scroll"].exists)
        XCTAssertEqual(table.frame, tableFrame)
        XCTAssertEqual(rack.frame, rackFrame)
        if actions.exists { XCTAssertTrue(table.frame.contains(actions.frame)) }
        capture("live-table-after-discard")

        arrange.tap()
        let tile = handTiles.element(boundBy: 2)
        let tileID = tile.identifier
        tile.tap()
        XCTAssertTrue(app.buttons[tileID].isSelected)
        capture("table-portrait")

        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = expectation(for: NSPredicate { _, _ in app.frame.width > app.frame.height },
                                    evaluatedWith: app)
        wait(for: [landscape], timeout: 8)
        XCTAssertTrue(gold.isHittable)
        XCTAssertTrue(app.buttons[tileID].isHittable)
        XCTAssertTrue(app.buttons[tileID].isSelected)
        capture("table-landscape")

        arrange.tap()
        gold.tap()
        XCTAssertTrue(app.staticTexts["rule-lesson-title"].waitForExistence(timeout: 5))
        capture("gold-guide-landscape")
    }

    private func replaceNickname(in field: XCUIElement, with name: String) throws {
        let current = try XCTUnwrap(field.value as? String)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let deletions = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count)
        field.typeText(deletions + name)
    }

    private func assertClassicPreview(_ card: XCUIElement, hasWindLabel wind: String,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let description = card.value as? String ?? ""
        let words = description.components(separatedBy: CharacterSet.alphanumerics.inverted)
        XCTAssertTrue(words.contains("8") && words.contains(wind), description, file: file, line: line)
    }

    private func reveal(_ element: XCUIElement, in scroll: XCUIElement, above footer: XCUIElement) {
        let pane = scroll.frame
        let top = pane.minY + 12
        let bottom = min(pane.maxY, footer.frame.minY) - 12
        XCTAssertGreaterThan(bottom, top)
        let middle = (top + bottom) / 2
        let origin = scroll.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<16 {
            let frame = element.exists ? element.frame : .zero
            let centerY = frame.isEmpty ? bottom + (bottom - top) : frame.midY
            // XCTest can fail the test when checking hittability of an off-pane Duo element.
            if !frame.isEmpty && centerY >= top && centerY <= bottom && element.isHittable { return }
            let span = min((bottom - top) * 0.62, max(50, abs(centerY - middle)))
            let distance = centerY > middle ? -span : span
            let start = origin.withOffset(CGVector(dx: pane.width / 2, dy: middle - pane.minY - distance / 2))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("Could not center \(element.identifier) in the chooser above the footer.")
    }

    private func reveal(_ element: XCUIElement, in container: XCUIElement) {
        for _ in 0..<7 {
            if element.exists && element.isHittable { return }
            let scroll = container.scrollViews["purchase-scroll"]
            if scroll.exists { scroll.swipeUp() } else { container.swipeUp() }
        }
        XCTFail("Could not scroll \(element.identifier) into view.")
    }
    private func skipOpening(_ app: XCUIApplication) {
        let skip = app.buttons["skip-opening"]
        if skip.waitForExistence(timeout: 3) { skip.tap() }
        XCTAssertTrue(app.buttons["BackButton"].waitForExistence(timeout: 8))
    }

    private func startSetup(_ app: XCUIApplication) {
        let start = app.buttons["start-solo-setup"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCTestCase {
    // System delivery must target this build when the release app is also installed.
    func roomInvitationURL() throws -> URL {
        let bundleID = try XCTUnwrap(Bundle(for: type(of: self)).bundleIdentifier)
        let scheme = bundleID.replacingOccurrences(of: "media.jenny.FuzhouMahjong.PurchaseFlowTests", with: "fuzhou-mahjong")
        return try XCTUnwrap(URL(string: "\(scheme)://join/\(UUID().uuidString)"))
    }

    func configureStore() throws -> SKTestSession {
        let file = try XCTUnwrap(Bundle(for: type(of: self)).url(forResource: "FuzhouMahjong", withExtension: "storekit"))
        let store = try SKTestSession(contentsOf: file)
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        return store
    }
}

extension XCUIApplication {
    func launchForTesting(preservingDefaultRuleset: Bool = false, resumeHost: Bool = false) {
        launchEnvironment["MAHJONG_UI_TEST_HOST"] = resumeHost ? "resume" : "fresh"
        if !launchArguments.contains("-app.language") {
            launchArguments += ["-app.language", "device"]
        }
        if !launchArguments.contains("-table.preferredRuleset") {
            launchArguments += ["-table.preferredRuleset", "pureSuit"]
        }
        if !preservingDefaultRuleset, !launchArguments.contains("-table.defaultRuleset") {
            launchArguments += ["-table.defaultRuleset", ""]
        }
        launch()
    }
}
