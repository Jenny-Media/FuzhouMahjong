import BoardKit
import PlayTogetherKit
import StarCore

/// Computer seats come last. Only the host advances computer turns.
struct StarMatch: RoomGame, Equatable {
    enum Move: Codable, Sendable {
        case play(StarMove)
        case agreement(BoardAgreement.Action)
    }

    enum Invalid: Error { case action }
    private(set) var board: StarGame
    let computers: Int
    var seatCount: Int { board.seatCount }
    var humanCount: Int { seatCount - computers }
    var advertisedTitle: String { "star.\(seatCount).\(computers)" }
    var turn: RoomTurn { board.turn.map(RoomTurn.player) ?? .finished }

    init(players: Int = 2, computers: Int = 0) {
        board = StarGame(seatCount: players) ?? StarGame()
        self.computers = min(max(0, computers), board.seatCount - 1)
    }

    private enum CodingKeys: CodingKey { case board, computers }
    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        board = try data.decode(StarGame.self, forKey: .board)
        computers = try data.decode(Int.self, forKey: .computers)
        guard (0..<board.seatCount).contains(computers) else { throw Invalid.action }
    }

    func view(for seat: Int) -> Self { self }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .agreement(.resign) = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        switch move {
        case .play(let move):
            guard board.play(move, by: seat) else { throw Invalid.action }
        case .agreement(.resign):
            guard board.resign(seat) else { throw Invalid.action }
        case .agreement: throw Invalid.action
        }
    }

    func nextRound() throws -> Self {
        var game = self
        guard game.board.rematch() else { throw Invalid.action }
        return game
    }

    mutating func undoPracticeTurn() throws {
        guard board.turn == 0 else { throw Invalid.action }
        var prior = board
        repeat {
            guard prior.undo() else { throw Invalid.action }
        } while prior.turn != 0
        board = prior
    }
}
