import Foundation
import PlayTogetherKit

enum BoardNickname {
    static func clean(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        for character in trimmed.prefix(18) {
            guard result.utf8.count + character.utf8.count <= 240 else { break }
            result.append(character)
        }
        return result.isEmpty ? String(localized: "棋友") : result
    }
}

/// Keep a small guest history. Trying a different host must not replace a previous reservation.
struct BoardReservation: Codable {
    let room: UUID
    let hostKey: Data
    let token: UUID

    static func token(for room: NearbyService.Advertisement) throws -> UUID {
        try token(room: room.id, hostKey: room.publicKey, directory: .applicationSupportDirectory)
    }

    static func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "board-seats-v1.json")
        var recent: [Self] = []
        if FileManager.default.fileExists(atPath: file.path) {
            recent = try JSONDecoder().decode([Self].self, from: Data(contentsOf: file))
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
