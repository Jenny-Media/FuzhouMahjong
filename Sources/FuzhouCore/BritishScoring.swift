struct BritishRound: Codable, Equatable, Sendable {
    var goulash = false
    var exchangePass = 0
    var fishing: [Seat: Set<TileKind>] = [:]
    var originalCall: Set<Seat> = []
    var standingDuringExchange: Set<Seat> = []
}

/// Peter Gregory's British Mahjong reference for BMJA normal play and the goulash.
enum BritishScoring {
    static let wild = TileKind(.bamboo, 2)

    struct Conditions {
        let context: RegionalWinContext
        let goulash: Bool
        let originalCall: Bool
    }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let total: Int
        let winningGroup: Int?
    }

    private struct Candidate {
        let shape: RegionalHand
        var special: RegionalPattern? = nil
        var value = 0
        var fishing = 0
    }

    private struct ScoringGroup {
        let kind: RegionalHand.Group.Kind
        let face: TileKind
        let open: Bool
        let kong: Bool
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: [Tile], conditions: Conditions) -> Score? {
        let context = conditions.context
        let shapes = candidates(concealed, melds: melds, goulash: conditions.goulash,
                                extraWildcard: context.winningTile == wild)
        return shapes.flatMap { shape -> [Score] in
            let winners = shape.shape.groups.indices.filter { shape.shape.groups[$0].tiles.contains(context.winningTile) }
            let placements: [Int?] = winners.isEmpty ? [nil] : winners.map(Optional.some)
            return placements.compactMap { index in
                if conditions.goulash, shape.special == nil,
                   let doubleWild = shape.shape.groups.firstIndex(where: { group in
                       group.tiles.count(where: { $0 == wild }) == 2
                   }), index != doubleWild { return nil }
                if context.robbedKong, shape.special == nil,
                   index.map({ shape.shape.groups[$0].kind != .sequence }) != false { return nil }
                return score(shape, winningGroup: index, melds: melds, flowers: flowers, conditions: conditions)
            }
        }.max { $0.total < $1.total }
    }

    static func waits(_ tiles: [TileKind], melds: [Meld], goulash: Bool) -> Set<TileKind> {
        let visible = tiles + melds.flatMap { $0.tiles.map(\.kind) }
        return Set(RegionalHand.kinds.filter { kind in
            visible.count(where: { $0 == kind }) < 4
                && !candidates(tiles + [kind], melds: melds, goulash: goulash, extraWildcard: kind == wild, onlyFirst: true).isEmpty
        })
    }

    static func losingValue(tiles: [TileKind], melds: [Meld], flowers: [Tile], fishing: Set<TileKind>?,
                            seatWind: Seat, prevailingWind: Seat, originalCall: Bool, goulash: Bool) -> Int {
        let grouped = Dictionary(grouping: tiles.filter { !goulash || $0 != wild }, by: { $0 })
        let concealed = grouped.compactMap { tile, copies -> ScoringGroup? in
            guard copies.count >= 2 else { return nil }
            return ScoringGroup(kind: copies.count == 2 ? .pair : .triplet, face: tile,
                                open: false, kong: copies.count == 4)
        }
        let all = concealed + exposed(melds)
        let context = RegionalWinContext(winningTile: wild, source: nil, seatWind: seatWind, prevailingWind: prevailingWind)
        let bases = baseValue(groups: all, bonuses: flowers, context: context, winner: false)
        let doubles = commonDoubles(in: all, context: context) + bonusDoubles(flowers, for: seatWind) + (originalCall ? 1 : 0)
        var value = min(1_000, bases * (1 << doubles))
        for next in fishing ?? [] {
            let options = candidates(tiles + [next], melds: melds, goulash: goulash, extraWildcard: next == wild)
            for option in options {
                let bonus = flowers.count * 4 * (1 << bonusDoubles(flowers, for: seatWind))
                if option.special == .britishPurity {
                    value = max(value, min(1_000, (bases - flowers.count * 4) * 8 + bonus))
                } else if option.fishing > 0 {
                    value = max(value, min(1_000, option.fishing + bonus))
                }
            }
        }
        return value
    }

    static func transfers(values: [Int], winner: Seat, dealer: Seat) -> [Int] {
        var result = [0, 0, 0, 0]
        let others = Seat.allCases.filter { $0 != winner }
        for seat in others {
            let amount = values[winner.id] * (winner == dealer || seat == dealer ? 2 : 1)
            result[seat.id] -= amount
            result[winner.id] += amount
        }
        for (index, first) in others.enumerated() {
            for second in others.dropFirst(index + 1) {
                let amount = (values[first.id] - values[second.id]) * (first == dealer || second == dealer ? 2 : 1)
                result[first.id] += amount
                result[second.id] -= amount
            }
        }
        return result
    }

    private static func candidates(_ tiles: [TileKind], melds: [Meld], goulash: Bool, extraWildcard: Bool,
                                   onlyFirst: Bool = false) -> [Candidate] {
        let meldChows = melds.count { $0.kind.isChow }
        let maxChows = goulash ? 0 : 1
        let setCount = 4 - melds.count
        guard tiles.count == 3 * setCount + 2 else { return [] }
        var result: [Candidate] = []
        func add(_ groups: [RegionalHand.Group]) {
            if groups.count(where: { $0.kind == .sequence }) + meldChows > maxChows { return }
            if goulash {
                let jokers = groups.map { $0.tiles.count(where: { $0 == wild }) }
                guard jokers.allSatisfy({ $0 <= (extraWildcard ? 2 : 1) }),
                      jokers.filter({ $0 == 2 }).count <= (extraWildcard ? 1 : 0) else { return }
                let triplets = groups.filter { $0.kind == .triplet }.compactMap { $0.wildcardFaces?[0] ?? $0.tiles.first }
                    + exposed(melds).filter { $0.kind == .triplet }.map(\.face)
                guard Set(triplets).count == triplets.count else { return }
            }
            let regular = RegionalHand(form: .regular, groups: groups)
            result.append(Candidate(shape: regular))
            let visible = groups.flatMap { group in
                group.tiles.enumerated().map { index, tile in group.wildcardFaces?[index] ?? tile }
            } + exposed(melds).flatMap { group in Array(repeating: group.face, count: 3) }
            let pungs = groups.filter { $0.kind == .triplet }.compactMap { $0.wildcardFaces?[0] ?? $0.tiles.first }
                + exposed(melds).filter { $0.kind == .triplet }.map(\.face)
            let suits = Set(visible.filter { $0.suit.isNumbered }.map(\.suit))
            let honors = visible.contains { $0.suit.isHonor }
            guard pungs.count == 4 else { return }
            func special(_ pattern: RegionalPattern, _ points: Int = 1_000, fishing: Int = 400) {
                result.append(.init(shape: regular, special: pattern, value: points, fishing: fishing))
            }
            if suits.count == 1, !honors { special(.britishPurity, 0, fishing: 0) }
            if suits.count <= 1, melds.isEmpty { special(.britishBuriedTreasure) }
            if visible.allSatisfy({ tile in tile == TileKind(.dragon, 2)
                || tile.suit == .bamboo && [2, 3, 4, 6, 8].contains(tile.rank) }),
               !goulash || visible.contains(where: { $0.suit == .bamboo }) {
                special(.britishImperialJade)
            }
            if visible.allSatisfy(\.isTerminal) { special(.britishHeadsAndTails) }
            if pungs.count(where: { $0.suit == .dragon }) == 3 { special(.britishThreeScholars) }
            if visible.allSatisfy({ $0.suit.isHonor }) { special(.britishWindsAndDragons) }
            if pungs.count(where: { $0.suit == .wind }) == 4 { special(.britishFourBlessings) }
            if melds.count(where: { $0.kind.isKong }) == 4 { special(.britishFourfoldPlenty) }
        }

        if goulash, tiles.contains(wild) {
            SubstitutedHand.visit(tiles, sets: setCount, wildcards: [wild], allowsSequences: false, canRepresent: { _, _ in true }) { groups in
                add(groups)
                return onlyFirst && !result.isEmpty
            }
        } else {
            for shape in RegionalHand.shapes(tiles, sets: 4, exposed: melds.count) {
                add(shape.groups)
            }
        }
        if melds.isEmpty, !onlyFirst || result.isEmpty {
            result += concealedSpecials(tiles, goulash: goulash, extraWildcard: extraWildcard, onlyFirst: onlyFirst)
        }
        return result
    }

    private static func concealedSpecials(_ tiles: [TileKind], goulash: Bool, extraWildcard: Bool, onlyFirst: Bool) -> [Candidate] {
        let jokerCount = goulash ? tiles.count(where: { $0 == wild }) : 0
        let natural = tiles.filter { !(goulash && $0 == wild) }
        let wildcards: Set<TileKind> = goulash ? [wild] : []
        let byFace = Dictionary(grouping: natural, by: { $0 })
        var result: [Candidate] = []
        func add(_ pattern: RegionalPattern, points: Int, and faces: [TileKind]) {
            guard let fit = SubstitutedHand.fit(tiles, template: .init(kind: .special, faces: faces),
                wildcards: wildcards, canRepresent: { _, _ in true }) else { return }
            if goulash {
                let missing = Dictionary(grouping: byMissing(faces, natural: byFace), by: { $0 })
                guard missing.values.allSatisfy({ $0.count <= (extraWildcard ? 2 : 1) }),
                      missing.values.count(where: { $0.count == 2 }) <= (extraWildcard ? 1 : 0) else { return }
            }
            result.append(.init(shape: .init(form: .regular, groups: [fit]), special: pattern,
                                value: points, fishing: points == 500 ? 200 : 400))
        }

        if natural.allSatisfy(\.isTerminalOrHonor),
           byFace.values.count(where: { !$0.count.isMultiple(of: 2) }) <= jokerCount {
            var pairFaces = natural.sorted()
            for face in byFace.keys.sorted() where !(byFace[face]?.count ?? 0).isMultiple(of: 2) {
                pairFaces.append(face)
            }
            if pairFaces.count < 14 && extraWildcard,
               let spare = RegionalHand.kinds.first(where: { $0.isTerminalOrHonor && !pairFaces.contains($0) }) {
                pairFaces += [spare, spare]
            }
            add(.britishAllPairHonors, points: 500, and: pairFaces.sorted())
        }

        if natural.allSatisfy({ $0.suit.isNumbered }) {
            let suits: [Suit] = [.characters, .circles, .bamboo]
            for pair in [(suits[0], suits[1]), (suits[0], suits[2]), (suits[1], suits[2])] {
                guard natural.allSatisfy({ $0.suit == pair.0 || $0.suit == pair.1 }) else { continue }
                var faces: [TileKind] = []
                for rank in 1...9 {
                    let first = TileKind(pair.0, rank)
                    let second = TileKind(pair.1, rank)
                    let copies = max(byFace[first, default: []].count, byFace[second, default: []].count)
                    faces += Array(repeating: [first, second], count: copies).flatMap { $0 }
                }
                if faces.count <= 14 {
                    for rank in 1...9 where faces.count < 14 {
                        let spare = [TileKind(pair.0, rank), TileKind(pair.1, rank)]
                        if !spare.contains(where: faces.contains) { faces += spare }
                    }
                    add(.britishKnitting, points: 500, and: faces)
                }
            }
            for rank in 1...9 {
                for pair in [(suits[0], suits[1]), (suits[0], suits[2]), (suits[1], suits[2])] {
                    let pairFaces = [TileKind(pair.0, rank), TileKind(pair.1, rank)]
                    var counts = byFace.mapValues(\.count)
                    for tile in pairFaces where counts[tile, default: 0] > 0 { counts[tile, default: 0] -= 1 }
                    var faces = pairFaces
                    for tripletRank in 1...9 {
                        let triplet = suits.map { TileKind($0, tripletRank) }
                        let copies = triplet.map { counts[$0, default: 0] }.max() ?? 0
                        faces += Array(repeating: triplet, count: copies).flatMap { $0 }
                    }
                    if faces.count <= 14 {
                        for rank in 1...9 where faces.count < 14 {
                            let spare = suits.map { TileKind($0, rank) }
                            if !spare.contains(where: faces.contains) { faces += spare }
                        }
                        add(.britishTripleKnitting, points: 500, and: faces)
                    }
                }
            }
        }
        if onlyFirst && !result.isEmpty { return result }
        let winds = (1...4).map { TileKind(.wind, $0) }
        let orphans = RegionalHand.kinds.filter(\.isTerminalOrHonor)
        for duplicate in orphans where natural.allSatisfy(\.isTerminalOrHonor) {
            add(.thirteenOrphans, points: 1_000, and: (orphans + [duplicate]).sorted())
        }
        for suit in [Suit.characters, .circles, .bamboo] {
            if natural.allSatisfy({ $0.suit == suit || $0.suit == .wind }) {
                let snake = ([1] + Array(1...9)).map { TileKind(suit, $0) } + winds
                add(.britishWrigglingSnake, points: 1_000, and: snake)
            }
            if natural.allSatisfy({ $0.suit == suit }) {
                let required = [1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9]
                for duplicate in 1...9 {
                    add(.nineGates, points: 1_000, and: (required + [duplicate]).sorted().map { TileKind(suit, $0) })
                }
            }
        }
        return result
    }

    private static func byMissing(_ faces: [TileKind], natural: [TileKind: [TileKind]]) -> [TileKind] {
        var remaining = natural.mapValues(\.count)
        return faces.filter { face in
            if remaining[face, default: 0] == 0 { return true }
            remaining[face, default: 0] -= 1
            return false
        }
    }

    static func setFace(_ meld: Meld) -> TileKind? {
        meld.tiles.first.map { meld.wildcardRepresentations?[$0.id] ?? $0.kind }
    }

    private static func exposed(_ melds: [Meld]) -> [ScoringGroup] {
        melds.compactMap { meld in
            guard let first = meld.tiles.first else { return nil }
            return ScoringGroup(kind: meld.kind.isChow ? .sequence : .triplet,
                face: meld.wildcardRepresentations?[first.id] ?? first.kind,
                open: meld.kind != .concealedKong, kong: meld.kind.isKong)
        }
    }

    private static func score(_ candidate: Candidate, winningGroup: Int?, melds: [Meld], flowers: [Tile],
                              conditions: Conditions) -> Score {
        let context = conditions.context
        let groups = candidate.shape.groups.enumerated().compactMap { index, group -> ScoringGroup? in
            guard let face = group.wildcardFaces?[0] ?? group.tiles.first, group.kind != .special else { return nil }
            return ScoringGroup(kind: group.kind, face: face, open: !context.selfDraw && index == winningGroup, kong: false)
        } + exposed(melds)
        let ownFlowerDoubles = bonusDoubles(flowers, for: context.seatWind)
        let bonusPoints = flowers.count * 4
        let reserveDraw = context.selfDraw && (context.kongChain > 0 || context.afterFlower)
        let finalDiscard = context.lastTile && !context.selfDraw && !context.robbedKong
        let basic = baseValue(groups: groups, bonuses: flowers, context: context, winner: true)
        let visible = groups.map(\.face)
        let suits = Set(visible.filter { $0.suit.isNumbered }.map(\.suit))
        let hasHonors = visible.contains { $0.suit.isHonor }
        var doubles = commonDoubles(in: groups, context: context) + ownFlowerDoubles
        if !conditions.goulash && groups.allSatisfy({ $0.kind != .sequence }) { doubles += 1 }
        if suits.count == 1 { doubles += 1 }
        if groups.allSatisfy({ $0.kind != .sequence }), visible.allSatisfy(\.isTerminalOrHonor), hasHonors {
            doubles += 1
        }
        if groups.allSatisfy({ !$0.open }), hasHonors, !suits.isEmpty { doubles += 1 }
        if reserveDraw { doubles += 1 }
        if context.lastTile && !context.robbedKong { doubles += 1 }
        if context.robbedKong { doubles += 1 }
        if conditions.originalCall { doubles += 2 }
        let intrinsic = min(1_000, basic * (1 << doubles))
        var total = intrinsic
        var lines = [RegionalScoreLine(.britishBaseScore, basic), .init(.britishDoubles, doubles)]
        var special = candidate.special
        if context.opening == .dealerDeal { special = .heavenlyWin }
        else if context.opening == .firstDiscard { special = .earthlyWin }
        else if reserveDraw && context.winningTile == TileKind(.circles, 5) { special = .ntsPlumBlossom }
        else if !reserveDraw && context.selfDraw && context.lastTile && context.winningTile == TileKind(.circles, 1) {
            special = .ntsMoonlitSea
        } else if context.selfDraw && context.kongChain >= 2 { special = .britishTwofoldFortune }
        if let special {
            if special == .britishPurity {
                let extraDraw = reserveDraw ? 2 : 0
                let handValue = (basic - bonusPoints + extraDraw) * (1 << (3 + (finalDiscard ? 1 : 0)))
                let flowerValue = bonusPoints * (1 << (ownFlowerDoubles + (finalDiscard ? 1 : 0)))
                if handValue + flowerValue >= intrinsic {
                    total = min(1_000, handValue + flowerValue)
                    lines = [.init(special, handValue)]
                    if flowerValue > 0 { lines.append(.init(.britishFlowerValue, flowerValue)) }
                }
            } else {
                let value = special == candidate.special ? candidate.value : 1_000
                let flowerValue = bonusPoints * (1 << (ownFlowerDoubles + (finalDiscard ? 1 : 0)))
                total = min(1_000, value + flowerValue)
                lines = [.init(special, value)]
                if value < 1_000 && flowerValue > 0 { lines.append(.init(.britishFlowerValue, flowerValue)) }
            }
        }
        return Score(shape: candidate.shape, lines: lines, total: total, winningGroup: winningGroup)
    }

    private static func baseValue(groups: [ScoringGroup], bonuses: [Tile], context: RegionalWinContext,
                                  winner: Bool) -> Int {
        let own = TileKind(.wind, context.seatWind.id + 1)
        let round = TileKind(.wind, context.prevailingWind.id + 1)
        let groupValue = groups.reduce(0) { sum, group in
            if group.kind == .pair {
                return sum + (group.face.suit == .dragon ? 2 : 0) + (group.face == own ? 2 : 0) + (group.face == round ? 2 : 0)
            }
            guard group.kind == .triplet else { return sum }
            let pung = (group.open ? 2 : 4) * (group.face.isTerminalOrHonor ? 2 : 1)
            return sum + pung * (group.kong ? 4 : 1)
        }
        let wallWin = winner && context.selfDraw && context.kongChain == 0 && !context.afterFlower
        return groupValue + bonuses.count * 4 + (winner ? 20 : 0) + (wallWin ? 2 : 0)
    }

    private static func commonDoubles(in groups: [ScoringGroup], context: RegionalWinContext) -> Int {
        let own = TileKind(.wind, context.seatWind.id + 1)
        let round = TileKind(.wind, context.prevailingWind.id + 1)
        return groups.filter { $0.kind == .triplet }.reduce(0) { sum, group in
            sum + (group.face.suit == .dragon ? 1 : 0) + (group.face == own ? 1 : 0) + (group.face == round ? 1 : 0)
        }
    }

    private static func bonusDoubles(_ flowers: [Tile], for wind: Seat) -> Int {
        [Suit.flower, .season].reduce(0) { total, suit in
            let family = flowers.filter { $0.kind.suit == suit }
            if family.count == 4 { return total + 2 }
            return total + (family.contains { $0.kind.rank == wind.id + 1 } ? 1 : 0)
        }
    }
}
