import GoCore
import BoardKit
import ChessCore
import PlayTogetherKit
import XiangqiCore

/// Two-player board games share consent, turn ownership and rematch behavior.
protocol DuelBoard: Codable, Sendable, Equatable {
    associatedtype Side: Equatable
    associatedtype Input: Codable & Sendable
    init()
    var turn: Side? { get }
    var moves: [Input] { get }
    func side(for seat: Int) -> Side
    mutating func play(_ move: Input, by side: Side) -> Bool
    mutating func resign(_ side: Side) -> Bool
    var allowedOffers: Set<BoardAgreement.Kind> { get }
    mutating func cancelScoreApproval()
    mutating func agreeDraw() -> Bool
    mutating func undo() -> Bool
    mutating func rematch() -> Bool
}

extension DuelBoard {
    var allowedOffers: Set<BoardAgreement.Kind> { [.undo, .draw] }
    mutating func cancelScoreApproval() {}
}

typealias GoMatch = DuelMatch<GoGame>

extension GoGame: DuelBoard {
    func side(for seat: Int) -> GoSide { seat == blackSeat ? .black : .white }
    var allowedOffers: Set<BoardAgreement.Kind> { canUndo ? [.undo] : [] }
    mutating func agreeDraw() -> Bool { false }
}

extension XiangqiGame: DuelBoard {
    func side(for seat: Int) -> XiangqiSide { seat == redSeat ? .red : .black }
}

extension ChessGame: DuelBoard {
    func side(for seat: Int) -> ChessSide { seat == whiteSeat ? .white : .black }
}

typealias XiangqiMatch = DuelMatch<XiangqiGame>
typealias ChessMatch = DuelMatch<ChessGame>

/// Keep the original Xiangqi wire keys for moves, the board and pending offers.
struct DuelMatch<Game: DuelBoard>: RoomGame, Equatable {
    enum Move: Codable, Sendable {
        case play(Game.Input)
        case agreement(BoardAgreement.Action)
    }

    enum Invalid: Error { case action }
    private(set) var board: Game
    init(board: Game = Game()) { self.board = board }
    private var agreement = BoardAgreement()
    var proposal: BoardAgreement.Proposal? { agreement.pending }

    var seatCount: Int { 2 }
    var turn: RoomTurn {
        guard let side = board.turn else { return .finished }
        return .player(side == board.side(for: 0) ? 0 : 1)
    }

    func view(for seat: Int) -> Self { self }

    mutating func cancelOffers(involving seat: Int) {
        agreement.positionChanged()
        board.cancelScoreApproval()
    }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .agreement = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        guard (0..<seatCount).contains(seat) else { throw Invalid.action }
        let side = board.side(for: seat)
        switch move {
        case .play(let input):
            guard board.play(input, by: side) else { throw Invalid.action }
            agreement.positionChanged()
        case .agreement(let action):
            if case .request(.undo) = action, turn == .player(seat) { throw Invalid.action }
            var decision = agreement
            let effect = try decision.apply(action, by: seat, moveCount: board.moves.count,
                                            playing: board.turn != nil, permitted: board.allowedOffers)
            switch effect {
            case .none: break
            case .undo: guard board.undo() else { throw Invalid.action }
            case .draw: guard board.agreeDraw() else { throw Invalid.action }
            case .resign: guard board.resign(side) else { throw Invalid.action }
            }
            agreement = decision
        }
    }

    mutating func undoPracticeTurn() throws {
        var prior = board
        guard turn == .player(0), prior.undo(), prior.undo() else { throw Invalid.action }
        board = prior
        agreement.positionChanged()
    }

    func nextRound() throws -> Self {
        var game = self
        guard game.board.rematch() else { throw Invalid.action }
        game.agreement.positionChanged()
        return game
    }
}
