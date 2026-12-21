/// Pattern matching and flat awards for the Perth 2025 tournament.
enum AustralianWAScoring {
    private enum GroupKind: Equatable { case pung, chow, pair, special }
    private struct Group {
        let kind: GroupKind
        let faces: [TileKind]

        var winningGroup: RegionalHand.Group {
            let type: RegionalHand.Group.Kind = switch kind {
            case .pung: .triplet
            case .chow: .sequence
            case .pair: .pair
            case .special: .special
            }
            return .init(kind: type, tiles: faces)
        }
    }

    private typealias Slot = [Group]

    private enum Exposure { case closed, pungs, sequences }

    private struct Form {
        let number: Int
        let exposure: Exposure
        let slots: [Slot]
    }

    struct Fit {
        let number: Int
        let shape: RegionalHand
    }

    private static let suits: [Suit] = [.characters, .circles, .bamboo]
    private static let orderedSuits = suits.indices.flatMap { first in
        suits.indices.filter { $0 != first }.map { second in
            [suits[first], suits[second], suits[3 - first - second]]
        }
    }
    private static let winds = (1...4).map { TileKind(.wind, $0) }
    private static let dragons = (1...3).map { TileKind(.dragon, $0) }
    private static let honors = winds + dragons
    private static let numbered = RegionalHand.kinds.filter { $0.suit.isNumbered }
    private static let all = RegionalHand.kinds
    private static let windsGroup = fixed(winds)
    private static let dragonsGroup = fixed(dragons)
    private static let allPungs = repeats(.pung, from: all)
    private static let anyPair = repeats(.pair, from: all)
    private static let suitedPair = repeats(.pair, from: numbered)
    private static let honorPair = repeats(.pair, from: honors)
    private static let terminalPair = repeats(.pair, from: numbered.filter(\.isTerminal))
    private static let redPair = repeats(.pair, from: [TileKind(.dragon, 1)])
    private static let windPair = repeats(.pair, from: winds)
    private static let dragonPair = repeats(.pair, from: dragons)
    private static let dragonPung = repeats(.pung, from: dragons)
    private static let windPung = repeats(.pung, from: winds)
    private static let loneWind = oneOf(winds)
    private static let loneDragon = oneOf(dragons)

    private static let mixedChows: Slot = orderedSuits.flatMap { permutation in
        (1...7).map { start in
            Group(kind: .special, faces: zip(permutation, start...(start + 2)).map(TileKind.init))
        }
    }
    private static let knittedTriples = (1...9).map { rank in
        Group(kind: .special, faces: suits.map { TileKind($0, rank) })
    }
    private static let knittedPairs = take(2, from: suits).flatMap { pair in
        (1...9).map { rank in Group(kind: .special, faces: pair.map { TileKind($0, rank) }) }
    }
    private static let knittedDragons: Slot = take(2, from: dragons).map { .init(kind: .special, faces: $0) }
    private static let distinctHonors: Slot = take(5, from: honors).map { .init(kind: .special, faces: $0) }
    private static let mixedNineWithPair: Slot = {
        var runs: [[Suit]] = suits.map { [$0] }
        for _ in 2...9 {
            runs = runs.flatMap { run in suits.filter { $0 != run.last }.map { run + [$0] } }
        }
        return runs.filter { Set($0).count == 3 }.flatMap { run in
            let faces = zip(run, 1...9).map(TileKind.init)
            return faces.map { Group(kind: .special, faces: faces + [$0]) }
        }
    }()

