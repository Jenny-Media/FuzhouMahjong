struct WuhanRound: Codable, Equatable, Sendable {
    let laizi: TileKind
    var seaDraw = false
    var discardedBonuses: [Seat: [Tile]] = [:]
}

/// The Bianfeng red-dragon version with one open-hand doubling per player.
enum WuhanScoring {
    static let red = TileKind(.dragon, 1)
    private static let suited = [Suit.characters, .circles, .bamboo]
    private static let playableFaces = Set(RegionalHand.kinds.filter { $0 != red })
    private static let honors = Set(playableFaces.filter { $0.suit.isHonor })
    private static let pairRanks: Set<Int> = [2, 5, 8]
    private static let jiang = Set(RegionalHand.kinds.filter { $0.suit.isNumbered && pairRanks.contains($0.rank) })

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var base: Int { lines.filter { $0.pattern != .wuhanHardWin }.reduce(0) { $0 + $1.value } }
        var hard: Bool { lines.contains { $0.pattern == .wuhanHardWin } }
        var allCalled: Bool { lines.contains { $0.pattern == .allCalled } }
        var pureSuit: Bool { lines.contains { $0.pattern == .fullFlush } }
    }

    static func wildcard(after indicator: TileKind) -> TileKind {
        if indicator.suit.isNumbered { return TileKind(indicator.suit, indicator.rank % 9 + 1) }
        switch (indicator.suit, indicator.rank) {
        case (.wind, 1...3): return TileKind(.wind, indicator.rank + 1)
        case (.wind, 4), (.dragon, 1): return TileKind(.dragon, 2)
        case (.dragon, 2): return TileKind(.dragon, 3)
        default: return TileKind(.wind, 1)
        }
    }

    static func opened(_ melds: [Meld]) -> [Meld] {
        melds.filter { $0.kind != .concealedKong && $0.from != nil }
    }

    static func best(concealed: [TileKind], melds: [Meld], laizi: TileKind,
                     context: RegionalWinContext, seaDraw: Bool) -> Score? {
        let open = opened(melds)
        guard !open.isEmpty, !concealed.contains(red), concealed.count == 3 * (4 - melds.count) + 2 else { return nil }
        let declaredFaces = melds.flatMap { $0.tiles.map(\.kind) }
        let natural = concealed + declaredFaces
        let wildCount = concealed.count(where: { $0 == laizi })
        let openedChow = open.contains { $0.kind.isChow }
        let openedPung = open.contains { !$0.kind.isChow }
        let afterKong = context.selfDraw && context.kongChain > 0
        let allCalled = !context.selfDraw && open.count == 4
        let sets = 4 - melds.count
        let wildOptions: [Set<TileKind>] = wildCount > 0 ? [[], [laizi]] : [[]]
        var scores: [Score] = []

        for wild in wildOptions {
            let fixed = natural.filter { !wild.contains($0) }
            let pureSuit = suited.first { suit in fixed.allSatisfy { $0.suit == suit } }
            let scope = pureSuit.map { suit in Set(RegionalHand.kinds.filter { $0.suit == suit }) }
            let pungsPossible = openedPung && melds.allSatisfy { !$0.kind.isChow }
            let basicPossible = openedChow && (wildCount < 2 || afterKong || seaDraw || context.robbedKong)

            if let scope {
                addGroups(using: .standard, faces: scope, pairFaces: nil, patterns: [.fullFlush])
                if pungsPossible { addGroups(using: .pungs, faces: scope, pairFaces: nil, patterns: [.fullFlush, .allPungs]) }
                if allCalled {
                    let patterns: [RegionalPattern] = pungsPossible ? [.fullFlush, .allPungs, .allCalled] : [.fullFlush, .allCalled]
                    addGroups(using: .standard, faces: scope, pairFaces: jiang, patterns: patterns)
                }
            }
            if pungsPossible {
                addGroups(using: .pungs, faces: nil, pairFaces: nil, patterns: [.allPungs])
                if allCalled { addGroups(using: .pungs, faces: nil, pairFaces: jiang, patterns: [.allPungs, .allCalled]) }
            }
            if basicPossible { addGroups(using: .standard, faces: nil, pairFaces: jiang, patterns: []) }
            if allCalled { addGroups(using: .standard, faces: nil, pairFaces: jiang, patterns: [.allCalled]) }

            if openedPung, !openedChow {
                if fixed.allSatisfy(honors.contains) { addLoose(allowed: honors, pattern: .allHonors) }
                if fixed.allSatisfy(jiang.contains) { addLoose(allowed: jiang, pattern: .wuhanAllJiang) }
            }

            func addGroups(using templates: WildcardHand.Sets, faces: Set<TileKind>?,
                           pairFaces: Set<TileKind>?, patterns: [RegionalPattern]) {
                guard let groups = WildcardHand.groups(concealed, wildcards: wild, sets: sets, using: templates,
                    showsSubstitutions: true, allowedFaces: faces ?? playableFaces, allowedPairFaces: pairFaces) else { return }
                var earned = patterns
                if allCalled, !earned.contains(.allCalled),
                   let pair = groups.first(where: { $0.kind == .pair }),
                   jiang.contains(pair.wildcardFaces?[0] ?? pair.tiles[0]) {
                    earned.append(.allCalled)
                }
                add(groups, patterns: earned)
            }

            func addLoose(allowed: Set<TileKind>, pattern: RegionalPattern) {
                guard let first = allowed.min() else { return }
                let representations = Dictionary(uniqueKeysWithValues: concealed.enumerated().compactMap { index, face in
                    allowed.contains(face) ? nil : (index, first)
                })
                add([.init(kind: .special, tiles: concealed,
                           wildcardFaces: representations.isEmpty ? nil : representations)], patterns: [pattern])
            }
        }

        func add(_ groups: [RegionalHand.Group], patterns: [RegionalPattern]) {
            var earned = patterns
            if afterKong { earned.append(.afterKong) }
            if seaDraw { earned.append(.lastDraw) }
            if context.robbedKong { earned.append(.robbingKong) }
            var lines = earned.isEmpty ? [RegionalScoreLine(.standardWin, 1)] : earned.map { RegionalScoreLine($0, 10) }
            if groups.allSatisfy({ $0.wildcardFaces?.isEmpty != false }) {
                lines.append(.init(.wuhanHardWin, 2))
            }
            scores.append(Score(shape: RegionalHand(form: .regular, groups: groups), lines: lines))
        }

        return scores.max {
            value($0) < value($1)
        }
    }

    private static func value(_ score: Score) -> Int {
        score.base * (score.hard ? 2 : 1)
    }

    static func tableDoubles(melds: [Meld], bonuses: [Tile], laizi: TileKind) -> Int {
        let opened = opened(melds).isEmpty ? 0 : 1
        let kongs = melds.reduce(0) { total, meld in
            total + (meld.kind == .concealedKong ? 2 : meld.kind.isKong ? 1 : 0)
        }
        return opened + kongs + bonuses.reduce(0) { $0 + ($1.kind == laizi ? 2 : 1) }
    }

    static func transfers(score: Score, winner: Seat, source: Seat?, dealer: Seat,
                          doubles: [Int], liable: Seat?, robbed: Bool) -> [Int] {
        var transfers = Array(repeating: 0, count: 4)
        for payer in Seat.allCases where payer != winner {
            let points: Int
            if robbed, let source {
                // The kong declarer covers all three shares at the soft small-kong rate.
                let dealerBoost = payer == dealer || source == dealer ? 1 : 0
                let payerDoubles = payer == source ? doubles[winner.id] : doubles[payer.id]
                points = 1 << (1 + doubles[source.id] + payerDoubles + dealerBoost)
            } else {
                var amount = score.base << (doubles[winner.id] + doubles[payer.id] + (score.hard ? 1 : 0))
                if score.base == 1 {
                    if winner == dealer || payer == dealer { amount *= 2 }
                    if source == nil || payer == source { amount *= 2 }
                } else if source == nil || payer == source {
                    amount = amount * 3 / 2
                }
                points = amount
            }
            transfers[(liable ?? payer).id] -= points
            transfers[winner.id] += points
        }
        return transfers
    }
}
