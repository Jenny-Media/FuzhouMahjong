/// Water points and the youjin wait for the Xiamen catalog table.
enum XiamenScoring {
    static let white = TileKind(.dragon, 3)
    private static let wildcardMarker = TileKind(.fei, 1)

    enum Win {
        case discard, selfDraw, heavenly, heavenlyReady, threeGold, youjin(Int)
        var multiplier: Int {
            switch self {
            case .discard: 1
            case .selfDraw: 2
            case .heavenly, .heavenlyReady, .threeGold: 4
            case .youjin(let stage): 4 * stage
            }
        }

        var pattern: RegionalPattern {
            switch self {
            case .discard: .standardWin
            case .selfDraw: .selfDraw
            case .heavenly: .heavenlyWin
            case .heavenlyReady: .xiamenHeavenlyReady
            case .threeGold: .xiamenThreeGold
            case .youjin: .xiamenYoujin
            }
        }
    }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let perPayer: Int
    }

    static func naturalFace(_ kind: TileKind, gold: TileKind) -> TileKind {
        kind == white ? gold : kind
    }

    private static func interpreted(_ tiles: [TileKind], gold: TileKind) -> [TileKind] {
        tiles.map { $0 == gold ? wildcardMarker : naturalFace($0, gold: gold) }
    }

    static func completes(_ tiles: [TileKind], sets: Int, gold: TileKind) -> Bool {
        WildcardHand.groups(interpreted(tiles, gold: gold), wildcards: [wildcardMarker], sets: sets) != nil
    }

    static func reachesYoujin(_ tiles: [TileKind], sets: Int, gold: TileKind) -> Bool {
        guard let index = tiles.firstIndex(of: gold) else { return false }
        var rest = tiles
        rest.remove(at: index)
        return WildcardHand.groups(interpreted(rest, gold: gold), wildcards: [wildcardMarker],
                                  sets: sets, needsPair: false) != nil
    }

    static func hasWait(_ tiles: [TileKind], melds: Int, gold: TileKind) -> Bool {
        for candidate in RegionalHand.kinds where tiles.count(where: { $0 == candidate }) < (candidate == gold ? 3 : 4) {
            if completes(tiles + [candidate], sets: 5 - melds, gold: gold) { return true }
        }
        return false
    }

    static func water(_ rack: [TileKind], melds: [Meld], flowers: [Tile], gold: TileKind) -> Int {
        let naturalTiles = rack.filter { $0 != gold }.map { naturalFace($0, gold: gold) }
        let pungs = Dictionary(grouping: naturalTiles, by: { $0 }).values.compactMap { group in
            group.count >= 3 ? group.first : nil
        }
        return visibleWater(melds: melds, flowers: flowers, gold: gold)
            + rack.count { $0 == gold } + pungs.reduce(0) { $0 + concealedPungWater($1) }
    }

    static func score(concealed: [TileKind], melds: [Meld], flowers: [Tile], gold: TileKind,
                      dealer: Bool, continuation: Int, win: Win) -> Score? {
        let ordinary = completes(concealed, sets: 5 - melds.count, gold: gold)
        let threeGold = if case .threeGold = win { true } else { false }
        guard ordinary || threeGold else { return nil }
        var best: RegionalHand?
        var concealedWater = 0
        let floating = if case .youjin = win { true } else { false }
        let winningFace = concealed.last
        let floatingPair = floating && winningFace != gold ? winningFace.map { naturalFace($0, gold: gold) } : nil

        if ordinary {
            var faces = concealed.filter { $0 != gold }.map { naturalFace($0, gold: gold) }
            let substitutions = concealed.count - faces.count
            let original = Dictionary(grouping: concealed.filter { $0 != gold }) { naturalFace($0, gold: gold) }.mapValues { $0.sorted() }
            func parse(_ remaining: Int, start: Int) {
                if remaining == 0 {
                    for shape in RegionalHand.shapes(faces, sets: 5, exposed: melds.count,
                                                     allowsOverfullKindForStructure: substitutions > 0) {
                        if floating {
                            guard let pair = shape.groups.first(where: { $0.kind == .pair })?.tiles.first,
                                  floatingPair == nil || floatingPair == pair,
                                  faces.count(where: { $0 == pair }) - (original[pair]?.count ?? 0)
                                    >= (winningFace == gold ? 2 : 1) else { continue }
                        }
                        let points = shape.groups.filter { $0.kind == .triplet }.reduce(0) {
                            $0 + concealedPungWater($1.tiles[0])
                        }
                        guard best == nil || points > concealedWater else { continue }
                        var natural = original
                        if floating, let winningFace, winningFace != gold {
                            let represented = naturalFace(winningFace, gold: gold)
                            if let index = natural[represented]?.firstIndex(of: winningFace) {
                                natural[represented]?.remove(at: index)
                            }
                        }
                        let groups = shape.groups.map { group -> RegionalHand.Group in
                            var represented: [Int: TileKind] = [:]
                            let physical = group.tiles.enumerated().map { index, face -> TileKind in
                                let physical: TileKind
                                if floating && group.kind == .pair {
                                    physical = index == 0 ? gold : winningFace ?? gold
                                } else if let tile = natural[face]?.popLast() {
                                    physical = tile
                                } else {
                                    physical = gold
                                }
                                if physical != face || physical == gold { represented[index] = face }
                                return physical
                            }
                            return .init(kind: group.kind, tiles: physical,
                                         wildcardFaces: represented.isEmpty ? nil : represented)
                        }
                        best = .init(form: shape.form, groups: groups)
                        concealedWater = points
                    }
                    return
                }
                for index in start..<RegionalHand.kinds.count {
                    let face = RegionalHand.kinds[index]
                    faces.append(face)
                    parse(remaining - 1, start: index)
                    faces.removeLast()
                }
            }
            parse(substitutions, start: 0)
        }

        guard !ordinary || best != nil else { return nil }
        var lines: [RegionalScoreLine] = []
        let base = dealer ? 16 << continuation : 8
        lines.append(.init(.xiamenBase, base))
        let goldWater = concealed.count { $0 == gold }
        let bonus = if ordinary {
            visibleWater(melds: melds, flowers: flowers, gold: gold) + concealedWater
        } else {
            water(concealed, melds: melds, flowers: flowers, gold: gold) - goldWater
        }
        if bonus > 0 { lines.append(.init(.xiamenWater, bonus)) }
        if goldWater > 0 { lines.append(.init(.xiamenGoldWater, goldWater)) }
        lines.append(.init(win.pattern, win.multiplier))
        return .init(shape: best ?? .init(form: .regular, groups: []), lines: lines,
                     perPayer: (base + bonus + goldWater) * win.multiplier)
    }

    private static func concealedPungWater(_ kind: TileKind) -> Int { kind.suit.isHonor ? 2 : 1 }

    private static func visibleWater(melds: [Meld], flowers: [Tile], gold: TileKind) -> Int {
        let meldWater = melds.reduce(0) { current, meld in
            guard let tile = meld.tiles.first else { return current }
            let honor = naturalFace(tile.kind, gold: gold).suit.isHonor ? 1 : 0
            let points = switch meld.kind {
            case .chow, .readyChow, .americanQuint, .americanSextet: 0
            case .pung: honor
            case .openKong, .addedKong: 2 + honor
            case .concealedKong: 3 + honor
            }
            return current + points
        }
        if flowers.count == 8 { return meldWater + 16 }
        if flowers.count(where: { $0.kind.suit == .flower }) == 4 || flowers.count(where: { $0.kind.suit == .season }) == 4 {
            return meldWater + 8 + flowers.count - 4
        }
        return meldWater + flowers.count
    }
}
