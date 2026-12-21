/// SingaporeMahjong.com web rules with the published default minimum, cap and payments.
enum SingaporeScoring {
    static let fanLimit = 5

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var fan: Int { min(SingaporeScoring.fanLimit, lines.reduce(0) { $0 + $1.value }) }
    }

    static func best(concealed: [TileKind], melds: [Meld], bonuses: [Tile],
                     context: RegionalWinContext) -> Score? {
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, thirteenOrphans: true)
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        return shapes.compactMap { shape in
            let lines = score(shape, tiles: tiles, concealed: concealed, melds: melds, bonuses: bonuses,
                              context: context)
            let result = Score(shape: shape, lines: lines)
            return result.fan >= 1 ? result : nil
        }.max { $0.fan < $1.fan }
    }

    private static func score(_ shape: RegionalHand, tiles: [TileKind], concealed: [TileKind],
                              melds: [Meld], bonuses: [Tile], context: RegionalWinContext) -> [RegionalScoreLine] {
        if shape.form == .thirteenOrphans { return [.init(.thirteenOrphans, 8)] }
        let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
        let pungs = shape.groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
            + melds.filter { $0.kind != .chow }.map { $0.tiles[0].kind }
        var lines = visibleLines(bonuses: bonuses, pungs: pungs, seatWind: context.seatWind,
                                 prevailingWind: context.prevailingWind)
        let dragonPungs = pungs.count { $0.suit == .dragon }
        let windPungs = pungs.count { $0.suit == .wind }
        if dragonPungs == 3 {
            lines.removeAll { $0.pattern == .dragonPungs }
            lines.append(.init(.bigDragons, 7))
        } else if dragonPungs == 2, pair?.suit == .dragon {
            lines.append(.init(.smallDragons, 1))
        }
        if windPungs == 4 || (windPungs == 3 && pair?.suit == .wind) {
            lines.removeAll { $0.pattern == .seatWind || $0.pattern == .prevailingWind }
            lines.append(windPungs == 4 ? .init(.bigWinds, 12) : .init(.smallWinds, 4))
        }

        let suits = Set(tiles.filter { $0.suit.isNumbered }.map(\.suit))
        let hasHonors = tiles.contains { $0.suit.isHonor }
        if suits.isEmpty { lines.append(.init(.allHonors, 4)) }
        else if suits.count == 1 { lines.append(hasHonors ? .init(.halfFlush, 2) : .init(.fullFlush, 4)) }
        if pungs.count == 4 { lines.append(.init(.allPungs, 2)) }
        if tiles.allSatisfy(\.isTerminal) { lines.append(.init(.allTerminals, 9)) }
        else if hasHonors, !suits.isEmpty, tiles.allSatisfy(\.isTerminalOrHonor) {
            lines.append(.init(.terminalsAndHonors, 2))
        }
        if pungs.isEmpty, let pair, pair.suit != .dragon,
           pair != TileKind(.wind, context.seatWind.id + 1), pair != TileKind(.wind, context.prevailingWind.id + 1),
           context.selfDraw || hasMultipleWaits(concealed, melds: melds, winningTile: context.winningTile) {
            lines.append(bonuses.isEmpty ? .init(.pingWu, 4) : .init(.allSequences, 1))
        }
        if context.selfDraw, context.kongChain > 0 || context.afterFlower { lines.append(.init(.replacementWin, 1)) }
        if context.lastTile { lines.append(.init(.lastDraw, 1)) }
        if context.robbedKong { lines.append(.init(.robbingKong, 1)) }
        return lines
    }

    private static func hasMultipleWaits(_ concealed: [TileKind], melds: [Meld], winningTile: TileKind) -> Bool {
        guard let index = concealed.firstIndex(of: winningTile) else { return false }
        var ready = concealed
        ready.remove(at: index)
        let known = ready + melds.flatMap { $0.tiles.map(\.kind) }
        return RegionalHand.kinds.contains { tile in
            tile != winningTile && known.count(where: { $0 == tile }) < 4
                && !RegionalHand.shapes(ready + [tile], sets: 4, exposed: melds.count, thirteenOrphans: true).isEmpty
        }
    }

    static func visibleLines(bonuses: [Tile], pungs: [TileKind], seatWind: Seat, prevailingWind: Seat) -> [RegionalScoreLine] {
        let animalCount = bonuses.count { $0.kind.suit == .animal }
        let flowers = bonuses.filter { $0.kind.suit == .flower }
        let seasons = bonuses.filter { $0.kind.suit == .season }
        let seatFlowers = (flowers + seasons).count { $0.kind.rank == seatWind.id + 1 }
        let dragons = pungs.count { $0.suit == .dragon }
        var lines: [RegionalScoreLine] = []
        if animalCount > 0 { lines.append(.init(.animals, animalCount)) }
        if animalCount == 4 { lines.append(.init(.animalSet, 1)) }
        if flowers.count == 4 { lines.append(.init(.flowerSet, 1)) }
        if seasons.count == 4 { lines.append(.init(.seasonSet, 1)) }
        if seatFlowers > 0 { lines.append(.init(.seatFlowers, seatFlowers)) }
        if dragons > 0 { lines.append(.init(.dragonPungs, dragons)) }
        if pungs.contains(TileKind(.wind, seatWind.id + 1)) { lines.append(.init(.seatWind, 1)) }
        if pungs.contains(TileKind(.wind, prevailingWind.id + 1)) { lines.append(.init(.prevailingWind, 1)) }
        return lines
    }

    static func transfers(fan: Int, winner: Seat, source: Seat?, liable: Seat?, asSelfDraw: Bool = false) -> [Int] {
        let base = 1 << min(fan, fanLimit)
        let shares = Seat.allCases.map { seat in
            if seat == winner { return 0 }
            return source == nil || source == seat || asSelfDraw ? -2 * base : -base
        }
        let award = -shares.reduce(0, +)
        return Seat.allCases.map { seat in
            if seat == winner { return award }
            if let liable { return seat == liable ? -award : 0 }
            return shares[seat.id]
        }
    }
}
