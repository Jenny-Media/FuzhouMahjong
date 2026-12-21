import BoardKit

extension StarGame {
    /// Search each reachable landing once. The first route there uses the
    /// fewest jumps. Fixed hole and direction order makes equal choices stable.
    public func computerMove(difficulty: BoardDifficulty = .medium) -> StarMove? {
        guard let seat = turn else { return nil }
        let home = homeCamp(for: seat)
        let goal = targetCamp(for: seat)
        let targets = StarPosition.camps[goal]
        let missing = targets.filter { piece(at: $0) != seat }
        let empty = missing.filter { piece(at: $0) == nil }
        let aim = empty.isEmpty ? missing : empty
        var best: StarMove?
        var bestScore = Int.min

        func distance(_ point: StarPoint) -> Int {
            aim.map { other in
                let q = point.q - other.q, r = point.r - other.r
                return max(abs(q), abs(r), abs(q + r))
            }.min() ?? 0
        }

        func score(_ from: StarPoint, _ to: StarPoint) -> Int {
            let start = from.rotated(by: -home), finish = to.rotated(by: -home)
            let entered = (finish.r < -4 ? 1 : 0) - (start.r < -4 ? 1 : 0)
            if entered == 1, missing.count == 1 { return Int.max }
            let advance = start.r - finish.r
            let centerGain = abs(start.q * 2 + start.r) - abs(finish.q * 2 + finish.r)
            let approach = distance(from) - distance(to)
            let reversal = moves.suffix(seatCount * 2).contains { $0.path.first == to && $0.path.last == from }
            return entered * 240 + approach * 80 + advance * 32 + start.r * 5
                + centerGain * 2 - (reversal ? 200 : 0)
        }

        func consider(_ path: [StarPoint]) {
            guard let from = path.first, let to = path.last else { return }
            var value = score(from, to)
            if value != Int.max {
                if difficulty == .easy {
                    // Prefer a simple forward hop. Still finish if the last camp hole is reachable.
                    if path.count > 2 { return }
                    value = from.rotated(by: -home).r - to.rotated(by: -home).r
                } else if difficulty == .hard && missing.count > 1 {
                    // Only reward bridges for trailing marbles. With one
                    // marble left, prioritize reaching the last open hole.
                    var after = position
                    guard after.play(StarMove(path: path), by: seat) else { return }
                    for other in StarPoint.all where after.marbles[other] == seat && StarGame.camp(at: other) != goal {
                        let start = other.rotated(by: -home).r
                        for jump in after.jumps(from: other, origin: other) {
                            if jump.rotated(by: -home).r < start { value += 20 }
                        }
                    }
                }
            }
            if value > bestScore {
                best = StarMove(path: path)
                bestScore = value
            }
        }

        for origin in StarPoint.all where piece(at: origin) == seat {
            for step in position.steps(from: origin) { consider([origin, step]) }
            var queue = [[origin]]
            var seen: Set<StarPoint> = [origin]
            var index = 0
            while index < queue.count {
                let path = queue[index]
                index += 1
                guard let hole = path.last else { continue }
                for landing in position.jumps(from: hole, origin: origin) where seen.insert(landing).inserted {
                    let next = path + [landing]
                    consider(next)
                    queue.append(next)
                }
            }
        }
        return best
    }
}
