import Foundation
import PlayTogetherKit
import PlayTogetherUI

enum BoardReservation {
    static func token(for room: NearbyService.Advertisement) throws -> UUID {
        try NearbySeatHistory.board.token(for: room)
    }

    static func token(room: UUID, hostKey: Data, directory: URL) throws -> UUID {
        try NearbySeatHistory.board.token(room: room, hostKey: hostKey, directory: directory)
    }
}
