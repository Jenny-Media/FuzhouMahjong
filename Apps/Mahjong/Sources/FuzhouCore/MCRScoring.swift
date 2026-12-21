/// World Mahjong Organization 2006 scoring. Fan identifiers retain the rulebook's numbering.
enum MCRScoring {
    enum Fan: Int, CaseIterable {
        case bigFourWinds = 1, bigThreeDragons, allGreen, nineGates, fourKongs, shiftedPairs, orphans
        case allTerminals, littleFourWinds, littleThreeDragons, allHonors, fourConcealedPungs, pureTerminalChows
        case quadrupleChow, fourPureShiftedPungs, fourPureShiftedChows, threeKongs, terminalsAndHonors
        case sevenPairs, greaterKnitted, allEvenPungs, fullFlush, pureTripleChow, pureShiftedPungs, upperTiles, middleTiles, lowerTiles
        case pureStraight, threeSuitTerminalChows, pureShiftedChows, allFives, triplePung, threeConcealedPungs
        case lesserKnitted, knittedStraight, upperFour, lowerFour, bigThreeWinds
        case mixedStraight, reversibleTiles, mixedTripleChow, mixedShiftedPungs, chickenHand, lastDraw, lastDiscard
        case kongReplacement, robbingKong, twoConcealedKongs
        case allPungs, halfFlush, mixedShiftedChows, allTypes, meldedHand, twoDragonPungs
        case outsideHand, fullyConcealed, twoOpenKongs, lastCopy
        case dragonPung, prevailingWind, seatWind, concealedHand, allChows, tileHog, doublePung, twoConcealedPungs
        case concealedKong, allSimples
        case pureDoubleChow, mixedDoubleChow, shortStraight, twoTerminalChows, terminalPung, openKong, oneVoidedSuit, noHonors
        case edgeWait, closedWait, singleWait, selfDraw, flower

        var value: Int {
            switch rawValue {
            case 1...7: 88
            case 8...13: 64
            case 14...15: 48
            case 16...18: 32
            case 19...27: 24
            case 28...33: 16
            case 34...38: 12
            case 39...48: 8
            case 49...54: 6
            case 55...58: 4
            case 59...68: 2
            default: 1
            }
        }
    }

    private static let labels: [RegionalPattern] = [
            .bigWinds, .bigDragons, .riichiAllGreen, .nineGates, .fourKongs, .mcrShiftedPairs,
            .thirteenOrphans, .allTerminals, .smallWinds, .smallDragons, .allHonors, .concealedPungs,
            .mcrPureTerminalChows, .fourIdenticalSequences, .fourConsecutiveTriplets, .mcrFourPureShiftedChows, .threeKongs, .terminalsAndHonors,
            .sevenPairs, .mcrGreaterKnitted, .mcrAllEvenPungs, .fullFlush, .threeIdenticalSequences, .threeConsecutiveTriplets,
            .mcrUpperTiles, .mcrMiddleTiles, .mcrLowerTiles, .nineTileStraight, .mcrThreeSuitTerminalChows, .mcrPureShiftedChows,
            .mcrAllFives, .threeSimilarTriplets, .threeConcealedPungs, .mcrLesserKnitted, .mcrKnittedStraight, .mcrUpperFour,
            .mcrLowerFour, .bigThreeWinds, .mcrMixedStraight, .mcrReversibleTiles, .threeSimilarSequences, .mcrMixedShiftedPungs,
            .mcrChickenHand, .lastDraw, .lastDiscard, .afterKong, .robbingKong, .mcrTwoConcealedKongs,
            .allPungs, .halfFlush, .mcrMixedShiftedChows, .mcrAllTypes, .allCalled, .mcrTwoDragonPungs,
            .terminalInEveryGroup, .noCallsSelfDraw, .mcrTwoOpenKongs, .mcrLastCopy, .dragonPungs, .prevailingWind,
            .seatWind, .concealed, .allSequences, .mcrTileHog, .mcrDoublePung, .twoConcealedPungs,
            .mcrConcealedKong, .noTerminals, .twoIdenticalSequences, .mcrMixedDoubleChow, .mcrShortStraight, .mcrTwoTerminalChows,
            .mcrTerminalPung, .mcrOpenKong, .mcrOneVoidedSuit, .mcrNoHonors, .edgeWait, .closedWait,
            .pairWait, .selfDraw, .mcrFlowers,
    ]

