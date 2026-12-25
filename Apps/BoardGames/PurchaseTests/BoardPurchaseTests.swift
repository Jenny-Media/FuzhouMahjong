import GomokuCore
import PlayTogetherAccess
import PlayTogetherKit
import Security
import StoreKit
import StoreKitTest
import XCTest
@testable import BoardGames

@MainActor
final class BoardPurchaseTests: XCTestCase {
    private let suite = "BoardPurchaseTests." + UUID().uuidString
    private var session: SKTestSession!
    private var defaults: UserDefaults!
    private var now = Date()

    override func setUp() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "BoardGames", withExtension: "storekit"))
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

    private func open() -> BoardAccess {
        BoardAccess(defaults: defaults, keychainService: suite, now: { self.now })
    }

    func testCatalogFailureAndRetryUseOnlyBoardGamesProducts() async throws {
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
        XCTAssertEqual(trial.id, "media.jenny.BoardGames.trial14")
        XCTAssertEqual(lifetime.id, "media.jenny.BoardGames.lifetime")
        XCTAssertEqual(trial.type, .nonConsumable)
        XCTAssertEqual(lifetime.type, .nonConsumable)
        XCTAssertEqual(trial.price, 0)
        XCTAssertEqual(lifetime.price, Decimal(499) / 100)
        XCTAssertFalse(lifetime.displayPrice.isEmpty)
        XCTAssertTrue(session.allTransactions().isEmpty)
    }

    func testFailedPurchaseCancellationAndPendingRetryDoNotGrantUnverifiedAccess() async throws {
        let access = open()
        let id = BoardAccess.lifetimeID
        await access.start()
        try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
        await access.purchase(id)
        XCTAssertEqual(access.message, .purchaseIncomplete)
        XCTAssertFalse(access.authorizeHosting())
        XCTAssertTrue(access.canJoin)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        await access.complete(.userCancelled, productID: id)
        XCTAssertNil(access.message)
        await access.complete(.pending, productID: id)
        XCTAssertEqual(access.message, .pendingApproval)
        await access.complete(.userCancelled, productID: id)
        XCTAssertEqual(access.message, .approvalStatusUnknown)
        XCTAssertTrue(access.pending.contains(id))
        XCTAssertFalse(open().authorizeHosting())
        XCTAssertTrue(session.allTransactions().isEmpty)
        await access.purchase(id)
        XCTAssertEqual(access.tier, .lifetime)
        XCTAssertTrue(access.pending.isEmpty)
        XCTAssertTrue(open().authorizeHosting())
    }

    func testRestoreFailurePreservesVerifiedOfflineAccessAndCanBeRetried() async throws {
        let access = open()
        await access.start()
        await access.purchase(BoardAccess.lifetimeID)
        let offline = open()
        XCTAssertTrue(offline.authorizeHosting())
        try await session.setSimulatedError(.generic(.unknown), forAPI: .appStoreSync)
        await offline.restore()
        XCTAssertEqual(offline.message, .restoreFailed)
        XCTAssertTrue(offline.authorizeHosting())
        XCTAssertTrue(open().authorizeHosting())
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        await offline.restore()
        XCTAssertEqual(offline.message, .lifetimeRestored)
    }

    func testFreeGuestWithNoPracticeLeftCanJoinAndReconnectToPaidHost() async throws {
        let guestSuite = suite + ".guest"
        let guestDefaults = try XCTUnwrap(UserDefaults(suiteName: guestSuite))
        defer { guestDefaults.removePersistentDomain(forName: guestSuite) }
        let guest = BoardAccess(defaults: guestDefaults, keychainService: nil, now: { self.now })
        XCTAssertEqual(guest.remainingPractice, 5)
        for _ in 0..<3 { XCTAssertTrue(guest.beginPractice(key: "go", save: Data([0]))) }
        XCTAssertTrue(guest.beginPractice(key: "gomoku", save: Data([1])))
        XCTAssertTrue(guest.beginPractice(key: "gomoku", save: Data([2])))
        XCTAssertFalse(guest.beginPractice(key: "gomoku", save: Data([3])))
        XCTAssertFalse(guest.authorizeHosting())
        XCTAssertTrue(guest.canJoin)

        let host = open()
        XCTAssertFalse(host.authorizeHosting())
        let lifetime = try await session.buyProduct(identifier: BoardAccess.lifetimeID)
        await host.restore()
        XCTAssertEqual(host.message, .lifetimeRestored)
        XCTAssertTrue(host.authorizeHosting())
        await lifetime.finish()

        // Use a real room with an isolated guest device and no network discovery.
        var room = try GameRoom(game: GomokuMatch(), hostName: "A")
        let token = UUID()
        let connection = UUID()
        let seat = try room.join(name: "B", token: token, connection: connection)
        try room.start()
        try room.submitHost(.init(revision: room.revision, move: .place(.init(row: 7, column: 7))))
        let position = try room.snapshot(for: connection).game
        room.disconnect(connection)
        XCTAssertEqual(room.phase, .paused)

        let reopened = BoardAccess(defaults: guestDefaults, keychainService: nil, now: { self.now })
        XCTAssertTrue(reopened.canReconnect)
        let reconnected = UUID()
        XCTAssertEqual(try room.join(name: "B", token: token, connection: reconnected), seat)
        XCTAssertEqual(room.phase, .playing)
        XCTAssertEqual(try room.snapshot(for: reconnected).game, position)
        XCTAssertEqual(reopened.tier, .free)
        XCTAssertFalse(reopened.authorizeHosting())
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertEqual(reopened.archive.saves["gomoku"], Data([2]))

        // The current Board app hosts a six-person room even for two-player games.
        // Keep the direct-room checks above for saved games from older versions.
        XCTAssertTrue(host.authorizeHosting())
        var hall = try GameRoom<BoardGroup>.gathering(BoardTitle.gomoku.newRound(), host: "A")
        XCTAssertEqual(hall.unified?.capacity, 6)
        let game = try BoardGroup.unified(round: BoardTitle.gomoku.newRound(), humans: [0, 1])
        XCTAssertThrowsError(try hall.startUnifiedRound(game, expectedRevision: hall.revision, computers: []))
        XCTAssertEqual(hall.phase, .lobby)
        let guestToken = UUID(), first = UUID()
        let member = try hall.join(name: "B", token: guestToken, connection: first)
        XCTAssertEqual(member, 1)
        let identity = try XCTUnwrap(hall.seats[member].membershipID)
        try hall.startUnifiedRound(game, expectedRevision: hall.revision, computers: [])
        let view = try XCTUnwrap(hall.hostSnapshot.game)
        let move = view.move(.gomoku(.place(.init(row: 7, column: 7))))
        try hall.submitHost(.init(revision: hall.revision, move: move))
        let played = try XCTUnwrap(hall.snapshot(for: first).game?.position)
        hall.disconnect(first)
        XCTAssertEqual(hall.phase, .paused)
        XCTAssertTrue(reopened.canReconnect)
        let returning = UUID()
        XCTAssertEqual(try hall.join(name: "New name", token: guestToken, connection: returning), member)
        XCTAssertEqual(hall.phase, .playing)
        XCTAssertEqual(hall.seats[member].membershipID, identity)
        XCTAssertEqual(hall.seats[member].name, "B")
        XCTAssertEqual(try hall.snapshot(for: returning).game?.position, played)
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertFalse(reopened.authorizeHosting())
    }

    func testRestoredTrialExpiresAtOriginalDeadlineEvenWhenOffline() async throws {
        let trial = try await session.buyProduct(identifier: BoardAccess.trialID)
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
        for _ in 0..<3 { XCTAssertTrue(offline.beginPractice(key: "gomoku", save: Data([1]))) }
        XCTAssertEqual(offline.remainingPractice, 5)
        now = end
        XCTAssertFalse(offline.authorizeHosting())
        offline.savePractice(key: "gomoku", save: Data([2]))
        let expired = open()
        XCTAssertEqual(expired.archive.saves["gomoku"], Data([2]))
        await expired.restore()
        XCTAssertEqual(expired.tier, .free)
        XCTAssertEqual(expired.trialEligibility, .used)
        XCTAssertEqual(expired.trialEnd, end)
        XCTAssertTrue(expired.canJoin)
        XCTAssertEqual(session.allTransactions().count, 1)
    }

    func testLifetimeRefundRemovesOfflineHostingButPreservesTheCurrentGame() async throws {
        let access = open()
        for _ in 0..<3 { XCTAssertTrue(access.beginPractice(key: "go", save: Data([0]))) }
        XCTAssertTrue(access.beginPractice(key: "gomoku", save: Data([1])))
        XCTAssertTrue(access.beginPractice(key: "gomoku", save: Data([2])))
        await access.start()
        XCTAssertEqual(access.tier, .free)
        // Exercise the same verified purchase completion as the screen. An out-of-process
        // test purchase can finish before StoreKit publishes the entitlement to this app.
        await access.purchase(BoardAccess.lifetimeID)
        XCTAssertEqual(access.tier, .lifetime)
        XCTAssertTrue(access.beginPractice(key: "gomoku", save: Data([3])))
        XCTAssertTrue(open().authorizeHosting())

        let purchase = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == BoardAccess.lifetimeID })
        XCTAssertEqual(session.allTransactions().count, 1)
        let reopened = open()
        await reopened.restore()
        XCTAssertEqual(reopened.message, .lifetimeRestored)
        guard case .verified(let grant)? = await Transaction.latest(for: BoardAccess.lifetimeID) else {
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
            if case .verified(let record)? = await Transaction.latest(for: BoardAccess.lifetimeID) {
                XCTFail("StoreKit returned a verified record. Revoked = \(record.revocationDate != nil), access message = \(String(describing: access.message))")
            } else {
                XCTFail("StoreKit had no verified lifetime record after the refund.")
            }
        }
        XCTAssertEqual(access.tier, .free)
        XCTAssertEqual(access.message, .revoked)
        XCTAssertFalse(access.authorizeHosting())
        access.savePractice(key: "gomoku", save: Data([4]))
        let offline = open()
        XCTAssertFalse(offline.authorizeHosting())
        XCTAssertFalse(offline.beginPractice(key: "gomoku", save: Data([5])))
        XCTAssertEqual(offline.archive.saves["gomoku"], Data([4]))
        XCTAssertTrue(offline.canReconnect)
        // An inactive instance that missed the listener update also reconciles on foreground.
        await reopened.refreshEntitlements()
        XCTAssertFalse(reopened.authorizeHosting())
    }
}
