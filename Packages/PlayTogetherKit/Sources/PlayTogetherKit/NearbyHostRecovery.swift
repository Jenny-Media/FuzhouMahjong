import CryptoKit
import Foundation
import Security

/// A preview of the room as it would appear after reopening, with remote seats offline.
public struct NearbySavedHost: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let gameID: String
    public let phase: RoomPhase
    public let revision: Int
}

@MainActor
protocol NearbyHostStorage {
    var namespace: String { get }
    func read(gameID: String) throws -> Data?
    func write(_ data: Data, gameID: String, creating: Bool) throws
    func remove(gameID: String) throws
}

/// One local host save per service and game. Change rulesVersion when old game data
/// can no longer be safely interpreted. Compatible app updates may keep the same version.
@MainActor
public struct NearbyHostRecovery {
    private let storage: any NearbyHostStorage
    private let rulesVersion: String

    public static func keychain(service: String, rulesVersion: String) -> Self {
        Self(storage: KeychainStorage(namespace: service), rulesVersion: rulesVersion)
    }

    init(storage: any NearbyHostStorage, rulesVersion: String) {
        self.storage = storage
        self.rulesVersion = rulesVersion
    }

    // Different scenes of the same app must never resume or discard one another's live room.
    private struct Slot: Hashable {
        let namespace: String
        let gameID: String
    }
    private final class Owner {
        weak var session: AnyObject?
        init(_ session: AnyObject) { self.session = session }
    }
    private static var owners: [Slot: Owner] = [:]

    func claim(_ session: AnyObject, gameID: String) throws {
        let slot = Slot(namespace: storage.namespace, gameID: gameID)
        guard Self.owners[slot]?.session == nil else { throw NearbyRoomError.checkpointExists }
        Self.owners[slot] = Owner(session)
    }

    func release(_ session: AnyObject, gameID: String) {
        let slot = Slot(namespace: storage.namespace, gameID: gameID)
        if Self.owners[slot]?.session === session { Self.owners[slot] = nil }
    }

    func discard(_ session: AnyObject, gameID: String) throws {
        let slot = Slot(namespace: storage.namespace, gameID: gameID)
        if let owner = Self.owners[slot]?.session, owner !== session { throw NearbyRoomError.checkpointExists }
        try storage.remove(gameID: gameID)
        release(session, gameID: gameID)
    }

    private struct Header: Codable {
        let format: Int
        let rulesVersion: String
        let service: String
        let gameID: String
        let wireVersion: String
    }

    private struct Envelope: Decodable {
        let header: Header
    }

    private struct Checkpoint<Game: RoomGame>: Codable {
        let header: Header
        let room: GameRoom<Game>
        let name: String
        let identity: Data
    }

    func save<Game: RoomGame>(_ room: GameRoom<Game>, name: String, key: Curve25519.KeyAgreement.PrivateKey,
                              service: NearbyService, gameID: String, version: String, creating: Bool) throws {
        // A legacy build could otherwise decode a unified party, then rewrite it without memberships.
        let header = Header(format: room.unified == nil ? 1 : 2, rulesVersion: rulesVersion, service: service.type,
                            gameID: gameID, wireVersion: version)
        let checkpoint = Checkpoint(header: header, room: room, name: name, identity: key.rawRepresentation)
        guard let data = try? JSONEncoder().encode(checkpoint) else { throw NearbyRoomError.checkpointFailed }
        try storage.write(data, gameID: gameID, creating: creating)
    }

    func load<Game: RoomGame>(_ type: Game.Type, service: NearbyService, gameID: String) throws
        -> (room: GameRoom<Game>, name: String, version: String, key: Curve25519.KeyAgreement.PrivateKey)? {
        guard let data = try storage.read(gameID: gameID) else { return nil }
        let decoder = JSONDecoder()
        // Check compatibility before invoking a game's decoder on potentially newer state.
        guard let header = try? decoder.decode(Envelope.self, from: data).header else {
            throw NearbyRoomError.invalidCheckpoint
        }
        guard (1...2).contains(header.format), header.rulesVersion == rulesVersion, header.gameID == gameID,
              header.service == service.type, service.supportedVersions.contains(header.wireVersion) else {
            throw NearbyRoomError.incompatibleCheckpoint
        }
        guard let saved = try? decoder.decode(Checkpoint<Game>.self, from: data),
              (saved.room.unified == nil ? 1 : 2) == header.format,
              saved.room.validCheckpoint,
              let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: saved.identity) else {
            throw NearbyRoomError.invalidCheckpoint
        }
        return (saved.room, saved.name, header.wireVersion, key)
    }
}

/// Store the host's identity and entire private room as one atomic, device-only item.
/// No guest snapshot, app preferences or cloud save contains this record.
private struct KeychainStorage: NearbyHostStorage {
    let namespace: String

    private func query(_ gameID: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: namespace,
         kSecAttrAccount as String: gameID,
         kSecUseDataProtectionKeychain as String: true]
    }

    func read(gameID: String) throws -> Data? {
        var request = query(gameID)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw NearbyRoomError.checkpointFailed }
        return data
    }

    func write(_ data: Data, gameID: String, creating: Bool) throws {
        var request = query(gameID)
        let status: OSStatus
        if creating {
            request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            request[kSecValueData as String] = data
            status = SecItemAdd(request as CFDictionary, nil)
            if status == errSecDuplicateItem { throw NearbyRoomError.checkpointExists }
        } else {
            status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw NearbyRoomError.checkpointFailed }
    }

    func remove(gameID: String) throws {
        let status = SecItemDelete(query(gameID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NearbyRoomError.checkpointFailed
        }
    }
}