    struct Win {
        let shape: RegionalHand
        let winningGroup: Int?
        let fans: [Fan]
        let flowers: Int

        var qualifyingFan: Int { fans.reduce(0) { $0 + $1.value } }
        var total: Int { qualifyingFan + flowers }

        var lines: [RegionalScoreLine] {
            let counted = Dictionary(grouping: fans, by: { $0 })
            var lines = counted.keys.sorted { $0.rawValue < $1.rawValue }.map { fan in
                RegionalScoreLine(labels[fan.rawValue - 1], fan.value * counted[fan, default: []].count)
            }
            if flowers > 0 { lines.append(.init(.mcrFlowers, flowers)) }
            return lines
        }
    }

    private struct Interpretation {
        let shape: RegionalHand
        var special: Fan? = nil
        var knitted = false
    }

    private struct SetUse {
        let fan: Fan
        let mask: Int
    }

    private struct SetInHand {
        let kind: RegionalHand.Group.Kind
        let face: TileKind
        let tiles: [TileKind]
        let isOpen: Bool
        let isKong: Bool
        let isConcealedPung: Bool
        let mask: Int

        var isChow: Bool { kind == .sequence }
        var isPung: Bool { kind == .triplet }
    }

    private static let suits: [Suit] = [.characters, .circles, .bamboo]
    private static let knittedSets: [[TileKind]] = suits.flatMap { first in
        suits.filter { $0 != first }.map { second in
            let third = suits.first { $0 != first && $0 != second }!
            return [first, second, third].enumerated().flatMap { start, suit in
                [1 + start, 4 + start, 7 + start].map { TileKind(suit, $0) }
            }
        }
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: Int, context: RegionalWinContext,
                     lastCopy: Bool) -> Win? {
        let shapes = interpretations(concealed, exposed: melds.count)
        guard !shapes.isEmpty else { return nil }
        let counts = Dictionary(grouping: Array(concealed.dropLast()) + melds.flatMap { $0.tiles.map(\.kind) }, by: { $0 })
        let waitsOnAnother = RegionalHand.kinds.contains { kind in
            kind != context.winningTile && counts[kind, default: []].count < 4
                && !interpretations(Array(concealed.dropLast()) + [kind], exposed: melds.count).isEmpty
        }
        return shapes.flatMap { interpretation -> [Win] in
            let matches = interpretation.shape.groups.indices.filter {
                interpretation.shape.groups[$0].tiles.contains(context.winningTile)
            }
            let assignments: [Int?] = matches.isEmpty ? [nil] : matches.map(Optional.some)
            return assignments.map { index in
                let fans = score(interpretation, winningGroup: index, melds: melds, tiles: concealed,
                                 context: context, lastCopy: lastCopy, singleWait: !waitsOnAnother)
                return Win(shape: interpretation.shape, winningGroup: index, fans: fans, flowers: flowers)
            }
        }.filter { $0.qualifyingFan >= 8 }.max { $0.total < $1.total }
    }

    static func seating(round: Int, firstDealer: Seat) -> [Seat] {
        let offsets = [
            [0, 1, 2, 3],
            [1, 0, 3, 2],
            [2, 3, 1, 0],
            [3, 2, 0, 1],
        ]
        return offsets[round % offsets.count].map { firstDealer.advanced($0) }
    }

    static func tablePoints(scores: [Int]) -> [Seat: Double] {
        let available = [4.0, 2.0, 1.0, 0.0]
        let counts = Dictionary(grouping: scores, by: { $0 })
        var index = 0
        var points: [Int: Double] = [:]
        for value in counts.keys.sorted(by: >) {
            let count = counts[value, default: []].count
            points[value] = available[index..<(index + count)].reduce(0, +) / Double(count)
            index += count
        }
        return Dictionary(uniqueKeysWithValues: Seat.allCases.map { ($0, points[scores[$0.id], default: 0]) })
    }

