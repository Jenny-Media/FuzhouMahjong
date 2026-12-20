import BoardKit
import Foundation
import GomokuCore
import PlayTogetherKit
import XiangqiCore
import StarCore
import JunqiCore

enum BoardTitle: String, CaseIterable, Sendable {
    case gomoku, xiangqi, star, junqi

    func newRound(players: Int = 2, computers: Int = 0, variant: JunqiVariant = .flip) -> BoardRound {
        switch self {
        case .gomoku: .gomoku(GomokuMatch())
        case .xiangqi: .xiangqi(XiangqiMatch())
        case .star: .star(StarMatch(players: players, computers: computers))
        case .junqi: .junqi(JunqiGame(variant: variant))
        }
    }
}

/// Wrap the rules, projection and input independently. Original Gomoku saves,
/// room checkpoints and messages retain their flat, untagged representation.
enum BoardPayload<G: Codable & Sendable, X: Codable & Sendable, S: Codable & Sendable, J: Codable & Sendable>: Codable, Sendable {
    case gomoku(G)
    case xiangqi(X)
    case star(S)
    case junqi(J)

    private enum Keys: CodingKey { case xiangqi, star, junqi }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        if values.contains(.junqi) {
            self = .junqi(try values.decode(J.self, forKey: .junqi))
        } else if values.contains(.star) {
            self = .star(try values.decode(S.self, forKey: .star))
        } else if values.contains(.xiangqi) {
            self = .xiangqi(try values.decode(X.self, forKey: .xiangqi))
        } else {
            self = .gomoku(try G(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .gomoku(let value): try value.encode(to: encoder)
        case .junqi(let value):
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(value, forKey: .junqi)
        case .star(let value):
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(value, forKey: .star)
        case .xiangqi(let value):
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(value, forKey: .xiangqi)
        }
    }

    var title: BoardTitle {
        switch self {
        case .gomoku: .gomoku
        case .xiangqi: .xiangqi
        case .star: .star
        case .junqi: .junqi
        }
    }
}

extension BoardPayload: Equatable where G: Equatable, X: Equatable, S: Equatable, J: Equatable {}

typealias BoardRound = BoardPayload<GomokuMatch, XiangqiMatch, StarMatch, JunqiGame>
typealias BoardPosition = BoardPayload<GomokuMatch.VisibleState, XiangqiMatch, StarMatch, JunqiView>
typealias BoardMove = BoardPayload<GomokuMatch.Move, XiangqiMatch.Move, StarMatch.Move, JunqiMove>
typealias BoardSession = NearbyRoomSession<BoardRound>

extension BoardPayload: RoomGame where G == GomokuMatch, X == XiangqiMatch, S == StarMatch, J == JunqiGame {
    var seatCount: Int {
        if case .star(let match) = self { return match.seatCount }
        if case .junqi(let game) = self { return game.seatCount }
        return 2
    }

    var advertisedTitle: String {
        if case .star(let match) = self { return match.advertisedTitle }
        if case .junqi(let game) = self { return "junqi." + game.variant.rawValue }
        return title.rawValue
    }

    var turn: RoomTurn {
        switch self {
        case .gomoku(let match): match.turn
        case .xiangqi(let match): match.turn
        case .star(let match): match.turn
        case .junqi(let game): game.turn.map(RoomTurn.player) ?? .finished
        }
    }

    func view(for seat: Int) -> BoardPosition {
        switch self {
        case .gomoku(let game): .gomoku(game.view(for: seat))
        case .xiangqi(let game): .xiangqi(game.view(for: seat))
        case .star(let game): .star(game.view(for: seat))
        case .junqi(let game): .junqi(game.view(for: seat))
        }
    }

    mutating func cancelOffers(involving seat: Int) {
        switch self {
        case .gomoku(var game):
            game.cancelOffers(involving: seat)
            self = .gomoku(game)
        case .star, .junqi: break
        case .xiangqi(var game):
            game.cancelOffers(involving: seat)
            self = .xiangqi(game)
        }
    }

