import BigTwoCore
import CardKit
import PlayTogetherKit

/// A guest receives its own cards and the public sequence of plays.
struct CardPosition: Codable, Equatable, Sendable {
    let visible: BigTwoView
    let humanCount: Int
}

/// Only the host or a solo practice session retains the complete deal.
struct CardMatch: RoomGame, Equatable {
    private(set) var board: BigTwoGame
    let humanCount: Int

    init(humanCount: Int = 4) {
        self.humanCount = min(4, max(1, humanCount))
        board = BigTwoGame()
    }

    #if DEBUG
    init(practiceSeed: UInt64) {
        humanCount = 1
        board = BigTwoGame(seed: practiceSeed)
    }
    #endif

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        humanCount = try fields.decode(Int.self, forKey: .humanCount)
        guard (1...4).contains(humanCount) else { throw RoomError.invalidConfiguration }
        board = try fields.decode(BigTwoGame.self, forKey: .board)
    }

    var seatCount: Int { 4 }
    var advertisedTitle: String { "big-two.\(humanCount)" }
    var lobbyTitle: String? { advertisedTitle }
    var turn: RoomTurn { board.turn.map(RoomTurn.player) ?? .finished }

    func view(for seat: Int) -> CardPosition {
        CardPosition(visible: board.view(for: seat), humanCount: humanCount)
    }

    mutating func apply(_ move: BigTwoMove, by seat: Int) throws {
        guard board.play(move, by: seat) else { throw CardError.invalidPlay }
    }

    // Permanent changes to seat ownership end the previous group's series.
    // A reconnect using the same reservation bypasses this hook.
    mutating func cancelOffers(involving seat: Int) {
        board.startNewSeries()
    }

    func nextRound() throws -> CardMatch {
        guard let next = board.nextRound() else { throw RoomError.notReady }
        var match = self
        match.board = next
        return match
    }

    static func room(host: String, humanCount: Int, computerName: String) throws -> GameRoom<CardMatch> {
        guard (2...4).contains(humanCount) else { throw RoomError.invalidConfiguration }
        let match = Self(humanCount: humanCount)
        var room = try GameRoom(game: match, hostName: host, allowsComputers: humanCount < match.seatCount)
        for seat in humanCount..<match.seatCount {
            try room.addComputer(at: seat, name: "\(computerName) \(seat - humanCount + 1)")
        }
        return room
    }
}

typealias CardSession = NearbyRoomSession<CardMatch>

extension CardSession {
    static func forCards(recovery: NearbyHostRecovery? = nil) -> CardSession {
        CardSession(service: CardInvite.service, gameID: "big-two.4", hostRecovery: recovery,
                    additionalGameIDs: ["big-two.2", "big-two.3"], advertisedGame: { $0.advertisedTitle })
    }

    /// Discard a computer decision if the table changed while it was thinking.
    func submitCardComputer(_ move: BigTwoMove, at seat: Int, revision: Int) throws {
        guard let room = hostRoom else { throw NearbyRoomError.unavailable }
        guard room.revision == revision else { throw RoomError.staleRevision }
        try submitComputer(move, at: seat)
    }
}