    static func transfers(fan: Int, winner: Seat, source: Seat?) -> [Int] {
        var transfer = Seat.allCases.map { seat in
            seat == winner ? 0 : -(8 + (source == nil || seat == source ? fan : 0))
        }
        transfer[winner.id] = -transfer.reduce(0, +)
        return transfer
    }

    private static func interpretations(_ tiles: [TileKind], exposed: Int) -> [Interpretation] {
        let standard = RegionalHand.shapes(tiles, sets: 4, exposed: exposed, sevenPairs: true, thirteenOrphans: true)
        var result = standard.map { shape in
            let special: Fan? = switch shape.form {
            case .regular: nil
            case .sevenPairs: shiftedPairs(shape) ? .shiftedPairs : .sevenPairs
            case .thirteenOrphans: .orphans
            }
            return Interpretation(shape: shape, special: special)
        }
        guard exposed < 2, tiles.count == 14 - 3 * exposed else { return result }
        let distinct = Set(tiles)
        let honors = distinct.filter { $0.suit.isHonor }
        for knitted in knittedSets {
            let suitsFit = distinct.filter { !$0.suit.isHonor }.isSubset(of: knitted)
            if exposed == 0, distinct.count == 14, suitsFit {
                let category: Fan = honors.count == 7 ? .greaterKnitted : .lesserKnitted
                let group = RegionalHand.Group(kind: .special, tiles: tiles.sorted())
                result.append(.init(shape: .init(form: .regular, groups: [group]), special: category,
                                    knitted: honors.count == 5))
            }
            if distinct.isSuperset(of: knitted) {
                var rest = tiles
                for tile in knitted {
                    if let index = rest.firstIndex(of: tile) { rest.remove(at: index) }
                }
                let knit = RegionalHand.Group(kind: .special, tiles: knitted.sorted())
                let restShapes = RegionalHand.shapes(rest, sets: 1, exposed: exposed)
                for shape in restShapes {
                    result.append(.init(shape: .init(form: .regular, groups: [knit] + shape.groups), knitted: true))
                }
            }
        }
        return result
    }

    private static func shiftedPairs(_ shape: RegionalHand) -> Bool {
        let pairs = shape.groups.compactMap { $0.tiles.first }.sorted()
        guard let first = pairs.first, first.suit.isNumbered else { return false }
        return pairs.enumerated().allSatisfy { offset, tile in
            tile.suit == first.suit && tile.rank == first.rank + offset
        }
    }

