/// The American Charleston handles hidden tiles on the table owner, never in a player's snapshot.
struct AmericanCharleston: Codable, Equatable, Sendable {
    enum Stage: Int, Codable, CaseIterable, Sendable {
        case firstRight = 1, firstAcross, firstLeft, secondRoundDecision
        case secondLeft, secondAcross, lastRight, courtesy
        case firstLeftDealer, lastRightDealer

        var direction: Int? {
            switch self {
            case .firstRight, .lastRight, .lastRightDealer: 1
            case .firstAcross, .secondAcross, .courtesy: 2
            case .firstLeft, .secondLeft, .firstLeftDealer: -1
            case .secondRoundDecision: nil
            }
        }

        var minimum: Int {
            switch self {
            case .firstLeft, .lastRight, .courtesy, .secondRoundDecision: 0
            default: 3
            }
        }

        var dealerCompletion: Self? {
            switch self {
            case .firstLeft: .firstLeftDealer
            case .lastRight: .lastRightDealer
            default: nil
            }
        }

        var next: Self? {
            switch self {
            case .firstLeftDealer: .secondRoundDecision
            case .lastRightDealer: .courtesy
            case .courtesy: nil
            default: Self(rawValue: rawValue + 1)
            }
        }
    }

    var stage = Stage.firstRight
    var selections: [Seat: [Tile.ID]] = [:]
    var secondVotes: [Seat: Bool] = [:]

    static let joker = TileKind(.americanJoker, 1)
    static let tileSet = Tile.fullSet + (0..<8).map { Tile(id: Tile.fullSet.count + $0, kind: joker) }

    /// A blind lane travels through seats that chose to forward a tile unseen.
    /// Seats that contribute a tile receive the prior contributor's tile in that lane.
    static func exchanges(_ sent: [Seat: [Tile]], stage: Stage) -> [Seat: [Tile]] {
        guard let direction = stage.direction else { return [:] }
        if stage == .courtesy {
            return Dictionary(uniqueKeysWithValues: Seat.allCases.map { seat in
                let other = seat.advanced(direction)
                let count = min(sent[seat, default: []].count, sent[other, default: []].count)
                return (seat, Array(sent[other, default: []].prefix(count)))
            })
        }
        var received: [Seat: [Tile]] = [:]
        for lane in 0..<3 {
            let contributors = Set(Seat.allCases.filter { sent[$0, default: []].count > lane })
            for seat in contributors {
                guard let next = (1...4).map({ seat.advanced(direction * $0) }).first(where: contributors.contains),
                      let tiles = sent[seat], tiles.indices.contains(lane) else { continue }
                received[next, default: []].append(tiles[lane])
            }
        }
        return received
    }
}

enum AmericanMahjongSettlement {
    static func transfers(points: Int, winner: Seat, source: Seat?, jokerlessBonus: Bool) -> [Int] {
        let base = points * (jokerlessBonus ? 2 : 1)
        let payments = Seat.allCases.map { payer in
            payer == winner ? 0 : base * (source == nil || source == payer ? 2 : 1)
        }
        return Seat.allCases.map { $0 == winner ? payments.reduce(0, +) : -payments[$0.id] }
    }
}