    private static let halfLimit: [Form] = {
        var forms: [Form] = []
        func add(_ number: Int, _ exposure: Exposure, _ groups: Slot...) {
            forms.append(.init(number: number, exposure: exposure, slots: groups))
        }
        add(1, .closed, dragonsGroup, mixedChows, mixedChows, mixedChows, honorPair)
        // The pair overlaps the four-wind group by one tile.
        add(3, .closed, windsGroup, loneWind, mixedChows, mixedChows, mixedChows)
        add(4, .pungs, chows(), chows(), allPungs, allPungs, redPair)
        add(5, .closed, mixedChows, mixedChows, mixedChows, mixedChows, fixed([.init(.dragon, 2), .init(.dragon, 3)]))
        add(6, .closed, allPungs, chows(), knittedTriples, mixedChows, knittedPairs)
        add(9, .pungs, distinctHonors, allPungs, allPungs, allPungs)
        add(10, .closed, windsGroup, mixedNineWithPair)
        add(13, .closed, chows(suits[0]), chows(suits[1]), chows(suits[2]), mixedChows, suitedPair)
        add(14, .pungs, allPungs, allPungs, allPungs, allPungs, anyPair)
        add(16, .closed, knittedTriples, knittedTriples, knittedTriples, knittedTriples, loneWind, loneDragon)
        for order in orderedSuits {
            let first = order[0], second = order[1], third = order[2]
            add(2, .pungs, dragonsGroup, windsGroup, chows(first), pungs(second), oneOf(honors))
            add(7, .pungs, chows(first), chows(second), pairs(third), allPungs, allPungs)
            add(8, .pungs, pungs(first), pungs(first), chows(second), chows(second), loneWind, loneDragon)
            add(12, .closed, chows(first), chows(second), chows(second), chows(third), pairs(third))
            add(15, .pungs, chows(first), chows(second), pungs(second), chows(third), anyPair)
            let knit = (1...9).map { rank in Group(kind: .special, faces: [TileKind(first, rank), TileKind(second, rank)]) }
            add(11, .closed, knit, knit, knit, knit, knit, knittedDragons, knittedDragons)
        }
        return forms
    }()

    private static let limit = Seat.allCases.map { seatWind -> [Form] in
        var forms: [Form] = []
        func add(_ number: Int, _ exposure: Exposure, _ groups: Slot...) {
            forms.append(.init(number: 16 + number, exposure: exposure, slots: groups))
        }
        let a = suits[0], b = suits[1], c = suits[2]
        let tripletA = pungs(a), tripletB = pungs(b), tripletC = pungs(c)
        let wind = TileKind(.wind, seatWind.id + 1)
        add(1, .pungs, dragonsGroup, tripletA, tripletB, tripletC, windPair)
        add(3, .pungs, windsGroup, fixed([wind]), tripletA, tripletB, tripletC)
        add(6, .pungs, tripletA, tripletB, tripletC, repeats(.pung, from: [TileKind(.wind, 2)]), anyPair)
        add(7, .closed, jumps(a), jumps(b), jumps(c), jumps(a) + jumps(b) + jumps(c), honorPair)
        let minor = repeats(.pair, from: numbered.filter { !$0.isTerminal })
        let major = repeats(.pair, from: honors + numbered.filter(\.isTerminal))
        add(9, .closed, minor, minor, minor, minor, major, major, major)
        for rank in 1...9 {
            for neighbor in [rank - 1, rank + 1] where (1...9).contains(neighbor) {
                let pair = knittedPairs.filter { $0.faces.first?.rank == neighbor }
                add(10, .pungs, tripletA, tripletB, tripletC, [knittedTriples[rank - 1]], pair)
            }
        }
        add(12, .pungs, tripletA, tripletB, tripletC, pungs(nil), loneWind, loneDragon)
        for order in orderedSuits {
            let first = order[0], second = order[1], third = order[2]
            add(2, .pungs, dragonsGroup, chows(first), pungs(second), chows(third), knittedDragons)
            add(8, .pungs, pungs(first), pungs(second), pungs(second), chows(third), terminalPair)
            add(11, .closed, fixed((1...7).map { TileKind(first, $0) }), fixed((1...7).map { TileKind(second, $0) }))
            add(13, .sequences, dragonsGroup, chows(first, starts: 1...1), chows(second, starts: 4...4),
                chows(third, starts: 7...7), suitedPair)
        }
        for suit in suits {
            add(4, .pungs, windsGroup, pairs(suit), pairs(suit), pungs(suit), pungs(suit))
            add(5, .pungs, chows(suit), chows(suit), pungs(suit), dragonPung, windPair)
            add(5, .pungs, chows(suit), chows(suit), pungs(suit), windPung, dragonPair)
            let dragonRank = switch suit {
            case .characters: 1
            case .bamboo: 2
            default: 3
            }
            let dragon = TileKind(.dragon, dragonRank)
            add(14, .sequences, pungs(suit), chows(suit), jumps(suit), repeats(.pung, from: [dragon]), repeats(.pair, from: [wind]))
            add(16, .sequences, chows(suit, starts: 1...1), chows(suit, starts: 4...4), chows(suit, starts: 7...7), pungs(suit), pairs(suit))
        }
        for start in 1...7 {
            add(15, .sequences, chows(a, starts: start...start), chows(b, starts: start...start),
                chows(c, starts: start...start), allPungs, anyPair)
        }
        return forms
    }

