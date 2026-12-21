extension GomokuGame {
    /// Considers every legal point. Equal scores prefer the center, then row-major order.
    public func computerMove() -> GomokuPoint? {
        guard let stone = turn else { return nil }
        let center = Self.size / 2
        if moves.isEmpty { return GomokuPoint(row: center, column: center) }

        var best: GomokuPoint?
        var bestRank = (-1, 0, 0)
        for row in 0..<Self.size {
            for column in 0..<Self.size {
                let point = GomokuPoint(row: row, column: column)
                guard canPlace(at: point) else { continue }
                let (attack, defense) = threats(at: point, for: stone)
                let priority: Int
                if attack.wins {
                    priority = 4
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
                let rank = (priority, attack.wins ? 0 : attack.score + defense.score, -(dx * dx + dy * dy))
                if rank > bestRank {
                    best = point
                    bestRank = rank
                }
            }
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
