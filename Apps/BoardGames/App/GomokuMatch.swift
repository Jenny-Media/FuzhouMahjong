import BoardKit
import Foundation
import GomokuCore
import PlayTogetherKit

/// One rules engine for pass-and-play, practice and nearby games.
/// Only the host chooses the acting seat. The move never includes a color.
struct GomokuMatch: RoomGame {
    static let undoFeature = "gomoku.undo"

    enum Move: Codable, Sendable {
        case place(GomokuPoint)
        case agreement(BoardAgreement.Action)
        case resign
    }

    enum Invalid: Error { case action }
    private(set) var board = GomokuGame()
    // Leave the original save format untouched when no one is requesting a takeback.
    private var agreement: BoardAgreement?
    var proposal: BoardAgreement.Proposal? { agreement?.pending }

    struct VisibleState: Equatable, Codable, Sendable {
        let board: GomokuGame
        let proposal: BoardAgreement.Proposal?
        let supportsUndo: Bool

        private enum CodingKeys: CodingKey { case proposal, supportsUndo }

        init(board: GomokuGame, proposal: BoardAgreement.Proposal?) {
            self.board = board
            self.proposal = proposal
            supportsUndo = true
        }

        // A board without a proposal still round-trips through a pre-BoardKit client.
        init(from decoder: Decoder) throws {
            board = try GomokuGame(from: decoder)
            let data = try decoder.container(keyedBy: CodingKeys.self)
            proposal = try data.decodeIfPresent(BoardAgreement.Proposal.self, forKey: .proposal)
            supportsUndo = try data.decodeIfPresent(Bool.self, forKey: .supportsUndo) ?? false
        }

        func encode(to encoder: Encoder) throws {
            try board.encode(to: encoder)
            var data = encoder.container(keyedBy: CodingKeys.self)
            try data.encodeIfPresent(proposal, forKey: .proposal)
            try data.encode(supportsUndo, forKey: .supportsUndo)
        }
    }

    var seatCount: Int { 2 }
    var turn: RoomTurn {
        guard let color = board.turn else { return .finished }
        return .player(color == .black ? board.blackSeat : 1 - board.blackSeat)
    }

    func view(for seat: Int) -> VisibleState { VisibleState(board: board, proposal: proposal) }

    mutating func cancelOffers(involving seat: Int) { agreement = nil }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .place = move { return false }
        return true
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        guard (0..<seatCount).contains(seat) else { throw Invalid.action }
        let color: GomokuStone = seat == board.blackSeat ? .black : .white
        switch move {
        case .place(let point):
            guard board.place(point, by: color) else { throw Invalid.action }
            agreement = nil
        case .resign: try respond(.resign, by: seat)
        case .agreement(let action): try respond(action, by: seat)
        }
    }

    private mutating func respond(_ action: BoardAgreement.Action, by seat: Int) throws {
        if case .request(.undo) = action, turn == .player(seat) { throw Invalid.action }
        var decision = agreement ?? BoardAgreement()
        let effect = try decision.apply(action, by: seat, moveCount: board.moves.count,
                                        playing: board.outcome == .playing, permitted: [.undo])
        switch effect {
        case .none: break
        case .undo:
            guard board.undo() else { throw Invalid.action }
        case .draw: throw Invalid.action
        case .resign(let player):
            guard board.resign(player == board.blackSeat ? .black : .white) else { throw Invalid.action }
        }
        agreement = decision.pending == nil ? nil : decision
    }

    /// Practice returns to the last human decision, including when the computer opened.
    mutating func undoPracticeTurn() throws {
        guard turn == .player(0), board.moves.count >= 2 else { throw Invalid.action }
        var prior = board
        guard prior.undo(), prior.undo() else { throw Invalid.action }
        board = prior
        agreement = nil
    }

    func nextRound() throws -> Self {
        var game = self
        guard game.board.rematch() else { throw Invalid.action }
        game.agreement = nil
        return game
    }
}
