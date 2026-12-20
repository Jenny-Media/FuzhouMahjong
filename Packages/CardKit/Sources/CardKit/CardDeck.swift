public enum CardError: Error, Equatable, Sendable {
    case invalidDeal, duplicateCard, invalidSeat, invalidPlay, invalidDraw
}

public struct CardDeck<Card: Codable & Hashable & Sendable>: Equatable, Codable, Sendable {
    public let cards: [Card]

    public init(_ cards: [Card]) {
        self.cards = cards
    }

    public init<Face>(faces: [Face]) where Card == CardCopy<Face> {
        cards = faces.enumerated().map { CardCopy(id: $0.offset, face: $0.element) }
    }

    public func shuffled() -> Self { Self(cards.shuffled()) }

    /// Fixed Fisher–Yates sequence for reproducible fixtures. For live play use shuffled().
    public func shuffled(seed: UInt64) -> Self {
        var state = seed
        var result = cards
        for end in result.indices.reversed() where end > 0 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let index = state.multipliedFullWidth(by: UInt64(end + 1)).high
            result.swapAt(end, Int(index))
        }
        return Self(result)
    }

    /// Deal from the front, one card per seat in order, leaving the rest face down.
    public func deal(players: Int, cardsEach: Int) throws -> CardDeal<Card> {
        guard players > 0, cardsEach > 0, cardsEach <= cards.count / players else {
            throw CardError.invalidDeal
        }
        var hands = [[Card]](repeating: [], count: players)
        let count = players * cardsEach
        for (index, card) in cards.prefix(count).enumerated() {
            hands[index % players].append(card)
        }
        return try CardDeal(hands: hands, stock: Array(cards.dropFirst(count)))
    }
}

public extension CardDeck where Card == PlayingCard {
    static var standard: Self { Self(PlayingCard.standardDeck) }
}
