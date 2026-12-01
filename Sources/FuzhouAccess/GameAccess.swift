import Foundation
import Observation
import OSLog
import Security
import StoreKit

@MainActor
@Observable
public final class GameAccess {
    public enum TrialEligibility: Equatable, Sendable { case checking, eligible, used, unverified }
    public enum Message: Equatable, Sendable {
        case trialUnavailable, lifetimePriceUnavailable, catalogUnavailable, trialAlreadyUsed, trialHistoryUnverified
        case lifetimePriceRequired, purchaseNotAllowed, productUnavailable, storefrontUnavailable
        case purchaseIncomplete, pendingApproval, approvalStatusUnknown, unverified, updated, revoked
        case lifetimeRestored, trialRestored, nothingToRestore, restoreFailed
    }

    public static let trialID = "media.jenny.FuzhouMahjong.trial14"
    public static let lifetimeID = "media.jenny.FuzhouMahjong.lifetime"
    public static let archiveKey = "play-access.archive.v1"
    private static let clockKey = "play-access.last-seen.v1"
    public private(set) var license: LicenseState
    public private(set) var trialEligibility: TrialEligibility = .checking
    public private(set) var archive: PlayArchive
    public private(set) var clock: Date
    public private(set) var products: [String: Product] = [:]
    public private(set) var busy = false
    public private(set) var loadingProducts = false
    public private(set) var catalogMessage: Message?
    public private(set) var offlineCacheAvailable = true
    public private(set) var pending = Set<String>()
    public private(set) var message: Message?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let vault: LicenseVault?
    @ObservationIgnored private var lastVerifiedTrial: CachedTrialHistory?
    @ObservationIgnored private let currentDate: @MainActor () -> Date
    @ObservationIgnored private let currentCalendar: @MainActor () -> Calendar
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var entitlementRevision = 0
    @ObservationIgnored private var started = false
    private static let storeLog = Logger(subsystem: "media.jenny.FuzhouMahjong", category: "StoreKit")

    public init(defaults: UserDefaults = .standard,
                keychainService: String? = Bundle.main.bundleIdentifier.map { $0 + ".verified-license.v1" },
                now: @escaping @MainActor () -> Date = { Date() },
                calendar: @escaping @MainActor () -> Calendar = {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = .current
                    return calendar
                }) {
        self.defaults = defaults
        currentDate = now
        currentCalendar = calendar
        vault = keychainService.map(LicenseVault.init)
        let cached = vault?.read()
        license = LicenseState(lifetime: cached?.lifetime ?? false, trialStart: cached?.trialStart)
        // Earlier cache entries contain the verified start but no original transaction ID.
        let history = cached?.trialHistory ?? (cached?.trialStart).map { CachedTrialHistory(originalID: nil, start: $0) }
        lastVerifiedTrial = history
        var stored = defaults.data(forKey: Self.archiveKey)
            .flatMap { try? JSONDecoder().decode(PlayArchive.self, from: $0) } ?? PlayArchive()
        if stored.firstTrialStart == nil, let history {
            if let originalID = history.originalID { stored.selectTrial((originalID, history.start)) }
            else { stored.recordTrialStart(history.start) }
        }
        for key in SoloSaveSlot.allCases.map(\.rawValue) where stored.saves[key] == nil {
            if let match = defaults.data(forKey: key) {
                stored.saves[key] = SoloSave(match: match, rackOrder: defaults.array(forKey: key + ".rack-order") as? [Int])
            }
        }
        let date = now()
        let checkpoint = defaults.object(forKey: Self.clockKey) as? Date
        clock = stored.observe(max(checkpoint ?? date, date), calendar: calendar())
        archive = stored
        persist()
    }

