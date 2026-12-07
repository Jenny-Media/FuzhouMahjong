struct VietnameseRound: Codable, Equatable, Sendable {
    var dealtTileIDs: Set<Tile.ID> = []
    var openingBanked: Set<Tile.ID> = []
    var heldHonorsOrBonuses: Set<Seat> = []
    var dealtBonuses: Set<Seat> = []
    var exposedJokers: Set<Seat> = []
    var thrownBonuses: [Seat: [Tile]] = [:]
}

enum VietnameseScoring {
    struct Win {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let winningGroup: Int?
        var phan: Int { lines.reduce(0) { $0 + $1.value } }
    }

    struct Conditions {
        let context: RegionalWinContext
        let dealtBonus: Bool
        let everHeldHonorsOrBonuses: Bool
        let everExposedJoker: Bool
        let openingBanked: Set<Tile.ID>
        let thrownBonuses: [TileKind]
        let noCallsYet: Bool
    }

    private struct Form {
        let shape: RegionalHand
        var special: RegionalPattern? = nil
    }

    static let anything = TileKind(.khung, 1)
    static let bigFlower = TileKind(.khung, 5)
    static let number = TileKind(.khung, 8)
    static let wildcardKinds = Set((1...8).filter { $0 != 5 }.map { TileKind(.khung, $0) })
    static let tileSet = Tile.fullSet + [
        Suit.emperorFlower, .empressFlower, .khung,
    ].flatMap { suit in
        (1...suit.rankCount).map { TileKind(suit, $0) }
    }.enumerated().map { Tile(id: Tile.fullSet.count + $0.offset, kind: $0.element) }

    static func flower(_ kind: TileKind) -> Bool { kind.suit.isBonus || kind == bigFlower }

    static func canRepresent(_ joker: TileKind, _ face: TileKind) -> Bool {
        if joker.suit.isBonus { return face.suit.isNumbered || face.suit.isHonor }
        guard joker.suit == .khung else { return false }
        switch joker.rank {
        case 1: return face.suit.isNumbered || face.suit.isHonor
        case 2: return face.suit == .circles
        case 3: return face.suit == .bamboo
        case 4: return face.suit == .characters
        case 6: return face.suit == .wind
        case 7: return face.suit == .dragon
        case 8: return face.suit.isNumbered
        default: return false
        }
    }

    static func strength(_ joker: TileKind) -> Int {
        switch joker.rank {
        case 1: 34
        case 8: 27
        case 2, 3, 4: 9
        case 6: 4
        case 7: 3
        default: 0
        }
    }

    static func representedFace(of tile: Tile, in meld: Meld) -> TileKind {
        meld.wildcardRepresentations?[tile.id] ?? tile.kind
    }

    static func best(concealed: [TileKind], melds: [Meld], bonuses: [Tile], conditions: Conditions) -> Win? {
        let context = conditions.context
        guard concealed.count == 3 * (4 - melds.count) + 2 else { return nil }
        var wild = wildcardKinds
        if !context.selfDraw, flower(context.winningTile) { wild.insert(context.winningTile) }
        let potential = forms(concealed, exposed: melds.count, wildcards: wild)
        let mayThrowWin = !conditions.dealtBonus && conditions.thrownBonuses.count >= 3
            && context.winningTile.suit.isNumbered && concealed.allSatisfy { !flower($0) }
        guard !potential.isEmpty || mayThrowWin else { return nil }

        let full = melds.allSatisfy { $0.kind == .concealedKong } && context.selfDraw
        let beforeWin = Array(concealed.dropLast())
        let naturalWaits = context.selfDraw ? RegionalHand.kinds.filter { face in
            beforeWin.count(where: { $0 == face }) < 4
                && !forms(beforeWin + [face], exposed: melds.count, wildcards: wild, onlyFirst: true).isEmpty
        } : []
        let singleWait = naturalWaits.count == 1
            && (naturalWaits.first == context.winningTile || wild.contains(context.winningTile))
        var best = potential.flatMap { form -> [Win] in
            let matches = form.shape.groups.indices.filter { form.shape.groups[$0].tiles.contains(context.winningTile) }
            let winningGroups: [Int?] = matches.isEmpty ? [nil] : matches.map(Optional.some)
            return winningGroups.map { group in
                score(form, winningGroup: group, melds: melds, bonuses: bonuses, conditions: conditions,
                      fullyClosed: full, singleWait: singleWait)
            }
        }.max { $0.phan < $1.phan }
        if mayThrowWin {
            let group = RegionalHand.Group(kind: .special, tiles: concealed)
            let thrown = Form(shape: .init(form: .regular, groups: [group]), special: .vietThrowingBonuses)
            let candidate = score(thrown, winningGroup: 0, melds: melds, bonuses: bonuses, conditions: conditions,
                                  fullyClosed: false, singleWait: false)
            if candidate.phan > (best?.phan ?? -1) { best = candidate }
        }
        return best
    }

