/// Nederlandse Mahjong Bond, tournament rules 2002, revision July 2019.
/// Source: https://mahjongbond.org/spelregels/
enum DutchNTSScoring {
    static let handLimit = 2_000

    struct Limit {
        let pattern: RegionalPattern
        let points: Int
    }

    struct Score {
        let shape: RegionalHand
        let completingGroup: Int?
        let lines: [RegionalScoreLine]
        let points: Int
        let winsPriority: Int
    }

    static func transfers(values: [Int], winner: Seat, dealer: Seat) -> [Int] {
        var totals = Array(repeating: 0, count: Seat.allCases.count)
        for receiver in Seat.allCases {
            for payer in Seat.allCases where payer != receiver && payer != winner {
                let stake = values[receiver.id] * (payer == dealer || receiver == dealer ? 2 : 1)
                totals[receiver.id] += stake
                totals[payer.id] -= stake
            }
        }
        return totals
    }

    static func best(concealed: [TileKind], melds: [Meld], context: RegionalWinContext) -> Score? {
        let shapes = winningShapes(concealed, melds: melds, winningTile: context.winningTile)
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        var limits = shapes.compactMap { shape -> Score? in
            guard let limit = regularLimit(shape, melds: melds, tiles: tiles, context: context) else { return nil }
            return limitScore(limit, shape: shape,
                              index: shape.groups.indices.first { shape.groups[$0].tiles.contains(context.winningTile) })
        }
        if melds.isEmpty, let limit = irregularLimit(concealed) {
            limits.append(limitScore(limit, shape: RegionalHand(form: .regular, groups: []), index: nil))
        }
        if let limit = limits.max(by: { $0.points < $1.points }) { return limit }
        guard !shapes.isEmpty else { return nil }

        var remaining = concealed
        if let winner = remaining.firstIndex(of: context.winningTile) { remaining.remove(at: winner) }
        let known = remaining + melds.flatMap { $0.tiles.map(\.kind) }
        let uniqueWait = !RegionalHand.kinds.contains { candidate in
            guard candidate != context.winningTile, known.count(where: { $0 == candidate }) < 4 else { return false }
            let completed = remaining + [candidate]
            return (melds.isEmpty && irregularLimit(completed) != nil)
                || !winningShapes(completed, melds: melds, winningTile: candidate).isEmpty
        }

        return shapes.flatMap { shape in
            shape.groups.indices.filter { shape.groups[$0].tiles.contains(context.winningTile) }.compactMap { index -> Score? in
                let concealed = scoredGroups(shape.groups, melds: melds, source: context.source, completingGroup: index)
                let ordinary = ordinary(groups: concealed, tiles: tiles, seatWind: context.seatWind,
                                        prevailingWind: context.prevailingWind)
                var points = ordinary.points + 20
                if context.selfDraw { points += 2 }
                if uniqueWait { points += 2 }
                let completed = shape.groups[index]
                if completed.kind == .pair { points += 2 }
                if completed.kind == .pair, Set(completed.tiles).count == 2 { points += 10 }

                var special: [RegionalScoreLine] = []
                if concealed.allSatisfy({ $0.kind != .triplet }) { special.append(.init(.allSequences, 1)) }
                if concealed.count(where: { $0.kind == .triplet }) == 4 { special.append(.init(.allPungs, 1)) }
                if tiles.allSatisfy({ !$0.isTerminalOrHonor }) { special.append(.init(.noTerminals, 1)) }
                let pungs = concealed.filter { $0.kind == .triplet }
                let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
                if pungs.count(where: { $0.tile.suit == .wind }) == 3 && pair?.suit == .wind {
                    special.append(.init(.smallWinds, 1))
                }
                if pungs.count(where: { $0.tile.suit == .dragon }) == 2 && pair?.suit == .dragon {
                    special.append(.init(.smallDragons, 1))
                }
                if context.robbedKong { special.append(.init(.robbingKong, 1)) }
                if context.selfDraw {
                    if melds.allSatisfy({ $0.kind == .concealedKong }) { special.append(.init(.ntsHiddenTreasure, 2)) }
                    if context.kongChain > 0 {
                        if context.winningTile == TileKind(.circles, 5) { special.append(.init(.ntsPlumBlossom, 3)) }
                        else if context.kongChain >= 2 { special.append(.init(.consecutiveKongs, 2)) }
                        else { special.append(.init(.afterKong, 1)) }
                    } else if context.lastTile {
                        if context.winningTile == TileKind(.circles, 1) { special.append(.init(.ntsMoonlitSea, 3)) }
                        else { special.append(.init(.lastDraw, 1)) }
                    }
                }
                let doubles = ordinary.doubles + special.reduce(0) { $0 + $1.value }
                guard doubles >= 2 else { return nil }
                let priority: Int = switch completed.kind {
                case .pair: 5
                case .triplet: 4
                case .sequence: 3
                case .special: 0
                }
                let lines: [RegionalScoreLine] = [.init(.ntsBasePoints, points)]
                    + (ordinary.doubles == 0 ? [] : [.init(.ntsHandDoubles, ordinary.doubles)]) + special
                return Score(shape: shape, completingGroup: index, lines: lines,
                             points: min(handLimit, points << min(10, doubles)), winsPriority: priority)
            }
        }.max { lhs, rhs in
            context.selfDraw ? lhs.points < rhs.points
                : (lhs.winsPriority, lhs.points) < (rhs.winsPriority, rhs.points)
        }
    }