    deinit { listener?.cancel() }
    public var tier: AccessTier { license.tier(at: clock) }
    public var canHost: Bool { tier != .free }
    public var remainingSoloHands: Int { archive.remaining }
    public var canBeginSoloHand: Bool { tier != .free || remainingSoloHands > 0 }
    public var hasUsedTrial: Bool { archive.firstTrialStart != nil || license.trialStart != nil }
    public var trialProduct: Product? { products[Self.trialID] }
    public var lifetimeProduct: Product? { products[Self.lifetimeID] }
    public var trialEnd: Date? { license.trialStart?.addingTimeInterval(14 * 86_400) }

    public func refreshClock() {
        refreshClock(savingArchive: false)
    }

    private func refreshClock(savingArchive: Bool) {
        let previousDay = archive.usageDay
        let previousClock = clock
        clock = archive.observe(currentDate(), calendar: currentCalendar())
        if savingArchive || previousDay != archive.usageDay {
            persist()
        } else if clock > previousClock {
            // Keep rollback protection across launches without rewriting an unchanged hand.
            defaults.set(clock, forKey: Self.clockKey)
        }
    }
    public func authorizeHosting() -> Bool { refreshClock(); return canHost }
    public func soloSave(key: String) -> SoloSave? { archive.saves[key] }
    public func beginSoloHand(key: String, match: Data) -> Bool {
        let allowed = archive.beginHand(key: key, save: SoloSave(match: match), license: license,
                                        at: currentDate(), calendar: currentCalendar())
        clock = archive.lastSeen ?? currentDate()
        persist()
        return allowed
    }
    public func saveSolo(key: String, match: Data, rackOrder: [Int]?) {
        guard var save = archive.saves[key] else { return }
        save.match = match
        save.rackOrder = rackOrder
        archive.saves[key] = save
        refreshClock(savingArchive: true)
    }

    public func removeSoloSave(key: String) {
        removeOldDefaults(for: key)
        archive.saves.removeValue(forKey: key)
        persist()
    }

    public func retainSoloSave(_ slot: SoloSaveSlot, replacingWith replacement: (match: Data, rackOrder: [Int]?)? = nil) -> Bool {
        guard var saved = archive.saves[slot.rawValue] else { return false }
        if let replacement {
            saved.match = replacement.match
            saved.rackOrder = replacement.rackOrder
        }
        var updated = archive
        updated.saves[SoloSaveSlot.first.rawValue] = saved
        updated.saves.removeValue(forKey: SoloSaveSlot.second.rawValue)
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        for oldSlot in SoloSaveSlot.allCases { removeOldDefaults(for: oldSlot.rawValue) }
        defaults.set(data, forKey: Self.archiveKey)
        archive = updated
        return true
    }

