struct HongKongModernRound: Codable, Equatable, Sendable {
    enum Ting: String, Codable {
        case open, closed, heavenly, earthly, firstCall

        var line: RegionalScoreLine {
            switch self {
            case .open: .init(.hkOpenTing, 5)
            case .closed: .init(.hkClosedTing, 15)
            case .heavenly: .init(.heavenlyReady, 40)
            case .earthly: .init(.earthlyReady, 30)
            case .firstCall: .init(.hkFirstCallTing, 20)
            }
        }
    }

    struct FlowerOffer: Codable, Equatable, Sendable {
        let winner: Seat
        let payer: Seat?
        let last: Tile
        let resumesOpening: Bool
        let isDealerDraw: Bool

        var points: Int { payer == nil ? 40 : 30 }
        var pattern: RegionalPattern { payer == nil ? .eightFlowers : .hkRobbingAFlower }
    }

    var ting: [Seat: Ting] = [:]
    var immediate: Set<Seat> = []
    var openingResponses: Set<Seat>? = nil
    var horizontalDiscards: [Seat: Tile.ID] = [:]
    var replacementChain = 0
    var flowerOffer: FlowerOffer? = nil
    var acceptedFlowerAward = false
    var interruptedOpening = false
    var winBlocked: Set<Seat> = []
    var restrictedUntilDraw: Set<Seat> = []
    var openingReplacements: [Seat] = []
    var nextOpeningReplacements: [Seat] = []
}

public struct HongKongModernBalance: Identifiable, Codable, Equatable, Sendable {
    public var id: Int { creditor.id * 4 + debtor.id }
    public let creditor: Seat
    public let debtor: Seat
    public var amount: Int
    public var wins: Int
}

/// The game carries a separate balance for each ordered pair of players.
enum HongKongModernSettlement {
    struct Win {
        let seat: Seat
        let source: Seat?
        let points: Int
        var flower = false

        func wonFrom(_ seat: Seat) -> Bool { source == nil || source == seat }
    }

    struct Payment {
        let balance: HongKongModernBalance
        let amount: Int
        let kicked: Bool
    }

    static func settle(_ previous: [HongKongModernBalance], wins: [Win], dealer: Seat, carry: Int)
        -> (outstanding: [HongKongModernBalance], payments: [Payment]) {
        guard !wins.isEmpty else { return (previous, []) }
        let outcomes = Dictionary(uniqueKeysWithValues: wins.map { ($0.seat, $0) })
        var payments: [Payment] = []
        var ledger: [Int: HongKongModernBalance] = [:]
        for var debt in previous {
            let creditorWin = outcomes[debt.creditor]
            let debtorWin = outcomes[debt.debtor]
            if debtorWin?.wonFrom(debt.creditor) == true {
                payments.append(.init(balance: debt, amount: debt.amount / 2, kicked: true))
            } else if debtorWin != nil || wins.contains(where: { $0.seat != debt.creditor && $0.seat != debt.debtor }) {
                payments.append(.init(balance: debt, amount: debt.amount, kicked: false))
            } else {
                if creditorWin?.wonFrom(debt.debtor) == true {
                    debt.amount = debt.amount + (debt.amount + 1) / 2
                    debt.wins += 1
                }
                ledger[debt.id] = debt
            }
        }
        for win in wins {
            for debtor in Seat.allCases where debtor != win.seat && win.wonFrom(debtor) {
                let dealerFaan = !win.flower && (dealer == win.seat || debtor == dealer) ? 1 + 2 * carry : 0
                let amount = win.points + dealerFaan
                guard amount > 0 else { continue }
                let id = win.seat.id * 4 + debtor.id
                if var debt = ledger[id] {
                    debt.amount += amount
                    ledger[id] = debt
                } else {
                    ledger[id] = .init(creditor: win.seat, debtor: debtor, amount: amount, wins: 1)
                }
            }
        }
        return (ledger.values.sorted { $0.id < $1.id }, payments)
    }
}

enum HongKongModernScoring {
    enum Form { case standard, orphans, isolated, liGu }

    struct Interpretation {
        let form: Form
        let shape: RegionalHand
    }

