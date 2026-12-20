import Foundation
import PlayTogetherKit

enum CardNickname {
    static func label(for seat: RoomSeat, among seats: [RoomSeat]) -> String {
        guard let name = seat.name, !name.isEmpty else { return String(localized: "玩家 \(seat.id + 1)") }
        guard seats.contains(where: { $0.id != seat.id && $0.name == name }) else { return name }
        return "\(seat.id + 1) · \(name)"
    }

    static func clean(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        for character in trimmed.prefix(18) {
            guard result.utf8.count + character.utf8.count <= 240 else { break }
            result.append(character)
        }
        return result.isEmpty ? String(localized: "牌友") : result
    }
}

/// Keep a small guest history. Trying a different host must not replace a previous reservation.
struct CardReservation: Codable {
    let room: UUID
    let hostKey: Data
    let token: UUID

    private struct Entry: Decodable {
        let reservation: CardReservation?
        init(from decoder: Decoder) throws {
            reservation = try? CardReservation(from: decoder)
        }
    }

    static func token(for room: NearbyService.Advertisement) throws -> UUID {
        try token(room: room.id, hostKey: room.publicKey, directory: .applicationSupportDirectory)
    }

    static func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "card-seats-v1.json")
        var recent: [Self] = []
        if FileManager.default.fileExists(atPath: file.path) {
            // A locked device must never turn a read failure into an empty history.
            let raw = try Data(contentsOf: file)
            let entries = try? JSONDecoder().decode([Entry].self, from: raw)
            recent = entries?.compactMap(\.reservation) ?? []
            if entries?.count != recent.count {
                let backup = directory.appending(path: "card-seats-unreadable-\(UUID()).json")
                try raw.write(to: backup, options: [.atomic, .completeFileProtection])
            }
        }
        let seat: Self
        if let index = recent.firstIndex(where: { $0.room == room && $0.hostKey == hostKey }) {
            seat = recent.remove(at: index)
        } else {
            seat = Self(room: room, hostKey: hostKey, token: UUID())
        }
        recent.insert(seat, at: 0)
        try JSONEncoder().encode(Array(recent.prefix(24))).write(to: file, options: [.atomic, .completeFileProtection])
        return seat.token
    }
}
