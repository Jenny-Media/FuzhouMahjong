import Foundation
import Security

// Only verified StoreKit results reach this device-local cache. StoreKit's cached
// entitlement sequence reconciles it at launch/foreground, including revocations.
struct CachedTrialHistory: Codable {
    let originalID: UInt64?
    let start: Date
}

protocol LicenseCache {
    func read() -> LicenseVault.Entry?
    func write(_ license: LicenseState, trialHistory: CachedTrialHistory?) -> Bool
}

struct LicenseVault: LicenseCache {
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