    struct Conditions {
        let context: RegionalWinContext
        let ting: HongKongModernRound.Ting?
        let immediate: Bool
        let rivers: Int
        let consecutiveReplacements: Int
        let discardWinners: Int
    }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let winningGroup: Int?
        var total: Int { lines.reduce(0) { $0 + $1.value } }
    }

    struct Group {
        let kind: RegionalHand.Group.Kind
        let tiles: [TileKind]
        var exposed = false
        var kong = false

        var face: TileKind { tiles[0] }
        var isChow: Bool { kind == .sequence }
        var isPung: Bool { kind == .triplet }
        var isPair: Bool { kind == .pair }
    }

    static func waits(_ tiles: [TileKind], melds: [Meld]) -> Set<TileKind> {
        guard tiles.count + 3 * melds.count == 16 else { return [] }
        let visible = Dictionary(grouping: tiles + melds.flatMap { $0.tiles.map(\.kind) }, by: { $0 })
        return Set(RegionalHand.kinds.filter { kind in
            visible[kind, default: []].count < 4 && !interpretations(tiles + [kind], melds: melds, first: true).isEmpty
        })
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: [Tile], conditions: Conditions) -> Score? {
        let shapes = interpretations(concealed, melds: melds)
        guard !shapes.isEmpty else { return nil }
        let winner = conditions.context.winningTile
        var prior = concealed
        if let index = prior.firstIndex(of: winner) { prior.remove(at: index) }
        let winningWaits = waits(prior, melds: melds)
        var standard: [Score] = []
        var liGu: [Score] = []
        var other: [Score] = []
        for interpretation in shapes {
            let indices = interpretation.shape.groups.indices.filter { interpretation.shape.groups[$0].tiles.contains(winner) }
            for winningGroup in indices {
                let score = score(interpretation, winningGroup: winningGroup, exposed: melds, flowers: flowers,
                                  prior: prior, waits: winningWaits, conditions: conditions)
                switch interpretation.form {
                case .standard: standard.append(score)
                case .liGu: liGu.append(score)
                case .orphans, .isolated: other.append(score)
                }
            }
        }
        let bestStandard = standard.max { $0.total < $1.total }
        let bestLiGu = liGu.max { $0.total < $1.total }
        if let bestStandard, let bestLiGu {
            let additions = bestLiGu.lines.filter {
                $0.pattern != .twoIdenticalSequences && $0.pattern != .twoIdenticalSequencesTwice
            }
            other.append(.init(shape: bestStandard.shape, lines: bestStandard.lines + additions,
                               winningGroup: bestStandard.winningGroup))
        } else if let basic = bestStandard ?? bestLiGu {
            other.append(basic)
        }
        return other.max { $0.total < $1.total }
    }

    static func interpretations(_ tiles: [TileKind], melds: [Meld], first: Bool = false) -> [Interpretation] {
        let natural = RegionalHand.shapes(tiles, sets: 5, exposed: melds.count)
        var result = natural.map { Interpretation(form: .standard, shape: $0) }
        if first && !result.isEmpty { return result }
        guard melds.allSatisfy({ $0.kind == .concealedKong }) else { return result }
        let counts = Dictionary(grouping: tiles, by: { $0 }).mapValues(\.count)
        guard counts.values.allSatisfy({ $0 <= 4 }), counts.keys.allSatisfy({ RegionalHand.index(of: $0) != nil })
        else { return result }
        if tiles.count == 17, melds.isEmpty {
            if counts.count == 16, counts.keys.filter({ $0.suit.isHonor }).count == 7,
               [Suit.characters, .circles, .bamboo].allSatisfy({ suit in
                   let ranks = counts.keys.filter { $0.suit == suit }.map(\.rank).sorted()
                   return ranks.count == 3 && ranks[1] - ranks[0] >= 3 && ranks[2] - ranks[1] >= 3
               }) {
                result.append(.init(form: .isolated, shape: .init(form: .regular,
                    groups: [.init(kind: .special, tiles: tiles.sorted())])))
            }
            if let odd = counts.first(where: { !$0.value.isMultiple(of: 2) }),
               odd.value == 3, counts.values.count(where: { !$0.isMultiple(of: 2) }) == 1 {
                let groups = counts.keys.sorted().flatMap { face in
                    face == odd.key ? [RegionalHand.Group(kind: .triplet, tiles: [face, face, face])]
                    : Array(repeating: .init(kind: .pair, tiles: [face, face]), count: counts[face, default: 0] / 2)
                }
                result.append(.init(form: .liGu, shape: .init(form: .regular, groups: groups)))
            }
        }
        if first && !result.isEmpty { return result }
        let majors = RegionalHand.kinds.filter(\.isTerminalOrHonor)
        if (melds.count == 1 && tiles.count == 14 || melds.isEmpty && tiles.count == 17),
           majors.allSatisfy({ counts[$0] != nil }) {
            var extra = tiles
            for major in majors {
                if let index = extra.firstIndex(of: major) { extra.remove(at: index) }
            }
            for eye in Set(extra.filter(\.isTerminalOrHonor)).sorted() {
                var set = extra
                guard let index = set.firstIndex(of: eye) else { continue }
                set.remove(at: index)
                if set.isEmpty && melds.count == 1 {
                    let shape = RegionalHand(form: .thirteenOrphans, groups: [.init(kind: .special, tiles: majors + [eye])])
                    result.append(.init(form: .orphans, shape: shape))
                } else if set.count == 3, let group = closedSet(set.sorted()) {
                    let shape = RegionalHand(form: .thirteenOrphans, groups: [.init(kind: .special, tiles: majors + [eye]), group])
                    result.append(.init(form: .orphans, shape: shape))
                }
            }
        }
        return result
    }

    private static func closedSet(_ tiles: [TileKind]) -> RegionalHand.Group? {
        if Set(tiles).count == 1 { return .init(kind: .triplet, tiles: tiles) }
        let first = tiles[0]
        guard first.suit.isNumbered, first.rank <= 7, tiles[1] == TileKind(first.suit, first.rank + 1),
              tiles[2] == TileKind(first.suit, first.rank + 2) else { return nil }
        return .init(kind: .sequence, tiles: tiles)
    }
}

