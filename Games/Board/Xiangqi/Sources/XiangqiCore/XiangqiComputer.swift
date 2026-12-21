import BoardKit

extension XiangqiGame {
    /// Score legal replies in stable rank/file order. A forced win outranks material.
    public func computerMove(difficulty: BoardDifficulty = .medium) -> XiangqiMove? {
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
                let reply = difficulty == .easy ? 0 : next.exchangeRisk(difficulty)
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
    // Hard examines the opponent's captures and our best legal recapture.
    // A defended piece can be worth offering for a more valuable attacker.
    private func exchangeRisk(_ difficulty: BoardDifficulty) -> Int {
        var risk = 0
        for reply in legalMoves {
            let cost = piece(at: reply.to)?.kind.value ?? 0
            if difficulty == .hard {
                // Even a quiet move or a small capture can end the game.
                guard let response = current.after(reply) else { continue }
                if !response.hasLegalMove { return 90_000 }
                guard cost > risk else { continue }
                let recapture = response.legalMoves.contains { $0.to == reply.to }
                let gain = recapture ? (piece(at: reply.from)?.kind.value ?? 0) : 0
                risk = max(risk, cost - gain)
            } else {
                risk = max(risk, cost)
            }
        }
        return risk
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
