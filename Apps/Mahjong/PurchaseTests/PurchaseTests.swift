@testable import FuzhouAccess
import FuzhouCore
import StoreKit
import Security
import StoreKitTest
import XCTest
@testable import FuzhouMahjong

@MainActor
final class SoloSaveMigrationTests: XCTestCase {
    func testResumingAnOlderTableKeepsItsArchiveAndStartingNewUsesCurrentRules() throws {
        let suite = "DealerRestoreTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = GameAccess(defaults: defaults, keychainService: nil)
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(FuzhouMatch())) as? [String: Any])
        saved.removeValue(forKey: "resetsStreakOnPassingDraw")
        saved["dealer"] = Seat.south.id
        saved["dealerTurns"] = 1
        saved["roundNumber"] = 4
        saved["continuation"] = 3
        saved["scores"] = [22, -12, -10, 0]
        let data = try JSONSerialization.data(withJSONObject: saved)
        let key = SoloSaveSlot.first.rawValue
        XCTAssertTrue(access.beginSoloHand(key: key, match: data))
        let remaining = access.remainingSoloHands

        let solo = SoloMatch(access: access)
        let resumed = try XCTUnwrap(solo.table)
        XCTAssertNil(resumed.resetsStreakOnPassingDraw)
        XCTAssertEqual(resumed.continuation, 3)
        XCTAssertEqual(resumed.players.map(\.score), [22, -12, -10, 0])
        XCTAssertEqual(access.soloSave(key: key)?.match, data)
        XCTAssertEqual(access.remainingSoloHands, remaining)

        XCTAssertTrue(solo.startNew())
        let fresh = try XCTUnwrap(SoloMatch(access: access).table)
        XCTAssertEqual(fresh.resetsStreakOnPassingDraw, true)
        XCTAssertEqual(fresh.continuation, 0)
        XCTAssertEqual(fresh.players.map(\.score), [0, 0, 0, 0])
    }

    func testCancelledComputerTurnDoesNotAdvanceOrOverwriteTheSave() async throws {
        let suite = "SoloComputerTurnTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = GameAccess(defaults: defaults, keychainService: nil)
        let player = FuzhouMatch.player
        var match = FuzhouMatch()
        for _ in 0..<4 where !match.hasComputerMove(excluding: [player]) {
            let move = try XCTUnwrap(match.legalMoves(for: player).first { $0 != .win })
            XCTAssertTrue(match.apply(move, by: player))
        }
        _ = match.settleRestoredDiscard()
        let (seat, move) = try XCTUnwrap(match.nextComputerMove(excluding: [player]))
        let key = SoloSaveSlot.first.rawValue
        let saved = try JSONEncoder().encode(match)
        XCTAssertTrue(access.beginSoloHand(key: key, match: saved))
        let solo = SoloMatch(access: access)
        let revision = solo.revision

        let cancelled = Task { await solo.advanceComputer() }
        cancelled.cancel()
        await cancelled.value
        XCTAssertEqual(solo.revision, revision)
        XCTAssertEqual(access.soloSave(key: key)?.match, saved)

        await solo.advanceComputer()
        XCTAssertTrue(match.apply(move, by: seat))
        XCTAssertEqual(solo.revision, revision + 1)
        XCTAssertEqual(solo.table, match.table(for: player))
        let updatedSave = try XCTUnwrap(access.soloSave(key: key)?.match)
        XCTAssertEqual(try JSONDecoder().decode(FuzhouMatch.self, from: updatedSave), match)
    }

    func testLegacyAndCurrentSoloTablesWaitForAChoiceWithoutUsingAFreeHand() throws {
        let encoder = JSONEncoder()
        let legacy = FuzhouMatch(ruleset: .legacy)
        let legacySave = try encoder.encode(legacy)
        let current = FuzhouMatch(houseRules: .init(name: "Family", goldIndicators: .includeDragons))
        let currentSave = try encoder.encode(current)

        for legacyInFirstSlot in [true, false] {
            let suite = "SoloSaveMigrationTests." + UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }

            let oldKey = legacyInFirstSlot ? "solo-match.v2" : "solo-match.second.v1"
            let currentKey = legacyInFirstSlot ? "solo-match.second.v1" : "solo-match.v2"
            let legacyOrder = legacy.table(for: .south).hand.reversed().map(\.id)
            defaults.set(legacySave, forKey: oldKey)
            defaults.set(legacyOrder, forKey: oldKey + ".rack-order")
            let access = GameAccess(defaults: defaults, keychainService: nil)
            XCTAssertTrue(access.beginSoloHand(key: currentKey, match: currentSave))
            let savedOrder = current.table(for: .south).hand.reversed().map(\.id)
            access.saveSolo(key: currentKey, match: currentSave, rackOrder: savedOrder)
            let savedLegacy = try XCTUnwrap(access.soloSave(key: oldKey))
            let savedCurrent = try XCTUnwrap(access.soloSave(key: currentKey))

            let resumed = SoloMatch(access: access)
            XCTAssertNil(resumed.table)
            XCTAssertEqual(Set(resumed.savedTableChoices.map { $0.table.ruleset }), [.legacy, current.ruleset])
            XCTAssertEqual(access.soloSave(key: currentKey), savedCurrent)
            XCTAssertEqual(access.soloSave(key: oldKey), savedLegacy)
            XCTAssertEqual(access.remainingSoloHands, 1)

            let legacySlot: SoloSaveSlot = legacyInFirstSlot ? .first : .second
            XCTAssertTrue(resumed.keepSavedTable(legacySlot))
            XCTAssertEqual(resumed.table, legacy.table(for: .south))
            XCTAssertEqual(resumed.rackOrder, legacyOrder)
            XCTAssertEqual(access.remainingSoloHands, 1)

            let reopened = GameAccess(defaults: defaults, keychainService: nil)
            XCTAssertNil(reopened.soloSave(key: SoloSaveSlot.second.rawValue))
            XCTAssertEqual(reopened.soloSave(key: SoloSaveSlot.first.rawValue), savedLegacy)
            XCTAssertEqual(SoloMatch(access: reopened).table, legacy.table(for: .south))
        }
    }

    func testTwoCurrentSavesWaitForAChoiceAndKeepTheExactChosenSave() throws {
        let encoder = JSONEncoder()
        let first = FuzhouMatch(ruleset: .oldThree)
        let second = FuzhouMatch(houseRules: .init(name: "Family", goldIndicators: .includeDragons))
        for slotToKeep in SoloSaveSlot.allCases {
            let suite = "SoloSaveMigrationTests." + UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let access = GameAccess(defaults: defaults, keychainService: nil)
            for (slot, match) in [(SoloSaveSlot.first, first), (.second, second)] {
                let data = try encoder.encode(match)
                let key = slot.rawValue
                defaults.set(data, forKey: key)
                XCTAssertTrue(access.beginSoloHand(key: key, match: data))
                access.saveSolo(key: key, match: data, rackOrder: match.table(for: .south).hand.reversed().map(\.id))
            }
            let original = access.archive.saves
            let pending = SoloMatch(access: access)
            XCTAssertNil(pending.table)
            XCTAssertEqual(pending.savedTableChoices.map(\.slot), SoloSaveSlot.allCases)
            XCTAssertFalse(pending.startNew())
            XCTAssertEqual(access.archive.saves, original)

            let reopened = GameAccess(defaults: defaults, keychainService: nil)
            let choosing = SoloMatch(access: reopened)
            XCTAssertEqual(choosing.savedTableChoices.count, 2)
            XCTAssertTrue(choosing.keepSavedTable(slotToKeep))
            XCTAssertTrue(choosing.savedTableChoices.isEmpty)
            XCTAssertEqual(choosing.table, (slotToKeep == .first ? first : second).table(for: .south))
            XCTAssertEqual(reopened.remainingSoloHands, 0)

            let final = GameAccess(defaults: defaults, keychainService: nil)
            XCTAssertEqual(final.soloSave(key: SoloSaveSlot.first.rawValue), original[slotToKeep.rawValue])
            XCTAssertNil(final.soloSave(key: SoloSaveSlot.second.rawValue))
            XCTAssertNil(defaults.data(forKey: SoloSaveSlot.second.rawValue))
        }
    }
}

