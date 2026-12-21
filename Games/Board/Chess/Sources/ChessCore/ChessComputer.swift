public enum ChessDifficulty: String, Codable, Sendable, CaseIterable {
    case easy, medium, hard

    fileprivate var depth: Int {
        switch self {
        case .easy: 1
        case .medium: 2
        case .hard: 3
        }
    }
}

extension ChessGame {
    /// Deterministic, local practice opponent. Calling this does not advance the game.
    public func computerMove(difficulty: ChessDifficulty = .medium) -> ChessMove? {
        guard turn != nil else { return nil }
        var candidate = self
        return candidate.search(depth: difficulty.depth, alpha: -100_000, beta: 100_000).move
    }

    private mutating func search(depth: Int, alpha: Int, beta: Int) -> (score: Int, move: ChessMove?) {
        if outcome == .draw { return (0, nil) }
        if winner != nil { return (-90_000 - depth, nil) }
        guard depth > 0 else { return (evaluate(), nil) }

        // Search promotions and valuable captures early to prune losing replies.
        let ordered = legalMoves.map { move in
            let captured = piece(at: move.to)?.kind.value ?? 0
            let cost = captured == 0 ? 0 : piece(at: move.from)?.kind.value ?? 0
            return (move, (move.promotion?.value ?? 0) + 10 * captured - cost)
        }.sorted { $0.1 > $1.1 }
        var best = alpha
        var choice: ChessMove?
        for (move, _) in ordered {
            playLegalMove(move)
            let score = -search(depth: depth - 1, alpha: -beta, beta: -best).score
            undo()
            if score > best {
                best = score
                choice = move
            }
            if best >= beta { break }
        }
        return (best, choice)
    }

    private func evaluate() -> Int {
        let position = current
        var result = position.inCheck ? -20 : 0
        for index in position.cells.indices {
            guard let piece = position.cells[index] else { continue }
            let file = index % 8, row = index / 8
            let center = min(file, 7 - file) + min(row, 7 - row)
            let rank = abs(row - piece.side.homeRow)
            let bonus: Int
            switch piece.kind {
            case .pawn: bonus = rank * rank + 2 * center
            case .knight, .bishop: bonus = 5 * center
            case .king: bonus = rank == 0 && (file == 2 || file == 6) ? 30 : -rank * 3
            case .rook, .queen: bonus = center
            }
            let value = piece.kind.value + bonus
            result += piece.side == position.side ? value : -value
        }
        return result
    }
}

private extension ChessKind {
    var value: Int {
        switch self {
        case .king: 0
        case .queen: 900
        case .rook: 500
        case .bishop: 330
        case .knight: 320
        case .pawn: 100
        }
    }
}