    private static func score(_ interpretation: Interpretation, winningGroup: Int?, melds: [Meld],
                              tiles: [TileKind], context: RegionalWinContext, lastCopy: Bool, singleWait: Bool) -> [Fan] {
        let sets = setInfo(interpretation.shape, winningGroup: winningGroup, melds: melds, selfDraw: context.selfDraw)
        let crowns = sets.filter { $0.kind == .pair }
        let pair = crowns.first?.face
        let chows = sets.filter(\.isChow)
        let pungs = sets.filter(\.isPung)
        let concealedPungs = pungs.count(where: \.isConcealedPung)
        let closedKongs = pungs.count { $0.isKong && !$0.isOpen }
        let openKongs = pungs.count { $0.isKong && $0.isOpen }
        let allTiles = tiles + melds.flatMap { $0.tiles.map(\.kind) }
        let suitKinds = Set(allTiles.map(\.suit))
        let numberedSuits = suitKinds.filter(\.isNumbered)
        let honors = suitKinds.count > numberedSuits.count
        let ordinary = interpretation.special == nil && !interpretation.knitted
        let hasValidPair = ordinary || interpretation.special == .sevenPairs || interpretation.special == .shiftedPairs
        let closed = melds.allSatisfy { $0.kind == .concealedKong }
        let windPungs = pungs.filter { $0.face.suit == .wind }
        let dragonPungs = pungs.filter { $0.face.suit == .dragon }
        let groupedChows = selectChowFans(chows)
        var fans: [Fan] = groupedChows
        func add(_ fan: Fan, when condition: Bool) { if condition { fans.append(fan) } }
        func addCopies(_ fan: Fan, _ count: Int) { fans += Array(repeating: fan, count: count) }

        if let special = interpretation.special { fans.append(special) }
        add(.knittedStraight, when: interpretation.knitted)
        add(.allGreen, when: allTiles.allSatisfy { $0 == TileKind(.dragon, 2) || ($0.suit == .bamboo && [2, 3, 4, 6, 8].contains($0.rank)) })
        add(.reversibleTiles, when: allTiles.allSatisfy {
            switch $0.suit {
            case .circles: [1, 2, 3, 4, 5, 8, 9].contains($0.rank)
            case .bamboo: [2, 4, 5, 6, 8, 9].contains($0.rank)
            case .dragon: $0.rank == 3
            default: false
            }
        })
        add(.nineGates, when: melds.isEmpty && RegionalHand.isNineGates(
            tiles, winningTile: context.winningTile, requiresNineSidedWait: true
        ))
        add(.allTerminals, when: hasValidPair && allTiles.allSatisfy(\.isTerminal))
        add(.allHonors, when: hasValidPair && allTiles.allSatisfy { $0.suit.isHonor })
        add(.terminalsAndHonors, when: hasValidPair && honors && numberedSuits.count > 0 && allTiles.allSatisfy(\.isTerminalOrHonor))
        add(.fullFlush, when: numberedSuits.count == 1 && !honors)
        add(.halfFlush, when: numberedSuits.count == 1 && honors)
        add(.allTypes, when: suitKinds.count == 5)
        add(.oneVoidedSuit, when: numberedSuits.count == 2)
        add(.noHonors, when: !honors)
        add(.allSimples, when: allTiles.allSatisfy { $0.suit.isNumbered && !$0.isTerminal })
        if !honors {
            let ranks = allTiles.map(\.rank)
            add(.upperTiles, when: ranks.allSatisfy { $0 >= 7 })
            add(.middleTiles, when: ranks.allSatisfy { (4...6).contains($0) })
            add(.lowerTiles, when: ranks.allSatisfy { $0 <= 3 })
            add(.upperFour, when: ranks.allSatisfy { $0 >= 6 })
            add(.lowerFour, when: ranks.allSatisfy { $0 <= 4 })
        }
        if ordinary, let pair, pair.rank == 5, pair.suit.isNumbered, chows.count == 4 {
            let allTerminalChows = chows.allSatisfy { $0.face.rank == 1 || $0.face.rank == 7 }
            if allTerminalChows, chows.count(where: { $0.face.rank == 1 }) == 2 {
                add(.pureTerminalChows, when: chows.allSatisfy { $0.face.suit == pair.suit })
                let bySuit = Dictionary(grouping: chows, by: { $0.face.suit })
                add(.threeSuitTerminalChows, when: bySuit.count == 2 && bySuit[pair.suit] == nil
                    && bySuit.values.allSatisfy { $0.map(\.face.rank).sorted() == [1, 7] })
            }
        }
        add(.allPungs, when: ordinary && pungs.count == 4)
        add(.allChows, when: !honors && sets.allSatisfy { !$0.isPung }
            && (chows.count == 4 || (interpretation.special == nil && interpretation.knitted && chows.count == 1)))
        add(.allEvenPungs, when: ordinary && pungs.count == 4 && !honors && allTiles.allSatisfy { $0.rank.isMultiple(of: 2) })
        add(.allFives, when: ordinary && sets.allSatisfy { $0.tiles.contains { $0.suit.isNumbered && $0.rank == 5 } })
        add(.outsideHand, when: ordinary && sets.allSatisfy { $0.tiles.contains(where: \.isTerminalOrHonor) })

        add(.bigFourWinds, when: windPungs.count == 4)
        add(.littleFourWinds, when: windPungs.count == 3 && pair?.suit == .wind)
        add(.bigThreeWinds, when: windPungs.count == 3)
        add(.bigThreeDragons, when: dragonPungs.count == 3)
        add(.littleThreeDragons, when: dragonPungs.count == 2 && pair?.suit == .dragon)
        add(.twoDragonPungs, when: dragonPungs.count == 2)
        addCopies(.dragonPung, dragonPungs.count)
        let round = TileKind(.wind, context.prevailingWind.id + 1)
        let seat = TileKind(.wind, context.seatWind.id + 1)
        add(.prevailingWind, when: windPungs.contains { $0.face == round })
        add(.seatWind, when: windPungs.contains { $0.face == seat })
        addCopies(.terminalPung, pungs.count { $0.face.isTerminal
            || (windPungs.count < 3 && $0.face.suit == .wind && $0.face != round && $0.face != seat) })

        let suitedPungs = pungs.filter { $0.face.suit.isNumbered }
        fans += pungCombinationFans(suitedPungs)
        switch concealedPungs {
        case 4: fans.append(.fourConcealedPungs)
        case 3: fans.append(.threeConcealedPungs)
        case 2: fans.append(.twoConcealedPungs)
        default: break
        }
        switch openKongs + closedKongs {
        case 4: fans.append(.fourKongs)
        case 3: fans.append(.threeKongs)
        default:
            if closedKongs == 2 { fans.append(.twoConcealedKongs) }
            else if openKongs == 2 || (openKongs == 1 && closedKongs == 1) { fans.append(.twoOpenKongs) }
            else if openKongs == 1 { fans.append(.openKong) }
            if closedKongs == 1 { fans.append(.concealedKong) }
        }
        let kongKinds = Set(pungs.filter(\.isKong).map(\.face))
        addCopies(.tileHog, Dictionary(grouping: allTiles, by: { $0 }).count { tile, copies in
            tile.suit.isNumbered && copies.count == 4 && !kongKinds.contains(tile)
        })
        add(.fullyConcealed, when: closed && context.selfDraw)
        add(.concealedHand, when: closed && !context.selfDraw)
        add(.meldedHand, when: ordinary && !context.selfDraw && melds.count == 4 && melds.allSatisfy { $0.kind != .concealedKong })
        add(.selfDraw, when: context.selfDraw)
        add(.lastDraw, when: context.lastTile && context.selfDraw)
        add(.lastDiscard, when: context.lastTile && !context.selfDraw && !context.robbedKong)
        add(.kongReplacement, when: context.selfDraw && context.kongChain > 0 && !context.afterFlower)
        add(.robbingKong, when: context.robbedKong)
        add(.lastCopy, when: lastCopy)
        if singleWait, interpretation.special == nil, let index = winningGroup {
            let group = interpretation.shape.groups[index]
            switch group.kind {
            case .pair: fans.append(.singleWait)
            case .sequence:
                let low = group.tiles[0].rank
                let rank = context.winningTile.rank
                if (low == 1 && rank == 3) || (low == 7 && rank == 7) { fans.append(.edgeWait) }
                else if rank == low + 1 { fans.append(.closedWait) }
            default: break
            }
        }

        let excluded = Set(fans.flatMap { exclusions[$0, default: []] })
        let eligible = fans.filter { !excluded.contains($0) }
        return eligible.isEmpty ? [.chickenHand] : eligible.sorted { $0.rawValue < $1.rawValue }
    }