extension HongKongModernScoring {
    private static func score(_ hand: Interpretation, winningGroup: Int, exposed: [Meld], flowers: [Tile],
                              prior: [TileKind], waits: Set<TileKind>, conditions: Conditions) -> Score {
        let context = conditions.context
        let closed = exposed.allSatisfy { $0.kind == .concealedKong }
        let groups = hand.shape.groups.enumerated().flatMap { index, group -> [Group] in
            let opensPung = !context.selfDraw && index == winningGroup && group.kind == .triplet && hand.form == .standard
            if group.kind == .special {
                return Dictionary(grouping: group.tiles, by: { $0 }).values.sorted { $0[0] < $1[0] }.map { tiles in
                    Group(kind: tiles.count == 2 ? .pair : .special, tiles: tiles)
                }
            }
            return [Group(kind: group.kind, tiles: group.tiles, exposed: opensPung)]
        } + exposed.map { .init(kind: $0.kind.isChow ? .sequence : .triplet,
                               tiles: $0.tiles.map(\.kind).sorted(),
                               exposed: $0.kind != .concealedKong, kong: $0.kind.isKong) }
        let tiles = groups.flatMap(\.tiles)
        let honorTiles = tiles.filter { $0.suit.isHonor }
        let bonuses = bonusLines(flowers, seatWind: context.seatWind)
        var lines = bonuses
        let triplets = groups.filter(\.isPung)
        let chows = groups.filter(\.isChow)
        let eyes = groups.filter(\.isPair)
        let windCount = triplets.count(where: { $0.face.suit == .wind })
        let dragonCount = triplets.count(where: { $0.face.suit == .dragon })
        let seat = TileKind(.wind, context.seatWind.id + 1)
        let prevailing = TileKind(.wind, context.prevailingWind.id + 1)

        let windPattern: RegionalPattern? = switch (windCount, eyes.contains { $0.face.suit == .wind }) {
        case (4, _): .bigWinds
        case (3, true): .smallWinds
        case (3, false): .bigThreeWinds
        case (2, true): .smallThreeWinds
        default: nil
        }
        if let windPattern {
            let points: Int = switch windPattern {
            case .bigWinds: 180
            case .smallWinds: 120
            case .bigThreeWinds: 60
            default: 30
            }
            lines.append(.init(windPattern, points))
        }
        if hand.form != .liGu {
            if dragonCount == 3 { lines.append(.init(.bigDragons, 80)) }
            else if dragonCount == 2, eyes.contains(where: { $0.face.suit == .dragon }) { lines.append(.init(.smallDragons, 40)) }
            for group in triplets where group.face.suit.isHonor {
                if group.face.suit == .dragon {
                    if !lines.contains(where: { $0.pattern == .bigDragons || $0.pattern == .smallDragons }) {
                        lines += [.init(.hkHonorSet, 1), .init(.hkMatchingHonor, 1)]
                    }
                } else if windPattern != .bigWinds {
                    let matching = (group.face == seat ? 1 : 0) + (group.face == prevailing ? 1 : 0)
                    if windPattern == nil || matching > 0 { lines.append(.init(.hkHonorSet, 1)) }
                    if matching > 0 { lines.append(.init(.hkMatchingHonor, matching)) }
                }
            }
        }

        if let ting = conditions.ting { lines.append(ting.line) }
        let isClosedTing = conditions.ting != nil && conditions.ting != .open && conditions.ting != .firstCall
        if closed && hand.form == .standard && !isClosedTing && context.opening == .none {
            lines.append(.init(.concealed, 5))
        }
        if conditions.immediate { lines.append(.init(.hkImmediateWin, 5)) }
        if context.selfDraw && context.opening != .dealerDeal {
            if closed { lines.append(.init(.noCallsSelfDraw, 5)) }
            else if conditions.consecutiveReplacements == 0 { lines.append(.init(.selfDraw, 1)) }
        }
        if context.opening == .dealerDeal { lines.append(.init(.heavenlyWin, 120)) }
        else if context.opening == .firstDiscard { lines.append(.init(.earthlyWin, 120)) }
        else if context.opening == .firstCircuit { lines.append(.init(.humanWin, 80)) }

        if conditions.rivers <= 4 { lines.append(.init(.hkFourDiscards, 40)) }
        else if conditions.rivers <= 7 { lines.append(.init(.hkSevenDiscards, 20)) }
        else if conditions.rivers <= 10 { lines.append(.init(.hkTenDiscards, 10)) }
        if context.lastTile { lines.append(.init(context.selfDraw ? .lastDraw : .lastDiscard, 10)) }
        if context.robbedKong { lines.append(.init(.robbingKong, 10)) }
        if conditions.discardWinners == 2 { lines.append(.init(.hkDoubleWin, 5)) }
        if conditions.discardWinners == 3 { lines.append(.init(.hkTripleWin, 10)) }
        if context.selfDraw {
            if conditions.consecutiveReplacements > 1 {
                lines.append(.init(.hkReplacementChain, 5 * (1 << (conditions.consecutiveReplacements - 1))))
            } else if context.afterFlower { lines.append(.init(.hkFlowerDraw, 5)) }
            else if context.kongChain > 0 { lines.append(.init(.afterKong, 5)) }
        }

        switch hand.form {
        case .standard:
            let options = hand.shape.groups[winningGroup]
            let allCalled = exposed.count == 5 && exposed.allSatisfy { !$0.kind.isKong }
            if allCalled {
                lines.append(.init(context.selfDraw ? .halfWait : .allCalled, context.selfDraw ? 20 : 40))
            } else if options.kind == .pair || options.kind == .sequence && isNarrowWait(context.winningTile, in: options.tiles) {
                lines.append(.init(waits.count == 1 ? .hkTrueSingle : .hkApparentSingle, waits.count == 1 ? 2 : 1))
            } else if options.kind == .triplet {
                lines.append(.init(.hkTwoPairsWait, 1))
            }
            if eyes.contains(where: { $0.face.suit.isNumbered && [2, 5, 8].contains($0.face.rank) }) {
                lines.append(.init(.hk258Eyes, 2))
            }
            if chows.count == 5 {
                lines.append(.init(honorTiles.isEmpty && flowers.isEmpty ? .hkGrandAllChows : .allSequences,
                                   honorTiles.isEmpty && flowers.isEmpty ? 15 : 5))
            }
            let kongs = triplets.count(where: \.kong)
            if kongs > 0 { lines.append(.init(.oneKong, kongs * 2)) }
            let closedPungs = triplets.count(where: { !$0.exposed })
            if closedPungs >= 2 {
                let pattern: RegionalPattern = switch closedPungs {
                case 5: kongs == 0 ? .hkFiveNaturalPungs : .fiveConcealedPungs
                case 4: .concealedPungs
                case 3: .threeConcealedPungs
                default: .twoConcealedPungs
                }
                let points = closedPungs == 5 && kongs == 0 ? 240 : [0, 0, 5, 20, 60, 180][closedPungs]
                lines.append(.init(pattern, points))
                if pattern == .hkFiveNaturalPungs { lines.removeAll { $0.pattern == .concealed } }
            }
            if triplets.count == 5 && closedPungs < 5 { lines.append(.init(.allPungs, 40)) }
            lines += groupPatterns(groups)
        case .orphans:
            lines.append(.init(.thirteenOrphans, 120))
            if waits.count >= 13 { lines.append(.init(.hkOrphanGates, 20)) }
        case .isolated:
            lines.append(.init(.hkSixteenIsolated, 60))
            if waits.count >= 16 { lines.append(.init(.hkSixteenGates, 20)) }
            let numbered = tiles.filter { $0.suit.isNumbered }
            if (1...9).contains(where: { rank in Set(numbered.filter { $0.rank == rank }.map(\.suit)).count == 3 }) {
                lines.append(.init(.hkIsolatedTriples, 20))
            }
            let suits: [Suit] = [.characters, .circles, .bamboo]
            let residues = suits.map { suit in Set(numbered.filter { $0.suit == suit }.map { $0.rank % 3 }) }
            if residues.allSatisfy({ $0.count == 1 }), Set(residues).count == 3 {
                lines.append(.init(.hkIsolatedStraight, 30))
            }
        case .liGu:
            lines += liGuPatterns(eyes: eyes, prior: prior)
        }

        lines += distributionPatterns(groups, hand: hand.form, flowers: flowers)
        lines += unkanQuads(groups)
        if lines.contains(where: { $0.pattern == .hkPairs8 || $0.pattern == .hkMinorRun6 }) {
            lines.removeAll { $0.pattern == .fullFlush }
        }
        if lines.contains(where: { [.hkFiveMatchingChows, .hkMixedSteps5, .hkPureSteps5].contains($0.pattern) }) {
            lines.removeAll { $0.pattern == .allSequences || $0.pattern == .hkGrandAllChows }
        }
        if lines.contains(where: { $0.pattern == .hkRun5 || $0.pattern == .hkMinorRun6 }) {
            lines.removeAll { $0.pattern == .allPungs }
        }
        let hasGrandChows = lines.contains { $0.pattern == .hkGrandAllChows }
        if hasGrandChows { lines.removeAll { $0.pattern == .hkNoHonors || $0.pattern == .hkNoFlowers || $0.pattern == .hkNoHonorsOrFlowers } }
        if honorTiles.isEmpty && !hasGrandChows
            && !lines.contains(where: { [.fullFlush, .allTerminals, .pureOutside, .noTerminals,
                                        .hkMissingFive, .hkMissingSuit, .hkPureCommonRank].contains($0.pattern) }) {
            let noFlowers = flowers.isEmpty
            if noFlowers { lines.removeAll { $0.pattern == .hkNoFlowers } }
            lines.append(.init(noFlowers ? .hkNoHonorsOrFlowers : .hkNoHonors, noFlowers ? 5 : 1))
        }
        let conditional = lines.filter { line in
            ![.mcrFlowers, .seatFlowers, .flowerSet, .hkNoFlowers, .selfDraw].contains(line.pattern)
        }
        if conditional.isEmpty, bonuses.reduce(0, { $0 + $1.value }) == 1, hand.form == .standard {
            lines.append(.init(context.selfDraw ? .hkDuck : .hkChicken, context.selfDraw ? 30 : 60))
        }
        return Score(shape: hand.shape, lines: lines, winningGroup: winningGroup)
    }

