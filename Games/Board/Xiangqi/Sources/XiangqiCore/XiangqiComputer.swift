extension XiangqiGame {
    /// Score legal replies in stable rank/file order. A forced win outranks material.
    public func computerMove() -> XiangqiMove? {
        guard let side = turn else { return nil }
        var best: XiangqiMove?
        var bestScore = Int.min
        for move in legalMoves {
            var next = self
            guard next.play(move, by: side) else { continue }
            if next.winner == side { return move }
            let score: Int
            if next.winner != nil {
                score = -100_000
            } else if next.outcome == .draw {
                score = 0
            } else {
                let capture = piece(at: move.to)?.kind.value ?? 0
                let reply = next.legalMoves.compactMap { next.piece(at: $0.to)?.kind.value }.max() ?? 0
                let advance = side.forward * (move.to.row - move.from.row)
                let centrality = abs(move.from.column - 4) - abs(move.to.column - 4)
                let development = piece(at: move.from)?.kind == .general ? -10 : min(advance, 2) + centrality
                score = capture - reply + development + (next.inCheck ? 15 : 0)
            }
            if score > bestScore {
                bestScore = score
                best = move
            }
        }
        return best
    }
}

private extension XiangqiKind {
    var value: Int {
        switch self {
        case .general: 10_000
        case .chariot: 900
        case .cannon: 450
        case .horse: 400
        case .elephant, .advisor: 200
        case .soldier: 100
        }
    }
}
