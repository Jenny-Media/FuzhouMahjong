/// Hi8 Shanghai knocking uses a flower base, doubling bonuses and fixed lezi hands.
enum ShanghaiScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let points: Int
    }

    static func waits(in hand: [TileKind], melds: [Meld]) -> Set<TileKind> {
        let owned = hand + melds.flatMap { $0.tiles.map(\.kind) }
        return Set(RegionalHand.kinds.filter { tile in
            tile.suit != .dragon && owned.count(where: { $0 == tile }) < 4
                && (allWinds(concealed: hand + [tile], melds: melds)
                    || !RegionalHand.shapes(hand + [tile], sets: 4, exposed: melds.count).isEmpty)
        })
    }

    static func best(concealed: [TileKind], melds: [Meld], flowers: [Tile], context: RegionalWinContext,
                     drawStreak: Int, rolledDouble: Bool) -> Score? {
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count)
        if shapes.isEmpty, allWinds(concealed: concealed, melds: melds) {
            return Score(shape: RegionalHand(form: .regular, groups: []), lines: [.init(.allHonors, 40)], points: 40)
        }
        return shapes.compactMap { shape in
            let pungs = shape.groups.filter { $0.kind == .triplet }
            let flowersTotal = flowers.count + pungs.count { $0.tiles[0].suit == .wind }
                + melds.reduce(0) { $0 + meldFlowers($1) }
            guard context.selfDraw || flowersTotal > 0 else { return nil }
            if let limit = limitScore(tiles: tiles, pungs: pungs, melds: melds, context: context,
                                      raisesFlush: drawStreak > 0 || rolledDouble) {
                return Score(shape: shape, lines: [limit], points: limit.value)
            }

            let suits = Set(tiles.filter { $0.suit.isNumbered }.map(\.suit))
            var doubling: [RegionalScoreLine] = []
            if melds.allSatisfy({ $0.kind == .concealedKong }) { doubling.append(.init(.concealed, 1)) }
            if pungs.count + melds.count(where: { $0.kind != .chow }) == 4 { doubling.append(.init(.allPungs, 1)) }
            if suits.count == 1, tiles.contains(where: { $0.suit == .wind }) { doubling.append(.init(.halfFlush, 1)) }
            if context.selfDraw && (context.afterFlower || context.kongChain > 0) { doubling.append(.init(.replacementWin, 1)) }
            if context.selfDraw && context.lastTile { doubling.append(.init(.lastDraw, 1)) }
            if melds.count == 4 && melds.allSatisfy({ $0.kind != .concealedKong }) {
                doubling.append(.init(.shanghaiSingleWait, 1))
            }
            if drawStreak > 0 { doubling.append(.init(.shanghaiDrawStreak, drawStreak)) }
            if rolledDouble { doubling.append(.init(.shanghaiOpeningDouble, 1)) }
            let exponent = min(5, doubling.reduce(0) { $0 + $1.value })
            let points = min(20, (1 + flowersTotal) << exponent)
            return Score(shape: shape, lines: [.init(.shanghaiFlowers, 1 + flowersTotal)] + doubling, points: points)
        }.max { $0.points < $1.points }
    }

    private static func allWinds(concealed: [TileKind], melds: [Meld]) -> Bool {
        concealed.count + 3 * melds.count == 14
            && concealed.allSatisfy { $0.suit == .wind }
            && melds.allSatisfy { $0.tiles[0].kind.suit == .wind }
    }

    private static func meldFlowers(_ meld: Meld) -> Int {
        let isWind = meld.tiles[0].kind.suit == .wind
        switch meld.kind {
        case .chow, .readyChow, .americanQuint, .americanSextet: return 0
        case .pung: return isWind ? 1 : 0
        case .openKong, .addedKong: return isWind ? 2 : 1
        case .concealedKong: return isWind ? 3 : 2
        }
    }

    private static func limitScore(tiles: [TileKind], pungs: [RegionalHand.Group], melds: [Meld],
                                   context: RegionalWinContext, raisesFlush: Bool) -> RegionalScoreLine? {
        let allPungs = pungs.count + melds.count(where: { $0.kind != .chow }) == 4
        let windPungs = pungs.count { $0.tiles[0].suit == .wind }
            + melds.count { $0.tiles[0].kind.suit == .wind }
        if windPungs == 4 { return .init(.shanghaiWindPungs, 80) }
        if tiles.allSatisfy({ $0.suit == .wind }) {
            return allPungs ? .init(.shanghaiWindPungs, 80) : .init(.allHonors, 40)
        }
        if Set(tiles.map(\.suit)).count == 1, allPungs {
            return .init(.shanghaiPurePungs, 40)
        }
        if context.opening == .dealerDeal { return .init(.heavenlyWin, 40) }
        if context.opening == .firstCircuit { return .init(.earthlyWin, 40) }
        if Set(tiles.map(\.suit)).count == 1 { return .init(.fullFlush, raisesFlush ? 40 : 20) }
        return nil
    }

    static func transfers(points: Int, winner: Seat, source: Seat?, robbedKong: Bool,
                          contracts: Set<Seat>, discarderKnocked: Bool) -> [Int] {
        var result = Array(repeating: 0, count: Seat.allCases.count)
        if let source {
            let thirdParty = !contracts.isEmpty && !contracts.contains(source)
            if robbedKong {
                result[source.id] = -3 * points
                for seat in contracts where seat != source { result[seat.id] = -3 * points }
            } else {
                result[source.id] = -(thirdParty && !discarderKnocked ? 2 : 1) * points
                if thirdParty && discarderKnocked {
                    for seat in contracts { result[seat.id] = -points }
                }
            }
        } else {
            for seat in Seat.allCases where seat != winner {
                result[seat.id] = -(contracts.contains(seat) ? 3 : 1) * points
            }
        }
        result[winner.id] = -result.reduce(0, +)
        return result
    }
}
