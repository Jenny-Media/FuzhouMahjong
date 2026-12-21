import BoardKit

extension GomokuGame {
    /// Considers every legal point. Equal scores prefer the center, then row-major order.
    public func computerMove(difficulty: BoardDifficulty = .medium) -> GomokuPoint? {
        guard let stone = turn else { return nil }
        let center = Self.size / 2
        if moves.isEmpty { return GomokuPoint(row: center, column: center) }

        var best: GomokuPoint?
        var bestRank = (-1, 0, 0)
        var candidates: [(point: GomokuPoint, rank: (Int, Int, Int))] = []
        for row in 0..<Self.size {
            for column in 0..<Self.size {
                let point = GomokuPoint(row: row, column: column)
                guard canPlace(at: point) else { continue }
                let (attack, defense) = threats(at: point, for: stone)
                let priority: Int
                if attack.wins {
                    priority = 4
                } else if difficulty == .easy {
                    priority = 0
                } else if defense.wins {
                    priority = 3
                } else if attack.nextWins.count > 1 {
                    priority = 2
                } else if defense.nextWins.count > 1 {
                    priority = 1
                } else {
                    priority = 0
                }
                let dx = column - center
                let dy = row - center
                let weight = attack.score + (difficulty == .easy ? defense.score / 8 : defense.score)
                let rank = (priority, attack.wins ? 0 : weight, -(dx * dx + dy * dy))
                if difficulty == .hard { candidates.append((point, rank)) }
                if rank > bestRank {
                    best = point
                    bestRank = rank
                }
            }
        }
        guard difficulty == .hard, bestRank.0 < 2 else { return best }

        // Compare the strongest answers to the leading moves. A forced block
        // gives us the initiative, even when the first move scores less.
        var value = Int.min
        for (point, rank) in candidates.sorted(by: { $0.rank > $1.rank }).prefix(8) {
            var next = self
            guard next.place(point, by: stone) else { continue }
            let attack = threats(at: point, for: stone).0
            let forced = attack.nextWins.first
            var continuations = 0
            var risk = 0
            for (reply, _) in candidates where reply != point && (forced == nil || forced == reply) {
                let (response, followUp) = next.threats(at: reply, for: stone.opponent)
                if followUp.nextWins.count > 1 { continuations += 1 }
                risk = max(risk, response.score + (response.nextWins.count > 1 ? 10_000 : 0))
            }
            // Count ways to create an open four. The opponent can occupy
            // one of these points, so multiple continuations are valuable.
            let initiative = attack.score / 2 + min(continuations, 4) * 45
            let net = rank.1 + initiative - risk + (forced == nil ? 0 : 60)
            if net > value { value = net; best = point }
        }
        return best
    }

    private struct Threats {
        var wins = false
        // Two different winning replies cannot both be blocked in one turn.
        var nextWins: Set<GomokuPoint> = []
        var score = 0

        mutating func record(stones: Int, gap: GomokuPoint?) {
            switch stones {
            case 4: wins = true
            case 3:
                if let gap { nextWins.insert(gap) }
                score += 100
            case 2: score += 10
            case 1: score += 1
            default: break
            }
        }
    }

    /// Each five-point window containing the candidate can help at most one color.
    /// Looking at complete windows also catches broken lines and edge threats.
    private func threats(at point: GomokuPoint, for color: GomokuStone) -> (Threats, Threats) {
        var attack = Threats()
        var defense = Threats()
        for axis in Self.axes {
            for start in -4...0 {
                guard point.offset(axis, by: start).index != nil,
                      point.offset(axis, by: start + 4).index != nil else { continue }
                var friendly = 0
                var enemy = 0
                var gap: GomokuPoint?
                for step in start...(start + 4) where step != 0 {
                    let neighbor = point.offset(axis, by: step)
                    if let occupant = stone(at: neighbor) {
                        if occupant == color { friendly += 1 } else { enemy += 1 }
                    } else {
                        gap = neighbor
                    }
                }
                if enemy == 0 { attack.record(stones: friendly, gap: gap) }
                if friendly == 0 { defense.record(stones: enemy, gap: gap) }
            }
        }
        return (attack, defense)
    }
}