    private static func isNarrowWait(_ tile: TileKind, in sequence: [TileKind]) -> Bool {
        tile == sequence[1] || tile.rank == 3 && sequence[0].rank == 1 || tile.rank == 7 && sequence[0].rank == 7
    }

    private static func bonusLines(_ flowers: [Tile], seatWind: Seat) -> [RegionalScoreLine] {
        if flowers.isEmpty { return [.init(.hkNoFlowers, 1)] }
        if flowers.count == 8 { return [.init(.eightFlowers, 40)] }
        var lines: [RegionalScoreLine] = []
        for suit in [Suit.flower, .season] {
            let family = flowers.filter { $0.kind.suit == suit }
            if family.count == 4 { lines.append(.init(.flowerSet, 10)) }
            else if !family.isEmpty {
                lines.append(.init(.mcrFlowers, family.count))
                if family.contains(where: { $0.kind.rank == seatWind.id + 1 }) { lines.append(.init(.seatFlowers, 1)) }
            }
        }
        return lines
    }

    private static func liGuPatterns(eyes: [Group], prior: [TileKind]) -> [RegionalScoreLine] {
        var lines = [RegionalScoreLine(.hkLiGu, 40)]
        let counts = Dictionary(grouping: prior, by: { $0 }).mapValues(\.count)
        if counts.values.allSatisfy({ $0.isMultiple(of: 2) }) { lines.append(.init(.hkEightPairWait, 10)) }
        let faces = Set(eyes.map(\.face))
        if faces.count(where: { $0.suit == .wind }) == 4 { lines.append(.init(.hkWindPairs, 40)) }
        if faces.count(where: { $0.suit == .dragon }) == 3 { lines.append(.init(.hkDragonPairs, 20)) }
        for rank in 1...9 where faces.count(where: { $0.suit.isNumbered && $0.rank == rank }) == 3 {
            lines.append(.init(.hkSameRankPairs, 10))
        }
        for suit in [Suit.characters, .circles, .bamboo] {
            let ranks = faces.filter { $0.suit == suit }.map(\.rank).sorted()
            let count = longestConsecutive(ranks)
            if count >= 3 {
                let pattern: RegionalPattern = [.hkPairs3, .hkPairs4, .hkPairs5, .hkPairs6, .hkPairs7, .hkPairs8][count - 3]
                lines.append(.init(pattern, [5, 15, 30, 60, 120, 420][count - 3]))
            }
        }
        return lines
    }

