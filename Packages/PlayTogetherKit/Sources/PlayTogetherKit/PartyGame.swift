import Foundation

public enum PartyGameError: Error, Equatable {
    case abandonmentRequired, staleRound
}

/// Keep the same room members across rounds. A member is a stable RoomSeat.id.
/// The wrapped game sees only its own seats, numbered from zero. For example,
/// membersBySeat [3, 1] puts member 3 in game seat 0 and member 1 in game seat 1.
/// The other members wait, including the host in this example.
public struct PartyGame<Game: RoomGame>: RoomGame {
    public enum Move: Codable, Sendable {
        case play(roundID: UUID, move: Game.Move)
        case abandon(roundID: UUID)
    }

    public struct View: Codable, Sendable {
        public let roundID: UUID
        public let gameID: String
        public let membersBySeat: [Int]
        public let isAbandoned: Bool
        /// Both fields are nil for a waiting member.
        public let playerSeat: Int?
        public let game: Game.View?

        /// Bind an input to the round displayed when the player chose it.
        public func move(_ move: Game.Move) -> Move {
            .play(roundID: roundID, move: move)
        }
    }

    public let seatCount: Int
    public let roundID: UUID
    public let gameID: String
    public let membersBySeat: [Int]
    public private(set) var game: Game
    public private(set) var isAbandoned = false

    public init(memberCount: Int, gameID: String, game: Game, membersBySeat: [Int]) throws {
        seatCount = memberCount
        roundID = UUID()
        self.gameID = gameID
        self.game = game
        self.membersBySeat = membersBySeat
        guard !gameID.isEmpty, game.seatCount >= 2, memberCount >= game.seatCount,
              Set(membersBySeat).count == membersBySeat.count,
              membersBySeat.allSatisfy((0..<memberCount).contains),
              turn != .finished else { throw RoomError.invalidConfiguration }
    }

    public func requiresPlayer(at member: Int) -> Bool { membersBySeat.contains(member) }
    public mutating func cancelOffers(involving member: Int) {
        if let seat = membersBySeat.firstIndex(of: member) { game.cancelOffers(involving: seat) }
    }
    public var decisionID: Int? { game.decisionID }
    public var turn: RoomTurn { isAbandoned ? .finished : mappedTurn(game) ?? .finished }

    private func mappedTurn(_ game: Game) -> RoomTurn? {
        guard game.seatCount == membersBySeat.count else { return nil }
        switch game.turn {
        case .player(let seat):
            guard membersBySeat.indices.contains(seat) else { return nil }
            return .player(membersBySeat[seat])
        case .simultaneous(let seats):
            guard !seats.isEmpty, seats.allSatisfy(membersBySeat.indices.contains) else { return nil }
            return .simultaneous(Set(seats.map { membersBySeat[$0] }))
        case .finished:
            return .finished
        }
    }

    public func view(for member: Int) -> View {
        let seat = membersBySeat.firstIndex(of: member)
        return View(roundID: roundID, gameID: gameID, membersBySeat: membersBySeat,
                    isAbandoned: isAbandoned, playerSeat: seat, game: seat.map { game.view(for: $0) })
    }

    public func allowsOutOfTurn(_ move: Move, by member: Int) -> Bool {
        switch move {
        case .abandon: return member == 0
        case .play(_, let input):
            guard let seat = membersBySeat.firstIndex(of: member) else { return false }
            return game.allowsOutOfTurn(input, by: seat)
        }
    }

    public mutating func apply(_ move: Move, by member: Int) throws {
        guard turn != .finished else { throw RoomError.notPlaying }
        switch move {
        case .abandon(let id):
            // An on-turn guest can reach apply without going through allowsOutOfTurn.
            guard member == 0 else { throw RoomError.outOfTurn }
            guard id == roundID else { throw PartyGameError.staleRound }
            isAbandoned = true
        case .play(let id, let input):
            guard id == roundID else { throw PartyGameError.staleRound }
            guard let seat = membersBySeat.firstIndex(of: member) else { throw RoomError.outOfTurn }
            var next = game
            try next.apply(input, by: seat)
            guard mappedTurn(next) != nil else { throw RoomError.invalidConfiguration }
            game = next
        }
    }
}

public extension NearbyRoomSession {
    /// The host can rematch, rotate seats or switch games without changing channels.
    /// Omit membersBySeat to retain the previous order. To replace a live game,
    /// pass its roundID only after the host has confirmed abandoning that round.
    /// The room waits in the lobby if any newly assigned player is absent.
    func startNextRound<Round: RoomGame>(gameID: String, game: Round, membersBySeat: [Int]? = nil,
                                         abandoning roundID: UUID? = nil) throws where Game == PartyGame<Round> {
        guard let room = hostRoom else { throw NearbyRoomError.unavailable }
        let current = room.game
        if let roundID, roundID != current.roundID { throw PartyGameError.staleRound }
        // Check the entire new seating and opening turn before ending the current game.
        let next = try PartyGame(memberCount: current.seatCount, gameID: gameID, game: game,
                                 membersBySeat: membersBySeat ?? current.membersBySeat)
        if room.phase == .playing, roundID == nil { throw PartyGameError.abandonmentRequired }
        try rematch(game: next, endingWith: room.phase == .playing ? .abandon(roundID: current.roundID) : nil)
    }
}