@MainActor
final class CustomRulesPersistenceTests: XCTestCase {
    func testFivePresetLimitAllowsEditsAndFreesASlotOnDelete() throws {
        let suite = "CustomRulesPersistenceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let library = RulesetLibrary(defaults: defaults)
        for index in 1...5 { XCTAssertTrue(library.save(FuzhouHouseRules(name: "Preset \(index)"))) }
        let loaded = RulesetLibrary(defaults: defaults)
        let extra = FuzhouHouseRules(name: "Preset 6")
        XCTAssertFalse(loaded.canAddPreset)
        XCTAssertFalse(loaded.save(extra))
        XCTAssertEqual(loaded.presets.count, 5)

        var edited = try XCTUnwrap(loaded.presets.first)
        edited.name = "Renamed"
        XCTAssertTrue(loaded.save(edited))
        XCTAssertEqual(loaded.presets.first, edited)
        XCTAssertTrue(loaded.delete(edited.id))
        XCTAssertTrue(loaded.canAddPreset)
        XCTAssertTrue(loaded.save(extra))
        XCTAssertEqual(RulesetLibrary(defaults: defaults).presets.count, 5)
    }

    func testExistingLibraryAboveTheLimitKeepsItsPresets() throws {
        let suite = "CustomRulesPersistenceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let existing = (1...6).map { FuzhouHouseRules(name: "Existing \($0)") }
        defaults.set(try JSONEncoder().encode(existing), forKey: "table.custom-rulesets.v1")
        let library = RulesetLibrary(defaults: defaults)
        XCTAssertEqual(library.presets, existing)
        XCTAssertFalse(library.canAddPreset)
        var edited = try XCTUnwrap(library.presets.last)
        edited.name = "Edited"
        XCTAssertTrue(library.save(edited))
        XCTAssertEqual(library.presets.count, 6)
    }

