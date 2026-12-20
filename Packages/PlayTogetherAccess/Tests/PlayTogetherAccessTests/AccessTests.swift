import Foundation
import StoreKit
import XCTest
@testable import PlayTogetherAccess

// Different fixture limits make accidental use of another app's policy visible.
private enum Board: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.BoardGames"
    static let dailyLimit = 1
}

private enum Tiles: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.FuzhouMahjong"
    static let dailyLimit = 2
}

private final class MemoryVault: LicenseCache {
    private var entry: LicenseVault.Entry?
    func read() -> LicenseVault.Entry? { entry }
    func write(_ license: LicenseState, trialHistory: CachedTrialHistory?) -> Bool {
        entry = .init(lifetime: license.lifetime, trialStart: license.trialStart, trialHistory: trialHistory)
        return true
    }
}

/// One isolated device. Relaunches read its defaults and cache without ever starting StoreKit.
private final class Device {
    let suite = "PlayTogetherAccessTests." + UUID().uuidString
    lazy var defaults = UserDefaults(suiteName: suite)!
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    private var vaults: [String: MemoryVault] = [:]

    deinit { defaults.removePersistentDomain(forName: suite) }

    @MainActor
    func open<P: AccessPolicy>(_ policy: P.Type) -> PlayAccess<P> {
        let service = P.keychainService!
        if vaults[service] == nil { vaults[service] = MemoryVault() }
        return PlayAccess(defaults: defaults, vault: vaults[service], now: { self.now }, calendar: {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            return calendar
        })
    }
}

@MainActor
final class AccessTests: XCTestCase {
    private typealias BoardAccess = PlayAccess<Board>
    private typealias TileAccess = PlayAccess<Tiles>

    func testProductsArchivesClockAndCachedPurchasesAreIndependentInSharedDefaults() {
        XCTAssertEqual(BoardAccess.trialID, "media.jenny.BoardGames.trial14")
        XCTAssertEqual(BoardAccess.lifetimeID, "media.jenny.BoardGames.lifetime")
        XCTAssertNotEqual(Board.archiveKey, Tiles.archiveKey)
        XCTAssertNotEqual(Board.clockKey, Tiles.clockKey)
        XCTAssertNotEqual(Board.keychainService, Tiles.keychainService)

        let device = Device()
        let board = device.open(Board.self)
        XCTAssertTrue(board.beginPractice(key: "game", save: Data([1])))
        XCTAssertFalse(board.applyVerifiedPurchase(productID: TileAccess.lifetimeID, originalID: 1,
                                                   start: device.now, revoked: false))
        XCTAssertEqual(board.tier, .free)
        XCTAssertTrue(board.applyVerifiedPurchase(productID: BoardAccess.trialID, originalID: 2,
                                                  start: device.now, revoked: false))
        let tiles = device.open(Tiles.self)
        XCTAssertEqual(tiles.tier, .free)
        XCTAssertFalse(tiles.hasUsedTrial)
        XCTAssertFalse(tiles.applyVerifiedPurchase(productID: BoardAccess.trialID, originalID: 2,
                                                   start: device.now, revoked: false))
        XCTAssertTrue(tiles.archive.saves.isEmpty)
        XCTAssertEqual(tiles.remainingPractice, 2)
        XCTAssertTrue(tiles.beginPractice(key: "game", save: Data([2])))
        XCTAssertTrue(tiles.applyVerifiedPurchase(productID: TileAccess.lifetimeID, originalID: 1,
                                                  start: device.now, revoked: false))
        let reopened = device.open(Board.self)
        XCTAssertEqual(reopened.tier, board.tier)
        XCTAssertEqual(reopened.archive.saves["game"], Data([1]))
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertEqual(device.open(Tiles.self).tier, .lifetime)
    }

    func testForeignCompletionsCannotChangePendingApprovalOrMessages() async {
        let device = Device()
        let board = device.open(Board.self)
        await board.complete(.pending, productID: TileAccess.lifetimeID)
        XCTAssertTrue(board.pending.isEmpty)
        XCTAssertNil(board.message)

        await board.complete(.pending, productID: BoardAccess.lifetimeID)
        await board.complete(.userCancelled, productID: TileAccess.trialID)
        XCTAssertEqual(board.message, .pendingApproval)
        await board.complete(.userCancelled, productID: BoardAccess.lifetimeID)
        await board.complete(.pending, productID: TileAccess.trialID)
        XCTAssertEqual(board.message, .approvalStatusUnknown)
        XCTAssertEqual(board.pending, [BoardAccess.lifetimeID])
        XCTAssertTrue(board.applyVerifiedPurchase(productID: BoardAccess.lifetimeID, originalID: 1,
                                                  start: device.now, revoked: false))
        XCTAssertTrue(board.pending.isEmpty)
        XCTAssertEqual(board.message, .updated)
        XCTAssertEqual(board.tier, .lifetime)
    }

    func testUnverifiedForeignUpdatesCannotBlockTheTrialOrReplaceMessages() async {
        let board = Device().open(Board.self)
        await board.complete(.pending, productID: BoardAccess.lifetimeID)
        board.applyUnverifiedPurchase(productID: TileAccess.trialID)
        board.applyUnverifiedPurchase(productID: TileAccess.lifetimeID, purchasedProductID: BoardAccess.trialID)
        XCTAssertEqual(board.message, .pendingApproval)
        XCTAssertEqual(board.trialEligibility, .checking)
        XCTAssertEqual(board.pending, [BoardAccess.lifetimeID])

        board.applyUnverifiedPurchase(productID: BoardAccess.lifetimeID)
        XCTAssertEqual(board.message, .unverified)
        board.applyUnverifiedPurchase(productID: BoardAccess.trialID, purchasedProductID: BoardAccess.trialID)
        XCTAssertEqual(board.trialEligibility, .unverified)
        XCTAssertEqual(board.message, .trialHistoryUnverified)
        XCTAssertEqual(board.tier, .free)
    }

