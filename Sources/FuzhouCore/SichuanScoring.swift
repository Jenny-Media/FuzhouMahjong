/// Sichuan hand shapes shared by the WMT Blood Battle and Hi8 Blood Flow rule editions.
enum SichuanScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let maximumFan: Int
        var points: Int { 1 << min(maximumFan, lines.reduce(0) { $0 + $1.value }) }
    }

    static func best(concealed: [TileKind], melds: [Meld], missing: Suit,
                     opening: RegionalWinContext.Opening = .none, bloodFlow: RegionalWinContext? = nil) -> Score? {
        let tiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        guard tiles.allSatisfy({ $0.suit.isNumbered && $0.suit != missing }) else { return nil }
        let roots = Dictionary(grouping: tiles, by: { $0 }).values.count { $0.count == 4 }
        let pure = Set(tiles.map(\.suit)).count == 1

        return RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, sevenPairs: true)
            .map { shape in
                var lines: [RegionalScoreLine] = []
                if bloodFlow == nil {
                    if opening == .dealerDeal { lines.append(.init(.heavenlyWin, 3)) }
                    if opening == .firstDiscard || opening == .firstCircuit {
                        lines.append(.init(.earthlyWin, 3))
                    }
                }
                if shape.form == .sevenPairs {
                    lines.append(.init(.sevenPairs, 2))
                } else if melds.count == 4 {
                    lines.append(.init(.goldenHook, 2))
                } else if shape.groups.allSatisfy({ $0.kind != .sequence }) {
                    lines.append(.init(.allPungs, 1))
                }
                if pure { lines.append(.init(.fullFlush, 2)) }
                if roots > 0 { lines.append(.init(.roots, roots)) }
                if let context = bloodFlow {
                    let everyGroupHasATerminal = shape.groups.allSatisfy { $0.tiles.contains(where: \.isTerminal) }
                        && melds.allSatisfy { $0.tiles.contains { $0.kind.isTerminal } }
                    if shape.form == .regular && everyGroupHasATerminal {
                        lines.append(.init(.terminalInEveryGroup, 2))
                    }
                    if context.robbedKong { lines.append(.init(.robbingKong, 1)) }
                    else if context.kongChain > 0 {
                        lines.append(.init(context.selfDraw ? .afterKong : .afterKongDiscard, 1))
                    }
                    if context.lastTile { lines.append(.init(context.selfDraw ? .lastDraw : .lastDiscard, 1)) }
                }
                if lines.isEmpty { lines.append(.init(.standardWin, 0)) }
                return Score(shape: shape, lines: lines, maximumFan: bloodFlow == nil ? 3 : 4)
            }
            .max { a, b in a.points < b.points }
    }

    static func settlement(base: Int, winner: Seat, context: RegionalWinContext,
                           active: Set<Seat>, kongDiscarder: Seat?) -> (deltas: [Int], lines: [RegionalScoreLine]) {
        var lines: [RegionalScoreLine] = []
        let amount: Int
        let payers: Set<Seat>
        if let source = context.source {
            payers = [source]
            if context.robbedKong {
                amount = 2 * base
                lines.append(.init(.robbingKong, 1))
            } else if context.kongChain > 0 {
                amount = 2 * base
                lines.append(.init(.afterKongDiscard, 1))
            } else if context.lastTile {
                amount = 2 * base
                lines.append(.init(.lastDiscard, 1))
            } else {
                amount = base
            }
        } else {
            payers = kongDiscarder.map { [$0] } ?? active.subtracting([winner])
            if context.kongChain > 0 {
                amount = 4 * base + 1
                lines.append(.init(.afterKong, 2))
            } else if context.lastTile {
                amount = 2 * base + 1
                lines.append(.init(.lastDraw, 1))
            } else {
                amount = base + 1
            }
        }
        return (transfer(amount, to: winner, from: payers), lines)
    }

    static func transfer(_ amount: Int, to receiver: Seat, from payers: Set<Seat>) -> [Int] {
        var changes = Array(repeating: 0, count: Seat.allCases.count)
        for payer in payers where payer != receiver {
            changes[payer.id] -= amount
            changes[receiver.id] += amount
        }
        return changes
    }
}
