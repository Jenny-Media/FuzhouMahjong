import BoardKit

extension JunqiView {
    /// Evaluate only the same projection delivered to a human player.
    public func computerMove(difficulty: BoardDifficulty = .medium) -> JunqiMove? {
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

        // Only exposed enemy pieces have a known range and strength. Never
        // reconstruct hidden ranks from the host's deployment or deck.
        var threats: [Int: [JunqiRank]] = [:]
        var flagAttackers = Set<Int>()
        if difficulty == .hard {
            for start in geometry.points {
                guard let owner = pieces[start]?.owner, seat % 2 != owner % 2,
                      let rank = pieces[start]?.rank else { continue }
                for target in geometry.targets(from: start, for: owner, pieces: pieces) {
                    threats[target, default: []].append(rank)
                    if pieces[target]?.rank == .flag { flagAttackers.insert(start) }
                }
            }
        }
        var best: JunqiMove?
        var score = Int.min
        if let point = geometry.points.first(where: canFlip) {
            let reveal = difficulty == .hard ? geometry.points.filter(canFlip).min {
                distance($0) < distance($1)
            } : nil
            best = .flip(reveal ?? point)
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
                if difficulty == .easy {
                    value = pieces[target]?.rank == .flag ? 1000 : (pieces[target] == nil ? 0 : 70) - after
                } else if difficulty == .hard {
                    if flagAttackers.contains(target), value > 0 { value += 300 }
                    if geometry.camps.contains(target) { value += 18 }
                    if let defender = pieces[target], defender.rank == nil {
                        // Keep valuable officers out of blind exchanges.
                        if rank.strength >= 7 { value -= 40 }
                        if geometry.headquarters.contains(target) { value += 45 }
                    }
                    if let attackers = threats[start], attackers.contains(where: {
                        JunqiBattle.resolve($0, against: rank) == .attackerWins
                    }) { value += 55 }
                    if let attackers = threats[target], attackers.contains(where: {
                        JunqiBattle.resolve($0, against: rank) == .attackerWins
                    }) { value -= 55 }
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