    func testOnlyHostNeedsAccessAndAnOutOfPracticeGuestCanJoinAndReconnect() {
        let host = Device()
        let guest = Device()
        let owner = host.open(Board.self)
        XCTAssertTrue(owner.applyVerifiedPurchase(productID: BoardAccess.lifetimeID, originalID: 1,
                                                  start: host.now, revoked: false))
        XCTAssertTrue(owner.authorizeHosting())
        let friend = guest.open(Board.self)
        XCTAssertTrue(friend.beginPractice(key: "computer", save: Data([1])))
        XCTAssertFalse(friend.canBeginPractice)
        XCTAssertFalse(friend.authorizeHosting())
        XCTAssertTrue(friend.canJoin)
        let reconnected = guest.open(Board.self)
        XCTAssertTrue(reconnected.canReconnect)
        XCTAssertEqual(reconnected.tier, .free)
        XCTAssertEqual(reconnected.remainingPractice, 0)
        XCTAssertFalse(reconnected.authorizeHosting())
    }

    func testBlockedRestartPreservesPracticeAndResumeDoesNotChargeAgain() {
        let device = Device()
        let first = device.open(Board.self)
        XCTAssertTrue(first.beginPractice(key: "computer", save: Data([1])))
        first.savePractice(key: "computer", save: Data([2]))
        let reopened = device.open(Board.self)
        XCTAssertFalse(reopened.beginPractice(key: "computer", save: Data([3])))
        XCTAssertFalse(reopened.beginPractice(key: "another", save: Data([4])))
        XCTAssertEqual(reopened.archive.saves, ["computer": Data([2])])
        reopened.savePractice(key: "computer", save: Data([5]))
        XCTAssertEqual(device.open(Board.self).archive.saves["computer"], Data([5]))
        device.now.addTimeInterval(86_400)
        XCTAssertTrue(reopened.beginPractice(key: "computer", save: Data([6])))
        device.now.addTimeInterval(-86_400)
        XCTAssertFalse(device.open(Board.self).canBeginPractice)
    }

    func testTrialRestoreAndOfflineExpiryPreserveOriginalDateAndGame() async {
        let device = Device()
        let start = device.now
        let end = start.addingTimeInterval(14 * 86_400)
        let access = device.open(Board.self)
        XCTAssertTrue(access.applyVerifiedPurchase(productID: BoardAccess.trialID, originalID: 7,
                                                   start: start, revoked: false))
        device.now.addTimeInterval(86_400)
        await access.restore {
            XCTAssertTrue(access.applyVerifiedPurchase(productID: BoardAccess.trialID, originalID: 7,
                                                       start: device.now, revoked: false))
        }
        XCTAssertEqual(access.message, .trialRestored)
        XCTAssertEqual(access.tier, .trial(ends: end))

        device.now = end.addingTimeInterval(-1)
        let offline = device.open(Board.self)
        XCTAssertTrue(offline.authorizeHosting())
        for _ in 0..<3 { XCTAssertTrue(offline.beginPractice(key: "active", save: Data([1]))) }
        XCTAssertEqual(offline.remainingPractice, Board.dailyLimit)
        device.now = end
        XCTAssertFalse(offline.authorizeHosting())
        XCTAssertTrue(offline.hasUsedTrial)
        XCTAssertTrue(offline.beginPractice(key: "other", save: Data([2])))
        offline.savePractice(key: "active", save: Data([3]))
        device.now = start
        let rolledBack = device.open(Board.self)
        XCTAssertEqual(rolledBack.tier, .free)
        XCTAssertFalse(rolledBack.beginPractice(key: "active", save: Data()))
        XCTAssertEqual(rolledBack.archive.saves["active"], Data([3]))
    }

    func testLifetimeRestoreAndRevocationKeepTheCurrentGameAndSpentAllowance() async {
        let device = Device()
        let access = device.open(Board.self)
        XCTAssertTrue(access.beginPractice(key: "active", save: Data([1])))
        await access.restore {
            XCTAssertTrue(access.applyVerifiedPurchase(productID: BoardAccess.lifetimeID, originalID: 4,
                                                       start: device.now, revoked: false))
        }
        XCTAssertEqual(access.message, .lifetimeRestored)
        XCTAssertEqual(device.open(Board.self).tier, .lifetime)
        XCTAssertTrue(access.beginPractice(key: "active", save: Data([2])))
        XCTAssertTrue(access.applyVerifiedPurchase(productID: BoardAccess.lifetimeID, originalID: 4,
                                                   start: device.now, revoked: true))
        XCTAssertEqual(access.message, .revoked)
        XCTAssertFalse(access.authorizeHosting())
        access.savePractice(key: "active", save: Data([3]))
        let offline = device.open(Board.self)
        XCTAssertFalse(offline.authorizeHosting())
        XCTAssertFalse(offline.beginPractice(key: "active", save: Data()))
        XCTAssertEqual(offline.archive.saves["active"], Data([3]))
    }

    func testRevokedTrialPersistsHistoryWithoutGrantingAccess() {
        let device = Device()
        let access = device.open(Board.self)
        for revoked in [false, true] {
            XCTAssertTrue(access.applyVerifiedPurchase(productID: BoardAccess.trialID, originalID: 5,
                                                       start: device.now, revoked: revoked))
        }
        XCTAssertEqual(access.trialEligibility, .used)
        let offline = device.open(Board.self)
        XCTAssertTrue(offline.hasUsedTrial)
        XCTAssertEqual(offline.tier, .free)
        XCTAssertFalse(offline.authorizeHosting())
    }
}
