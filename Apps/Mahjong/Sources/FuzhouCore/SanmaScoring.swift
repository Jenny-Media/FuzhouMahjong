/// Three-seat scoring for Tenhou's ranked rules. There is no fourth payer on a self-draw.
/// Source: https://tenhou.net/man/#RULE
enum SanmaScoring {
    static let seats: [Seat] = [.east, .south, .west]
    static let north = TileKind(.wind, 4)
    static let redFives: Set<Tile.ID> = Set([Suit.circles, .bamboo].compactMap { suit in
        Tile.fullSet.first(where: { $0.kind == TileKind(suit, 5) })?.id
    })
    static let tileSet = Tile.fullSet.filter(usesTile)

    static func usesTile(_ tile: Tile) -> Bool {
        !tile.kind.suit.isBonus && (tile.kind.suit != .characters || tile.kind.isTerminal)
    }

    static func dora(after indicator: TileKind) -> TileKind {
        if indicator.suit == .characters { return TileKind(.characters, indicator.rank == 1 ? 9 : 1) }
        return RiichiScoring.dora(after: indicator)
    }

    static func transfers(base: Int, winner: Seat, source: Seat?, dealer: Seat, honba: Int,
                          pot: Int, liable: Seat?) -> [Int] {
        var result = Array(repeating: 0, count: Seat.allCases.count)
        func pay(_ points: Int, by payer: Seat) {
            let rounded = (points + 99) / 100 * 100
            result[payer.id] -= rounded
            result[winner.id] += rounded
        }
        let ronValue = base * (winner == dealer ? 6 : 4)
        let honbaPoints = honba * 200
        if let liable {
            if let source, source != liable {
                pay(ronValue / 2, by: source)
                pay(ronValue / 2 + honbaPoints, by: liable)
            } else {
                pay(ronValue + honbaPoints, by: liable)
            }
        } else if let source {
            pay(ronValue + honbaPoints, by: source)
        } else {
            for payer in seats where payer != winner {
                pay(base * (payer == dealer || winner == dealer ? 2 : 1) + honba * 100, by: payer)
            }
        }
        result[winner.id] += pot
        return result
    }

    static func notenTransfers(tenpai: Set<Seat>) -> [Int] {
        let count = tenpai.count
        guard count > 0, count < seats.count else { return Array(repeating: 0, count: Seat.allCases.count) }
        return Seat.allCases.map { seat in
            guard seats.contains(seat) else { return 0 }
            return tenpai.contains(seat) ? 2_000 / count : -2_000 / (seats.count - count)
        }
    }

    static func positions(scores: [Int], startingDealer: Seat) -> [Seat] {
        let order = seats.indices.map { seats[(startingDealer.id + $0) % seats.count] }
        return order.enumerated().sorted { lhs, rhs in
            (scores[lhs.element.id], -lhs.offset) > (scores[rhs.element.id], -rhs.offset)
        }.map(\.element)
    }

    static func finished(scores: [Int], handIndex: Int, dealer: Seat, startingDealer: Seat, repeats: Bool) -> Bool {
        if seats.contains(where: { scores[$0.id] < 0 }) { return true }
        guard handIndex >= 5, let leader = positions(scores: scores, startingDealer: startingDealer).first else { return false }
        let reachedTarget = scores[leader.id] >= 40_000
        if repeats { return reachedTarget && leader == dealer }
        return reachedTarget || handIndex >= 8
    }
}