    private static func setInfo(_ shape: RegionalHand, winningGroup: Int?, melds: [Meld], selfDraw: Bool) -> [SetInHand] {
        let concealed = shape.groups.enumerated().map { index, group in
            SetInHand(kind: group.kind, face: group.tiles[0], tiles: group.tiles, isOpen: false, isKong: false,
                      isConcealedPung: group.kind == .triplet && (selfDraw || winningGroup != index), mask: 1 << index)
        }
        let exposed = melds.enumerated().map { index, meld in
            let faces = meld.tiles.map(\.kind).sorted()
            return SetInHand(kind: meld.kind.isChow ? .sequence : .triplet, face: faces[0], tiles: faces,
                             isOpen: meld.kind != .concealedKong, isKong: meld.kind.isKong,
                             isConcealedPung: meld.kind == .concealedKong, mask: 1 << (shape.groups.count + index))
        }
        return concealed + exposed
    }

    private static func selectChowFans(_ chows: [SetInHand]) -> [Fan] {
        var options: [SetUse] = []
        for group in subsets(chows, size: 4) + subsets(chows, size: 3) + subsets(chows, size: 2) {
            let faces = group.map(\.face)
            let ranks = faces.map(\.rank).sorted()
            let mask = group.reduce(0) { $0 | $1.mask }
            let suits = Set(faces.map(\.suit)).count
            let runs = Set(ranks).count
            let adjacent = ranks.dropFirst().enumerated().allSatisfy { $0.element == ranks[$0.offset] + 1 }
            let alternate = ranks.dropFirst().enumerated().allSatisfy { $0.element == ranks[$0.offset] + 2 }
            if group.count == 4, suits == 1 {
                if runs == 1 { options.append(.init(fan: .quadrupleChow, mask: mask)) }
                if adjacent || alternate { options.append(.init(fan: .fourPureShiftedChows, mask: mask)) }
            } else if group.count == 3 {
                if suits == 1, runs == 1 { options.append(.init(fan: .pureTripleChow, mask: mask)) }
                if suits == 1, ranks == [1, 4, 7] { options.append(.init(fan: .pureStraight, mask: mask)) }
                if suits == 1, adjacent || alternate { options.append(.init(fan: .pureShiftedChows, mask: mask)) }
                if suits == 3, ranks == [1, 4, 7] { options.append(.init(fan: .mixedStraight, mask: mask)) }
                if suits == 3, runs == 1 { options.append(.init(fan: .mixedTripleChow, mask: mask)) }
                if suits == 3, adjacent { options.append(.init(fan: .mixedShiftedChows, mask: mask)) }
            } else if group.count == 2 {
                if suits == 1, runs == 1 { options.append(.init(fan: .pureDoubleChow, mask: mask)) }
                if suits == 2, runs == 1 { options.append(.init(fan: .mixedDoubleChow, mask: mask)) }
                if suits == 1, ranks[1] - ranks[0] == 3 { options.append(.init(fan: .shortStraight, mask: mask)) }
                if suits == 1, ranks == [1, 7] { options.append(.init(fan: .twoTerminalChows, mask: mask)) }
            }
        }
        return combine(options)
    }

