import BoardKit

extension GoGame {
    /// Local practice policy. Leave life and death judgments to the human
    /// during scoring. They may edit the proposal or resume before accepting.
    public func computerMove(difficulty: BoardDifficulty = .medium) -> GoMove? {
        guard let side = turn else { return nil }
        if scoring { return .accept }
        if passed { return .pass }

        let n = size.rawValue
        let regions = score.territory
        var best: Int?
        var value = Int.min
        for p in stones.indices where stones[p] == nil {
            let adjacent = neighbors(p)
            let friends = adjacent.filter { stones[$0] == side }
            let enemies = adjacent.filter { stones[$0] == side.opponent }
            guard friends.count < adjacent.count, let result = placement(p, by: side) else { continue }
            let group = chain(p, on: result.board)
            let liberties = group.boundary.filter { result.board[$0] == nil }
            let captures = result.captured.count
            let edge = min(p / n, n - 1 - p / n, p % n, n - 1 - p % n)
            let line = n == 9 ? 2 : 3
            let corner = abs(min(p / n, n - 1 - p / n) - line) + abs(min(p % n, n - 1 - p % n) - line)
            var weight = captures * 500 + min(edge, line) * 3 - corner + enemies.count * 3

            if difficulty != .easy {
                // Save friendly chains on their last liberty and threaten
                // adjacent enemy chains. Count a connected group only once.
                var visited = Set<Int>()
                for q in friends where !visited.contains(q) {
                    let old = chain(q, on: stones)
                    visited.formUnion(old.group)
                    if old.boundary.filter({ stones[$0] == nil }).count == 1 && liberties.count > 1 {
                        weight += 240 * old.group.count
                    }
                }
                for q in enemies where result.board[q] != nil && !visited.contains(q) {
                    let enemy = chain(q, on: result.board)
                    visited.formUnion(enemy.group)
                    if enemy.boundary.filter({ result.board[$0] == nil }).count == 1 {
                        weight += 45 * enemy.group.count
                    }
                }
                weight += min(liberties.count, 5) * 3
                if liberties.count == 1 { weight -= 200 * group.group.count }
            }
            if difficulty == .hard {
                // Read the opponent's immediate local capture replies, including snapback.
                var after = self
                after.play(.place(p), by: side)
                var loss = 0
                for reply in liberties.union(result.captured) {
                    if let response = after.placement(reply, by: side.opponent) {
                        loss = max(loss, response.captured.count)
                    }
                }
                weight -= 500 * loss
                weight += friends.count == 0 ? 9 : 0
                if friends.count >= 2 && enemies.isEmpty { weight -= 12 }
            }
            if regions[p] == side && moves.count > n && captures == 0 && weight < 200 { continue }
            if weight > value { value = weight; best = p }
        }
        return best.map(GoMove.place) ?? .pass
    }
}
