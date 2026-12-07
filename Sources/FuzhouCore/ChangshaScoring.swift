/// The Hi8 Changsha rules with 2/5/8 small hands, opening bonuses, and two birds.
/// Source: https://hi8.com/g/changshamajiang
public enum ChangshaScoring {
    private static let pairRanks: Set<Int> = [2, 5, 8]
    private static let numbered = RegionalHand.kinds.filter { $0.suit.isNumbered }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var basePoints: Int { lines.reduce(0) { $0 + $1.value } }
    }

    struct OpeningBonus {
        let pattern: RegionalPattern
        let revealed: [Tile]
    }

    static func openingBonuses(_ rack: [Tile]) -> [OpeningBonus] {
        let counts = Dictionary(grouping: rack, by: \.kind)
        let quads = counts.values.filter { $0.count == 4 }.flatMap { $0 }
        let triplets = counts.values.filter { $0.count >= 3 }.sorted { $0[0].kind < $1[0].kind }
        var result: [OpeningBonus] = []
        if !quads.isEmpty { result.append(.init(pattern: .changshaOpeningQuad, revealed: quads)) }
        if rack.allSatisfy({ !pairRanks.contains($0.kind.rank) }) {
            result.append(.init(pattern: .changshaOpeningNo258, revealed: rack))
        }
        if Set(rack.map(\.kind.suit)).count < 3 {
            result.append(.init(pattern: .changshaOpeningMissingSuit, revealed: rack))
        }
        if triplets.count >= 2 {
            result.append(.init(pattern: .changshaOpeningTwoPungs,
                                revealed: triplets.prefix(2).flatMap { $0.prefix(3) }))
        }
        return result
    }

    static func waits(_ rack: [TileKind], melds: [Meld]) -> Set<TileKind> {
        let known = rack + melds.flatMap { $0.tiles.map(\.kind) }
        return Set(numbered.filter { candidate in
            known.count(where: { $0 == candidate }) < 4
                && best(concealed: rack + [candidate], melds: melds, events: []) != nil
        })
    }

    static func best(concealed: [TileKind], melds: [Meld], events: [RegionalPattern]) -> Score? {
        let all = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        guard all.allSatisfy({ $0.suit.isNumbered }), concealed.count + 3 * melds.count == 14 else { return nil }
        let all258 = all.allSatisfy { pairRanks.contains($0.rank) }
        let pure = Set(all.map(\.suit)).count == 1
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, sevenPairs: true)
        var scores: [Score] = []
        if all258, shapes.isEmpty {
            scores.append(Score(shape: .init(form: .regular, groups: []),
                                lines: [.init(.changshaAll258, 6)] + events.map { .init($0, 6) }))
        }
        let allExposed = melds.count == 4 && melds.allSatisfy { $0.kind != .concealedKong }
        for shape in shapes {
            var lines: [RegionalScoreLine] = []
            if all258 { lines.append(.init(.changshaAll258, 6)) }
            if pure { lines.append(.init(.fullFlush, 6)) }
            if allExposed { lines.append(.init(.allCalled, 6)) }
            if shape.form == .sevenPairs {
                lines.append(.init(.sevenPairs, 6))
                let roots = Dictionary(grouping: concealed, by: { $0 }).values.count { $0.count == 4 }
                if roots > 0 { lines.append(.init(.roots, 6 * roots)) }
            } else if shape.groups.allSatisfy({ $0.kind != .sequence }), melds.allSatisfy({ !$0.kind.isChow }) {
                lines.append(.init(.allPungs, 6))
            }
            if lines.isEmpty {
                guard let pair = shape.groups.first(where: { $0.kind == .pair }),
                      pairRanks.contains(pair.tiles[0].rank) else { continue }
            }
            lines += events.map { .init($0, 6) }
            if lines.isEmpty { lines.append(.init(.standardWin, 1)) }
            scores.append(Score(shape: shape, lines: lines))
        }
        return scores.max { $0.basePoints < $1.basePoints }
    }

    public static func birdSeat(_ bird: TileKind, dealer: Seat) -> Seat {
        dealer.advanced((bird.rank - 1) % 4)
    }

    static func transfers(base: Int, winner: Seat, source: Seat?, dealer: Seat, birds: [TileKind]) -> [Int] {
        var totals = Array(repeating: 0, count: Seat.allCases.count)
        let hits = birds.map { birdSeat($0, dealer: dealer) }
        for payer in Seat.allCases where payer != winner && (source == nil || source == payer) {
            let doubleCount = hits.count { $0 == winner || $0 == payer }
            let dealerPoint = payer == dealer || winner == dealer ? 1 : 0
            let payment = (base + dealerPoint) << doubleCount
            totals[payer.id] -= payment
            totals[winner.id] += payment
        }
        return totals
    }
}