    static func win(concealed: [TileKind], melds: [Meld], seatWind: Seat, limits: Bool, used: Set<Int>) -> Fit? {
        fit(concealed: concealed, melds: melds, seatWind: seatWind, limits: limits, used: used, missing: 0)
    }

    static func fishing(concealed: [TileKind], melds: [Meld], seatWind: Seat, limits: Bool, used: Set<Int>) -> Bool {
        fit(concealed: concealed, melds: melds, seatWind: seatWind, limits: limits, used: used, missing: 1) != nil
    }

    static func allows(melds: [Meld], seatWind: Seat, limits: Bool, used: Set<Int>) -> Bool {
        forms(over: melds, seatWind: seatWind, limits: limits, used: used).first != nil
    }

    static func bonusLines(flowers: [Tile], seatWind: Seat, melds: [Meld], fishing: Bool, winning: Bool) -> [RegionalScoreLine] {
        let own = flowers.count { $0.kind.rank == seatWind.id + 1 }
        let bouquets = [Suit.flower, .season].count { suit in flowers.count { $0.kind.suit == suit } == 4 }
        let quads = melds.count { $0.kind.isKong }
        var lines: [RegionalScoreLine] = []
        if own > 0 { lines.append(.init(.seatFlowers, own)) }
        if bouquets > 0 { lines.append(.init(.flowerSet, 4 * bouquets)) }
        if (fishing || winning), quads > 0 { lines.append(.init(.waKongs, quads)) }
        if fishing && !winning { lines.append(.init(.waFishing, 3)) }
        return lines
    }

    private static func forms(over melds: [Meld], seatWind: Seat, limits: Bool,
                              used: Set<Int>) -> [(number: Int, slots: [Slot])] {
        let indexed = limits ? limit[seatWind.id] : halfLimit
        let exposedChows = melds.contains { $0.kind == .chow }
        let exposed = melds.contains { $0.kind != .concealedKong }
        return indexed.filter {
            !used.contains($0.number) && (!exposed || $0.exposure != .closed)
                && (!exposedChows || $0.exposure == .sequences)
        }.flatMap { form in
            let groups = melds.map {
                let faces = $0.kind == .chow ? $0.tiles.map(\.kind).sorted() : Array(repeating: $0.tiles[0].kind, count: 3)
                return Group(kind: $0.kind == .chow ? .chow : .pung, faces: faces)
            }
            return consume(groups[...], from: form.slots).map { (form.number, $0) }
        }
    }

    private static func consume(_ melds: ArraySlice<Group>, from slots: [Slot]) -> [[Slot]] {
        guard let meld = melds.first else { return [slots] }
        return slots.indices.filter { index in
            slots[index].contains { $0.kind == meld.kind && $0.faces == meld.faces }
        }.flatMap { index in
            var remaining = slots
            remaining.remove(at: index)
            return consume(melds.dropFirst(), from: remaining)
        }
    }