    private func removeOldDefaults(for key: String) {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: key + ".rack-order")
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(archive) { defaults.set(data, forKey: Self.archiveKey) }
    }

    public func start() async {
        guard !started else { return }
        started = true
        listener = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled, let self else { return }
                await accept(result)
            }
        }
        await refreshEntitlements()
        #if DEBUG
        // A declined Ask to Buy request leaves the app with a pending result and no update.
        if ProcessInfo.processInfo.arguments.contains("--ui-test-pending-lifetime") {
            await complete(.pending, productID: Self.lifetimeID)
        }
        #endif
    }
    public func refreshEntitlements() async {
        let revision = entitlementRevision
        var refreshed = LicenseState()
        var trial: VerificationResult<Transaction>?
        var unverifiedCurrentTrial: VerificationResult<Transaction>?
        for await result in Transaction.currentEntitlements {
            if case .unverified(let candidate, _) = result, candidate.productID == Self.trialID {
                // An untrusted result can prevent a new offer, but can never unlock the trial.
                unverifiedCurrentTrial = result
            }
            guard case .verified(let transaction) = result, transaction.revocationDate == nil,
                  transaction.productType == .nonConsumable else { continue }
            if transaction.productID == Self.lifetimeID { refreshed.lifetime = true }
            if transaction.productID == Self.trialID {
                refreshed.trialStart = transaction.originalPurchaseDate
                trial = result
            }
        }
        if trial == nil { trial = await Transaction.latest(for: Self.trialID) ?? unverifiedCurrentTrial }
        // A purchase/update that arrived during enumeration is newer than this snapshot.
        guard entitlementRevision == revision else { await refreshEntitlements(); return }
        applyEntitlements(refreshed, trialHistory: trial)
    }

    func applyEntitlements(_ current: LicenseState, trialHistory: VerificationResult<Transaction>?) {
        entitlementRevision += 1
        var refreshed = current
        let trialChanged: Bool
        switch trialHistory {
        case .verified(let transaction):
            trialChanged = recordVerifiedTrial(transaction)
            if refreshed.trialStart != nil { refreshed.trialStart = archive.firstTrialStart }
            trialEligibility = .used
        case .unverified:
            refreshed.trialStart = nil
            trialChanged = false
            trialEligibility = .unverified
        case nil:
            lastVerifiedTrial = nil
            trialChanged = archive.selectTrial(nil)
            trialEligibility = .eligible
        }
        if trialEligibility != .unverified, message == .trialHistoryUnverified { message = nil }
        license = refreshed
        for id in pending where hasVerifiedPurchase(id) {
            pending.remove(id)
            message = .updated
        }
        offlineCacheAvailable = vault?.write(license, trialHistory: lastVerifiedTrial) ?? true
        refreshClock(savingArchive: trialChanged)
    }

    private func recordVerifiedTrial(_ transaction: Transaction) -> Bool {
        let changed = archive.selectTrial((transaction.originalID, transaction.originalPurchaseDate))
        lastVerifiedTrial = CachedTrialHistory(originalID: transaction.originalID,
                                               start: archive.firstTrialStart ?? transaction.originalPurchaseDate)
        return changed
    }
    public func loadProducts() async {
        guard !loadingProducts else { return }
        loadingProducts = true
        defer { loadingProducts = false }
        do {
            let loaded = try await Product.products(for: [Self.trialID, Self.lifetimeID])
            guard !Task.isCancelled else { return }
            products = Dictionary(uniqueKeysWithValues: loaded.filter { $0.type == .nonConsumable }.map { ($0.id, $0) })
            if let trialProduct, trialProduct.price != 0 {
                Self.storeLog.error("The trial product returned a nonzero price")
                products.removeValue(forKey: Self.trialID)
            }
            switch (trialProduct != nil, lifetimeProduct != nil) {
            case (true, true): catalogMessage = nil
            case (false, true): catalogMessage = .trialUnavailable
            case (_, false): catalogMessage = .lifetimePriceUnavailable
            }
            if products.count < 2 {
                let returned = loaded.map(\.id).sorted().joined(separator: ", ")
                Self.storeLog.warning("Incomplete product catalog. StoreKit returned [\(returned, privacy: .public)]")
            }
        } catch {
            guard !Task.isCancelled else { return }
            let error = error as NSError
            Self.storeLog.error("Product request failed: \(error.domain, privacy: .public) \(error.code)")
            catalogMessage = .catalogUnavailable
        }
    }
    public func purchase(_ productID: String) async {
        guard !busy, !loadingProducts, [Self.trialID, Self.lifetimeID].contains(productID) else { return }
        busy = true
        message = nil
        defer { busy = false }
        if productID == Self.trialID {
            if trialEligibility == .checking { await refreshEntitlements() }
            if trialEligibility == .eligible, trialProduct == nil { await loadProducts() }
            guard trialEligibility == .eligible else {
                message = trialEligibility == .used ? .trialAlreadyUsed : .trialHistoryUnverified
                return
            }
        } else if lifetimeProduct == nil {
            await loadProducts()
        }
        guard let product = products[productID] else { return }
        if productID == Self.trialID, lifetimeProduct == nil {
            message = .lifetimePriceRequired
            return
        }
        do { await complete(try await product.purchase(), productID: productID) }
        catch where hasVerifiedPurchase(productID) { return }
        catch StoreKitError.userCancelled { await complete(.userCancelled, productID: productID) }
        catch Product.PurchaseError.purchaseNotAllowed {
            message = .purchaseNotAllowed
        } catch Product.PurchaseError.productUnavailable {
            catalogMessage = .productUnavailable
            products.removeValue(forKey: productID)
        } catch StoreKitError.notAvailableInStorefront {
            catalogMessage = .storefrontUnavailable
            products.removeValue(forKey: productID)
        } catch {
            let error = error as NSError
            Self.storeLog.error("Purchase failed for \(productID, privacy: .public): \(error.domain, privacy: .public) \(error.code)")
            message = .purchaseIncomplete
        }
    }
    private func hasVerifiedPurchase(_ productID: String?) -> Bool {
        switch productID {
        case Self.lifetimeID: license.lifetime
        case Self.trialID: license.trialStart != nil
        default: false
        }
    }
    public func complete(_ result: Product.PurchaseResult, productID: String? = nil) async {
        switch result {
        case .success(let verification):
            if case .unverified = verification, hasVerifiedPurchase(productID) { return }
            await accept(verification, purchasedProductID: productID)
        // The listener can deliver a verified approval before an in-flight retry returns.
        case _ where hasVerifiedPurchase(productID): return
        case .userCancelled:
            if let productID, pending.contains(productID) {
                message = .approvalStatusUnknown
            } else {
                message = nil
            }
        case .pending:
            if let productID { pending.insert(productID) }
            message = .pendingApproval
        @unknown default: message = .purchaseIncomplete
        }
    }
    private func accept(_ result: VerificationResult<Transaction>, purchasedProductID: String? = nil) async {
        guard case .verified(let transaction) = result else {
            message = .unverified
            if case .unverified(let candidate, _) = result, (purchasedProductID ?? candidate.productID) == Self.trialID {
                entitlementRevision += 1
                if trialEligibility != .used {
                    trialEligibility = .unverified
                    message = .trialHistoryUnverified
                }
            }
            return
        }
        guard [Self.trialID, Self.lifetimeID].contains(transaction.productID),
              transaction.productType == .nonConsumable else { return }
        entitlementRevision += 1
        pending.remove(transaction.productID)
        var trialChanged = false
        if transaction.productID == Self.lifetimeID { license.lifetime = transaction.revocationDate == nil }
        else {
            trialChanged = recordVerifiedTrial(transaction)
            trialEligibility = .used
            license.trialStart = transaction.revocationDate == nil ? archive.firstTrialStart : nil
        }
        offlineCacheAvailable = vault?.write(license, trialHistory: lastVerifiedTrial) ?? true
        refreshClock(savingArchive: trialChanged)
        message = transaction.revocationDate == nil ? .updated : .revoked
        await transaction.finish()
    }
    public func restore() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            switch tier {
            case .lifetime: message = .lifetimeRestored
            case .trial: message = .trialRestored
            case .free: message = trialEligibility == .unverified ? .trialHistoryUnverified : .nothingToRestore
            }
        } catch { message = .restoreFailed }
    }
}

// Only verified StoreKit results reach this device-local cache. StoreKit's cached
// entitlement sequence reconciles it at launch/foreground, including revocations.
private struct CachedTrialHistory: Codable {
    let originalID: UInt64?
    let start: Date
}

private struct LicenseVault {
    struct Entry: Codable {
        // Keep the original entitlement keys readable by older builds.
        let lifetime: Bool
        let trialStart: Date?
        let trialHistory: CachedTrialHistory?
    }
    let service: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "verified-license"]
    }
    func read() -> Entry? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }
    func write(_ license: LicenseState, trialHistory: CachedTrialHistory?) -> Bool {
        let entry = Entry(lifetime: license.lifetime, trialStart: license.trialStart, trialHistory: trialHistory)
        guard let data = try? JSONEncoder().encode(entry) else { return false }
        let changes = [kSecValueData as String: data,
                       kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            changes.forEach { item[$0.key] = $0.value }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
