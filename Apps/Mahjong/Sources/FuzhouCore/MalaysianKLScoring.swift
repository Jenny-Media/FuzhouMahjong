/// Three-seat Kuala Lumpur preset, using the published scoring and payout rules.
enum MalaysianKLScoring {
    static let seats: [Seat] = [.east, .south, .west]
    static let fei = TileKind(.fei, 1)
    static let eligibleFaces = RegionalHand.kinds.filter { $0.suit == .circles || $0.suit.isHonor }
    private static let orphans = eligibleFaces.filter(\.isTerminalOrHonor)
    private static let numberedBonusSuits: Set<Suit> = [.flower, .season]

    struct Conditions {
        let context: RegionalWinContext
        var afterBonus: Bool
        var afterKong: Bool
        var kongFlower: Bool
        var heavenly: Bool
        var earthly: Bool
    }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var rawFan: Int { lines.reduce(0) { $0 + $1.value } }
        var paidFan: Int { min(10, rawFan) }
        var bomb: Bool { lines.contains { $0.value == 10 } }
    }

    private static let specialCards = (1...4).map {
        Tile(id: Tile.singaporeSet.count + $0 - 1, kind: .init(.face, $0))
    } + (1...4).map {
        Tile(id: Tile.singaporeSet.count + 4 + $0 - 1, kind: fei)
    }

    static let tileSet = Tile.singaporeSet.filter { !($0.kind.suit == .characters || $0.kind.suit == .bamboo) }
        + specialCards

    static func isTile(_ tile: Tile) -> Bool {
        tile.kind.suit == .circles || tile.kind.suit.isHonor || tile.kind.suit.isBonus || tile.kind.suit == .fei
    }

    static func numberedBonusCount(_ exposed: [Tile]) -> Int {
        exposed.count { numberedBonusSuits.contains($0.kind.suit) }
    }

    static func representedFace(of tile: Tile, in meld: Meld) -> TileKind {
        meld.wildcardRepresentations?[tile.id] ?? tile.kind
    }

    static func best(concealed: [TileKind], melds: [Meld], bonuses: [Tile], conditions: Conditions) -> Score? {
        guard concealed.count + 3 * melds.count == 14 else { return nil }
        let wildcards = Set([fei])
        var interpreted = concealed.filter { $0 != fei }
        let feiInHand = concealed.count - interpreted.count
        let totalFei = feiInHand + melds.flatMap(\.tiles).count { $0.kind == fei } + bonuses.count { $0.kind == fei }
        let standard = WildcardHand.groups(concealed, wildcards: wildcards, sets: 4 - melds.count) != nil
        let sevenPairs = melds.isEmpty
            && Dictionary(grouping: interpreted, by: { $0 }).values.count { !$0.count.isMultiple(of: 2) } <= feiInHand
        var contextLines = bonusLines(bonuses, seatWind: conditions.context.seatWind)
        let closed = melds.allSatisfy { $0.kind == .concealedKong }
        let noFlowers = bonuses.allSatisfy { $0.kind == fei }
        if closed && !conditions.context.selfDraw { contextLines.append(.init(.malaysianClosedDiscard, 4)) }
        if conditions.afterBonus { contextLines.append(.init(.replacementWin, 1)) }
        if conditions.afterKong { contextLines.append(.init(.afterKong, 1)) }
        if conditions.context.robbedKong { contextLines.append(.init(.robbingKong, 1)) }
        if numberedBonusCount(bonuses) == 7 { contextLines.append(.init(.sevenFlowers, 10)) }
        if conditions.context.selfDraw && conditions.context.lastTile { contextLines.append(.init(.malaysianMoonGrab, 10)) }
        if conditions.kongFlower { contextLines.append(.init(.malaysianKongFlower, 10)) }
        if totalFei == 4 { contextLines.append(.init(.malaysianFourFei, 10)) }
        if conditions.heavenly { contextLines.append(.init(.heavenlyWin, 10)) }
        if conditions.earthly { contextLines.append(.init(.earthlyWin, 10)) }
        if noFlowers { contextLines.append(.init(.malaysianNoFlowers, 10)) }

        let openedTiles = melds.flatMap { meld in meld.tiles.map { representedFace(of: $0, in: meld) } }
        let openPungs = melds.filter { $0.kind != .chow }.compactMap { meld in
            meld.tiles.first.map { representedFace(of: $0, in: meld) }
        }
        let openChows = melds.count { $0.kind == .chow }
        let isOrphans = melds.isEmpty && feiInHand == 4 && Set(interpreted) == Set(orphans)
        var best: Score? = isOrphans
            ? Score(shape: .init(form: .thirteenOrphans, groups: []),
                    lines: contextLines + [.init(.thirteenOrphans, 10), .init(.halfFlush, 1), .init(.malaysianOnesNines, 1)])
            : nil
        guard standard || sevenPairs else { return best }
        let originals = Dictionary(grouping: interpreted, by: { $0 }).mapValues(\.count)
        var replacements: [TileKind: Int] = [:]

        func consider(_ shape: RegionalHand) {
            let all = interpreted + openedTiles
            let pungs = openPungs + shape.groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
            let sequences = openChows + shape.groups.count { $0.kind == .sequence }
            let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
            let dragons = Set(pungs.filter { $0.suit == .dragon })
            let winds = Set(pungs.filter { $0.suit == .wind })
            let dots = all.filter { $0.suit == .circles }
            var lines = contextLines
            let seatWind = TileKind(.wind, conditions.context.seatWind.id + 1)
            let prevailingWind = TileKind(.wind, conditions.context.prevailingWind.id + 1)
            let north = TileKind(.wind, 4)
            if winds.contains(seatWind) { lines.append(.init(.seatWind, 1)) }
            if winds.contains(prevailingWind) { lines.append(.init(.prevailingWind, 1)) }
            if north != prevailingWind, winds.contains(north) { lines.append(.init(.malaysianNorth, 1)) }
            if !dragons.isEmpty { lines.append(.init(.dragonPungs, dragons.count)) }
            if !dots.isEmpty && dots.count < all.count { lines.append(.init(.halfFlush, 1)) }
            if !dots.isEmpty && dots.allSatisfy(\.isTerminal) { lines.append(.init(.malaysianOnesNines, 1)) }
            if shape.form == .sevenPairs {
                lines.append(dots.count == all.count ? .init(.malaysianDotPairs, 5) : .init(.sevenPairs, 4))
            } else {
                if sequences == 4 && pair?.suit == .circles { lines.append(.init(.allSequences, 2)) }
                if pungs.count == 4 { lines.append(.init(.allPungs, 3)) }
                if dragons.count == 2, let pair, pair.suit == .dragon, !dragons.contains(pair) {
                    lines.append(.init(.smallDragons, 6))
                }
                if dragons.count == 3 { lines.append(.init(.bigDragons, 10)) }
                if winds.count == 3, let pair, pair.suit == .wind, !winds.contains(pair) {
                    lines.append(.init(.smallWinds, 10))
                }
                if winds.count == 4 { lines.append(.init(.bigWinds, 10)) }
                if melds.count == 4 && melds.allSatisfy({ $0.kind.isKong }) { lines.append(.init(.fourKongs, 10)) }
                if pungs.count == 4 && closed && !conditions.context.selfDraw { lines.append(.init(.malaysianClosedPungs, 10)) }
            }
            if dots.isEmpty { lines.append(.init(.allHonors, 10)) }
            // With one extra dot, containing all of 1112345678999 is sufficient.
            if melds.isEmpty && RegionalHand.isNineGates(interpreted, winningTile: .init(.circles, 1), requiresNineSidedWait: false) {
                lines.append(.init(.nineGates, 10))
            }
            let raw = lines.reduce(0) { $0 + $1.value }
            guard raw >= 5, best.map({ raw > $0.rawFan }) ?? true,
                  let physical = project(shape.groups[...], natural: originals, wild: replacements) else { return }
            best = Score(shape: .init(form: shape.form, groups: physical), lines: lines)
        }

        func assign(_ remaining: Int, from start: Int) {
            if remaining == 0 {
                for shape in RegionalHand.shapes(interpreted, sets: 4, exposed: melds.count,
                                                 sevenPairs: sevenPairs, allowsOverfullKindForStructure: feiInHand > 0)
                    where standard || shape.form == .sevenPairs {
                    consider(shape)
                }
                return
            }
            for index in start..<eligibleFaces.count {
                let face = eligibleFaces[index]
                interpreted.append(face)
                replacements[face, default: 0] += 1
                assign(remaining - 1, from: index)
                replacements[face, default: 0] -= 1
                interpreted.removeLast()
            }
        }

        assign(feiInHand, from: 0)
        return best
    }

    /// A concealed set, unlike a pair, retains a natural anchor.
    private static func project(_ groups: ArraySlice<RegionalHand.Group>, natural: [TileKind: Int],
                                wild: [TileKind: Int]) -> [RegionalHand.Group]? {
        guard let group = groups.first else { return [] }
        func next(_ index: Int, natural: [TileKind: Int], wild: [TileKind: Int],
                  faces: [TileKind], wildcardCount: Int) -> [RegionalHand.Group]? {
            guard index < group.tiles.count else {
                guard let rest = project(groups.dropFirst(), natural: natural, wild: wild) else { return nil }
                let substitutions = Dictionary(uniqueKeysWithValues: faces.indices.compactMap { index in
                    faces[index] == fei ? (index, group.tiles[index]) : nil
                })
                return [.init(kind: group.kind, tiles: faces,
                              wildcardFaces: substitutions.isEmpty ? nil : substitutions)] + rest
            }
            let face = group.tiles[index]
            if natural[face, default: 0] > 0 {
                var available = natural
                available[face, default: 0] -= 1
                if let match = next(index + 1, natural: available, wild: wild, faces: faces + [face],
                                    wildcardCount: wildcardCount) { return match }
            }
            if wild[face, default: 0] > 0, wildcardCount < 2 {
                var available = wild
                available[face, default: 0] -= 1
                return next(index + 1, natural: natural, wild: available, faces: faces + [fei], wildcardCount: wildcardCount + 1)
            }
            return nil
        }
        return next(0, natural: natural, wild: wild, faces: [], wildcardCount: 0)
    }

    static func bonusLines(_ tiles: [Tile], seatWind: Seat) -> [RegionalScoreLine] {
        var lines: [RegionalScoreLine] = []
        let numbered = tiles.count {
            numberedBonusSuits.contains($0.kind.suit) && ($0.kind.rank == seatWind.id + 1 || $0.kind.rank == 4)
        }
        let animals = tiles.count { $0.kind.suit == .animal }
        let faces = tiles.count { $0.kind.suit == .face }
        let feiCount = tiles.count { $0.kind == fei }
        if numbered > 0 { lines.append(.init(.seatFlowers, numbered)) }
        if animals > 0 { lines.append(.init(.animals, animals)) }
        if faces > 0 { lines.append(.init(.malaysianFaceTiles, faces)) }
        if feiCount > 0 { lines.append(.init(.malaysianOfferedFei, feiCount)) }
        if animals == 4 { lines.append(.init(.animalSet, 1)) }
        if faces == 4 { lines.append(.init(.malaysianFaceSet, 1)) }
        if tiles.count(where: { $0.kind.suit == .flower }) == 4 { lines.append(.init(.flowerSet, 1)) }
        if tiles.count(where: { $0.kind.suit == .season }) == 4 { lines.append(.init(.seasonSet, 1)) }
        return lines
    }

    static func transfers(paidFan: Int, winner: Seat, source: Seat?, dangerous: Bool = false) -> [Int] {
        let payers = source.map { Set([$0]) } ?? Set(seats.filter { $0 != winner })
        return SichuanScoring.transfer(paidFan * (dangerous ? 4 : 2), to: winner, from: payers)
    }
}