    private static func forms(_ tiles: [TileKind], exposed: Int, wildcards: Set<TileKind>,
                              onlyFirst: Bool = false) -> [Form] {
        var output: [Form] = []
        let fits: (TileKind, TileKind) -> Bool = { joker, face in joker == bigFlower || canRepresent(joker, face) }
        if !tiles.contains(where: wildcards.contains) {
            output = RegionalHand.shapes(tiles, sets: 4, exposed: exposed, sevenPairs: true, thirteenOrphans: true)
                .map { shape in
                    switch shape.form {
                    case .regular: Form(shape: shape)
                    case .sevenPairs: Form(shape: shape, special: .sevenPairs)
                    case .thirteenOrphans: Form(shape: shape, special: .thirteenOrphans)
                    }
                }
        } else {
            SubstitutedHand.visit(tiles, sets: 4 - exposed, wildcards: wildcards, canRepresent: fits) { groups in
                output.append(Form(shape: .init(form: .regular, groups: groups)))
                return onlyFirst
            }
            if exposed == 0, output.isEmpty || !onlyFirst {
                SubstitutedHand.visit(tiles, sets: 0, pairs: 7, wildcards: wildcards, canRepresent: fits) { groups in
                    output.append(Form(shape: .init(form: .sevenPairs, groups: groups), special: .sevenPairs))
                    return onlyFirst
                }
                if output.isEmpty || !onlyFirst {
                    output += specialForms(tiles, templates: orphans, pattern: .thirteenOrphans, wildcards: wildcards)
                }
            }
        }
        if exposed == 0, output.isEmpty || !onlyFirst {
            output += specialForms(tiles, templates: nineGates, pattern: .nineGates, wildcards: wildcards)
        }
        return output
    }

    private static let orphans: [[TileKind]] = {
        let required = RegionalHand.kinds.filter(\.isTerminalOrHonor)
        return required.map { (required + [$0]).sorted() }
    }()

    private static let nineGates: [[TileKind]] = [Suit.characters, .circles, .bamboo].flatMap { suit in
        (1...9).map { duplicate in
            ([1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9, duplicate]).sorted().map { TileKind(suit, $0) }
        }
    }

    private static func specialForms(_ tiles: [TileKind], templates: [[TileKind]], pattern: RegionalPattern,
                                     wildcards: Set<TileKind>) -> [Form] {
        let natural = Dictionary(grouping: tiles.filter { !wildcards.contains($0) }, by: { $0 }).mapValues(\.count)
        return templates.compactMap { faces in
            let available = Dictionary(grouping: faces, by: { $0 }).mapValues(\.count)
            guard natural.allSatisfy({ $0.value <= available[$0.key, default: 0] }),
                  let group = SubstitutedHand.fit(tiles, template: .init(kind: .special, faces: faces),
                                                  wildcards: wildcards, canRepresent: { joker, face in
                    joker == bigFlower || canRepresent(joker, face)
                }) else { return nil }
            return Form(shape: .init(form: .regular, groups: [group]), special: pattern)
        }
    }

