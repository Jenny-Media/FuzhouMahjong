/// The 112-tile JJ edition with open-hand ready declarations and a private lucky tile.
/// Source: https://www.jj.cn/news/320/20111024100300019327.shtml
enum HarbinScoring {
    static let redDragon = TileKind(.dragon, 1)
    private static let kinds = RegionalHand.kinds.filter { $0.suit.isNumbered || $0 == redDragon }

    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let closingGroup: Int?
        var multiplier: Int { lines.reduce(1) { $0 * $1.value } }
    }

    static func waits(_ concealed: [TileKind], melds: [Meld]) -> Set<TileKind> {
        guard !melds.isEmpty, melds.count < 4, melds.contains(where: { $0.kind != .concealedKong }) else { return [] }
        let known = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        return Set(kinds.filter { tile in
            known.count(where: { $0 == tile }) < 4
                && !eligibleShapes(concealed + [tile], melds: melds).isEmpty
        })
    }

    static func best(concealed: [TileKind], melds: [Meld], tile: TileKind, luckyDraw: Bool) -> Score? {
        for (shape, index) in eligibleShapes(concealed + [tile], melds: melds).map({ shape in
            (shape, shape.groups.firstIndex {
                $0.kind == .sequence && $0.tiles[1] == tile
            })
        }).sorted(by: { $0.1 != nil && $1.1 == nil }) {
            var lines: [RegionalScoreLine] = []
            if index != nil { lines.append(.init(.closedWait, 2)) }
            if luckyDraw { lines += [.init(.harbinLuckyDraw, 2), .init(.harbinDoubleLucky, 2)] }
            if lines.isEmpty { lines.append(.init(.standardWin, 1)) }
            return Score(shape: shape, lines: lines, closingGroup: index)
        }
        guard luckyDraw, !waits(concealed, melds: melds).isEmpty else { return nil }
        // A lucky draw can win even when its face cannot complete the hand naturally.
        return Score(shape: .init(form: .regular, groups: []), lines: [.init(.harbinLuckyDraw, 2)], closingGroup: nil)
    }

    private static func eligibleShapes(_ tiles: [TileKind], melds: [Meld]) -> [RegionalHand] {
        guard melds.count < 4, tiles.allSatisfy({ $0.suit.isNumbered || $0 == redDragon }) else { return [] }
        let allTiles = tiles + melds.flatMap { $0.tiles.map(\.kind) }
        let numberedSuits = Set(allTiles.filter { $0.suit.isNumbered }.map(\.suit))
        guard numberedSuits.count >= 2,
              allTiles.contains(where: { $0.isTerminal || $0 == redDragon }) else { return [] }
        let hasChow = melds.contains { $0.kind == .chow }
        let hasPung = melds.contains { $0.kind != .chow }
        return RegionalHand.shapes(tiles, sets: 4, exposed: melds.count).filter { shape in
            let makesSequence = hasChow || shape.groups.contains { $0.kind == .sequence }
            let makesPung = hasPung || shape.groups.contains { $0.kind == .triplet }
            let redPair = shape.groups.contains { $0.kind == .pair && $0.tiles[0] == redDragon }
            return makesSequence && (makesPung || redPair)
        }
    }

    static func transfers(winner: Seat, source: Seat?, readyBeforeDiscard: Bool,
                          concealedSeats: Set<Seat>, multiplier: Int) -> [Int] {
        var totals = Array(repeating: 0, count: Seat.allCases.count)
        for payer in Seat.allCases where payer != winner {
            let highBase = (payer == source && !readyBeforeDiscard) || concealedSeats.contains(payer)
            let base = highBase ? 4 : source == nil ? 2 : 1
            let payment = base * multiplier
            totals[payer.id] -= payment
            totals[winner.id] += payment
        }
        return totals
    }
}
