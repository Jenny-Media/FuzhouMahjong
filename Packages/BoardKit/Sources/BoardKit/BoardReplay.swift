/// A read-only view of move history. Replay a prefix through the game's own
/// rules. Moving the cursor never mutates the live game or its save.
public struct BoardReplay<Move: Sendable>: Sendable {
    public let moves: [Move]
    public private(set) var cursor: Int

    /// Use only for moves that are already visible to this viewer.
    public init(publicMoves: [Move]) {
        moves = publicMoves
        cursor = moves.count
    }

    /// For hidden games expose no history, not even its length, during play.
    /// After the game, the rules still choose which fields and moves to show.
    public init<PrivateMove>(privateMoves: [PrivateMove], gameEnded: Bool,
                             project: (PrivateMove) -> Move?) {
        self.init(publicMoves: gameEnded ? privateMoves.compactMap(project) : [])
    }

    public var visibleMoves: ArraySlice<Move> { moves.prefix(cursor) }
    public var lastMove: Move? { visibleMoves.last }

    @discardableResult
    public mutating func seek(to count: Int) -> Bool {
        guard (0...moves.count).contains(count) else { return false }
        cursor = count
        return true
    }
}
