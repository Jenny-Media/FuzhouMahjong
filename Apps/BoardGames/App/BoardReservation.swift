import Foundation
import PlayTogetherKit
import PlayTogetherUI

enum BoardNickname {
    static func clean(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        for character in trimmed.prefix(18) {
            guard result.utf8.count + character.utf8.count <= 240 else { break }
            result.append(character)
        }
        return result.isEmpty ? GameLanguage.text("棋友") : result
    }
}

enum BoardReservation {
    static func token(for room: NearbyService.Advertisement) throws -> UUID {
        try token(room: room.id, hostKey: room.publicKey, directory: .applicationSupportDirectory)
    }

    static func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try NearbySeatHistory.board.token(room: room, hostKey: hostKey, directory: directory)
    }
}