    private static func score(_ form: Form, winningGroup: Int?, melds: [Meld], bonuses: [Tile], conditions: Conditions,
                              fullyClosed: Bool, singleWait: Bool) -> Win {
        let context = conditions.context
        let groups = form.shape.groups
        let settled = groups.map { group in
            (group.kind, group.tiles.enumerated().map { index, actual in group.wildcardFaces?[index] ?? actual })
        } + melds.map { meld in
            (meld.kind.isChow ? .sequence : .triplet, meld.tiles.map { representedFace(of: $0, in: meld) })
        }
        let all = settled.flatMap(\.1)
        let natural = !conditions.everExposedJoker && groups.allSatisfy {
            $0.tiles.allSatisfy { $0.suit != .khung && !$0.suit.isBonus }
        }
        let pungs = settled.filter { $0.0 == .triplet }.compactMap { $0.1.first }
        let closedPungs = groups.enumerated().count { index, group in
            group.kind == .triplet && (context.selfDraw || index != winningGroup)
        } + melds.count { $0.kind == .concealedKong }
        let pair = settled.first { $0.0 == .pair }?.1.first
        let characters = Set(all.filter { $0.suit.isNumbered }.map(\.suit))
        let hasHonors = all.contains { $0.suit.isHonor }
        let windSets = pungs.filter { $0.suit == .wind }
        let dragonSets = pungs.filter { $0.suit == .dragon }
        let seat = TileKind(.wind, context.seatWind.id + 1)
        let round = TileKind(.wind, context.prevailingWind.id + 1)
        var regular: [RegionalScoreLine] = []
        var event: [RegionalScoreLine] = []
        func add(_ pattern: RegionalPattern, _ value: Int, when condition: Bool) {
            if condition { regular.append(.init(pattern, value)) }
        }
        func extra(_ pattern: RegionalPattern, _ value: Int, when condition: Bool) {
            if condition { event.append(.init(pattern, value)) }
        }

        let allHonors = !all.isEmpty && all.allSatisfy { $0.suit.isHonor }
        let allEnds = !all.isEmpty && all.allSatisfy(\.isTerminal)
        let mixedEnds = form.special != .thirteenOrphans && hasHonors && all.allSatisfy(\.isTerminalOrHonor)
        let bigWinds = windSets.count == 4
        let littleWinds = windSets.count == 3 && pair?.suit == .wind
        let extraClosed = singleWait && fullyClosed ? 6 : 0
        let noJokerMun = natural ? 6 : 0
        if let special = form.special {
            let base: Int = switch special {
            case .thirteenOrphans: 13 + noJokerMun + extraClosed
            case .nineGates: 18 + noJokerMun + extraClosed
            case .vietThrowingBonuses: 6 * (1 + max(0, conditions.thrownBonuses.count - 4))
            default: 6
            }
            regular.append(.init(special, base))
        }
        if form.special != .vietThrowingBonuses {
            add(.allHonors, 24 + noJokerMun + extraClosed, when: allHonors)
            add(.allTerminals, 24 + noJokerMun + extraClosed, when: allEnds)
            add(.terminalsAndHonors, 6, when: mixedEnds && !allHonors && !allEnds)
            add(.bigWinds, 48 + noJokerMun + extraClosed, when: bigWinds)
            add(.smallWinds, 24 + noJokerMun + extraClosed, when: littleWinds)
            add(.bigDragons, 9 + noJokerMun, when: dragonSets.count == 3)
            add(.smallDragons, 6 + noJokerMun, when: dragonSets.count == 2 && pair?.suit == .dragon)
            if !allHonors && !bigWinds && !littleWinds {
                add(.seatWind, 1, when: windSets.contains(seat))
                add(.prevailingWind, 1, when: windSets.contains(round))
            }
            if !allHonors && (dragonSets.count == 1 || (dragonSets.count == 2 && pair?.suit != .dragon)) {
                add(.dragonPungs, dragonSets.count, when: true)
            }
            let quads = melds.count { $0.kind.isKong }
            add(.fourKongs, 24 + (closedPungs == 4 ? 6 : 0), when: quads == 4)
            add(.oneKong, quads, when: quads > 0 && quads < 4)
            add(.concealedPungs, 18 + noJokerMun + extraClosed, when: closedPungs == 4)
            if !allHonors && !bigWinds && !mixedEnds && pungs.count == 4 {
                add(.allPungs, 3, when: true)
                add(.vietJokerFree, 1, when: natural)
            }
            add(.allSequences, 1, when: settled.count { $0.0 == .sequence } == 4
                && pair != round && pair != seat && pair?.suit != .dragon)
            if characters.count == 1 {
                add(.halfFlush, 3, when: hasHonors)
                add(.fullFlush, 6 + noJokerMun, when: !hasHonors && form.special != .nineGates)
            }
            add(.vietNoFlowersNoLeaves, 6, when: form.special == nil && !conditions.everHeldHonorsOrBonuses
                && !hasHonors && natural)
            add(.vietSingleWait, 1, when: singleWait && context.selfDraw)
            add(.noCallsSelfDraw, 1, when: fullyClosed)
            add(.allCalled, 3, when: !context.selfDraw && melds.count == 4 && melds.allSatisfy { $0.from != nil })
            add(.vietJokerFree, 1, when: !context.selfDraw && melds.count == 4
                && melds.allSatisfy { $0.from != nil } && natural)
        }

        normalizeProgression(&regular)
        extra(.robbingKong, 1, when: context.robbedKong)
        extra(.replacementWin, 1, when: context.selfDraw && (context.afterFlower || context.kongChain > 0))
        extra(context.selfDraw ? .lastDraw : .lastDiscard, 1, when: context.lastTile && !context.robbedKong)
        extra(.heavenlyWin, 12, when: fullyClosed && context.opening == .dealerDeal)
        extra(.earthlyWin, 12, when: melds.isEmpty && context.opening == .firstDiscard)
        extra(.humanWin, 12, when: fullyClosed && context.opening == .firstCircuit && conditions.noCallsYet)
        let keptJokers = groups.flatMap(\.tiles) + melds.flatMap { $0.tiles.map(\.kind) }
        let awards = bonusLines(bonuses, seat: context.seatWind, openingBanked: conditions.openingBanked, kept: keptJokers)
        var lines = regular + event + awards
        if lines.isEmpty { lines = [natural ? .init(.vietNaturalMosquito, 6) : .init(.vietMosquito, 0)] }
        return Win(shape: form.shape, lines: lines, winningGroup: winningGroup)
    }

