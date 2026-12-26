import CryptoKit
import Foundation
import FuzhouCore
import PlayTogetherKit
import Security

/// A public preview never contains the wall, other hands, seat credentials or the host key.
public struct SavedMahjongTable: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let ruleset: FuzhouRuleset
    public let houseRules: FuzhouHouseRules?
    public let round: Int?
    public let revision: Int
    public var code: String { NearbyService.shortCode(for: id) }
}

struct HostedTable {
    let id: UUID
    let agreementKey: Curve25519.KeyAgreement.PrivateKey
    let name: String
    var selectedRuleset: FuzhouRuleset
    var match: NearbyMatch
    var configuration: UUID?
    var becameReady = false

    init(name: String, selectedRuleset: FuzhouRuleset, match: NearbyMatch) {
        id = UUID()
        agreementKey = .init()
        self.name = name
        self.selectedRuleset = selectedRuleset
        self.match = match
    }

    var preview: SavedMahjongTable {
        let update = match.update(for: .east)
        return SavedMahjongTable(id: id, name: name, ruleset: match.ruleset, houseRules: update.houseRules,
                                 round: update.table?.roundNumber, revision: match.revision)
    }

    private struct Header: Decodable { let version: Int }
    private struct Checkpoint: Codable {
        let version: Int
        let id: UUID
        let identity: Data
        let name: String
        let selection: FuzhouRuleset
        let match: NearbyMatch
        let configuration: UUID?
    }

    func encoded() throws -> Data {
        let checkpoint = Checkpoint(version: 1, id: id, identity: agreementKey.rawRepresentation,
                                    name: name, selection: selectedRuleset, match: match, configuration: configuration)
        return try JSONEncoder().encode(checkpoint)
    }

    init(checkpoint data: Data) throws {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw HostSaveError.invalid }
        guard header.version == 1 else { throw HostSaveError.incompatible }
        guard let saved = try? decoder.decode(Checkpoint.self, from: data), saved.match.validCheckpoint,
              saved.name == saved.match.players.first?.name,
              saved.selection == saved.match.ruleset || (saved.selection.isFuzhou && saved.match.usesCustomRules),
              let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: saved.identity)
        else { throw HostSaveError.invalid }
        id = saved.id
        name = saved.name
        agreementKey = key
        selectedRuleset = saved.selection
        match = saved.match
        configuration = saved.configuration
    }
}

public enum HostSaveError: Error, Equatable, Sendable {
    case unavailable, invalid, incompatible, busy
}

@MainActor
protocol MahjongHostStorage: AnyObject {
    func read() throws -> Data?
    func write(_ data: Data, creating: Bool) throws
    func remove() throws
}

/// One atomic device-only record. All local scenes share the same writer lease.
@MainActor
final class MahjongHostSlot {
    static let device: MahjongHostSlot = {
        #if DEBUG && targetEnvironment(simulator)
        // A separate account keeps UI tests independent of manually saved simulator tables.
        if let mode = ProcessInfo.processInfo.environment["MAHJONG_UI_TEST_HOST"] {
            let storage = KeychainTable(account: "ui-test")
            if mode == "fresh" { try? storage.remove() }
            return MahjongHostSlot(storage: storage)
        }
        #endif
        return MahjongHostSlot(storage: KeychainTable(account: "mahjong"))
    }()
    let storage: any MahjongHostStorage
    weak var owner: NearbySession?

    init(storage: any MahjongHostStorage) { self.storage = storage }

    func load() throws -> HostedTable? {
        guard owner == nil else { throw HostSaveError.busy }
        guard let data = try storage.read() else { return nil }
        return try HostedTable(checkpoint: data)
    }
}

@MainActor
private final class KeychainTable: MahjongHostStorage {
    private let account: String

    init(account: String) { self.account = account }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "media.jenny.FuzhouMahjong") + ".nearby.host",
         kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true]
    }

    func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw HostSaveError.unavailable }
        return data
    }

    func write(_ data: Data, creating: Bool) throws {
        let value = [kSecValueData as String: data]
        let status: OSStatus
        if creating {
            var request = query
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            request[kSecValueData as String] = data
            status = SecItemAdd(request as CFDictionary, nil)
        } else {
            status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        }
        guard status == errSecSuccess else { throw HostSaveError.unavailable }
    }

    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw HostSaveError.unavailable }
    }
}
