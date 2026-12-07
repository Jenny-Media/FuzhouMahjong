/// Mahj Life's Manila sheet, with the table's agreed base expressed in points.
enum ManilaScoring {
    private static let base = 25
    static let popEye = 100
    static let openingFlowers = 5
    static let flowerMilestones: Set<Int> = [13, 16, 19]

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var points: Int { lines.reduce(0) { $0 + $1.value } }
    }

    static func bonus(_ tile: Tile) -> Bool { !tile.kind.suit.isNumbered }

    static func roll<R: RandomNumberGenerator>(using random: inout R) -> Int {
        Int.random(in: 1...6, using: &random) + Int.random(in: 1...6, using: &random)
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: Int,
                     joker: TileKind, beforeFifthDiscard: Bool) -> Score? {
        guard let winningTile = concealed.last else { return nil }
        let remainingSets = 5 - melds.count
        let exposureGroups = melds.map {
            RegionalHand.Group(kind: $0.kind == .chow ? .sequence : .triplet, tiles: $0.tiles.map(\.kind))
        }
        let sevenPairsPossible = melds.isEmpty
        let standardPossible = WildcardHand.groups(concealed, wildcards: [joker], sets: remainingSets) != nil
        guard standardPossible || sevenPairsPossible else { return nil }
        let availableFaces = RegionalHand.kinds.filter { $0.suit.isNumbered }
        var natural = concealed.filter { $0 != joker }
        let jokerCount = concealed.count - natural.count
        // The hand with all three copies is resolved as soon as it is drawn.
        guard jokerCount < 3 else { return nil }

        var beforeWin = Array(concealed.dropLast())
        let singleJokerWait: Bool
        if let index = beforeWin.firstIndex(of: joker) {
            beforeWin.remove(at: index)
            singleJokerWait = WildcardHand.groups(beforeWin, wildcards: [joker], sets: remainingSets, needsPair: false) != nil
        } else {
            singleJokerWait = false
        }
        let physicalSuits = Set((natural + exposureGroups.flatMap(\.tiles)).map(\.suit))
        let naturalCounts = Dictionary(grouping: natural, by: { $0 }).mapValues(\.count)
        let oddCount = naturalCounts.values.count { !$0.isMultiple(of: 2) }
        let mayBeSevenPairs = sevenPairsPossible && natural.count >= 15 && naturalCounts.count + jokerCount >= 7
            && oddCount <= 3 + jokerCount
        guard standardPossible || mayBeSevenPairs else { return nil }

        var common: [RegionalScoreLine] = [.init(.standardWin, base)]
        if physicalSuits.count == 1 { common.append(.init(.fullFlush, 25)) }
        if flowers == 0 { common.append(.init(.manilaNoFlowers, 25)) }
        if melds.isEmpty { common.append(.init(.concealed, 25)) }
        if beforeFifthDiscard { common.append(.init(.manilaBeforeFifth, 50)) }

        var best: Score?
        var replacements: [TileKind: Int] = [:]
        func score(_ shape: RegionalHand) {
            let groups = shape.groups + exposureGroups
            let sequences = groups.filter { $0.kind == .sequence }
            var lines = common
            if shape.form == .sevenPairs {
                lines.append(.init(.sevenPairs, 25))
            } else {
                if sequences.count == 5 { lines.append(.init(.allSequences, 25)) }
                if sequences.isEmpty { lines.append(.init(.allPungs, 25)) }
                if singleJokerWait { lines.append(.init(.manilaJokerWait, 50)) }
            }
            if [Suit.characters, .circles, .bamboo].contains(where: { suit in
                let starts = Set(sequences.compactMap { group in
                    group.tiles.first.flatMap { $0.suit == suit ? $0.rank : nil }
                })
                return starts.isSuperset(of: [1, 4, 7])
            }) { lines.append(.init(.nineTileStraight, 25)) }

            if let best, best.points >= lines.reduce(0, { $0 + $1.value }) { return }

            // Keep the actual drawn/discarded tile together with the original physical jokers.
            var unplaced = replacements
            let winningKind = winningTile == joker ? nil : winningTile
            var reservedWinningTile = winningKind != nil
            let physical = shape.groups.map { group in
                RegionalHand.Group(kind: group.kind, tiles: group.tiles.map { kind in
                    if reservedWinningTile, kind == winningKind {
                        reservedWinningTile = false
                        return kind
                    }
                    guard let count = unplaced[kind], count > 0 else { return kind }
                    unplaced[kind] = count - 1
                    return joker
                })
            }
            best = Score(shape: .init(form: shape.form, groups: physical), lines: lines)
        }

        func assign(_ pending: Int, from start: Int) {
            if pending == 0 {
                if standardPossible {
                    for shape in RegionalHand.shapes(natural, sets: 5, exposed: melds.count,
                                                     allowsOverfullKindForStructure: jokerCount > 0) {
                        score(shape)
                    }
                }
                if mayBeSevenPairs { sevenPairShapes(natural).forEach(score) }
                return
            }
            for index in start..<availableFaces.count {
                let face = availableFaces[index]
                natural.append(face)
                replacements[face, default: 0] += 1
                assign(pending - 1, from: index)
                replacements[face, default: 0] -= 1
                natural.removeLast()
            }
        }
        assign(jokerCount, from: 0)
        return best
    }

    private static func sevenPairShapes(_ tiles: [TileKind]) -> [RegionalHand] {
        let counts = Dictionary(grouping: tiles, by: { $0 }).mapValues(\.count)
        // With seven distinct pairs, the final set must carry precisely the odd counts.
        let odd = counts.keys.filter { counts[$0, default: 0] % 2 == 1 }.sorted()
        let set: RegionalHand.Group
        switch odd.count {
        case 1 where counts[odd[0], default: 0] >= 3:
            set = .init(kind: .triplet, tiles: Array(repeating: odd[0], count: 3))
        case 3 where odd[0].suit == odd[2].suit
            && odd[1].rank == odd[0].rank + 1 && odd[2].rank == odd[0].rank + 2:
            set = .init(kind: .sequence, tiles: odd)
        default:
            return []
        }
        var remainder = counts
        for face in set.tiles { remainder[face, default: 0] -= 1 }
        let pairs = remainder.keys.filter { remainder[$0] == 2 }.sorted()
        guard pairs.count == 7 else { return [] }
        return [.init(form: .sevenPairs, groups: pairs.map { .init(kind: .pair, tiles: [$0, $0]) } + [set])]
    }

    static func transfers(_ amount: Int, winner: Seat, source: Seat?) -> [Int] {
        let payers = source.map { Set([$0]) } ?? Set(Seat.allCases.filter { $0 != winner })
        return SichuanScoring.transfer(amount, to: winner, from: payers)
    }
}