    private static func longestConsecutive(_ ranks: [Int]) -> Int {
        var longest = 0
        var consecutive = 0
        var previous = -1
        for rank in ranks {
            consecutive = rank == previous + 1 ? consecutive + 1 : 1
            longest = max(longest, consecutive)
            previous = rank
        }
        return longest
    }

    private static func distributionPatterns(_ groups: [Group], hand: Form, flowers: [Tile]) -> [RegionalScoreLine] {
        let tiles = groups.flatMap(\.tiles)
        let suits = Set(tiles.map(\.suit))
        let honors = tiles.contains(where: { $0.suit.isHonor })
        let numberSuits = suits.filter(\.isNumbered)
        var result: [RegionalScoreLine] = []
        if numberSuits.isEmpty { result.append(.init(.allHonors, 240)) }
        else if numberSuits.count == 1 {
            result.append(.init(honors ? .halfFlush : .fullFlush, honors ? 40 : 120))
        } else if !honors, numberSuits.count == 2 {
            result.append(.init(.hkMissingSuit, 10))
        }
        if hand != .isolated, suits.count == 5 {
            let complete = Set(groups.filter { $0.isChow || $0.isPung }.map { $0.face.suit }).count == 5
            let hasFlowersAndSeasons = Set(flowers.map { $0.kind.suit }).count == 2
            let pattern: RegionalPattern = if complete { hasFlowersAndSeasons ? .hkBigSevenKinds : .hkBigFiveKinds }
                else { hasFlowersAndSeasons ? .hkSmallSevenKinds : .hkSmallFiveKinds }
            result.append(.init(pattern, complete ? (hasFlowersAndSeasons ? 30 : 20) : (hasFlowersAndSeasons ? 15 : 10)))
        }
        if !honors, tiles.allSatisfy({ !$0.isTerminal }) { result.append(.init(.noTerminals, 10)) }
        if !numberSuits.isEmpty {
            if tiles.allSatisfy(\.isTerminalOrHonor) {
                result.append(.init(honors ? .mixedTerminalsAndHonors : .allTerminals, honors ? 80 : 420))
            } else if groups.allSatisfy({ $0.tiles.contains(where: \.isTerminalOrHonor) }) {
                result.append(.init(honors ? .mixedOutside : .pureOutside, honors ? 40 : 80))
            }
            if (1...9).contains(where: { rank in
                groups.allSatisfy { group in
                    group.face.suit.isHonor || group.tiles.contains(where: { $0.rank == rank })
                }
            }) {
                result.append(.init(honors ? .hkMixedCommonRank : .hkPureCommonRank, honors ? 40 : 120))
            }
        }
        if !honors, !tiles.contains(where: { $0.rank == 5 }),
           !result.contains(where: { [.allTerminals, .pureOutside].contains($0.pattern) }) {
            result.append(.init(.hkMissingFive, 10))
        }
        return result
    }

