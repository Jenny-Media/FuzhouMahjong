/// All cards in a pile are public, in the order chosen by the player.
public struct CardPile<Card: Codable & Hashable & Sendable>: Equatable, Codable, Sendable {
    public let seat: Int
    public let cards: [Card]

    public init(seat: Int, cards: [Card]) {
        self.seat = seat
        self.cards = cards
    }
}

/// A per-recipient snapshot. Waiting members and spectators receive an empty hand.
public struct CardTableView<Card: Codable & Hashable & Sendable>: Equatable, Codable, Sendable {
    public let seat: Int?
    public let hand: [Card]
    public let counts: [Int]
    public let stockCount: Int
    public let piles: [CardPile<Card>]
}

/// Host state. Encode only view(for:) into messages sent to participants.
public struct CardDeal<Card: Codable & Hashable & Sendable>: Equatable, Codable, Sendable {
    public private(set) var hands: [[Card]]
    public private(set) var stock: [Card]
    public private(set) var piles: [CardPile<Card>]

    public init(hands: [[Card]], stock: [Card] = [], piles: [CardPile<Card>] = []) throws {
        guard !hands.isEmpty else { throw CardError.invalidDeal }
        guard piles.allSatisfy({ hands.indices.contains($0.seat) && !$0.cards.isEmpty }) else {
            throw CardError.invalidPlay
        }
        let all = hands.flatMap { $0 } + stock + piles.flatMap(\.cards)
        guard Set(all).count == all.count else { throw CardError.duplicateCard }
        self.hands = hands
        self.stock = stock
        self.piles = piles
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(hands: values.decode([[Card]].self, forKey: .hands),
                      stock: values.decode([Card].self, forKey: .stock),
                      piles: values.decode([CardPile<Card>].self, forKey: .piles))
    }

    /// The host supplies the seat from the connection's reservation.
    public func view(for seat: Int?) -> CardTableView<Card> {
        let viewer = seat.flatMap { hands.indices.contains($0) ? $0 : nil }
        return CardTableView(seat: viewer, hand: viewer.map { hands[$0] } ?? [],
                             counts: hands.map(\.count), stockCount: stock.count, piles: piles)
    }

    public mutating func draw(_ count: Int, for seat: Int) throws {
        guard hands.indices.contains(seat) else { throw CardError.invalidSeat }
        guard count > 0, count <= stock.count else { throw CardError.invalidDraw }
        hands[seat].append(contentsOf: stock.prefix(count))
        stock.removeFirst(count)
    }

    /// The game checks whose turn it is and which combinations are legal before calling this.
    public mutating func play(_ cards: [Card], from seat: Int) throws {
        guard hands.indices.contains(seat) else { throw CardError.invalidSeat }
        guard !cards.isEmpty, cards.count <= hands[seat].count else { throw CardError.invalidPlay }
        var available = Set(hands[seat])
        // A custom card may compare by ID only. Publish the host's copy of its face.
        let played = try cards.map { request in
            guard let owned = available.remove(request) else { throw CardError.invalidPlay }
            return owned
        }
        hands[seat].removeAll { !available.contains($0) }
        piles.append(CardPile(seat: seat, cards: played))
    }
}
