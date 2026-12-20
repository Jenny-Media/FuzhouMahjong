import Foundation
import GomokuCore
import PlayTogetherKit

/// One rules engine for pass-and-play, practice and nearby games.
/// Only the host chooses the acting seat. The move never includes a color.
struct GomokuMatch: RoomGame {
    enum Move: Codable, Sendable {
        case place(GomokuPoint)
        case resign
    }

    enum Invalid: Error { case action }
    private(set) var board = GomokuGame()
    var seatCount: Int { 2 }
    var turn: RoomTurn {
        guard let color = board.turn else { return .finished }
        return .player(color == .black ? board.blackSeat : 1 - board.blackSeat)
    }

    func view(for seat: Int) -> GomokuGame { board }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .resign = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        guard (0..<seatCount).contains(seat) else { throw Invalid.action }
        let color: GomokuStone = seat == board.blackSeat ? .black : .white
        switch move {
        case .place(let point):
            guard board.place(point, by: color) else { throw Invalid.action }
        case .resign:
            guard board.resign(color) else { throw Invalid.action }
        }
    }

    func nextRound() throws -> Self {
        var game = self
        guard game.board.rematch() else { throw Invalid.action }
        return game
    }
}
