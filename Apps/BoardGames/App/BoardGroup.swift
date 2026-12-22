import GoCore
import ChessCore
import GomokuCore
import StarCore
import XiangqiCore
import Foundation
import JunqiCore
import PlayTogetherKit
import PlayTogetherUI

/// Keep direct games in their original wire and checkpoint format. Only
/// group rooms add a round ID and a map from player seats to room members.
enum BoardEnvelope<Direct: Codable & Sendable, Group: Codable & Sendable>: Codable, Sendable {
    case direct(Direct)
    case party(Group)

    private enum Keys: CodingKey { case party }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        if values.contains(.party) {
            self = .party(try values.decode(Group.self, forKey: .party))
        } else {
            self = .direct(try Direct(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .direct(let value): try value.encode(to: encoder)
        case .party(let value):
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(value, forKey: .party)
        }
    }
}

typealias BoardGroup = BoardEnvelope<BoardRound, PartyGame<BoardRound>>
typealias GroupPosition = BoardEnvelope<BoardPosition, BoardPartyView>
typealias GroupMove = BoardEnvelope<BoardMove, PartyGame<BoardRound>.Move>
typealias GroupSession = NearbyRoomSession<BoardGroup>

/// Keep the existing party fields at their original wire level. Older guests
/// ignore the optional public board. Older hosts still provide a waiting hall.
struct BoardPartyView: Codable, Sendable {
    let base: PartyGame<BoardRound>.View
    let spectator: BoardPosition?
    private enum Keys: CodingKey { case spectator }

    init(_ base: PartyGame<BoardRound>.View, spectator: BoardPosition? = nil) {
        self.base = base
        self.spectator = spectator
    }

    init(from decoder: Decoder) throws {
        base = try PartyGame<BoardRound>.View(from: decoder)
        let fields = try decoder.container(keyedBy: Keys.self)
        spectator = try fields.decodeIfPresent(BoardPosition.self, forKey: .spectator)
    }

    func encode(to encoder: Encoder) throws {
        try base.encode(to: encoder)
        if let spectator {
            var fields = encoder.container(keyedBy: Keys.self)
            try fields.encode(spectator, forKey: .spectator)
        }
    }
}

extension GroupPosition {
    var spectator: BoardPosition? {
        guard case .party(let view) = self, view.base.playerSeat == nil, view.base.game == nil else { return nil }
        return view.spectator
    }

    /// Only a seated player can receive a playable position.
    var position: BoardPosition? {
        switch self {
        case .direct(let board): board
        case .party(let view): view.base.game
        }
    }

    var membersBySeat: [Int] {
        switch self {
        case .direct: [0, 1]
        case .party(let view): view.base.membersBySeat
        }
    }

    func playerSeat(for member: Int) -> Int? { membersBySeat.firstIndex(of: member) }

    func move(_ input: BoardMove) -> GroupMove {
        switch self {
        case .direct: .direct(input)
        case .party(let view): .party(view.base.move(input))
        }
    }
}

extension BoardEnvelope: RoomGame where Direct == BoardRound, Group == PartyGame<BoardRound> {
    static func party(round: BoardRound, membersBySeat: [Int]) throws -> BoardGroup {
        .party(try PartyGame(memberCount: 6, gameID: round.title.rawValue, game: round,
                             membersBySeat: membersBySeat))
    }

    /// Slots 0...5 belong to people. The last four exist only for this round's computers.
    static func unified(round: BoardRound, humans: [Int]) throws -> BoardGroup {
        let bots = round.seatCount - humans.count
        guard humans.count >= 2, humans.allSatisfy({ (0..<6).contains($0) }),
              (0...4).contains(bots), round.title != .junqi || humans.contains(0),
              GroupSetup(advertisement: "room." + round.advertisedTitle)?.computers == bots
        else { throw RoomError.invalidConfiguration }
        return .party(try PartyGame(memberCount: 10, gameID: round.title.rawValue, game: round,
                                    membersBySeat: humans + Array(6..<(6 + bots))))
    }

    var unseatedView: GroupPosition? {
        guard case .party(let party) = self, party.seatCount == 10 else { return nil }
        return .party(BoardPartyView(party.view(for: -1)))
    }

    var publicOutcome: RoomOutcome? {
        guard turn == .finished else { return nil }
        let seats = membersBySeat
        func win(_ first: Int, _ firstWon: Bool) -> RoomOutcome {
            .won([seats[firstWon ? first : 1 - first]])
        }
        switch round {
        case .gomoku(let match):
            return match.board.winner.map { win(match.board.blackSeat, $0 == .black) } ?? .draw
        case .go(let match):
            return match.board.winner.map { win(match.board.blackSeat, $0 == .black) } ?? .draw
        case .chess(let match):
            return match.board.winner.map { win(match.board.whiteSeat, $0 == .white) } ?? .draw
        case .xiangqi(let match):
            return match.board.winner.map { win(match.board.redSeat, $0 == .red) } ?? .draw
        case .junqi(let match):
            guard case .win(let player) = match.result else { return .draw }
            return .won(seats.count == 4 ? [seats[player], seats[(player + 2) % 4]] : [seats[player]])
        case .star(let match):
            if case .resigned(let player) = match.board.outcome { return .resigned(seats[player]) }
            return match.board.winner.map { .won([seats[$0]]) } ?? .draw
        }
    }

    var publicResult: GroupPosition? {
        guard round.title == .gomoku, turn == .finished else { return nil }
        return .direct(round.view(for: 0))
    }

    var round: BoardRound {
        switch self {
        case .direct(let game): game
        case .party(let party): party.game
        }
    }

