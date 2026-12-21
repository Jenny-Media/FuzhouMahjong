/// Tianjin's rolling wildcards and additive straight plus Catch Five score.
/// Source: https://game.haiyong.site/tjmj/rules.html
enum TianjinScoring {
    static func reserveCount<R: RandomNumberGenerator>(using random: inout R) -> Int {
        let stacks = Int.random(in: 1...6, using: &random) + Int.random(in: 1...6, using: &random)
        return 2 * stacks - 1
    }

    static func wildcardKinds(indicator: TileKind) -> [TileKind] {
        [indicator, TileKind(indicator.suit, indicator.rank % indicator.suit.rankCount + 1)]
    }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let winningGroup: Int?
        var points: Int { lines.reduce(1) { $0 * $1.value } }
    }

    private struct Choice {
        let remaining: [TileKind]
        var prefix: [RegionalHand.Group] = []
        var wildWait = false
        var catchesFive = false
        var independentDragon = false

        var needsPair: Bool { !prefix.contains { $0.kind == .pair } }
        var setsUsed: Int { prefix.count(where: { $0.kind != .pair }) }
    }

    static func best(beforeWin: [TileKind], melds: [Meld], winningTile: TileKind,
                     wildcards: Set<TileKind>, afterKong: Bool) -> Score? {
        let complete = beforeWin + [winningTile]
        let setCount = 4 - melds.count
        guard let groups = WildcardHand.groups(complete, wildcards: wildcards, sets: setCount) else { return nil }
        let natural = !complete.contains(where: wildcards.contains)
        let canCatchFive = winningTile == TileKind(.characters, 5) || wildcards.contains(winningTile)
        let base = Choice(remaining: complete)
        var choices: [Choice] = []
        let beforeWild = beforeWin.filter(wildcards.contains)

        if let wildcard = beforeWild.first {
            var rack = beforeWin
            remove(wildcard, from: &rack)
            choices.append(Choice(remaining: rack, prefix: [.init(kind: .pair, tiles: [wildcard, winningTile])],
                                  wildWait: true))
            if beforeWild.count >= 2 {
                let another = beforeWild[1]
                remove(another, from: &rack)
                choices.append(Choice(remaining: rack,
                                      prefix: [.init(kind: .triplet, tiles: [wildcard, another, winningTile])],
                                      wildWait: true, independentDragon: true))
                if canCatchFive {
                    choices.append(Choice(remaining: rack,
                                          prefix: [.init(kind: .sequence, tiles: [wildcard, winningTile, another])],
                                          wildWait: true, catchesFive: true, independentDragon: true))
                }
            }
        }
        if canCatchFive {
            let sideTiles = [TileKind(.characters, 4), TileKind(.characters, 6)]
            for reserve in reserving(sideTiles, from: beforeWin, wildcards: wildcards) {
                let sequence = RegionalHand.Group(kind: .sequence, tiles: [reserve.faces[0], winningTile, reserve.faces[1]])
                choices.append(Choice(remaining: reserve.tiles, prefix: [sequence], catchesFive: true))
            }
        }

        var best = score(groups, choice: base, dragon: nil, wildcards: wildcards, natural: natural, afterKong: afterKong)
        for choice in [base] + choices {
            let remainingSets = setCount - choice.setsUsed
            if !choice.prefix.isEmpty,
               let rest = WildcardHand.groups(choice.remaining, wildcards: wildcards, sets: remainingSets,
                                               needsPair: choice.needsPair) {
                let candidate = score(choice.prefix + rest, choice: choice, dragon: nil,
                                      wildcards: wildcards, natural: natural, afterKong: afterKong)
                if candidate.points > best.points { best = candidate }
            }
            for suit in [Suit.characters, .circles, .bamboo] {
                let reservedStarts = choice.catchesFive && !choice.independentDragon && suit == .characters ? [1, 7] : [1, 4, 7]
                guard remainingSets >= reservedStarts.count else { continue }
                let targets = reservedStarts.flatMap { start in (start..<(start + 3)).map { TileKind(suit, $0) } }
                for reserve in reserving(targets, from: choice.remaining, wildcards: wildcards) {
                    guard let rest = WildcardHand.groups(reserve.tiles, wildcards: wildcards,
                            sets: remainingSets - reservedStarts.count, needsPair: choice.needsPair) else { continue }
                    let dragonGroups = reservedStarts.indices.map { index in
                        RegionalHand.Group(kind: .sequence, tiles: Array(reserve.faces[(3 * index)..<(3 * index + 3)]))
                    }
                    let candidate = score(choice.prefix + dragonGroups + rest, choice: choice, dragon: suit,
                                          wildcards: wildcards, natural: natural, afterKong: afterKong)
                    if candidate.points > best.points { best = candidate }
                    break
                }
            }
        }
        return best
    }

    private static func score(_ groups: [RegionalHand.Group], choice: Choice, dragon: Suit?,
                              wildcards: Set<TileKind>, natural: Bool, afterKong: Bool) -> Score {
        var lines: [RegionalScoreLine] = []
        if choice.catchesFive, dragon != nil { lines.append(.init(.tianjinFiveAndDragon, 7)) }
        else if choice.catchesFive { lines.append(.init(.tianjinCatchFive, 3)) }
        else if dragon != nil { lines.append(.init(.nineTileStraight, 4)) }
        if let dragon, wildcards.contains(where: { $0.suit == dragon }) { lines.append(.init(.tianjinOwnDragon, 2)) }
        if natural { lines.append(.init(.tianjinNatural, 2)) }
        if choice.wildWait { lines.append(.init(.tianjinWildcardWait, 2)) }
        if afterKong { lines.append(.init(.afterKong, 2)) }
        if lines.isEmpty { lines.append(.init(.standardWin, 1)) }
        return Score(shape: .init(form: .regular, groups: groups), lines: lines,
                     winningGroup: choice.prefix.isEmpty ? nil : 0)
    }

    private struct Reservation {
        var tiles: [TileKind]
        var faces: [TileKind] = []
    }

    private static func reserving(_ slots: [TileKind], from rack: [TileKind],
                                  wildcards: Set<TileKind>) -> [Reservation] {
        var partial = [Reservation(tiles: rack)]
        for target in slots {
            partial = partial.flatMap { reservation in
                var available: [TileKind] = []
                if !wildcards.contains(target), reservation.tiles.contains(target) { available.append(target) }
                if let wildcard = reservation.tiles.first(where: wildcards.contains) { available.append(wildcard) }
                return available.map { tile in
                    var next = reservation
                    remove(tile, from: &next.tiles)
                    next.faces.append(tile)
                    return next
                }
            }
            if partial.isEmpty { break }
        }
        return partial
    }

    private static func remove(_ tile: TileKind, from tiles: inout [TileKind]) {
        if let index = tiles.firstIndex(of: tile) { tiles.remove(at: index) }
    }
}
