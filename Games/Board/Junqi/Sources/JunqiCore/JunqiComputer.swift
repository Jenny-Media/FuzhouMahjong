extension JunqiView {
    /// Evaluate only the same projection delivered to a human player.
    public func computerMove() -> JunqiMove? {
        guard let seat = viewer, seat == turn else { return nil }
        let geometry = board
        if deploying { return .deploy(geometry.deployment(for: seat)) }

        var goals = geometry.points.filter { point in
            guard let owner = pieces[point]?.owner else { return false }
            return owner % 2 != seat % 2 && pieces[point]?.rank == .flag
        }
        if goals.isEmpty {
            goals = geometry.points.filter { point in
                guard let owner = pieces[point]?.owner else { return false }
                return owner % 2 != seat % 2 && geometry.headquarters.contains(point)
            }
        }
        func distance(_ point: Int) -> Int {
            let w = geometry.columns
            return goals.map { abs($0 / w - point / w) + abs($0 % w - point % w) }.min() ?? 0
        }

        var best: JunqiMove?
        var score = Int.min
        if let point = geometry.points.first(where: canFlip) {
            best = .flip(point)
            score = 60
        }
        for start in geometry.points where pieces[start]?.owner == seat {
            guard let rank = pieces[start]?.rank else { continue }
            let before = distance(start)
            for target in targets(from: start) {
                let after = distance(target)
                var value = 3 * (before - after) - after
                if let opponent = pieces[target] {
                    if let enemy = opponent.rank {
                        switch JunqiBattle.resolve(rank, against: enemy) {
                        case .attackerWins: value += 100 + enemy.strength
                        case .bothRemoved: value += 25 + enemy.strength - rank.strength
                        case .defenderWins: value -= 80
                        case .flagCaptured: value += 1000
                        }
                    } else {
                        value += 65 + rank.strength
                        if rank == .engineer || rank == .bomb { value += 12 }
                    }
                } else if geometry.headquarters.contains(target) {
                    value -= 40
                }
                if value > score {
                    best = .move(from: start, to: target)
                    score = value
                }
            }
        }
        return best
    }
}
