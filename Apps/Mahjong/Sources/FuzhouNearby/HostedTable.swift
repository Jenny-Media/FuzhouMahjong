import CryptoKit
import Foundation
import FuzhouCore
import PlayTogetherKit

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

    // Older clients reuse a seat key across both a disclosure prompt and a reconnect.
    // The table ID identifies the initial rules, before the first configuration change.
    private var legacyLobbyRules: [UUID: UUID] = [:]

    func hasStaleLegacyJoin(_ key: UUID) -> Bool {
        guard let original = legacyLobbyRules[key] else { return false }
        return original != (configuration ?? id)
    }

    @discardableResult
    mutating func rememberLegacyJoin(_ key: UUID) -> Bool {
        guard !match.started, legacyLobbyRules[key] == nil else { return false }
        legacyLobbyRules[key] = configuration ?? id
        return true
    }

    init(name: String, selectedRuleset: FuzhouRuleset, match: NearbyMatch) {
        id = UUID()
        agreementKey = .init()
        self.name = name
        self.selectedRuleset = selectedRuleset
        self.match = match
    }

    var preview: SavedMahjongTable {
        SavedMahjongTable(id: id, name: name, ruleset: match.ruleset, houseRules: match.savedHouseRules,
                          round: match.savedRound, revision: match.revision)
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
        let legacyLobbyRules: [UUID: UUID]?
    }

    func encoded() throws -> Data {
        let checkpoint = Checkpoint(version: 1, id: id, identity: agreementKey.rawRepresentation,
                                    name: name, selection: selectedRuleset, match: match, configuration: configuration,
                                    legacyLobbyRules: match.started || legacyLobbyRules.isEmpty ? nil : legacyLobbyRules)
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
        legacyLobbyRules = saved.legacyLobbyRules ?? [:]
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
        let directory = URL.applicationSupportDirectory.appending(path: "FuzhouMahjong/Nearby")
        #if DEBUG && targetEnvironment(simulator)
        if let mode = ProcessInfo.processInfo.environment["MAHJONG_UI_TEST_HOST"] {
            let storage = HostTableFile(file: directory.appending(path: "host-ui-test.json"))
            if mode == "fresh" { try? storage.remove() }
            return MahjongHostSlot(storage: storage)
        }
        #endif
        return MahjongHostSlot(storage: HostTableFile(file: directory.appending(path: "host.json")))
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

/// Use the same device protection and backup exclusion as the guest archive. The save
/// belongs to this installation, so deleting the app also removes the table and its key.
@MainActor
final class HostTableFile: MahjongHostStorage {
    private let file: URL

    init(file: URL) { self.file = file }

    func read() throws -> Data? {
        do { return try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    func write(_ data: Data, creating: Bool) throws {
        guard creating != FileManager.default.fileExists(atPath: file.path) else { throw HostSaveError.unavailable }
        try writeNearbyData(data, to: file)
    }

    func remove() throws {
        try FileManager.default.removeItem(at: file)
    }
}

func writeNearbyData(_ data: Data, to file: URL) throws {
    var directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var attributes = URLResourceValues()
    attributes.isExcludedFromBackup = true
    try directory.setResourceValues(attributes)
    #if os(iOS)
    try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    #else
    try data.write(to: file, options: .atomic)
    #endif
}