    private static func pungCombinationFans(_ pungs: [SetInHand]) -> [Fan] {
        var options: [SetUse] = []
        for group in subsets(pungs, size: 4) + subsets(pungs, size: 3) + subsets(pungs, size: 2) {
            let faces = group.map(\.face)
            let ranks = faces.map(\.rank).sorted()
            let suits = Set(faces.map(\.suit)).count
            let mask = group.reduce(0) { $0 | $1.mask }
            let sameRank = Set(ranks).count == 1
            let adjacent = ranks.dropFirst().enumerated().allSatisfy { $0.element == ranks[$0.offset] + 1 }
            if group.count == 4, suits == 1, adjacent { options.append(.init(fan: .fourPureShiftedPungs, mask: mask)) }
            if group.count == 3, suits == 1, adjacent { options.append(.init(fan: .pureShiftedPungs, mask: mask)) }
            if group.count == 3, suits == 3, adjacent { options.append(.init(fan: .mixedShiftedPungs, mask: mask)) }
            if group.count == 3, suits == 3, sameRank { options.append(.init(fan: .triplePung, mask: mask)) }
            if group.count == 2, suits == 2, sameRank { options.append(.init(fan: .doublePung, mask: mask)) }
        }
        return combine(options)
    }

    private static func subsets(_ groups: [SetInHand], size: Int) -> [[SetInHand]] {
        guard groups.count >= size else { return [] }
        return (0..<(1 << groups.count)).filter { $0.nonzeroBitCount == size }.map { mask in
            groups.indices.filter { mask & (1 << $0) != 0 }.map { groups[$0] }
        }
    }