    private static func unkanQuads(_ groups: [Group]) -> [RegionalScoreLine] {
        var result: [RegionalScoreLine] = []
        for face in Set(groups.flatMap(\.tiles)).sorted() {
            let owners = groups.filter { $0.tiles.contains(face) }
            guard owners.count >= 2,
                  owners.reduce(0, { count, group in count + group.tiles.count(where: { $0 == face }) }) == 4 else { continue }
            let closed = owners.allSatisfy { !$0.exposed }
            let pattern: RegionalPattern = [.hkFourInTwo, .hkFourInThree, .hkFourInFour][owners.count - 2]
            result.append(.init(pattern, [5, 15, 60][owners.count - 2] * (closed ? 2 : 1)))
        }
        if result.count == 2 { result.append(.init(.hkEightUnkanned, 20)) }
        else if result.count >= 3 { result.append(.init(.hkTwelveUnkanned, 80)) }
        return result
    }
}

extension HongKongModernScoring {
    private struct GroupAward {
        let line: RegionalScoreLine
        let mask: Int
        let family: Family

        enum Family {
            case chowMatch, straight, step, terminalChows, terminalPungs, pungMatch, pungRun
        }
    }

    private static func groupPatterns(_ source: [Group]) -> [RegionalScoreLine] {
        let groups = source.sorted { ($0.face, $0.isPair ? 0 : 1) < ($1.face, $1.isPair ? 0 : 1) }
        var options: [GroupAward] = []
        var additions: [RegionalScoreLine] = []
        var identicalChows: [Int] = []
        var similarChows: [Int] = []
        var twoTerminalChows: [Int] = []
        var twoTerminalPungs: [Int] = []
        var twoSimilarPungs: [Int] = []
        var twoConsecutivePungs: [Int] = []
        var maxStepLength = 0
        func add(_ pattern: RegionalPattern, _ value: Int, _ mask: Int, _ family: GroupAward.Family) {
            options.append(.init(line: .init(pattern, value), mask: mask, family: family))
        }
        let additive = Set([RegionalPattern.hkFourMatchingChows, .hkFiveMatchingChows])
        for mask in 1..<(1 << groups.count) where mask.nonzeroBitCount >= 2 {
            let subset = groups.indices.filter { mask & (1 << $0) != 0 }.map { groups[$0] }
            let size = subset.count
            let face = subset.map(\.face).sorted { ($0.rank, $0.suit.rawValue) < ($1.rank, $1.suit.rawValue) }
            guard face.allSatisfy({ $0.suit.isNumbered }) else { continue }
            let ranks = face.map(\.rank)
            let suits = face.map(\.suit)
            let suitCount = Set(suits).count
            let allClosed = subset.allSatisfy { !$0.exposed }
            let scale = allClosed ? 2 : 1
            if subset.allSatisfy(\.isChow) {
                if ranks.allSatisfy({ $0 == ranks[0] }) {
                    if suitCount == 1 {
                        switch size {
                        case 2:
                            identicalChows.append(mask)
                            add(.twoIdenticalSequences, 5, mask, .chowMatch)
                        case 3: add(.threeIdenticalSequences, 30 * scale, mask, .chowMatch)
                        case 4: add(.fourIdenticalSequences, 180 * scale, mask, .chowMatch)
                        default: break
                        }
                    } else if suitCount == size {
                        if size == 2 {
                            similarChows.append(mask)
                            add(.mcrMixedDoubleChow, 3, mask, .chowMatch)
                        } else if size == 3 {
                            add(.threeSimilarSequences, 10 * scale, mask, .chowMatch)
                        }
                    }
                    if size >= 4 {
                        additions.append(.init(size == 4 ? .hkFourMatchingChows : .hkFiveMatchingChows, size == 4 ? 20 : 60))
                    }
                }
                if ranks == [1, 4, 7] {
                    if suitCount == 3 { add(.mcrMixedStraight, 10 * scale, mask, .straight) }
                    if suitCount == 1 { add(.nineTileStraight, 15 * scale, mask, .straight) }
                }
                if ranks == [1, 7], suitCount == 1 {
                    twoTerminalChows.append(mask)
                    add(.mcrTwoTerminalChows, 3, mask, .terminalChows)
                }
                if size >= 3, strideRun(ranks, step: 1) {
                    if suitCount == 1 {
                        let pattern: RegionalPattern = [.hkPureSteps3, .hkPureSteps4, .hkPureSteps5][size - 3]
                        add(pattern, [20, 60, 200][size - 3] * scale, mask, .step)
                        maxStepLength = max(maxStepLength, size)
                    } else if suitCycle(suits) {
                        let pattern: RegionalPattern = [.hkMixedSteps3, .hkMixedSteps4, .hkMixedSteps5][size - 3]
                        add(pattern, [5, 15, 50][size - 3] * scale, mask, .step)
                        maxStepLength = max(maxStepLength, size)
                    }
                }
                if suitCount == 1, size == 3 || size == 4, strideRun(ranks, step: 2) {
                    add(size == 3 ? .hkLeapingChows : .hkGoldenGate, (size == 3 ? 15 : 50) * scale, mask, .step)
                    maxStepLength = max(maxStepLength, size)
                }
            }
            if subset.allSatisfy({ $0.isPung || $0.isPair }) {
                let pairs = subset.count(where: \.isPair)
                if size == 2, pairs == 0, suitCount == 1, ranks == [1, 9] {
                    twoTerminalPungs.append(mask)
                    add(.hkTerminalPungs, 5, mask, .terminalPungs)
                }
                if ranks.allSatisfy({ $0 == ranks[0] }), suitCount == size {
                    if size == 2, pairs == 0 {
                        twoSimilarPungs.append(mask)
                        add(.mcrDoublePung, 5, mask, .pungMatch)
                    }
                    if size == 3 { add(pairs == 0 ? .threeSimilarTriplets : .smallThreeSimilarTriplets,
                                      pairs == 0 ? 40 : 20, mask, .pungMatch) }
                }
                if strideRun(ranks, step: 1) {
                    if suitCount == 1, (pairs == 0 || size > 2) {
                        let major: [RegionalPattern] = [.hkRun2, .threeConsecutiveTriplets, .fourConsecutiveTriplets, .hkRun5]
                        let minor: [RegionalPattern] = [.hkMinorRun3, .hkMinorRun4, .hkMinorRun5, .hkMinorRun6]
                        if size == 2 { twoConsecutivePungs.append(mask) }
                        let pattern = pairs == 0 ? major[size - 2] : minor[size - 3]
                        add(pattern, pairs == 0 ? [5, 30, 90, 240][size - 2] : [15, 60, 150, 480][size - 3],
                            mask, .pungRun)
                    } else if size >= 3, suitCycle(suits) {
                        let major: [RegionalPattern] = [.hkMixedRun3, .hkMixedRun4, .hkMixedRun5]
                        let minor: [RegionalPattern] = [.hkMixedMinorRun3, .hkMixedMinorRun4, .hkMixedMinorRun5, .hkMixedMinorRun6]
                        let pattern = pairs == 0 ? major[size - 3] : minor[size - 3]
                        add(pattern, pairs == 0 ? [20, 60, 180][size - 3] : [10, 40, 90, 260][size - 3],
                            mask, .pungRun)
                    }
                }
            }
        }

        func addDoubles(_ masks: [Int], _ pattern: RegionalPattern, _ value: Int, _ family: GroupAward.Family) {
            let combinations = Set(masks.enumerated().flatMap { index, first in
                masks.dropFirst(index + 1).filter { first & $0 == 0 }.map { first | $0 }
            })
            for mask in combinations.sorted() { add(pattern, value, mask, family) }
        }
        addDoubles(identicalChows, .twoIdenticalSequencesTwice, 20, .chowMatch)
        addDoubles(similarChows, .hkDoubleSimilarChows, 10, .chowMatch)
        addDoubles(twoTerminalChows, .hkDoubleTerminalChows, 25, .terminalChows)
        addDoubles(twoTerminalPungs, .hkDoubleTerminalPungs, 30, .terminalPungs)
        addDoubles(twoSimilarPungs, .hkDoubleSimilarPungs, 20, .pungMatch)
        addDoubles(twoConsecutivePungs, .hkDoubleConsecutivePungs, 20, .pungRun)
        if maxStepLength > 3 {
            options.removeAll { $0.family == .step && $0.mask.nonzeroBitCount < maxStepLength }
        }
        let choice = bestGroupAwards(options)
        let rankMatch = additions.filter { additive.contains($0.pattern) }.max { $0.value < $1.value }
        return choice + [rankMatch].compactMap { $0 }
    }

