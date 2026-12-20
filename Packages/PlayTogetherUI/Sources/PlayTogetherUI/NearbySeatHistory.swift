import Foundation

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

    public func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "\(rawValue)-seats-v1.json")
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
