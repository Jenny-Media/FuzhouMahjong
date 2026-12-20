import Foundation
import PlayTogetherKit
import PlayTogetherUI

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

enum CardReservation {
    static func token(for room: NearbyService.Advertisement) throws -> UUID {
        try token(room: room.id, hostKey: room.publicKey, directory: .applicationSupportDirectory)
    }

    static func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try NearbySeatHistory.card.token(room: room, hostKey: hostKey, directory: directory)
    }
}
