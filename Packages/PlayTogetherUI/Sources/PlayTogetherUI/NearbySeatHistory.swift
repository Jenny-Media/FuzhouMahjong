import Foundation
import PlayTogetherKit

/// Keep a small guest history. Trying a different host must not replace a previous reservation.
public enum NearbySeatHistory: String, Sendable {
    case board, card

    private struct Reservation: Codable {
        let room: UUID
        let hostKey: Data
        let token: UUID
    }

    private struct Entry: Decodable {
        let reservation: Reservation?
        init(from decoder: Decoder) throws {
            reservation = try? Reservation(from: decoder)
        }
    }

    private func historyFile(in directory: URL) -> URL {
        directory.appending(path: "\(rawValue)-seats-v1.json")
    }

    /// A preview must never create a token, reorder the history or repair a damaged file.
    public func savedToken(for room: NearbyService.Advertisement, in directory: URL = .applicationSupportDirectory) throws -> UUID {
        let data = try Data(contentsOf: historyFile(in: directory))
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard let seat = entries.lazy.compactMap(\.reservation).first(where: {
            $0.room == room.id && $0.hostKey == room.publicKey
        }) else { throw NearbyRoomError.joinRejected }
        return seat.token
    }

    /// A matching local seat permits a return attempt. Only the host can confirm it is still reserved.
    public func canSwitch(to room: NearbyService.Advertisement,
                          directory: URL = .applicationSupportDirectory) -> Bool {
        switch room.admission {
        case .full: return false
        case .returning: return (try? savedToken(for: room, in: directory)) != nil
        case .open, .replacement, nil: return true
        }
    }

    public func token(for room: NearbyService.Advertisement,
                      directory: URL = .applicationSupportDirectory) throws -> UUID {
        // A lobby attempt must not manufacture a reservation for a later invitation.
        switch room.admission {
        case .full: throw NearbyRoomError.joinRejected
        case .returning: return try savedToken(for: room, in: directory)
        case .open, .replacement, nil:
            return try token(room: room.id, hostKey: room.publicKey, directory: directory)
        }
    }

    public func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = historyFile(in: directory)
        var recent: [Reservation] = []
        let data: Data?
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            // Other read failures (including file protection) must leave the history intact.
            data = nil
        }
        if let raw = data {
            let entries = try? JSONDecoder().decode([Entry].self, from: raw)
            recent = entries?.compactMap(\.reservation) ?? []
            if entries?.count != recent.count {
                let backup = directory.appending(path: "\(rawValue)-seats-unreadable-\(UUID()).json")
                try raw.write(to: backup, options: [.atomic, .completeFileProtection])
            }
        }
        let seat: Reservation
        if let index = recent.firstIndex(where: { $0.room == room && $0.hostKey == hostKey }) {
            seat = recent.remove(at: index)
        } else {
            seat = Reservation(room: room, hostKey: hostKey, token: UUID())
        }
        recent.insert(seat, at: 0)
        try JSONEncoder().encode(Array(recent.prefix(24))).write(to: file, options: [.atomic, .completeFileProtection])
        return seat.token
    }
}
