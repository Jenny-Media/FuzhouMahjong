struct NingboRound: Codable, Equatable, Sendable {
    let indicator: TileKind

    var wildcards: Set<TileKind> {
        if indicator.suit.isBonus {
            return Set((1...4).filter { $0 != indicator.rank }.map { TileKind(indicator.suit, $0) })
        }
        return [indicator]
    }
}

/// The three-caishen form described by Tongcheng, with a one-point offline base.
enum NingboScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let winningGroup: Int?

        var tai: Int { lines.reduce(0) { $0 + $1.value } }
    }

    static func contracts(_ melds: [[Meld]]) -> [Seat: Set<Seat>] {
        var result: [Seat: Set<Seat>] = [:]
        for seat in Seat.allCases {
            let sources = Dictionary(grouping: melds[seat.id].compactMap(\.from), by: { $0 })
            for partner in sources.keys where sources[partner, default: []].count >= 3 {
                result[seat, default: []].insert(partner)
                result[partner, default: []].insert(seat)
            }
        }
        return result
    }

    static func transfers(tai: Int, winner: Seat, source: Seat?, partners: Set<Seat>,
                          kongSource: Seat?, robbed: Bool) -> [Int] {
        let payments: [Seat: Int]
        if robbed, let source {
            payments = [source: 5]
        } else if let kongSource, source == nil {
            payments = [kongSource: partners.contains(kongSource) ? 10 : 5]
        } else if let source {
            let additional = partners.subtracting([source]).map { ($0, 2) }
            payments = Dictionary(uniqueKeysWithValues: [(source, partners.contains(source) ? 5 : 2)] + additional)
        } else if !partners.isEmpty {
            payments = Dictionary(uniqueKeysWithValues: partners.map { ($0, 5) })
        } else {
            payments = Dictionary(uniqueKeysWithValues: Seat.allCases.filter { $0 != winner }.map { ($0, 1) })
        }
        var result = Seat.allCases.map { -tai * payments[$0, default: 0] }
        result[winner.id] = -result.reduce(0, +)
        return result
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: [Tile], wildcards: Set<TileKind>,
                     context: RegionalWinContext) -> Score? {
        let wildCount = concealed.count(where: wildcards.contains)
        let sets = 4 - melds.count
        guard concealed.count == sets * 3 + 2 else { return nil }
        if !context.selfDraw && !context.robbedKong && wildCount == 3 { return nil }
        var best: Score?
        if wildCount == 0 {
            for shape in RegionalHand.shapes(concealed, sets: 4, exposed: melds.count) {
                examine(shape.groups)
            }
        } else {
            guard WildcardHand.groups(concealed, wildcards: wildcards, sets: sets) != nil else { return nil }
            SubstitutedHand.visit(concealed, sets: sets, wildcards: wildcards, canRepresent: { _, _ in true }) { groups in
                examine(groups)
                return false
            }
        }
        return best

        func examine(_ groups: [RegionalHand.Group]) {
            for (index, group) in groups.enumerated() where group.tiles.contains(context.winningTile) {
                let pairedWithWildcard = group.kind == .pair && group.tiles.contains(where: wildcards.contains)
                    && (group.wildcardFaces?.isEmpty == false || context.selfDraw)
                if !context.selfDraw && pairedWithWildcard { continue }
                let score = value(groups, winningGroup: index, melds: melds, flowers: flowers, context: context,
                                  wildcards: wildcards, wildCount: wildCount, pairedWithWildcard: pairedWithWildcard)
                if let score, score.tai > (best?.tai ?? 0) { best = score }
            }
        }
    }

    private static func value(_ groups: [RegionalHand.Group], winningGroup: Int, melds: [Meld],
                              flowers: [Tile], context: RegionalWinContext, wildcards: Set<TileKind>,
                              wildCount: Int, pairedWithWildcard: Bool) -> Score? {
        let interpreted = groups.map { group in
            (group.kind, group.tiles.enumerated().map { index, tile in group.wildcardFaces?[index] ?? tile }.sorted())
        }
        let open = melds.map { meld in (meld.kind.isChow ? RegionalHand.Group.Kind.sequence : .triplet,
                                      meld.tiles.map(\.kind).sorted()) }
        let complete = interpreted + open
        let all = complete.flatMap(\.1)
        let suits = Set(all.filter { $0.suit.isNumbered }.map(\.suit))
        let hasHonors = all.contains { $0.suit.isHonor }
        let pungs = complete.filter { $0.0 == .triplet }.compactMap { $0.1.first }
        let pair = complete.first { $0.0 == .pair }?.1.first
        let winning = interpreted[winningGroup]
        let seatWind = TileKind(.wind, context.seatWind.id + 1)
        let roundWind = TileKind(.wind, context.prevailingWind.id + 1)
        var lines: [RegionalScoreLine] = []
        func add(_ pattern: RegionalPattern, _ points: Int, if condition: Bool) {
            if condition { lines.append(.init(pattern, points)) }
        }
        if suits.isEmpty {
            add(.allHonors, 8, if: true)
        } else if suits.count == 1 {
            add(hasHonors ? .halfFlush : .fullFlush, hasHonors ? 2 : 4, if: true)
        }
        add(.allPungs, 2, if: pungs.count == 4)
        add(.dragonPungs, pungs.count { $0.suit == .dragon }, if: pungs.contains { $0.suit == .dragon })
        add(.seatWind, 1, if: pungs.contains(seatWind))
        add(.prevailingWind, 1, if: pungs.contains(roundWind))
        add(.ningboHard, 1, if: groups.allSatisfy { $0.wildcardFaces?.isEmpty != false })
        add(.selfDraw, 1, if: context.selfDraw)
        add(.afterKong, 1, if: context.selfDraw && (context.kongChain > 0 || context.afterFlower))
        add(.lastDraw, 1, if: context.selfDraw && context.lastTile)
        add(.robbingKong, 1, if: context.robbedKong)
        add(.allCalled, 1, if: melds.count == 4 && melds.allSatisfy { $0.from != nil })
        if pairedWithWildcard {
            add(.ningboCaishenWait, 1, if: true)
        } else if winning.0 == .pair {
            add(.pairWait, 1, if: true)
        } else if winning.0 == .triplet {
            add(.ningboTwoPairsWait, 1, if: true)
        } else if winning.0 == .sequence, let first = winning.1.first {
            let rank = context.winningTile.rank
            let fromWildcard = wildcards.contains(context.winningTile)
            let edge = !fromWildcard && ((first.rank == 1 && rank == 3) || (first.rank == 7 && rank == 7))
            let closed = !fromWildcard && rank == first.rank + 1
            add(.edgeWait, 1, if: edge)
            add(.closedWait, 1, if: closed)
            add(.allSequences, 1, if: !edge && !closed && !fromWildcard && pungs.isEmpty
                && pair != roundWind && pair != seatWind && pair?.suit != .dragon)
        }
        let flowerGroups = Dictionary(grouping: flowers, by: \.kind.suit)
        for family in [Suit.flower, .season] {
            let exposed = flowerGroups[family, default: []]
            if exposed.count == 4 {
                add(.flowerSet, 2, if: true)
            } else {
                add(.seatFlowers, 1, if: exposed.contains { $0.kind.rank == context.seatWind.id + 1 })
            }
        }
        guard lines.reduce(0, { $0 + $1.value }) > 4 else { return nil }
        if flowers.count == 8 {
            lines.removeAll { $0.pattern == .flowerSet || $0.pattern == .seatFlowers }
            lines.append(.init(.eightFlowers, 8))
        }
        add(.ningboThreeCaishen, 3, if: wildCount == 3 && context.selfDraw)
        add(.heavenlyWin, 8, if: context.opening == .dealerDeal)
        add(.earthlyWin, 6, if: context.opening == .firstDiscard)
        return Score(shape: .init(form: .regular, groups: groups), lines: lines, winningGroup: winningGroup)
    }
}