    private static func combine(_ options: [SetUse]) -> [Fan] {
        let ordered = options.sorted {
            ($0.fan.rawValue, $0.mask) < ($1.fan.rawValue, $1.mask)
        }
        var best: [SetUse] = []
        func pick(from index: Int, used: Int, chosen: [SetUse], value: Int) {
            if value > best.reduce(0, { $0 + $1.fan.value }) { best = chosen }
            for candidate in ordered.dropFirst(index).enumerated() {
                let use = candidate.element
                guard (used & use.mask).nonzeroBitCount <= 1,
                      !chosen.contains(where: { $0.fan == use.fan && $0.mask & use.mask != 0 }),
                      !chosen.contains(where: { exclusions[$0.fan, default: []].contains(use.fan) }) else { continue }
                pick(from: index + candidate.offset + 1, used: used | use.mask,
                     chosen: chosen + [use], value: value + use.fan.value)
            }
        }
        pick(from: 0, used: 0, chosen: [], value: 0)
        return best.map(\.fan)
    }

    private static let exclusions: [Fan: [Fan]] = [
        .bigFourWinds: [.littleFourWinds, .bigThreeWinds, .allPungs, .prevailingWind, .seatWind, .terminalPung],
        .bigThreeDragons: [.littleThreeDragons, .twoDragonPungs, .dragonPung],
        .nineGates: [.fullFlush, .concealedHand, .terminalPung, .noHonors],
        .fourKongs: [.singleWait],
        .shiftedPairs: [.sevenPairs, .fullFlush, .concealedHand, .singleWait, .noHonors],
        .orphans: [.allTypes, .concealedHand, .singleWait, .terminalsAndHonors],
        .allTerminals: [.terminalsAndHonors, .allPungs, .outsideHand, .terminalPung, .noHonors],
        .littleFourWinds: [.bigThreeWinds, .terminalPung],
        .littleThreeDragons: [.twoDragonPungs, .dragonPung],
        .allHonors: [.allPungs, .outsideHand, .terminalPung],
        .fourConcealedPungs: [.allPungs, .concealedHand],
        .pureTerminalChows: [.sevenPairs, .fullFlush, .allChows, .pureDoubleChow, .twoTerminalChows, .noHonors],
        .quadrupleChow: [.pureTripleChow, .pureShiftedPungs, .tileHog, .pureDoubleChow],
        .fourPureShiftedPungs: [.pureShiftedPungs, .pureTripleChow, .allPungs],
        .fourPureShiftedChows: [.pureShiftedChows, .shortStraight],
        .terminalsAndHonors: [.allPungs, .terminalPung, .outsideHand],
        .sevenPairs: [.concealedHand, .singleWait],
        .greaterKnitted: [.allTypes, .concealedHand, .singleWait],
        .allEvenPungs: [.allPungs, .allSimples, .noHonors],
        .fullFlush: [.noHonors],
        .pureTripleChow: [.pureShiftedPungs, .pureDoubleChow],
        .pureShiftedPungs: [.pureTripleChow],
        .upperTiles: [.upperFour, .noHonors],
        .middleTiles: [.allSimples, .noHonors],
        .lowerTiles: [.lowerFour, .noHonors],
        .threeSuitTerminalChows: [.allChows, .mixedDoubleChow, .pureDoubleChow, .twoTerminalChows, .noHonors],
        .allFives: [.allSimples, .noHonors],
        .triplePung: [.doublePung],
        .lesserKnitted: [.allTypes, .concealedHand, .singleWait],
        .upperFour: [.noHonors],
        .lowerFour: [.noHonors],
        .reversibleTiles: [.oneVoidedSuit],
        .lastDraw: [.selfDraw],
        .kongReplacement: [.selfDraw],
        .robbingKong: [.lastCopy],
        .twoConcealedKongs: [.twoConcealedPungs],
        .meldedHand: [.singleWait],
        .twoDragonPungs: [.dragonPung],
        .fullyConcealed: [.selfDraw],
        .allChows: [.noHonors],
        .allSimples: [.noHonors],
    ]
}
