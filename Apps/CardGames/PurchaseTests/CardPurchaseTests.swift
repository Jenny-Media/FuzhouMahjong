import BigTwoCore
import PlayTogetherAccess
import PlayTogetherKit
import Security
import StoreKit
import StoreKitTest
import XCTest
@testable import CardGames

@MainActor
final class CardPurchaseTests: XCTestCase {
    private let suite = "CardPurchaseTests." + UUID().uuidString
    private var session: SKTestSession!
    private var defaults: UserDefaults!
    private var now = Date()

    override func setUp() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "CardGames", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        session?.clearTransactions()
        session?.resetToDefaultState()
        defaults?.removePersistentDomain(forName: suite)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: suite,
                       kSecAttrAccount as String: "verified-license"] as CFDictionary)
        session = nil
    }

    private func open() -> CardAccess {
        CardAccess(defaults: defaults, keychainService: suite, now: { self.now })
    }

    func testCatalogFailureAndRetryUseOnlyCardGamesProducts() async throws {
        let access = open()
        try await session.setSimulatedError(.generic(.unknown), forAPI: .loadProducts)
        await access.loadProducts()
        XCTAssertNotNil(access.catalogMessage)
        XCTAssertNil(access.lifetimeProduct)
        XCTAssertFalse(access.authorizeHosting())
        XCTAssertTrue(access.canJoin)

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await access.loadProducts()
        XCTAssertNil(access.catalogMessage)
        let trial = try XCTUnwrap(access.trialProduct)
        let lifetime = try XCTUnwrap(access.lifetimeProduct)
        XCTAssertEqual(trial.id, "media.jenny.CardGames.trial14")
        XCTAssertEqual(lifetime.id, "media.jenny.CardGames.lifetime")
        XCTAssertEqual(trial.type, .nonConsumable)
        XCTAssertEqual(lifetime.type, .nonConsumable)
        XCTAssertEqual(trial.price, 0)
        XCTAssertGreaterThan(lifetime.price, 0)
        XCTAssertFalse(lifetime.displayPrice.isEmpty)
        await access.purchase("media.jenny.BoardGames.lifetime")
        await access.purchase("media.jenny.FuzhouMahjong.trial14")
        XCTAssertEqual(access.tier, .free)
        XCTAssertTrue(session.allTransactions().isEmpty)
    }

    func testFreeGuestWithNoPracticeLeftCanJoinAndReconnectToPaidHost() async throws {
        let guestSuite = suite + ".guest"
        let guestDefaults = try XCTUnwrap(UserDefaults(suiteName: guestSuite))
        defer { guestDefaults.removePersistentDomain(forName: guestSuite) }
        let guest = CardAccess(defaults: guestDefaults, keychainService: nil, now: { self.now })
        XCTAssertEqual(guest.remainingPractice, 2)
        XCTAssertTrue(guest.beginPractice(key: "big-two", save: Data([1])))
        XCTAssertTrue(guest.beginPractice(key: "big-two", save: Data([2])))
        XCTAssertFalse(guest.beginPractice(key: "big-two", save: Data([3])))
        XCTAssertFalse(guest.authorizeHosting())
        XCTAssertTrue(guest.canJoin)

        let host = open()
        XCTAssertFalse(host.authorizeHosting())
        let lifetime = try await session.buyProduct(identifier: CardAccess.lifetimeID)
        await host.restore()
        XCTAssertEqual(host.message, .lifetimeRestored)
        XCTAssertTrue(host.authorizeHosting())
        await lifetime.finish()

        // Exercise seat recovery in process with a separate guest allowance.
        var room = try CardMatch.room(host: "A", humanCount: 2, computerName: "CPU")
        let token = UUID()
        let connection = UUID()
        let seat = try room.join(name: "B", token: token, connection: connection)
        try room.start()
        let position = try XCTUnwrap(room.snapshot(for: connection).game)
        XCTAssertEqual(position.visible.viewer, seat)
        XCTAssertEqual(position.visible.hand.count, 13)
        XCTAssertEqual(position.humanCount, 2)
        room.disconnect(connection)
        XCTAssertEqual(room.phase, .paused)

        let reopened = CardAccess(defaults: guestDefaults, keychainService: nil, now: { self.now })
        XCTAssertTrue(reopened.canReconnect)
        let reconnected = UUID()
        XCTAssertEqual(try room.join(name: "B", token: token, connection: reconnected), seat)
        XCTAssertEqual(room.phase, .playing)
        XCTAssertEqual(try room.snapshot(for: reconnected).game, position)
        XCTAssertEqual(reopened.tier, .free)
        XCTAssertFalse(reopened.authorizeHosting())
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertEqual(reopened.archive.saves["big-two"], Data([2]))
    }

    func testRestoredTrialExpiresAtOriginalDeadlineEvenWhenOffline() async throws {
        let trial = try await session.buyProduct(identifier: CardAccess.trialID)
        let end = trial.originalPurchaseDate.addingTimeInterval(14 * 86_400)
        now = end.addingTimeInterval(-1)
        let restored = open()
        await restored.restore()
        XCTAssertEqual(restored.message, .trialRestored)
        XCTAssertEqual(restored.tier, .trial(ends: end))
        XCTAssertTrue(restored.offlineCacheAvailable)
        await trial.finish()

        // Reopen from the verified local cache without starting StoreKit on this instance.
        let offline = open()
        XCTAssertTrue(offline.authorizeHosting())
        for _ in 0..<3 { XCTAssertTrue(offline.beginPractice(key: "big-two", save: Data([1]))) }
        XCTAssertEqual(offline.remainingPractice, 2)
        now = end
        XCTAssertFalse(offline.authorizeHosting())
        offline.savePractice(key: "big-two", save: Data([2]))
        let expired = open()
        XCTAssertEqual(expired.archive.saves["big-two"], Data([2]))
        await expired.restore()
        XCTAssertEqual(expired.tier, .free)
        XCTAssertEqual(expired.trialEligibility, .used)
        XCTAssertEqual(expired.trialEnd, end)
        XCTAssertTrue(expired.canJoin)
        XCTAssertEqual(session.allTransactions().count, 1)
    }

    func testLifetimeRefundRemovesOfflineHostingButPreservesTheCurrentGame() async throws {
        let access = open()
        XCTAssertTrue(access.beginPractice(key: "big-two", save: Data([1])))
        XCTAssertTrue(access.beginPractice(key: "big-two", save: Data([2])))
        await access.start()
        XCTAssertEqual(access.tier, .free)
        // Exercise the same verified purchase completion as the screen. An out-of-process
        // test purchase can finish before StoreKit publishes the entitlement to this app.
        await access.purchase(CardAccess.lifetimeID)
        XCTAssertEqual(access.tier, .lifetime)
        XCTAssertTrue(access.beginPractice(key: "big-two", save: Data([3])))
        XCTAssertTrue(open().authorizeHosting())

        let purchase = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == CardAccess.lifetimeID })
        XCTAssertEqual(session.allTransactions().count, 1)
        let reopened = open()
        await reopened.restore()
        XCTAssertEqual(reopened.message, .lifetimeRestored)
        guard case .verified(let grant)? = await Transaction.latest(for: CardAccess.lifetimeID) else {
            return XCTFail("The purchased lifetime product is missing from StoreKit.")
        }
        XCTAssertEqual(grant.id, UInt64(purchase.identifier))
        XCTAssertNil(grant.revocationDate)
        try session.refundTransaction(identifier: purchase.identifier)
        let deadline = ContinuousClock.now + .seconds(5)
        while access.tier == .lifetime && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        if access.tier == .lifetime {
            if case .verified(let record)? = await Transaction.latest(for: CardAccess.lifetimeID) {
                XCTFail("StoreKit returned a verified record. Revoked = \(record.revocationDate != nil), access message = \(String(describing: access.message))")
            } else {
                XCTFail("StoreKit had no verified lifetime record after the refund.")
            }
        }
        XCTAssertEqual(access.tier, .free)
        XCTAssertEqual(access.message, .revoked)
        XCTAssertFalse(access.authorizeHosting())
        access.savePractice(key: "big-two", save: Data([4]))
        let offline = open()
        XCTAssertFalse(offline.authorizeHosting())
        XCTAssertFalse(offline.beginPractice(key: "big-two", save: Data([5])))
        XCTAssertEqual(offline.archive.saves["big-two"], Data([4]))
        XCTAssertTrue(offline.canReconnect)
        // An inactive instance that missed the listener update also reconciles on foreground.
        await reopened.refreshEntitlements()
        XCTAssertFalse(reopened.authorizeHosting())
    }
}
