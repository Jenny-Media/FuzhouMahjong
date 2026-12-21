/// Mahjong Masters Taiwanese 16-tile hand values, with a 1,000-point base and 200 points per tai.
enum TaiwaneseScoring {
    enum Ready: String, Codable, Sendable { case heavenly, earthly }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let winningGroup: Int
        var tai: Int { lines.reduce(0) { $0 + $1.value } }
    }

    static func waits(afterDiscard concealed: [TileKind], melds: [Meld]) -> Set<TileKind> {
        guard concealed.count == (5 - melds.count) * 3 + 1 else { return [] }
        let known = Dictionary(grouping: concealed + melds.flatMap { $0.tiles.map(\.kind) }, by: { $0 })
        return Set(Tile.fullSet.lazy.map(\.kind).filter { !$0.suit.isBonus }).filter { kind in
            (known[kind]?.count ?? 0) < 4 && !RegionalHand.shapes(concealed + [kind], sets: 5, exposed: melds.count).isEmpty
        }
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: [Tile], ready: Ready?,
                     context: RegionalWinContext) -> Score? {
        let shapes = RegionalHand.shapes(concealed, sets: 5, exposed: melds.count)
        guard !shapes.isEmpty else { return nil }
        var before = concealed
        guard let drawnIndex = before.firstIndex(of: context.winningTile) else { return nil }
        before.remove(at: drawnIndex)
        let singleWait = waits(afterDiscard: before, melds: melds).count == 1
        let allTiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        return shapes.flatMap { shape in
            shape.groups.indices.filter { shape.groups[$0].tiles.contains(context.winningTile) }.map { index in
                Score(shape: shape, lines: score(shape, winningGroup: index, melds: melds, flowers: flowers,
                                                 allTiles: allTiles, singleWait: singleWait, ready: ready, context: context),
                      winningGroup: index)
            }
        }.max { a, b in a.tai < b.tai }
    }

    private static func score(_ shape: RegionalHand, winningGroup: Int, melds: [Meld], flowers: [Tile],
                              allTiles: [TileKind], singleWait: Bool, ready: Ready?,
                              context: RegionalWinContext) -> [RegionalScoreLine] {
        if context.opening == .dealerDeal { return [.init(.heavenlyWin, 16)] }
        if context.opening == .firstCircuit, context.selfDraw { return [.init(.earthlyWin, 16)] }
        if context.opening == .firstDiscard { return [.init(.humanWin, 16)] }

        let pungs = shape.groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
            + melds.filter { $0.kind != .chow }.map { $0.tiles[0].kind }
        let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
        let dragons = pungs.count { $0.suit == .dragon }
        let winds = pungs.count { $0.suit == .wind }
        let honors = allTiles.contains { $0.suit.isHonor }
        let suits = Set(allTiles.filter { $0.suit.isNumbered }.map(\.suit))
        let group = shape.groups[winningGroup]
        let winningRank = context.winningTile.rank
        let sequenceStart = group.tiles.first?.rank ?? 0
        let sequenceEnd = group.tiles.last?.rank ?? 0
        let edgeWait = group.kind == .sequence &&
            ((sequenceStart == 1 && winningRank == 3) || (sequenceEnd == 9 && winningRank == 7))
        let closedWait = group.kind == .sequence && winningRank == sequenceStart + 1
        let pairWait = group.kind == .pair
        let twoSided = group.kind == .sequence && !edgeWait && !closedWait && !singleWait

        var lines: [RegionalScoreLine] = []
        if melds.isEmpty { lines.append(.init(.concealed, 1)) }
        if context.selfDraw {
            lines.append(.init(.selfDraw, 1))
            if melds.allSatisfy({ $0.kind == .concealedKong }) { lines.append(.init(.noCallsSelfDraw, 1)) }
        }
        if pungs.contains(TileKind(.wind, context.seatWind.id + 1)) { lines.append(.init(.seatWind, 1)) }
        if pungs.contains(TileKind(.wind, context.prevailingWind.id + 1)) { lines.append(.init(.prevailingWind, 1)) }
        if dragons > 0 { lines.append(.init(.dragonPungs, dragons)) }

        let seatFlowers = flowers.count { $0.kind.rank == context.seatWind.id + 1 }
        if seatFlowers > 0 { lines.append(.init(.seatFlowers, seatFlowers)) }
        let completeFlowerSets = [Suit.flower, .season].count { suit in flowers.count { $0.kind.suit == suit } == 4 }
        if completeFlowerSets > 0 { lines.append(.init(.flowerSet, 2 * completeFlowerSets)) }

        if context.robbedKong { lines.append(.init(.robbingKong, 1)) }
        if context.selfDraw, context.kongChain > 0 || context.afterFlower {
            lines.append(.init(.taiwaneseReplacementWin, 1))
        }
        if context.lastTile { lines.append(.init(context.selfDraw ? .lastDraw : .lastDiscard, 1)) }
        if singleWait {
            if edgeWait { lines.append(.init(.edgeWait, 1)) }
            else if closedWait { lines.append(.init(.closedWait, 1)) }
            else if pairWait { lines.append(.init(.pairWait, 1)) }
        }
        if !context.selfDraw, pungs.isEmpty, !honors, flowers.isEmpty, twoSided {
            lines.append(.init(.allSequences, 2))
        }
        if pairWait, melds.count == 5, melds.allSatisfy({ $0.kind != .concealedKong }) {
            lines.append(context.selfDraw ? .init(.halfWait, 1) : .init(.allCalled, 2))
        }
        if pungs.count == 5 { lines.append(.init(.allPungs, 4)) }
        if suits.count == 1 { lines.append(honors ? .init(.halfFlush, 4) : .init(.fullFlush, 8)) }
        if suits.isEmpty { lines.append(.init(.allHonors, 16)) }
        if dragons == 3 { lines.append(.init(.bigDragons, 8)) }
        if dragons == 2, pair?.suit == .dragon { lines.append(.init(.smallDragons, 4)) }
        if winds == 4 {
            let stackable = lines.filter { [.seatWind, .prevailingWind, .allHonors].contains($0.pattern) }
            return stackable + [.init(.bigWinds, 16)]
        }
        if winds == 3, pair?.suit == .wind { lines.append(.init(.smallWinds, 8)) }

        let concealedPungs = shape.groups.count { $0.kind == .triplet }
            + melds.count { $0.kind == .concealedKong }
            - (!context.selfDraw && group.kind == .triplet ? 1 : 0)
        if concealedPungs == 3 { lines.append(.init(.threeConcealedPungs, 2)) }
        if concealedPungs == 4 { lines.append(.init(.concealedPungs, 5)) }
        if concealedPungs == 5 { lines.append(.init(.fiveConcealedPungs, 8)) }
        if ready == .heavenly { lines.append(.init(.heavenlyReady, 8)) }
        if ready == .earthly { lines.append(.init(.earthlyReady, 4)) }
        return lines
    }

    static func transfers(winner: Seat, source: Seat?, dealer: Seat, continuation: Int,
                          tai: Int?, eightFlowers: Bool) -> [Int] {
        var changes = Array(repeating: 0, count: Seat.allCases.count)
        for seat in Seat.allCases where seat != winner {
            let owesNormalWin = source == nil || source == seat
            var payment = 0
            if let tai, owesNormalWin {
                let dealerTai = winner == dealer || seat == dealer ? 1 + 2 * continuation : 0
                payment += 1_000 + 200 * (tai + dealerTai)
            }
            if eightFlowers { payment += 1_600 }
            changes[seat.id] = -payment
            changes[winner.id] += payment
        }
        return changes
    }
}