    var membersBySeat: [Int] {
        switch self {
        case .direct: [0, 1]
        case .party(let party): party.membersBySeat
        }
    }

    var advertisedTitle: String {
        switch self {
        case .direct(let game): game.advertisedTitle
        case .party(let party): (party.seatCount == 10 ? "room." : "party.") + party.game.advertisedTitle
        }
    }

    var lobbyTitle: String? {
        if case .party = self { return advertisedTitle }
        return nil
    }

    var fillActiveSeatsFirst: Bool { true }

    func rematchRound() throws -> BoardGroup {
        try switching(to: round.nextRound(), membersBySeat: membersBySeat)
    }

    /// Preserve the outer capacity and every member's reservation. A group
    /// switch creates a fresh round ID even when the same players rematch.
    func switching(to game: BoardRound, membersBySeat: [Int]) throws -> BoardGroup {
        switch self {
        case .direct:
            guard game.title != .star, game.title != .junqi, membersBySeat == [0, 1] else { throw RoomError.invalidConfiguration }
            return .direct(game)
        case .party:
            return try .party(round: game, membersBySeat: membersBySeat)
        }
    }

    var seatCount: Int {
        switch self {
        case .direct(let game): game.seatCount
        case .party(let party): party.seatCount
        }
    }

    var turn: RoomTurn {
        switch self {
        case .direct(let game): game.turn
        case .party(let party): party.turn
        }
    }

    var decisionID: Int? { round.decisionID }

    func requiresPlayer(at member: Int) -> Bool {
        switch self {
        case .direct(let game): game.requiresPlayer(at: member)
        case .party(let party): party.requiresPlayer(at: member)
        }
    }

    func view(for member: Int) -> GroupPosition {
        switch self {
        case .direct(let game): return .direct(game.view(for: member))
        case .party(let party):
            let base = party.view(for: member)
            guard party.seatCount == 10, (0..<6).contains(member),
                  base.playerSeat == nil else {
                return .party(BoardPartyView(base))
            }
            // GameRoom sends unseatedView to replacements and late arrivals.
            // Existing members can follow the last move. Finished Gomoku already
            // travels in publicResult, so avoid duplicating its history.
            if party.turn == .finished, case .gomoku = party.game {
                return .party(BoardPartyView(base))
            }
            let board: BoardPosition?
            switch party.game {
            case .junqi(let game):
                board = game.deploying ? nil : .junqi(game.view(for: nil))
            case .gomoku, .xiangqi, .go, .chess, .star:
                board = party.game.view(for: 0)
            }
            return .party(BoardPartyView(base, spectator: board))
        }
    }

    mutating func cancelOffers(involving member: Int) {
        switch self {
        case .direct(var game):
            game.cancelOffers(involving: member)
            self = .direct(game)
        case .party(var party):
            party.cancelOffers(involving: member)
            self = .party(party)
        }
    }

    func allowsOutOfTurn(_ move: GroupMove, by member: Int) -> Bool {
        switch (self, move) {
        case (.direct(let game), .direct(let input)): game.allowsOutOfTurn(input, by: member)
        case (.party(let party), .party(let input)): party.allowsOutOfTurn(input, by: member)
        default: false
        }
    }

    mutating func apply(_ move: GroupMove, by member: Int) throws {
        switch (self, move) {
        case (.direct(var game), .direct(let input)):
            try game.apply(input, by: member)
            self = .direct(game)
        case (.party(var party), .party(let input)):
            try party.apply(input, by: member)
            self = .party(party)
        default: throw RoomError.staleRevision
        }
    }
}

extension GroupSession {
    static func forGroups(recovery: NearbyHostRecovery? = nil) -> GroupSession {
        var titles: Set<String> = ["xiangqi", "chess", "party.gomoku", "party.xiangqi", "party.chess"]
        for size in GoSize.allCases {
            titles.insert("go.\(size.rawValue)")
            titles.insert("party.go.\(size.rawValue)")
        }
        for variant in JunqiVariant.allCases { titles.insert("party.junqi." + variant.rawValue) }
        for count in [2, 3, 4, 6] {
            for bots in 0..<count { titles.insert("party.star.\(count).\(bots)") }
        }
        let supported = titles.filter { $0.hasPrefix("party.") }.compactMap { id -> String? in
            guard let setup = GroupSetup(advertisement: id), setup.players - setup.computers >= 2 else { return nil }
            return setup.unifiedTitle
        }
        titles.formUnion(supported)
        return GroupSession(service: BoardInvite.service, gameID: BoardTitle.gomoku.rawValue,
                            hostRecovery: recovery, features: [GomokuMatch.undoFeature],
                            additionalGameIDs: titles, advertisedGame: { $0.advertisedTitle })
    }

    func submitBoardMove(_ move: BoardMove) throws {
        guard let view = snapshot?.game, view.position != nil else { throw NearbyRoomError.unavailable }
        try submit(view.move(move))
    }

    /// Use the computer's game seat, even when the host is waiting. Pass the
    /// revision captured before computing a move off the main actor.
    func submitBoardComputer(_ move: BoardMove, at seat: Int, revision: Int? = nil) throws {
        guard let room = hostRoom else { throw NearbyRoomError.unavailable }
        if let revision, (room.unified?.playRevision ?? room.revision) != revision { throw RoomError.staleRevision }
        let members = room.game.membersBySeat
        guard members.indices.contains(seat) else { throw RoomError.unavailableSeat }
        let member = members[seat]
        try submitComputer(room.game.view(for: member).move(move), at: member)
    }
}
