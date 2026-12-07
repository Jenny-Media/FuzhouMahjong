/// A concealed grouping for the no-wildcard games. The existing Fuzhou solver owns gold substitution.
struct RegionalHand {
    enum Form { case regular, sevenPairs, thirteenOrphans }

    struct Group {
        enum Kind { case sequence, triplet, pair, special }
        let kind: Kind
        let tiles: [TileKind]
        var wildcardFaces: [Int: TileKind]? = nil
    }

    let form: Form
    var groups: [Group]

    static func shapes(_ tiles: [TileKind], sets: Int, exposed: Int,
                       sevenPairs: Bool = false, thirteenOrphans: Bool = false,
                       allowsOverfullKindForStructure: Bool = false) -> [Self] {
        guard (0...sets).contains(exposed), tiles.count == 3 * (sets - exposed) + 2 else { return [] }
        var counts = Array(repeating: 0, count: kinds.count)
        for tile in tiles {
            guard let index = index(of: tile) else { return [] }
            counts[index] += 1
            if counts[index] > 4 && !allowsOverfullKindForStructure { return [] }
        }

        var results: [Self] = []
        for index in counts.indices where counts[index] >= 2 {
            counts[index] -= 2
            let pair = Group(kind: .pair, tiles: [kinds[index], kinds[index]])
            var groups = [pair]
            decompose(&counts, groups: &groups, results: &results)
            counts[index] += 2
        }
        if sevenPairs, exposed == 0, tiles.count == 14, counts.allSatisfy({ $0.isMultiple(of: 2) }) {
            let pairs = counts.indices.flatMap { index in
                Array(repeating: Group(kind: .pair, tiles: [kinds[index], kinds[index]]), count: counts[index] / 2)
            }
            results.append(Self(form: .sevenPairs, groups: pairs))
        }
        if thirteenOrphans, exposed == 0, tiles.count == 14,
           orphans.allSatisfy({ counts[$0] > 0 }), orphans.contains(where: { counts[$0] == 2 }) {
            results.append(Self(form: .thirteenOrphans, groups: []))
        }
        return results
    }

    /// Some rulesets require the thirteen-tile Nine Gates wait before the winning tile arrives.
    static func isNineGates(_ tiles: [TileKind], winningTile: TileKind, requiresNineSidedWait: Bool) -> Bool {
        guard tiles.count == 14, winningTile.suit.isNumbered,
              tiles.allSatisfy({ $0.suit == winningTile.suit }) else { return false }
        var ranks = Array(repeating: 0, count: 9)
        for tile in tiles { ranks[tile.rank - 1] += 1 }
        let base = [3, 1, 1, 1, 1, 1, 1, 1, 3]
        if !requiresNineSidedWait { return zip(ranks, base).allSatisfy { $0.0 >= $0.1 } }
        ranks[winningTile.rank - 1] -= 1
        return ranks == base
    }

    static let kinds: [TileKind] = (0...Suit.dragon.rawValue).flatMap { value -> [TileKind] in
        guard let suit = Suit(rawValue: value) else { return [] }
        return (1...suit.rankCount).map { TileKind(suit, $0) }
    }

    private static let orphans = kinds.indices.filter { kinds[$0].isTerminalOrHonor }

    static func index(of tile: TileKind) -> Int? {
        switch tile.suit {
        case .characters, .circles, .bamboo:
            return tile.suit.rawValue * 9 + tile.rank - 1
        case .wind:
            return 27 + tile.rank - 1
        case .dragon:
            return 31 + tile.rank - 1
        case .flower, .season, .animal, .face, .fei, .emperorFlower, .empressFlower, .khung, .americanJoker:
            return nil
        }
    }

    private static func decompose(_ counts: inout [Int], groups: inout [Group], results: inout [Self]) {
        guard let index = counts.firstIndex(where: { $0 > 0 }) else {
            results.append(Self(form: .regular, groups: groups))
            return
        }
        let tile = kinds[index]
        if counts[index] >= 3 {
            counts[index] -= 3
            groups.append(Group(kind: .triplet, tiles: [tile, tile, tile]))
            decompose(&counts, groups: &groups, results: &results)
            groups.removeLast()
            counts[index] += 3
        }
        if tile.suit.isNumbered, tile.rank <= 7, counts[index + 1] > 0, counts[index + 2] > 0 {
            let indices = index..<(index + 3)
            for position in indices { counts[position] -= 1 }
            groups.append(Group(kind: .sequence, tiles: indices.map { kinds[$0] }))
            decompose(&counts, groups: &groups, results: &results)
            groups.removeLast()
            for position in indices { counts[position] += 1 }
        }
    }
}

extension Suit {
    var isNumbered: Bool { rawValue <= Self.bamboo.rawValue }
    var isHonor: Bool { self == .wind || self == .dragon }
}

extension TileKind {
    var isTerminal: Bool { suit.isNumbered && (rank == 1 || rank == 9) }
    var isTerminalOrHonor: Bool { isTerminal || suit.isHonor }
}
