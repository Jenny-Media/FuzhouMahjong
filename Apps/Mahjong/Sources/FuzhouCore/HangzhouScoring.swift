/// Bianfeng's 2020 white-dragon, fixed eightfold dealer tournament rules.
/// Source: https://wap.gameabc.com/rule/329/nMah2.html
enum HangzhouScoring {
    static let wildcard = TileKind(.dragon, 3)
    private static let wildcards: Set<TileKind> = [wildcard]

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var multiplier: Int { lines.reduce(1) { $0 * $1.value } }
        var winningGroup: Int? = nil
    }

    struct Float: Codable, Equatable, Sendable {
        var count: Int
        var kongChain: Int
    }

    private struct Pairs {
        let groups: [RegionalHand.Group]
        let luxury: Int
        let wildCount: Int
    }

    static func canFloat(afterDiscard concealed: [TileKind], melds: [Meld]) -> Bool {
        whiteWait(concealed, melds: melds) != nil
    }

    private static func whiteWait(_ beforeDraw: [TileKind], melds: [Meld])
        -> (sets: [RegionalHand.Group]?, pairs: Pairs?)? {
        var remainder = beforeDraw
        guard let white = remainder.firstIndex(of: wildcard) else { return nil }
        remainder.remove(at: white)
        let sets = WildcardHand.groups(remainder, wildcards: wildcards, sets: 4 - melds.count, needsPair: false)
        let pairs = melds.isEmpty ? formPairs(remainder, count: 6) : nil
        return sets == nil && pairs == nil ? nil : (sets, pairs)
    }

    static func best(beforeWin: [TileKind], melds: [Meld], context: RegionalWinContext,
                     floating: Float?) -> Score? {
        let winner = context.winningTile
        let concealed = beforeWin + [winner]
        let sets = WildcardHand.groups(concealed, wildcards: wildcards, sets: 4 - melds.count)
        let pairs = melds.isEmpty ? formPairs(concealed, count: 7) : nil
        let whitePair = RegionalHand.Group(kind: .pair, tiles: [wildcard, winner])
        let kong = context.selfDraw ? context.kongChain : 0
        let kongLines: [RegionalScoreLine] = kong > 0 ? [.init(.afterKong, 1 << min(4, kong))] : []
        var candidates: [Score] = []
        if let sets {
            let shape = RegionalHand(form: .regular, groups: sets)
            candidates.append(Score(shape: shape, lines: [.init(.standardWin, 1)] + kongLines))
        }
        if let pairs {
            let shape = RegionalHand(form: .sevenPairs, groups: pairs.groups)
            candidates.append(Score(shape: shape, lines: pairLines(pairs, addsWildcard: false) + kongLines))
        }
        if context.selfDraw, let boom = whiteWait(beforeWin, melds: melds) {
            let floats = floating?.count ?? 0
            let boutKong = max(kong, floating?.kongChain ?? 0)
            var bonuses: [RegionalScoreLine] = [.init(.hangzhouWhiteWait, 2)]
            if floats > 0 { bonuses.append(.init(.hangzhouFloat, 1 << min(3, floats))) }
            if boutKong > 0 { bonuses.append(.init(.afterKong, 1 << min(4, boutKong))) }
            if let sets = boom.sets {
                let shape = RegionalHand(form: .regular, groups: [whitePair] + sets)
                candidates.append(Score(shape: shape, lines: bonuses, winningGroup: 0))
            }
            if let pairs = boom.pairs {
                let shape = RegionalHand(form: .sevenPairs, groups: [whitePair] + pairs.groups)
                candidates.append(Score(shape: shape, lines: pairLines(pairs, addsWildcard: true) + bonuses,
                                        winningGroup: 0))
            }
        }
        return candidates.max { ($0.multiplier, $0.winningGroup != nil ? 1 : 0)
            < ($1.multiplier, $1.winningGroup != nil ? 1 : 0) }
    }

    private static func pairLines(_ pairs: Pairs, addsWildcard: Bool) -> [RegionalScoreLine] {
        var lines: [RegionalScoreLine] = [.init(.sevenPairs, 2)]
        if pairs.luxury > 0 { lines.append(.init(.hangzhouLuxuryPairs, 1 << pairs.luxury)) }
        if pairs.wildCount == 0, !addsWildcard { lines.append(.init(.hangzhouNaturalPairs, 2)) }
        return lines
    }

    private static func formPairs(_ tiles: [TileKind], count: Int) -> Pairs? {
        guard tiles.count == 2 * count else { return nil }
        let natural = Dictionary(grouping: tiles.filter { $0 != wildcard }, by: { $0 })
        let wildcardCount = tiles.count - natural.values.reduce(0) { $0 + $1.count }
        var availableWildcards = wildcardCount
        var groups: [RegionalHand.Group] = []
        var luxury = 0
        for kind in natural.keys.sorted() {
            let count = natural[kind, default: []].count
            guard count <= 4 else { return nil }
            for _ in 0..<(count / 2) { groups.append(.init(kind: .pair, tiles: [kind, kind])) }
            if !count.isMultiple(of: 2) {
                guard availableWildcards > 0 else { return nil }
                availableWildcards -= 1
                groups.append(.init(kind: .pair, tiles: [kind, wildcard]))
            }
            if count >= 3 { luxury += 1 }
        }
        for _ in 0..<(availableWildcards / 2) { groups.append(.init(kind: .pair, tiles: [wildcard, wildcard])) }
        return Pairs(groups: groups, luxury: luxury, wildCount: wildcardCount)
    }

    static func transfers(multiplier: Int, winner: Seat, source: Seat?, dealer: Seat) -> [Int] {
        var results = Array(repeating: 0, count: Seat.allCases.count)
        for payer in Seat.allCases where payer != winner && (source == nil || source == payer) {
            let payment = multiplier * (payer == dealer || winner == dealer ? 8 : 1)
            results[payer.id] -= payment
            results[winner.id] += payment
        }
        return results
    }
}
