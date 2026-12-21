struct WrightPattersonHandDoubles: Codable, Equatable, Sendable {
    let exposed: Int
    let concealed: Int

    var isValid: Bool { (0...8).contains(exposed) && (0...8).contains(concealed) }
}

/// Numerical values are supplied with the hand list for its particular printing.
struct WrightPattersonPointTable: Codable, Equatable, Sendable {
    // The four values are open simples, concealed simples, open majors, and concealed majors.
    let pung: [Int]
    let kong: [Int]
    let out: Int
    let selfDraw: Int
    let dragonPair: Int
    let seatPair: Int
    let prevailingPair: Int
    let flower: Int
    let seatFlowerDoubles: Int
    let dragonDoubles: Int
    let seatWindDoubles: Int
    let prevailingWindDoubles: Int
    let reserve: Int
    let maximumOrdinaryHand: Int
    let keepsDealerOnWin: Bool
    let keepsDealerOnDraw: Bool
    let drawsPrevailingWind: Bool

    var isValid: Bool {
        pung.count == 4 && kong.count == 4
            && (pung + kong + [out, selfDraw, dragonPair, seatPair, prevailingPair, flower])
                .allSatisfy { (0...1_000).contains($0) }
            && [seatFlowerDoubles, dragonDoubles, seatWindDoubles, prevailingWindDoubles]
                .allSatisfy { (0...2).contains($0) }
            && (8...34).contains(reserve) && (1...100_000).contains(maximumOrdinaryHand)
    }

    func handValue(sets: [WrightPattersonScoring.Set], flowers: [Tile], wind: Seat, prevailing: Seat,
                   win: Bool, selfDraw: Bool, namedLimit: Int?, handDoubles: Int? = nil)
        -> (base: Int, doubles: Int, total: Int) {
        let own = TileKind(.wind, wind.id + 1)
        let round = TileKind(.wind, prevailing.id + 1)
        var base = (win ? out : 0) + (win && selfDraw ? self.selfDraw : 0) + flowers.count * flower
        var doubles = flowers.count(where: { $0.kind.rank == wind.id + 1 }) * seatFlowerDoubles
        for set in sets {
            if set.count == 2 {
                if set.face.suit == .dragon { base += dragonPair }
                if set.face == own { base += seatPair }
                if set.face == round { base += prevailingPair }
            } else {
                let index = (set.face.isTerminalOrHonor ? 2 : 0) + (set.concealed ? 1 : 0)
                base += (set.count == 4 ? kong : pung)[index]
                if set.face.suit == .dragon { doubles += dragonDoubles }
                if set.face == own { doubles += seatWindDoubles }
                if set.face == round { doubles += prevailingWindDoubles }
            }
        }
        if win {
            let allConcealedPungs = sets.count(where: { $0.count > 2 && $0.concealed }) == 4
            doubles += handDoubles ?? (allConcealedPungs ? 1 : 0)
        }
        let intrinsic = min(maximumOrdinaryHand, base * (1 << doubles))
        return (base, doubles, max(intrinsic, namedLimit ?? 0))
    }
}

enum WrightPattersonScoring {
    struct Set {
        let face: TileKind
        let count: Int
        let concealed: Bool
    }

    static func sets(concealed: [TileKind], melds: [Meld]) -> [Set] {
        let natural = Dictionary(grouping: concealed, by: { $0 }).compactMap { face, copies -> Set? in
            guard copies.count >= 2 else { return nil }
            return .init(face: face, count: copies.count, concealed: true)
        }
        return natural + melds.compactMap { meld in
            guard !meld.kind.isChow, let face = meld.tiles.first?.kind else { return nil }
            return .init(face: face, count: meld.tiles.count, concealed: meld.kind == .concealedKong)
        }
    }

    static func winningValue(_ match: ListedMahjongMatcher.Match, melds: [Meld], flowers: [Tile],
                             points: WrightPattersonPointTable, tile: Tile, context: RegionalWinContext)
        -> (base: Int, doubles: Int, total: Int, winningGroup: Int?) {
        let exposed = sets(concealed: [], melds: melds)
        let isConcealed = context.selfDraw && melds.allSatisfy { $0.kind == .concealedKong }
        let handDoubles = match.hand.wrightPattersonDoubles.map { isConcealed ? $0.concealed : $0.exposed }
        func score(finishing index: Int?) -> (base: Int, doubles: Int, total: Int, winningGroup: Int?) {
            let rackSets = match.groups.enumerated().compactMap { groupIndex, group -> Set? in
                guard let first = group.first, group.count >= 2,
                      group.allSatisfy({ $0.kind == first.kind }) else { return nil }
                return .init(face: first.kind, count: group.count, concealed: context.selfDraw || groupIndex != index)
            }
            let value = points.handValue(sets: rackSets + exposed, flowers: flowers, wind: context.seatWind,
                                         prevailing: context.prevailingWind, win: true, selfDraw: context.selfDraw,
                                         namedLimit: match.hand.declaredLimit, handDoubles: handDoubles)
            return (value.base, value.doubles, value.total, index)
        }

        let original = match.groups.firstIndex { $0.contains(tile) }
        var best = score(finishing: original)
        if !context.selfDraw {
            // The winning discard can replace any identical tile in this arrangement.
            for index in match.groups.indices where index != original
                && match.groups[index].contains(where: { $0.kind == tile.kind }) {
                let candidate = score(finishing: index)
                if candidate.total > best.total { best = candidate }
            }
        }
        return best
    }
}
