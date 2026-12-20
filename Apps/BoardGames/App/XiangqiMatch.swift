import BoardKit
import PlayTogetherKit
import XiangqiCore

/// Both sides see the entire board. A guest acts only as the seat assigned by the host.
struct XiangqiMatch: RoomGame, Equatable {
    enum Move: Codable, Sendable {
        case play(XiangqiMove)
        case agreement(BoardAgreement.Action)
    }

    enum Invalid: Error { case action }
    private(set) var board = XiangqiGame()
    private var agreement = BoardAgreement()
    var proposal: BoardAgreement.Proposal? { agreement.pending }

    var seatCount: Int { 2 }
    var turn: RoomTurn {
        guard let side = board.turn else { return .finished }
        return .player(side == .red ? board.redSeat : 1 - board.redSeat)
    }

    func view(for seat: Int) -> Self { self }

    mutating func cancelOffers(involving seat: Int) { agreement.positionChanged() }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .agreement = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        guard (0..<seatCount).contains(seat) else { throw Invalid.action }
        let side: XiangqiSide = seat == board.redSeat ? .red : .black
        switch move {
        case .play(let input):
            guard board.play(input, by: side) else { throw Invalid.action }
            agreement.positionChanged()
        case .agreement(let action):
            if case .request(.undo) = action, turn == .player(seat) { throw Invalid.action }
            var decision = agreement
            let effect = try decision.apply(action, by: seat, moveCount: board.moves.count,
                                            playing: board.outcome == .playing, permitted: [.undo, .draw])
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
