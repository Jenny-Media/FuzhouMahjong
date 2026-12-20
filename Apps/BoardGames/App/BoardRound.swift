import BoardKit
import Foundation
import GomokuCore
import PlayTogetherKit
import XiangqiCore

enum BoardTitle: String, CaseIterable, Sendable {
    case gomoku, xiangqi

    func newRound() -> BoardRound {
        switch self {
        case .gomoku: .gomoku(GomokuMatch())
        case .xiangqi: .xiangqi(XiangqiMatch())
        }
    }
}

/// Wrap the rules, projection and input independently. Original Gomoku saves,
/// room checkpoints and messages retain their flat, untagged representation.
enum BoardPayload<G: Codable & Sendable, X: Codable & Sendable>: Codable, Sendable {
    case gomoku(G)
    case xiangqi(X)

    private enum Keys: CodingKey { case xiangqi }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        if values.contains(.xiangqi) {
            self = .xiangqi(try values.decode(X.self, forKey: .xiangqi))
        } else {
            self = .gomoku(try G(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .gomoku(let value): try value.encode(to: encoder)
        case .xiangqi(let value):
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(value, forKey: .xiangqi)
        }
    }

    var title: BoardTitle {
        switch self {
        case .gomoku: .gomoku
        case .xiangqi: .xiangqi
        }
    }
}

extension BoardPayload: Equatable where G: Equatable, X: Equatable {}

typealias BoardRound = BoardPayload<GomokuMatch, XiangqiMatch>
typealias BoardPosition = BoardPayload<GomokuMatch.VisibleState, XiangqiMatch>
typealias BoardMove = BoardPayload<GomokuMatch.Move, XiangqiMatch.Move>
typealias BoardSession = NearbyRoomSession<BoardRound>

extension BoardPayload: RoomGame where G == GomokuMatch, X == XiangqiMatch {
    var seatCount: Int { 2 }
    var turn: RoomTurn {
        switch self {
        case .gomoku(let match): match.turn
        case .xiangqi(let match): match.turn
        }
    }

    func view(for seat: Int) -> BoardPosition {
        switch self {
        case .gomoku(let game): .gomoku(game.view(for: seat))
        case .xiangqi(let game): .xiangqi(game.view(for: seat))
        }
    }

    mutating func cancelOffers(involving seat: Int) {
        switch self {
        case .gomoku(var game):
            game.cancelOffers(involving: seat)
            self = .gomoku(game)
        case .xiangqi(var game):
            game.cancelOffers(involving: seat)
            self = .xiangqi(game)
        }
    }

    func allowsOutOfTurn(_ move: BoardMove, by seat: Int) -> Bool {
        switch (self, move) {
        case (.gomoku(let game), .gomoku(let input)): game.allowsOutOfTurn(input, by: seat)
        case (.xiangqi(let game), .xiangqi(let input)): game.allowsOutOfTurn(input, by: seat)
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
        }
    }

    func computerMove() -> BoardMove? {
        switch self {
        case .gomoku(let game): game.board.computerMove().map { .gomoku(.place($0)) }
        case .xiangqi(let game): game.board.computerMove().map { .xiangqi(.play($0)) }
        }
    }

    func nextRound() throws -> BoardRound {
        switch self {
        case .gomoku(let game): .gomoku(try game.nextRound())
        case .xiangqi(let game): .xiangqi(try game.nextRound())
        }
    }
}

extension BoardPosition {
    var firstSeat: Int {
        switch self {
        case .gomoku(let view): view.board.blackSeat
        case .xiangqi(let game): game.board.redSeat
        }
    }

    var moveCount: Int {
        switch self {
        case .gomoku(let view): view.board.moves.count
        case .xiangqi(let game): game.board.moves.count
        }
    }

    var activeSeat: Int? {
        switch self {
        case .gomoku(let view): view.board.turn.map { $0 == .black ? firstSeat : 1 - firstSeat }
        case .xiangqi(let game): game.board.turn.map { $0 == .red ? firstSeat : 1 - firstSeat }
        }
    }

    var proposal: BoardAgreement.Proposal? {
        switch self {
        case .gomoku(let view): view.proposal
        case .xiangqi(let game): game.proposal
        }
    }

    func offer(_ action: BoardAgreement.Action) -> BoardMove {
        switch self {
        case .gomoku:
            if case .resign = action { return .gomoku(.resign) }
            return .gomoku(.agreement(action))
        case .xiangqi: return .xiangqi(.agreement(action))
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
