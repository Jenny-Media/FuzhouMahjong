import Foundation
import Network

/// Discovery and invitation identifiers belong to the app, not to a particular ruleset.
public struct NearbyService: Sendable {
    public let type: String
    public let inviteScheme: String
    public let inviteHosts: Set<String>
    public let supportedVersions: Set<String>

    public init(type: String, inviteScheme: String, inviteHosts: Set<String> = ["join"],
                supportedVersions: Set<String> = ["1"]) {
        self.type = type
        self.inviteScheme = inviteScheme
        self.inviteHosts = inviteHosts
        self.supportedVersions = supportedVersions
    }

    public func invitation(for id: UUID, host: String = "join") -> URL? {
        guard inviteHosts.contains(host) else { return nil }
        return URL(string: "\(inviteScheme)://\(host)/\(id.uuidString)")
    }

    public func roomID(from url: URL, registeredScheme: String? = nil) -> UUID? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), inviteHosts.contains(host),
              scheme == inviteScheme.lowercased() || scheme == registeredScheme?.lowercased(),
              let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString.lowercased() == "\(scheme)://\(host)/\(id.uuidString.lowercased())" else { return nil }
        return id
    }

    public static func shortCode(for id: UUID) -> String { String(id.uuidString.prefix(4)) }

    /// A short code is a lookup hint. A collision requires the player to select a room by name or QR.
    public static func room<Room: Identifiable>(for code: String, in rooms: [Room]) -> Room? where Room.ID == UUID {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = rooms.filter { shortCode(for: $0.id).caseInsensitiveCompare(trimmed) == .orderedSame }
        return matches.count == 1 ? matches.first : nil
    }

    public struct Advertisement: Identifiable {
        public let id: UUID
        public let name: String
        public let publicKey: Data
        public let endpoint: NWEndpoint
        public let version: String
        public let record: NWTXTRecord
    }

    public func advertisement(from record: NWTXTRecord, endpoint: NWEndpoint) -> Advertisement? {
        if case .service(_, let service, _, _) = endpoint {
            let advertisedType = service.hasSuffix(".") ? String(service.dropLast()) : service
            guard advertisedType.caseInsensitiveCompare(type) == .orderedSame else { return nil }
        }
        guard let version = record["v"], supportedVersions.contains(version),
              let rawID = record["id"], let id = UUID(uuidString: rawID),
              let name = record["name"], let rawKey = record["key"],
              let key = Data(base64Encoded: rawKey), key.count == 32 else { return nil }
        return Advertisement(id: id, name: name, publicKey: key, endpoint: endpoint, version: version, record: record)
    }

    public func record(id: UUID, name: String, publicKey: Data, version: String = "1",
                       metadata: [String: String] = [:], normalize: (String) -> String = { $0 }) -> NWTXTRecord {
        // Each TXT entry including its key and separator must fit in 255 bytes.
        var remainingBytes = 240
        var label = ""
        for character in name {
            let bytes = String(character).utf8.count
            guard bytes <= remainingBytes else { break }
            label.append(character)
            remainingBytes -= bytes
        }
        var fields = metadata
        fields["v"] = version
        fields["id"] = id.uuidString
        fields["name"] = normalize(label)
        fields["key"] = publicKey.base64EncodedString()
        return NWTXTRecord(fields)
    }

    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }
}