    func testSavedRulesCanBeEditedAndDeletedIndependently() throws {
        let suite = "CustomRulesPersistenceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let library = RulesetLibrary(defaults: defaults)
        var family = FuzhouHouseRules(name: " Family ", keepDealerOnDraw: true, goldIndicators: .includeWinds)
        let friends = FuzhouHouseRules(name: "Friends", flush: .faceValue, stackBonuses: true)
        XCTAssertTrue(library.save(family))
        XCTAssertTrue(library.save(friends))
        XCTAssertFalse(library.save(FuzhouHouseRules(name: "family")))

        let loaded = RulesetLibrary(defaults: defaults)
        XCTAssertEqual(loaded.presets.map(\.name), ["Family", "Friends"])
        family.name = "Family revised"
        XCTAssertTrue(loaded.save(family))
        XCTAssertEqual(loaded.preset(for: family.id.uuidString), family)
        XCTAssertTrue(loaded.delete(family.id))
        XCTAssertEqual(RulesetLibrary(defaults: defaults).presets, [friends])
    }
}

@MainActor
final class PurchaseTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!
    private var suite: String!
    private var date = Date()
    override func setUp() async throws {
        continueAfterFailure = true
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "FuzhouMahjong", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        suite = "FuzhouPurchaseTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        date = Date()
    }
    override func tearDown() async throws {
        session.clearTransactions()
        defaults.removePersistentDomain(forName: suite)
        session = nil
    }
    private func manager() -> GameAccess {
        GameAccess(defaults: defaults, keychainService: nil, now: { self.date })
    }
    private func eventually(file: StaticString = #filePath, line: UInt = #line, _ condition: () async -> Bool) async throws {
        for _ in 0..<100 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        let satisfied = await condition()
        XCTAssertTrue(satisfied, file: file, line: line)
    }
    // StoreKitTest can finish a purchase before currentEntitlements includes it on Mac.
    // Synchronize the fixture, then exercise the real restore or relaunch exactly once.
    private func waitForEntitlement(_ productID: String, id: UInt64,
                                    file: StaticString = #filePath, line: UInt = #line) async throws {
        try await eventually(file: file, line: line) {
            for await result in StoreKit.Transaction.currentEntitlements {
                if case .verified(let transaction) = result,
                   transaction.productID == productID, transaction.id == id, transaction.revocationDate == nil {
                    return true
                }
            }
            return false
        }
    }

    func testCatalogHasAFreeTrialAndFourNinetyNineLifetimeUnlock() async throws {
        let access = manager()
        await access.loadProducts()
        XCTAssertEqual(try XCTUnwrap(access.trialProduct).price, 0)
        XCTAssertEqual(try XCTUnwrap(access.lifetimeProduct).price, Decimal(string: "4.99"))
        XCTAssertFalse(access.authorizeHosting())
    }
    func testRetryClearsTheCatalogErrorAndLoadsBothProducts() async throws {
        let access = manager()
        try await session.setSimulatedError(.generic(.unknown), forAPI: .loadProducts)
        await access.loadProducts()
        XCTAssertNotNil(access.catalogMessage)
        XCTAssertNil(access.message)
        XCTAssertNil(access.lifetimeProduct)

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await access.loadProducts()
        XCTAssertNotNil(access.trialProduct)
        XCTAssertNotNil(access.lifetimeProduct)
        XCTAssertNil(access.catalogMessage)
    }
    func testRestoredTrialUsesCurrentTransactionDespiteExpiredLegacyTrialOnDevice() async throws {
        // Old releases recorded a device-wide date, without the purchasing account or transaction ID.
        let legacy: [String: Any] = ["saves": [:], "usageDay": "", "used": 0,
                                    "firstTrialStart": date.addingTimeInterval(-30 * 86_400).timeIntervalSinceReferenceDate]
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: GameAccess.archiveKey)
        let current = try await session.buyProduct(identifier: GameAccess.trialID)
        date = current.originalPurchaseDate.addingTimeInterval(60)
        let service = "FuzhouPurchaseTests.TrialMigration." + UUID().uuidString
        defer { SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary) }
        let access = GameAccess(defaults: defaults, keychainService: service, now: { self.date })
        XCTAssertTrue(access.hasUsedTrial)
        try await waitForEntitlement(current.productID, id: current.id)
        await access.restore()
        XCTAssertEqual(access.message, .trialRestored)
        XCTAssertEqual(access.license.trialStart, current.originalPurchaseDate)
        XCTAssertTrue(access.authorizeHosting())
        let offline = GameAccess(defaults: defaults, keychainService: service, now: { self.date })
        XCTAssertEqual(offline.license.trialStart, current.originalPurchaseDate)
        XCTAssertTrue(offline.authorizeHosting())
        session.clearTransactions()
        await access.refreshEntitlements()
        XCTAssertFalse(access.hasUsedTrial, "An account with no trial history can start its own trial.")
        XCTAssertFalse(access.authorizeHosting())
    }

    func testUnverifiedTrialHistoryPreservesKnownDatesAndBlocksAnUnconfirmedOffer() async throws {
        let transaction = try await session.buyProduct(identifier: GameAccess.trialID)
        let unverified: VerificationResult<StoreKit.Transaction> = .unverified(transaction, .invalidSignature)
        let access = manager()
        try await eventually {
            await access.refreshEntitlements()
            return access.trialEligibility == .used && access.archive.firstTrialStart == transaction.originalPurchaseDate
        }
        let knownStart = try XCTUnwrap(access.archive.firstTrialStart)

        // No verified current entitlement, and StoreKit cannot verify the latest trial.
        access.applyEntitlements(LicenseState(), trialHistory: unverified)
        XCTAssertEqual(access.archive.firstTrialStart, knownStart)
        XCTAssertEqual(manager().archive.firstTrialStart, knownStart)
        XCTAssertEqual(access.trialEligibility, .unverified)
        XCTAssertFalse(access.authorizeHosting())

        session.clearTransactions()
        try await eventually {
            await access.refreshEntitlements()
            return access.trialEligibility == .eligible
        }
        XCTAssertFalse(access.hasUsedTrial)

        let clean = manager()
        clean.applyEntitlements(LicenseState(), trialHistory: unverified)
        XCTAssertNil(clean.archive.firstTrialStart)
        XCTAssertEqual(clean.trialEligibility, .unverified)
        XCTAssertFalse(clean.authorizeHosting())
        try await session.setSimulatedError(.purchase(.purchaseNotAllowed), forAPI: .purchase)
        await clean.purchase(GameAccess.trialID)
        XCTAssertEqual(clean.message, .trialHistoryUnverified)
        XCTAssertTrue(session.allTransactions().isEmpty)
        await clean.refreshEntitlements()
        XCTAssertEqual(clean.trialEligibility, .eligible)
        XCTAssertNil(clean.message)

        await clean.complete(.success(unverified), productID: GameAccess.trialID)
        XCTAssertEqual(clean.trialEligibility, .unverified)
        XCTAssertEqual(clean.message, .trialHistoryUnverified)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        let purchase = try await session.buyProduct(identifier: GameAccess.trialID)
        try await eventually {
            guard let latest = await StoreKit.Transaction.latest(for: GameAccess.trialID),
                  case .verified(let recorded) = latest, recorded.id == purchase.id else { return false }
            await clean.complete(.success(latest), productID: GameAccess.trialID)
            return true
        }
        XCTAssertEqual(clean.trialEligibility, .used)
        XCTAssertEqual(clean.message, .updated)
    }

    func testUnverifiedTrialAfterReinstallRetainsHistoryFromTheVerifiedKeychainCache() async throws {
        let service = "FuzhouPurchaseTests.Reinstall." + UUID().uuidString
        defer { SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary) }
        let transaction = try await session.buyProduct(identifier: GameAccess.trialID)
        let original = GameAccess(defaults: defaults, keychainService: service)
        try await eventually {
            await original.refreshEntitlements()
            return original.license.trialStart == transaction.originalPurchaseDate
        }

        defaults.removeObject(forKey: GameAccess.archiveKey)
        XCTAssertNil(defaults.data(forKey: GameAccess.archiveKey))
        let reinstalled = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertEqual(reinstalled.license.trialStart, transaction.originalPurchaseDate)
        reinstalled.applyEntitlements(LicenseState(), trialHistory: .unverified(transaction, .invalidSignature))
        XCTAssertFalse(reinstalled.authorizeHosting())
        XCTAssertEqual(reinstalled.trialEligibility, .unverified)
        let offline = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertEqual(offline.archive.firstTrialStart, transaction.originalPurchaseDate)
        XCTAssertFalse(offline.authorizeHosting())

        defaults.removeObject(forKey: GameAccess.archiveKey)
        let secondReinstall = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertEqual(secondReinstall.archive.firstTrialStart, transaction.originalPurchaseDate)
        var restoredHistory = secondReinstall.archive
        restoredHistory.selectTrial((transaction.originalID, transaction.originalPurchaseDate.addingTimeInterval(86_400)))
        XCTAssertEqual(restoredHistory.firstTrialStart, transaction.originalPurchaseDate)
        XCTAssertTrue(secondReinstall.hasUsedTrial)
        XCTAssertNil(secondReinstall.license.trialStart)
        XCTAssertFalse(secondReinstall.authorizeHosting())
        secondReinstall.applyEntitlements(LicenseState(), trialHistory: .unverified(transaction, .invalidSignature))
        XCTAssertEqual(secondReinstall.trialEligibility, .unverified)
        XCTAssertEqual(secondReinstall.archive.firstTrialStart, transaction.originalPurchaseDate)
        XCTAssertNil(secondReinstall.license.trialStart)

        session.clearTransactions()
        await secondReinstall.refreshEntitlements()
        XCTAssertEqual(secondReinstall.trialEligibility, .eligible)
        defaults.removeObject(forKey: GameAccess.archiveKey)
        let cleanAccount = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertFalse(cleanAccount.hasUsedTrial)
        XCTAssertFalse(cleanAccount.authorizeHosting())
    }

    func testLegacyKeychainTrialMigratesWithoutBindingItsDateToAnotherAccount() async throws {
        let service = "FuzhouPurchaseTests.LegacyCache." + UUID().uuidString
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecAttrService as String: service, kSecAttrAccount as String: "verified-license"]
        defer { SecItemDelete(key as CFDictionary) }
        let current = try await session.buyProduct(identifier: GameAccess.trialID)
        let legacyStart = current.originalPurchaseDate.addingTimeInterval(-30 * 86_400)
        var item = key
        item[kSecValueData as String] = try JSONSerialization.data(withJSONObject: [
            "lifetime": false, "trialStart": legacyStart.timeIntervalSinceReferenceDate
        ])
        XCTAssertEqual(SecItemAdd(item as CFDictionary, nil), errSecSuccess)

        let upgraded = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertEqual(upgraded.license.trialStart, legacyStart)
        upgraded.applyEntitlements(LicenseState(), trialHistory: .unverified(current, .invalidSignature))
        defaults.removeObject(forKey: GameAccess.archiveKey)
        let reinstalled = GameAccess(defaults: defaults, keychainService: service)
        XCTAssertEqual(reinstalled.archive.firstTrialStart, legacyStart)
        XCTAssertNil(reinstalled.license.trialStart)
        XCTAssertFalse(reinstalled.authorizeHosting())
        try await waitForEntitlement(current.productID, id: current.id)
        await reinstalled.refreshEntitlements()
        XCTAssertEqual(reinstalled.license.trialStart, current.originalPurchaseDate)
        XCTAssertEqual(reinstalled.archive.firstTrialStart, current.originalPurchaseDate)
    }

    func testActualTrialPurchaseRestoreAndExpiryDoNotRestartTheClock() async throws {
        let access = manager()
        await access.start()
        await access.purchase(GameAccess.trialID)
        let transaction = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == GameAccess.trialID })
        let start = try XCTUnwrap(access.license.trialStart)
        date = start.addingTimeInterval(1)
        access.refreshClock()
        XCTAssertTrue(access.authorizeHosting())
        try await waitForEntitlement(GameAccess.trialID, id: UInt64(transaction.identifier))
        let reopened = manager()
        await reopened.start()
        XCTAssertEqual(reopened.license.trialStart, start)
        date = start.addingTimeInterval(14 * 86_400)
        reopened.refreshClock()
        XCTAssertFalse(reopened.authorizeHosting())
        XCTAssertTrue(reopened.hasUsedTrial)
        await reopened.purchase(GameAccess.trialID)
        XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == GameAccess.trialID }.count, 1)
        XCTAssertEqual(session.allTransactions().first?.identifier, transaction.identifier)
        XCTAssertTrue(reopened.beginSoloHand(key: "one", match: Data()))
        XCTAssertTrue(reopened.beginSoloHand(key: "two", match: Data()))
        XCTAssertFalse(reopened.beginSoloHand(key: "three", match: Data()))
    }
    func testLifetimeUnlocksSoloAndHostingAndRefundRevokesFutureAccess() async throws {
        let access = manager()
        await access.start()
        await access.purchase(GameAccess.lifetimeID)
        let purchase = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == GameAccess.lifetimeID })
        XCTAssertEqual(access.tier, .lifetime)
        for i in 0..<4 { XCTAssertTrue(access.beginSoloHand(key: "\(i)", match: Data())) }
        XCTAssertTrue(access.authorizeHosting())
        try await waitForEntitlement(GameAccess.lifetimeID, id: UInt64(purchase.identifier))
        let restored = manager()
        await restored.start()
        XCTAssertEqual(restored.tier, .lifetime)
        await restored.restore()
        XCTAssertEqual(restored.tier, .lifetime)
        try session.refundTransaction(identifier: purchase.identifier)
        try await eventually { access.tier == .free }
        XCTAssertFalse(access.authorizeHosting())
    }
    func testCancelledPendingUnverifiedAndFailedPurchasesDoNotUnlock() async throws {
        let access = manager()
        await access.complete(.userCancelled)
        XCTAssertNil(access.message)
        await access.complete(.pending, productID: GameAccess.lifetimeID)
        XCTAssertEqual(access.tier, .free)
        XCTAssertTrue(access.pending.contains(GameAccess.lifetimeID))
        // Use the trial to create a signed fixture so StoreKit has no existing lifetime purchase to return.
        let transaction = try await session.buyProduct(identifier: GameAccess.trialID)
        await access.complete(.success(.unverified(transaction, .invalidSignature)))
        XCTAssertEqual(access.tier, .free)
        session.clearTransactions()
        // Start listening only after removing the signed fixture used for the unverified result.
        await access.start()
        try await session.setSimulatedError(.purchase(.purchaseNotAllowed), forAPI: .purchase)
        await access.purchase(GameAccess.lifetimeID)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        XCTAssertEqual(access.tier, .free)
        XCTAssertNotNil(access.message)
    }
    func testAskToBuyDeclineDoesNotGrantLifetimeAndApprovalDeliversIt() async throws {
        let access = manager()
        await access.start()
        // StoreKit sends no transaction when a guardian declines a pending purchase.
        await access.complete(.pending, productID: GameAccess.lifetimeID)
        XCTAssertEqual(access.message, .pendingApproval)
        XCTAssertEqual(access.tier, .free)
        await access.refreshEntitlements()
        XCTAssertEqual(access.tier, .free)
        session.askToBuyEnabled = true
        await access.purchase(GameAccess.lifetimeID)
        XCTAssertEqual(access.tier, .free)
        let request = try XCTUnwrap(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try session.approveAskToBuyTransaction(identifier: request.identifier)
        try await eventually { access.tier == .lifetime }
        XCTAssertFalse(access.pending.contains(GameAccess.lifetimeID))
    }
    func testCancelledAndFailedRetriesKeepTheOriginalRequestUntilApproval() async throws {
        let access = manager()
        await access.start()
        let id = GameAccess.lifetimeID
        // Seed a pending result without a transaction so StoreKit can return each simulated retry error.
        await access.complete(.pending, productID: id)
        XCTAssertTrue(access.pending.contains(id))

        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertTrue(access.pending.contains(id), "Cancelling a retry leaves the original request pending.")
        XCTAssertEqual(access.message, .approvalStatusUnknown)
        await access.complete(.userCancelled, productID: GameAccess.trialID)
        XCTAssertNil(access.message, "The other product's approval history should not appear for a cancelled trial.")
        await access.complete(.userCancelled, productID: id)
        XCTAssertEqual(access.message, .approvalStatusUnknown)

        try await session.setSimulatedError(.purchase(.purchaseNotAllowed), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertTrue(access.pending.contains(id), "A failed retry cannot resolve the original request.")
        XCTAssertEqual(access.message, .purchaseNotAllowed)
        XCTAssertEqual(access.tier, .free)

        try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertEqual(access.message, .purchaseIncomplete, "A failed retry must not promise that a guardian is still reviewing it.")
        XCTAssertTrue(access.pending.contains(id))

        try await session.setSimulatedError(.purchase(.productUnavailable), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertEqual(access.catalogMessage, .productUnavailable)
        XCTAssertNil(access.message, "The product availability error is the current retry outcome.")
        XCTAssertTrue(access.pending.contains(id))

        try await session.setSimulatedError(.generic(.notAvailableInStorefront), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertEqual(access.catalogMessage, .storefrontUnavailable)
        XCTAssertNil(access.message, "A storefront error should not also claim the retry is awaiting approval.")
        XCTAssertTrue(access.pending.contains(id))

        try await session.setSimulatedError(nil, forAPI: .purchase)
        session.askToBuyEnabled = true
        await access.purchase(id)
        let original = try XCTUnwrap(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
        await access.purchase(id)
        XCTAssertTrue(access.pending.contains(id), "Retrying while StoreKit still has an outstanding request keeps it pending.")
        try session.approveAskToBuyTransaction(identifier: original.identifier)
        try await eventually { access.tier == .lifetime }
        XCTAssertFalse(access.pending.contains(id))
        XCTAssertEqual(access.message, .updated)

        // A retry can return after the original request's approval arrived on the listener.
        await access.complete(.userCancelled, productID: id)
        XCTAssertEqual(access.message, .updated)
        await access.complete(.pending, productID: id)
        XCTAssertFalse(access.pending.contains(id))
        XCTAssertEqual(access.message, .updated)
    }
    func testCachedVerifiedLicenseCanAuthorizeBeforeAnyNetworkRequest() async throws {
        let service = "FuzhouPurchasesTests.Cache." + UUID().uuidString
        defer { SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary) }
        let access = GameAccess(defaults: defaults, keychainService: service)
        await access.start()
        await access.purchase(GameAccess.lifetimeID)
        XCTAssertEqual(access.tier, .lifetime)
        let offlineRelaunch = GameAccess(defaults: defaults, keychainService: service)
        // No StoreKit start, product request, restore or server call has occurred on this instance.
        XCTAssertEqual(offlineRelaunch.tier, .lifetime)
        XCTAssertTrue(offlineRelaunch.authorizeHosting())
        XCTAssertTrue(offlineRelaunch.beginSoloHand(key: "offline", match: Data()))
        session.clearTransactions()
        await offlineRelaunch.refreshEntitlements()
        XCTAssertEqual(offlineRelaunch.tier, .free)
    }
    func testSoloResumeDoesNotSpendQuotaAndBlockedRestartPreservesTheSavedGame() throws {
        let access = manager()
        let solo = SoloMatch(access: access)
        XCTAssertTrue(solo.startIfNeeded())
        XCTAssertEqual(access.remainingSoloHands, 1)
        XCTAssertTrue(solo.startIfNeeded())
        let reopened = SoloMatch(access: access)
        XCTAssertEqual(solo.table, reopened.table)
        XCTAssertEqual(access.remainingSoloHands, 1)
        XCTAssertTrue(reopened.startNew(ruleset: .oldThree))
        let saved = reopened.table
        XCTAssertEqual(saved?.ruleset, .oldThree)
        XCTAssertFalse(reopened.startNew(ruleset: .pureSuit))
        XCTAssertEqual(reopened.table, saved)
        XCTAssertEqual(access.remainingSoloHands, 0)
    }
    func testTrialExpiryAllowsCurrentHandToFinishButBlocksNextHandAfterFreeAllowance() async throws {
        let access = manager()
        await access.start()
        await access.purchase(GameAccess.trialID)
        let start = try XCTUnwrap(access.license.trialStart)
        let solo = SoloMatch(access: access)
        XCTAssertTrue(solo.startNew())
        solo.finishOpening(1)
        date = start.addingTimeInterval(14 * 86_400 + 1)
        access.refreshClock()
        _ = access.beginSoloHand(key: "other-one", match: Data())
        _ = access.beginSoloHand(key: "other-two", match: Data())
        for _ in 0..<400 where solo.table?.result == nil {
            guard let table = solo.table else { XCTFail(); return }
            if let move = table.moves.first {
                let selected = table.moves.first { if case .discard = $0 { true } else { false } } ?? move
                XCTAssertTrue(solo.submit(selected))
            } else { await solo.advanceComputer() }
        }
        XCTAssertNotNil(solo.table?.result)
        let result = solo.table
        solo.nextHand()
        XCTAssertEqual(solo.table, result)
    }
}