    func allowsOutOfTurn(_ move: BoardMove, by seat: Int) -> Bool {
        switch (self, move) {
        case (.gomoku(let game), .gomoku(let input)): game.allowsOutOfTurn(input, by: seat)
        case (.xiangqi(let game), .xiangqi(let input)): game.allowsOutOfTurn(input, by: seat)
        case (.star(let game), .star(let input)): game.allowsOutOfTurn(input, by: seat)
        default: false
        }
    }

    mutating func apply(_ move: BoardMove, by seat: Int) throws {
        switch (self, move) {
        case (.gomoku(var game), .gomoku(let input)):
            try game.apply(input, by: seat)
            self = .gomoku(game)
        case (.xiangqi(var game), .xiangqi(let input)):
            try game.apply(input, by: seat)
            self = .xiangqi(game)
        case (.star(var game), .star(let input)):
            try game.apply(input, by: seat)
            self = .star(game)
        case (.junqi(var game), .junqi(let input)):
            guard game.play(input, by: seat) else { throw RoomError.staleRevision }
            self = .junqi(game)
        default: throw RoomError.staleRevision
        }
    }

    mutating func undoPracticeTurn() throws {
        switch self {
        case .gomoku(var game):
            try game.undoPracticeTurn()
            self = .gomoku(game)
        case .xiangqi(var game):
            try game.undoPracticeTurn()
            self = .xiangqi(game)
        case .star(var game):
            try game.undoPracticeTurn()
            self = .star(game)
        case .junqi: throw RoomError.invalidConfiguration
        }
    }

    var canUndoPractice: Bool {
        var candidate = self
        return (try? candidate.undoPracticeTurn()) != nil
    }

    func computerMove() -> BoardMove? {
        switch self {
        case .gomoku(let game): game.board.computerMove().map { .gomoku(.place($0)) }
        case .xiangqi(let game): game.board.computerMove().map { .xiangqi(.play($0)) }
        case .star(let game): game.board.computerMove().map { .star(.play($0)) }
        case .junqi(let game): game.computerMove().map(BoardMove.junqi)
        }
    }

    func nextRound() throws -> BoardRound {
        switch self {
        case .gomoku(let game): .gomoku(try game.nextRound())
        case .xiangqi(let game): .xiangqi(try game.nextRound())
        case .star(let game): .star(try game.nextRound())
        case .junqi(let game): .junqi(game.nextRound())
        }
    }
}

extension BoardPosition {
    var firstSeat: Int {
        switch self {
        case .gomoku(let view): view.board.blackSeat
        case .star(let game): game.board.startingSeat
        case .junqi(let view): view.startingSeat
        case .xiangqi(let game): game.board.redSeat
        }
    }

    var moveCount: Int {
        switch self {
        case .gomoku(let view): view.board.moves.count
        case .xiangqi(let game): game.board.moves.count
        case .star(let game): game.board.moves.count
        case .junqi(let view): view.moveCount
        }
    }

    var activeSeat: Int? {
        switch self {
        case .gomoku(let view): view.board.turn.map { $0 == .black ? firstSeat : 1 - firstSeat }
        case .star(let game): game.board.turn
        case .junqi(let view): view.turn
        case .xiangqi(let game): game.board.turn.map { $0 == .red ? firstSeat : 1 - firstSeat }
        }
    }

    var proposal: BoardAgreement.Proposal? {
        switch self {
        case .gomoku(let view): view.proposal
        case .star, .junqi: nil
        case .xiangqi(let game): game.proposal
        }
    }

    func offer(_ action: BoardAgreement.Action) -> BoardMove? {
        switch self {
        case .gomoku:
            if case .resign = action { return .gomoku(.resign) }
            return .gomoku(.agreement(action))
        case .xiangqi: return .xiangqi(.agreement(action))
        case .star: return .star(.agreement(action))
        case .junqi:
            guard case .resign = action else { return nil }
            return .junqi(.resign)
        }
    }
}

extension BoardSession {
    @MainActor
    static func forBoards(recovery: NearbyHostRecovery? = nil) -> BoardSession {
        BoardSession(service: BoardInvite.service, gameID: BoardTitle.gomoku.rawValue,
                     hostRecovery: recovery, features: [GomokuMatch.undoFeature],
                     additionalGameIDs: [BoardTitle.xiangqi.rawValue], advertisedGame: { $0.title.rawValue })
    }
}