    private static func limitScore(_ limit: Limit, shape: RegionalHand, index: Int?) -> Score {
        Score(shape: shape, completingGroup: index, lines: [.init(limit.pattern, limit.points)],
              points: limit.points, winsPriority: 6)
    }

    private static func winningShapes(_ concealed: [TileKind], melds: [Meld], winningTile: TileKind) -> [RegionalHand] {
        var shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count)
        let bird = TileKind(.bamboo, 1)
        let cake = TileKind(.circles, 1)
        guard winningTile == cake, concealed.contains(bird), concealed.contains(cake) else { return shapes }
        var remainder = concealed
        if let index = remainder.firstIndex(of: bird) { remainder.remove(at: index) }
        if let index = remainder.firstIndex(of: cake) { remainder.remove(at: index) }
        guard let standIn = RegionalHand.kinds.first(where: { !remainder.contains($0) }) else { return shapes }
        shapes += RegionalHand.shapes(remainder + [standIn, standIn], sets: 4, exposed: melds.count).compactMap { shape in
            guard let index = shape.groups.firstIndex(where: { $0.kind == .pair && $0.tiles[0] == standIn }) else { return nil }
            var groups = shape.groups
            groups[index] = .init(kind: .pair, tiles: [bird, cake])
            return RegionalHand(form: .regular, groups: groups)
        }
        return shapes
    }

    private static func regularLimit(_ shape: RegionalHand, melds: [Meld], tiles: [TileKind],
                                     context: RegionalWinContext) -> Limit? {
        let groups = scoredGroups(shape.groups, melds: melds, source: context.source, completingGroup: nil)
        let pungs = groups.filter { $0.kind == .triplet }.map(\.tile)
        if pungs.count(where: { $0.suit == .wind }) == 4 { return Limit(pattern: .bigWinds, points: handLimit) }
        if pungs.count(where: { $0.suit == .dragon }) == 3 { return Limit(pattern: .bigDragons, points: handLimit) }
        if tiles.allSatisfy({ ($0.suit == .bamboo && [2, 3, 4, 6, 8].contains($0.rank)) || $0 == TileKind(.dragon, 2) }) {
            return Limit(pattern: .ntsJadeHand, points: handLimit)
        }
        if tiles.allSatisfy(\.isTerminal) { return Limit(pattern: .allTerminals, points: handLimit) }
        if melds.count(where: { $0.kind == .concealedKong }) == 4 {
            return Limit(pattern: .fourKongs, points: handLimit)
        }
        if context.opening == .dealerDeal { return Limit(pattern: .heavenlyWin, points: handLimit) }
        if context.opening == .firstDiscard { return Limit(pattern: .earthlyWin, points: 1_000) }
        if Set(tiles.map(\.suit)).count == 1, tiles[0].suit.isNumbered,
           pungs.map(\.rank).sorted() == [1, 9],
           let pair = groups.first(where: { $0.kind == .pair })?.tile.rank {
            let starts = groups.filter { $0.kind == .sequence }.map(\.tile.rank).sorted()
            if (pair == 2 && starts == [3, 6]) || (pair == 5 && starts == [2, 6]) || (pair == 8 && starts == [2, 5]) {
                return Limit(pattern: .ntsWindingSnake, points: 1_000)
            }
        }
        return nil
    }

    static func irregularLimit(_ concealed: [TileKind]) -> Limit? {
        guard concealed.count == 14 else { return nil }
        let counts = Dictionary(grouping: concealed, by: { $0 }).mapValues(\.count)
        guard counts.values.allSatisfy({ $0 <= 4 }) else { return nil }
        let numbered = concealed.filter { $0.suit.isNumbered }
        let suits = Set(numbered.map(\.suit))
        let honors = concealed.filter { $0.suit.isHonor }
        let distinctHonors = Set(honors)
        let winds = distinctHonors.filter { $0.suit == .wind }
        let dragons = distinctHonors.filter { $0.suit == .dragon }
        if counts.keys.count == 13, counts.keys.allSatisfy(\.isTerminalOrHonor) {
            return Limit(pattern: .thirteenOrphans, points: handLimit)
        }
        if let tile = concealed.first, RegionalHand.isNineGates(concealed, winningTile: tile, requiresNineSidedWait: false) {
            return Limit(pattern: .nineGates, points: handLimit)
        }
        if counts.values.allSatisfy({ $0.isMultiple(of: 2) }) {
            if suits.isEmpty { return Limit(pattern: .ntsHonorTwins, points: handLimit) }
            if suits.count == 1 {
                if honors.isEmpty { return Limit(pattern: .ntsPureTwins, points: 1_000) }
                if numbered.allSatisfy(\.isTerminal) { return Limit(pattern: .ntsVeryCleanTwins, points: 1_000) }
                return Limit(pattern: .ntsCleanTwins, points: 500)
            }
            return Limit(pattern: .sevenPairs, points: 250)
        }
        if suits.count == 1 {
            let ranks = Set(numbered.map(\.rank))
            if numbered.count == 7, ranks == Set(1...7), winds.count == 4, dragons.count == 3 {
                return Limit(pattern: .ntsPekingCourt, points: 1_000)
            }
            if ranks == Set(1...9) {
                if counts.keys.count == 13, winds.count == 4, dragons.isEmpty {
                    return Limit(pattern: .ntsWindSnake, points: 1_000)
                }
                if numbered.count == 9, dragons.count == 3, winds.count == 1,
                   let wind = winds.first, counts[wind] == 2 {
                    return Limit(pattern: .ntsDragonSnake, points: 1_000)
                }
            }
        }
        return nil
    }

    static func settleLosingHand(_ concealed: [TileKind], melds: [Meld], seatWind: Seat, prevailingWind: Seat) -> Int {
        let kinds = Dictionary(grouping: concealed, by: { $0 })
        let sets = kinds.flatMap { tile, copies -> [RegionalHand.Group] in
            if copies.count >= 3 {
                return [.init(kind: .triplet, tiles: Array(copies.prefix(3)))]
            }
            return copies.count == 2 ? [.init(kind: .pair, tiles: [tile, tile])] : []
        }
        let groups = scoredGroups(sets, melds: melds, source: nil, completingGroup: nil)
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let value = ordinary(groups: groups, tiles: tiles, seatWind: seatWind, prevailingWind: prevailingWind)
        guard melds.isEmpty else { return min(handLimit, value.points << min(10, value.doubles)) }
        let waitingLimit = RegionalHand.kinds.compactMap { candidate -> Int? in
            guard kinds[candidate, default: []].count < 4 else { return nil }
            return irregularLimit(concealed + [candidate]).map { $0.points / 2 }
        }.max() ?? 0
        return max(waitingLimit, min(handLimit, value.points << min(10, value.doubles)))
    }

    private struct ScoredGroup {
        let kind: RegionalHand.Group.Kind
        let tile: TileKind
        let concealed: Bool
        let kong: Bool
    }

    private static func scoredGroups(_ groups: [RegionalHand.Group], melds: [Meld],
                                     source: Seat?, completingGroup: Int?) -> [ScoredGroup] {
        groups.enumerated().map { index, group in
            ScoredGroup(kind: group.kind, tile: group.tiles[0], concealed: source == nil || index != completingGroup, kong: false)
        } + melds.map { meld in
            ScoredGroup(kind: meld.kind == .chow ? .sequence : .triplet, tile: meld.tiles[0].kind,
                        concealed: meld.kind == .concealedKong, kong: meld.kind.isKong)
        }
    }

    private static func ordinary(groups: [ScoredGroup], tiles: [TileKind], seatWind: Seat,
                                 prevailingWind: Seat) -> (points: Int, doubles: Int) {
        let seat = TileKind(.wind, seatWind.id + 1)
        let prevailing = TileKind(.wind, prevailingWind.id + 1)
        var points = 0
        var doubles = 0
        for group in groups {
            let tile = group.tile
            let valueHonors = (tile.suit == .dragon ? 1 : 0) + (tile == seat ? 1 : 0) + (tile == prevailing ? 1 : 0)
            switch group.kind {
            case .pair:
                points += 2 * valueHonors
            case .sequence, .special:
                break
            case .triplet:
                let openPung = tile.isTerminalOrHonor ? 4 : 2
                points += openPung * (group.concealed ? 2 : 1) * (group.kong ? 4 : 1)
                doubles += valueHonors
            }
        }
        let concealedPungs = groups.count { $0.kind == .triplet && $0.concealed }
        let concealedKongs = groups.count { $0.kong && $0.concealed }
        let kongs = groups.count { $0.kong }
        if kongs == 4 { doubles += 3 }
        else if concealedPungs == 4 || concealedKongs == 3 { doubles += 2 }
        else if concealedPungs == 3 { doubles += 1 }

        let numbered = tiles.filter { $0.suit.isNumbered }
        let suits = Set(numbered.map(\.suit))
        let hasHonors = numbered.count < tiles.count
        let terminals = numbered.allSatisfy(\.isTerminal)
        if suits.isEmpty || (suits.count == 1 && !hasHonors) { doubles += 3 }
        else if suits.count == 1 && terminals { doubles += 2 }
        else if suits.count == 1 || (hasHonors && terminals) { doubles += 1 }
        return (points, doubles)
    }
}