    private static func normalizeProgression(_ lines: inout [RegionalScoreLine]) {
        let composite: Set<RegionalPattern> = [.vietSingleWait, .allSequences, .noCallsSelfDraw]
        var three = lines.indices.filter { lines[$0].value == 3 }
        let members = lines.indices.filter { lines[$0].value == 1 && composite.contains(lines[$0].pattern) }
        if members.count == 3, let first = members.first { three.append(first) }
        three.sort()
        let firstUpgrade = lines.contains { $0.value >= 6 } ? 0 : 2
        for index in three.dropFirst(firstUpgrade) {
            let increase = members.contains(index) ? 3 : 6 - lines[index].value
            lines[index] = .init(lines[index].pattern, lines[index].value + increase)
        }
    }

    static func bonusLines(_ bonuses: [Tile], seat: Seat, openingBanked: Set<Tile.ID>, kept: [TileKind] = []) -> [RegionalScoreLine] {
        let groups = Dictionary(grouping: bonuses.filter { $0.kind.suit.isBonus }, by: \.kind.suit)
        var lines = groups.keys.sorted { $0.rawValue < $1.rawValue }.flatMap { family -> [RegionalScoreLine] in
            let bundle = groups[family, default: []]
            if bundle.count == 4 { return [.init(.flowerSet, 6)] }
            return bundle.contains { $0.kind.rank == seat.id + 1 } ? [.init(.seatFlowers, 1)] : []
        }
        let jokers = bonuses.filter { $0.kind.suit == .khung }.sorted { $0.kind < $1.kind }
        for tile in jokers {
            let base = [1, 5, 8].contains(tile.kind.rank) ? 2 : 1
            let owner = (tile.kind.rank - 1) % 4
            let openingExtra = (tile.kind == anything || tile.kind == number) && openingBanked.contains(tile.id)
            let bonus = tile.kind == bigFlower ? 0 : (seat.id == owner || openingExtra ? 1 : 0)
            lines.append(.init(.vietBankedJoker, base + bonus))
        }
        let held = Set(kept.filter { $0.suit == .khung } + jokers.map(\.kind))
        for group in [1...4, 5...8] where held.count(where: { group.contains($0.rank) }) == 4 {
            let banked = jokers.count(where: { group.contains($0.kind.rank) }) == 4
            lines.append(.init(.vietJokerSet, banked ? 12 : 6))
        }
        return lines
    }

    static func payment(phan: Int, doubled: Bool) -> Int {
        if phan == 0 { return 1 }
        if phan < 6 { return doubled ? 1 << phan : 1 << (phan - 1) }
        return phan / 6 * (doubled ? 64 : 32) + phan % 6 * 6
    }

    static func transfers(phan: Int, winner: Seat, source: Seat?, liable: Seat?) -> [Int] {
        var result = Array(repeating: 0, count: 4)
        for seat in Seat.allCases where seat != winner {
            let share = payment(phan: phan, doubled: source == nil || source == seat)
            result[(liable ?? seat).id] -= share
            result[winner.id] += share
        }
        return result
    }
}
