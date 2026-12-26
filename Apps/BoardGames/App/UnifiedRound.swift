import Foundation
import PlayTogetherKit
import PlayTogetherUI

extension GameRoom where Game == BoardGroup {
    static func gathering(_ round: BoardRound, host: String) throws -> Self {
        let game = try BoardGroup.unified(round: round, humans: Array(0..<round.seatCount))
        return try Self(game: game, hostName: host, allowsComputers: true, humanCapacity: 6)
    }

    /// Compare identities, not just the room numbers that may since have been reused.
    var returningPlayers: [Int]? {
        guard let state = unified, phase == .finished, let result = hostSnapshot.resultSeats else { return nil }
        let people = game.membersBySeat.filter { $0 < state.capacity }
        guard people.allSatisfy({ id in
            let member = seats[id]
            return member.membershipID != nil && member.membershipID == result[id].membershipID &&
                (member.status == .host || member.status == .connected) && state.preferences[id]?.resting != true
        }) else { return nil }
        return people
    }
}

extension GroupSession {
    func configureLobby(_ setup: GroupSetup, expected room: GameRoom<BoardGroup>) throws {
        guard setup.computers == 0 else { throw RoomError.invalidConfiguration }
        // Replacing an unchanged lobby would invalidate the host's choice of who goes first.
        if setup.unifiedTitle == room.game.advertisedTitle {
            guard status == .hosting, let current = hostRoom, current.id == room.id,
                  current.revision == room.revision, current.phase == .lobby, current.unified != nil
            else { throw RoomError.notReady }
            return
        }
        let next = try BoardGroup.unified(round: setup.round, humans: Array(0..<setup.players))
        try configureUnifiedLobby(next, expected: room)
    }

    func startUnified(setup: GroupSetup, members: [Int], expected room: GameRoom<BoardGroup>) throws {
        guard room.unified != nil, members.count == setup.players - setup.computers else {
            throw RoomError.invalidConfiguration
        }
        let repeatRound = room.game.advertisedTitle == setup.unifiedTitle && room.returningPlayers == members
        let round = try repeatRound ? room.game.round.nextRound() : setup.round
        let next = try BoardGroup.unified(round: round, humans: members)
        let computers = (0..<setup.computers).map { GameLanguage.text("电脑") + " \($0 + 1)" }
        try startUnifiedRound(next, expected: room, computers: computers)
    }
}