    private static func strideRun(_ values: [Int], step: Int) -> Bool {
        zip(values, values.dropFirst()).allSatisfy { $0 + step == $1 }
    }

    private static func suitCycle(_ suits: [Suit]) -> Bool {
        Set(suits.prefix(3)).count == 3 && suits.indices.dropFirst(3).allSatisfy { suits[$0] == suits[$0 - 3] }
    }

    private static func bestGroupAwards(_ options: [GroupAward]) -> [RegionalScoreLine] {
        let candidates = options.sorted {
            ($0.line.value, $0.mask.nonzeroBitCount, $0.line.pattern.rawValue, $0.mask)
                > ($1.line.value, $1.mask.nonzeroBitCount, $1.line.pattern.rawValue, $1.mask)
        }
        var best: [GroupAward] = []
        var bestValue = 0
        func visit(_ from: Int, chosen: [GroupAward], value: Int) {
            if value > bestValue {
                best = chosen
                bestValue = value
            }
            for index in from..<candidates.count {
                let option = candidates[index]
                guard chosen.allSatisfy({ other in
                    (other.mask & option.mask).nonzeroBitCount * 2 < min(other.mask.nonzeroBitCount, option.mask.nonzeroBitCount)
                }) else { continue }
                visit(index + 1, chosen: chosen + [option], value: value + option.line.value)
            }
        }
        visit(0, chosen: [], value: 0)
        return best.map(\.line)
    }
}
