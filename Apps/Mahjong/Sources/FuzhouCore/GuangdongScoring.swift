/// The 136-tile Push-Down preset published by JJ. Point transfers keep the three shares explicit.
enum GuangdongScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let perPayer: Int
    }

    static func best(concealed: [TileKind], melds: [Meld], context: RegionalWinContext) -> Score? {
        guard context.selfDraw || context.robbedKong else { return nil }
        let all = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let suits = Set(all.map(\.suit))
        let closed = melds.allSatisfy { $0.kind == .concealedKong }
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, sevenPairs: true, thirteenOrphans: true)
        return shapes.map { shape in
            let pungs = shape.groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
                + melds.filter { $0.kind != .chow }.map { $0.tiles[0].kind }
            let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
            let winds = pungs.count { $0.suit == .wind }
            let dragons = pungs.count { $0.suit == .dragon }
            let big: RegionalPattern? =
                if context.selfDraw && context.opening == .dealerDeal { .heavenlyWin }
                else if shape.form == .thirteenOrphans { .thirteenOrphans }
                else if melds.count(where: { $0.kind.isKong }) == 4 { .fourKongs }
                else if winds == 4 { .bigWinds }
                else if winds == 3 && pair?.suit == .wind { .smallWinds }
                else if dragons == 3 { .bigDragons }
                else if all.allSatisfy({ $0.suit.isHonor }) { .allHonors }
                else if closed && pungs.count == 4 && (context.selfDraw || pair == context.winningTile) { .concealedPungs }
                else if shape.form == .sevenPairs { .sevenPairs }
                else if suits.count == 1 && suits.first?.isNumbered == true { .fullFlush }
                else { nil }
            var lines: [RegionalScoreLine] = [.init(big ?? .standardWin, 1)]
            if context.robbedKong { lines.append(.init(.robbingKong, 1)) }
            if context.selfDraw && context.kongChain > 0 { lines.append(.init(.afterKong, 1)) }
            return Score(shape: shape, lines: lines, perPayer: big == nil ? 2 : 4)
        }.max { $0.perPayer < $1.perPayer }
    }

    static func winTransfers(points: Int, winner: Seat, liable: Seat?) -> [Int] {
        if let liable { return SichuanScoring.transfer(3 * points, to: winner, from: [liable]) }
        return SichuanScoring.transfer(points, to: winner, from: Set(Seat.allCases.filter { $0 != winner }))
    }

    static func horseSeat(_ horse: TileKind, dealer: Seat) -> Seat {
        let number = switch horse.suit {
        case .dragon: 4 + horse.rank
        default: horse.rank
        }
        return dealer.advanced(number - 1)
    }

    static func horseTransfers(base: [RegionalScoreTransfer], horse: Seat, dealer: Seat) -> [RegionalScoreTransfer] {
        base.compactMap { transfer in
            if transfer.payer == horse {
                return .init(payer: dealer, receiver: transfer.receiver == dealer ? horse : transfer.receiver,
                             amount: transfer.amount, reason: .guangdongHorse)
            }
            if transfer.receiver == horse {
                return .init(payer: transfer.payer == dealer ? horse : transfer.payer, receiver: dealer,
                             amount: transfer.amount, reason: .guangdongHorse)
            }
            return nil
        }
    }
}
