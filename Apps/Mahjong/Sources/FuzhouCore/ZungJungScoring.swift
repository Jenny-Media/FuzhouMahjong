/// Zung Jung v3.3 standard game and formal competition payments.
/// https://www.zj-mahjong.info/zj33_rules_eng.html
enum ZungJungScoring {
    struct Score {
        let shape: RegionalHand
        let winningGroup: Int?
        let lines: [RegionalScoreLine]
        var points: Int { min(lines.reduce(0) { $0 + $1.value }, lines.count == 1 ? Int.max : 320) }
    }

    static func best(concealed: [TileKind], melds: [Meld], context: RegionalWinContext) -> Score? {
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, sevenPairs: true, thirteenOrphans: true)
        return shapes.flatMap { shape -> [Score] in
            let targets: [Int?] = shape.groups.isEmpty ? [nil] : shape.groups.indices
                .filter { shape.groups[$0].tiles.contains(context.winningTile) }.map(Optional.some)
            return targets.map {
                score(shape: shape, winningGroup: $0, concealed: concealed, melds: melds, context: context)
            }
        }.max { $0.points < $1.points }
    }

    static func responsibleSeat(winner: Seat, source: Seat?, winningTile: Tile, discards: [TableDiscard]) -> Seat? {
        guard let source else { return nil }
        let earlier = discards.filter { $0.tile.id != winningTile.id }
        let start = earlier.lastIndex { $0.seat == winner } ?? earlier.startIndex
        guard let first = earlier[start...].first(where: { $0.tile.kind == winningTile.kind }) else { return source }
        return first.seat == winner ? nil : first.seat
    }

    static func transfers(points: Int, winner: Seat, responsible: Seat?) -> [Int] {
        Seat.allCases.map { seat in
            if seat == winner { return 3 * points }
            guard let responsible, points > 25 else { return -points }
            return seat == responsible ? -(3 * points - 50) : -25
        }
    }

    private static func score(shape: RegionalHand, winningGroup: Int?, concealed: [TileKind],
                              melds: [Meld], context: RegionalWinContext) -> Score {
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let groups = shape.groups + melds.map {
            RegionalHand.Group(kind: $0.kind == .chow ? .sequence : .triplet, tiles: $0.tiles.map(\.kind))
        }
        let sequences = groups.filter { $0.kind == .sequence }.map { $0.tiles[0] }
        let triplets = groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
        let pair = groups.first { $0.kind == .pair }?.tiles.first
        let numberedSuits = Set(tiles.filter { $0.suit.isNumbered }.map(\.suit))
        let honors = tiles.contains { $0.suit.isHonor }
        var lines: [RegionalScoreLine] = []

        if sequences.count == 4 { lines.append(.init(.allSequences, 5)) }
        if shape.form == .regular, melds.allSatisfy({ $0.kind == .concealedKong }) { lines.append(.init(.concealed, 5)) }
        if tiles.allSatisfy({ !$0.isTerminalOrHonor }) { lines.append(.init(.noTerminals, 5)) }
        if numberedSuits.count == 1 { lines.append(honors ? .init(.halfFlush, 40) : .init(.fullFlush, 80)) }
        if melds.isEmpty, RegionalHand.isNineGates(tiles, winningTile: context.winningTile, requiresNineSidedWait: true) {
            lines.append(.init(.nineGates, 480))
        }
        lines += honorPatterns(triplets: triplets, pair: pair, onlyHonors: numberedSuits.isEmpty, seatWind: context.seatWind)

        if triplets.count == 4 { lines.append(.init(.allPungs, 30)) }
        let concealedTriplets = shape.groups.indices.count { index in
            shape.groups[index].kind == .triplet && (context.selfDraw || index != winningGroup)
        } + melds.count { $0.kind == .concealedKong }
        switch concealedTriplets {
        case 2: lines.append(.init(.twoConcealedPungs, 5))
        case 3: lines.append(.init(.threeConcealedPungs, 30))
        case 4: lines.append(.init(.concealedPungs, 125))
        default: break
        }
        switch melds.count(where: { $0.kind.isKong }) {
        case 1: lines.append(.init(.oneKong, 5))
        case 2: lines.append(.init(.twoKongs, 20))
        case 3: lines.append(.init(.threeKongs, 120))
        case 4: lines.append(.init(.fourKongs, 480))
        default: break
        }
        lines += setPatterns(sequences: sequences, triplets: triplets, pair: pair)
        if shape.form != .thirteenOrphans {
            if tiles.allSatisfy(\.isTerminal) { lines.append(.init(.allTerminals, 400)) }
            else if tiles.allSatisfy(\.isTerminalOrHonor) { lines.append(.init(.mixedTerminalsAndHonors, 100)) }
            else if shape.form == .regular, groups.allSatisfy({ $0.tiles.contains(where: \.isTerminalOrHonor) }) {
                lines.append(honors ? .init(.mixedOutside, 40) : .init(.pureOutside, 50))
            }
        }
        if context.lastTile { lines.append(.init(context.selfDraw ? .lastDraw : .lastDiscard, 10)) }
        if context.selfDraw, context.kongChain > 0 { lines.append(.init(.afterKong, 10)) }
        if context.robbedKong { lines.append(.init(.robbingKong, 10)) }
        if context.opening == .dealerDeal { lines.append(.init(.heavenlyWin, 155)) }
        if context.opening == .firstDiscard { lines.append(.init(.earthlyWin, 155)) }
        if shape.form == .thirteenOrphans { lines.append(.init(.thirteenOrphans, 160)) }
        if shape.form == .sevenPairs { lines.append(.init(.sevenPairs, 30)) }
        if let limit = lines.max(by: { $0.value < $1.value }), limit.value >= 320 { lines = [limit] }
        if lines.isEmpty { lines = [.init(.standardWin, 1)] }
        return Score(shape: shape, winningGroup: winningGroup, lines: lines)
    }

    private static func honorPatterns(triplets: [TileKind], pair: TileKind?, onlyHonors: Bool,
                                      seatWind: Seat) -> [RegionalScoreLine] {
        var lines: [RegionalScoreLine] = []
        let dragons = triplets.count { $0.suit == .dragon }
        if dragons > 0 { lines.append(.init(.dragonPungs, 10 * dragons)) }
        if triplets.contains(TileKind(.wind, seatWind.id + 1)) { lines.append(.init(.seatWind, 10)) }
        if dragons == 3 { lines.append(.init(.bigDragons, 130)) }
        else if dragons == 2, pair?.suit == .dragon { lines.append(.init(.smallDragons, 40)) }
        let winds = triplets.count { $0.suit == .wind }
        switch (winds, pair?.suit == .wind) {
        case (4, _): lines.append(.init(.bigWinds, 400))
        case (3, true): lines.append(.init(.smallWinds, 320))
        case (3, false): lines.append(.init(.bigThreeWinds, 120))
        case (2, true): lines.append(.init(.smallThreeWinds, 30))
        default: break
        }
        if onlyHonors { lines.append(.init(.allHonors, 320)) }
        return lines
    }

    private static func setPatterns(sequences: [TileKind], triplets: [TileKind], pair: TileKind?) -> [RegionalScoreLine] {
        var lines: [RegionalScoreLine] = []
        let identical = Dictionary(grouping: sequences, by: { $0 }).values.map(\.count).sorted(by: >)
        switch identical.first {
        case 4: lines.append(.init(.fourIdenticalSequences, 480))
        case 3: lines.append(.init(.threeIdenticalSequences, 120))
        case 2 where identical.count == 2: lines.append(.init(.twoIdenticalSequencesTwice, 60))
        case 2: lines.append(.init(.twoIdenticalSequences, 10))
        default: break
        }

        if Dictionary(grouping: sequences, by: \.rank).values.contains(where: { Set($0.map(\.suit)).count == 3 }) {
            lines.append(.init(.threeSimilarSequences, 35))
        }
        let similarTriplets = Dictionary(grouping: triplets.filter { $0.suit.isNumbered }, by: \.rank)
        if similarTriplets.values.contains(where: { Set($0.map(\.suit)).count == 3 }) {
            lines.append(.init(.threeSimilarTriplets, 120))
        } else if let pair, pair.suit.isNumbered,
                  let matches = similarTriplets[pair.rank], Set(matches.map(\.suit) + [pair.suit]).count == 3 {
            lines.append(.init(.smallThreeSimilarTriplets, 30))
        }

        let sequenceSuits = Dictionary(grouping: sequences, by: \.suit).values
        if sequenceSuits.contains(where: { Set($0.map(\.rank)).isSuperset(of: [1, 4, 7]) }) {
            lines.append(.init(.nineTileStraight, 40))
        }
        let tripletRanks = Dictionary(grouping: triplets.filter { $0.suit.isNumbered }, by: \.suit)
            .values.map { Set($0.map(\.rank)) }
        let consecutive = tripletRanks.map { ranks in
            ranks.map { rank in (1...3).prefix { ranks.contains(rank + $0) }.count + 1 }.max() ?? 0
        }.max()
        if consecutive == 4 { lines.append(.init(.fourConsecutiveTriplets, 200)) }
        else if consecutive == 3 { lines.append(.init(.threeConsecutiveTriplets, 100)) }
        return lines
    }
}