    private static func fit(concealed: [TileKind], melds: [Meld], seatWind: Seat, limits: Bool,
                            used: Set<Int>, missing: Int) -> Fit? {
        guard concealed.count + 3 * melds.count + missing == 14 else { return nil }
        var inventory = Dictionary(grouping: concealed, by: { $0 }).mapValues(\.count)
        let physical = Dictionary(grouping: concealed + melds.flatMap { $0.tiles.map(\.kind) }, by: { $0 }).mapValues(\.count)
        let available = Set(all.filter { physical[$0, default: 0] < 4 })
        formLoop: for (number, slots) in forms(over: melds, seatWind: seatWind, limits: limits, used: used) {
            var choices: [Slot] = []
            for slot in slots.sorted(by: { $0.count < $1.count }) {
                let eligible = slot.filter {
                    difference($0, inventory: inventory, available: available, limit: missing) != nil
                }
                // Fixed groups often rule out a form before we search its open-ended slots.
                if eligible.isEmpty { continue formLoop }
                choices.append(eligible)
            }
            choices.sort { $0.count < $1.count }
            if let groups = match(choices[...], inventory: &inventory, available: available, missing: missing) {
                return Fit(number: number, shape: .init(form: .regular, groups: groups.map(\.winningGroup)))
            }
        }
        return nil
    }

    private static func difference(_ group: Group, inventory: [TileKind: Int], available: Set<TileKind>,
                                   limit: Int) -> Int? {
        var missing = 0
        var seen: [TileKind: Int] = [:]
        for face in group.faces {
            seen[face, default: 0] += 1
            if seen[face, default: 0] > inventory[face, default: 0] {
                missing += 1
                if missing > limit || !available.contains(face) { return nil }
            }
        }
        return missing
    }

    private static func match(_ slots: ArraySlice<Slot>, inventory: inout [TileKind: Int],
                              available: Set<TileKind>, missing: Int) -> [Group]? {
        guard let slot = slots.first else { return missing == 0 ? [] : nil }
        for group in slot {
            guard let gap = difference(group, inventory: inventory, available: available, limit: missing) else { continue }
            for tile in group.faces { inventory[tile, default: 0] -= 1 }
            let rest = match(slots.dropFirst(), inventory: &inventory, available: available, missing: missing - gap)
            for tile in group.faces { inventory[tile, default: 0] += 1 }
            if let rest { return [group] + rest }
        }
        return nil
    }

    private static func fixed(_ faces: [TileKind]) -> Slot { [.init(kind: .special, faces: faces)] }
    private static func oneOf(_ faces: [TileKind]) -> Slot { faces.map { .init(kind: .special, faces: [$0]) } }

    private static func repeats(_ type: GroupKind, from faces: [TileKind]) -> Slot {
        faces.map { Group(kind: type, faces: Array(repeating: $0, count: type == .pung ? 3 : 2)) }
    }

    private static func pungs(_ suit: Suit?) -> Slot {
        repeats(.pung, from: numbered.filter { suit == nil || $0.suit == suit })
    }

    private static func pairs(_ suit: Suit) -> Slot { repeats(.pair, from: numbered.filter { $0.suit == suit }) }

    private static func chows(_ suit: Suit? = nil, starts: ClosedRange<Int> = 1...7) -> Slot {
        suits.filter { suit == nil || $0 == suit }.flatMap { suit in
            starts.map { rank in .init(kind: .chow, faces: (rank...(rank + 2)).map { TileKind(suit, $0) }) }
        }
    }

    private static func jumps(_ suit: Suit) -> Slot {
        (1...5).map { rank in .init(kind: .special, faces: [rank, rank + 2, rank + 4].map { TileKind(suit, $0) }) }
    }

    private static func take<T>(_ number: Int, from candidates: [T]) -> [[T]] {
        if number == 0 { return [[]] }
        if candidates.count < number { return [] }
        return candidates.indices.prefix(candidates.count - number + 1).flatMap { index in
            take(number - 1, from: Array(candidates.dropFirst(index + 1))).map { [candidates[index]] + $0 }
        }
    }
}
