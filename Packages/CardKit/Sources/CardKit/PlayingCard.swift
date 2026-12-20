/// Raw values identify the cards. Each game defines its own comparison rules.
public enum CardSuit: Int, CaseIterable, Codable, Sendable {
    case diamonds, clubs, hearts, spades

    public var symbol: String {
        switch self {
        case .diamonds: "♦"
        case .clubs: "♣"
        case .hearts: "♥"
        case .spades: "♠"
        }
    }

    public var isRed: Bool { self == .diamonds || self == .hearts }
}

public enum CardRank: Int, CaseIterable, Codable, Sendable {
    case ace = 1, two, three, four, five, six, seven, eight, nine, ten, jack, queen, king

    public var label: String {
        switch self {
        case .ace: "A"
        case .jack: "J"
        case .queen: "Q"
        case .king: "K"
        default: String(rawValue)
        }
    }
}

public struct PlayingCard: Hashable, Identifiable, Codable, Sendable {
    public let rank: CardRank
    public let suit: CardSuit

    public init(rank: CardRank, suit: CardSuit) {
        self.rank = rank
        self.suit = suit
    }

    public var id: Int { suit.rawValue * 13 + rank.rawValue - 1 }
    public var label: String { rank.label + suit.symbol }

    public static let standardDeck: [PlayingCard] = CardSuit.allCases.flatMap { suit in
        CardRank.allCases.map { PlayingCard(rank: $0, suit: suit) }
    }
}

/// Distinguish cards that share a face, such as the two aces of hearts in a double deck.
public struct CardCopy<Face: Codable & Hashable & Sendable>: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let face: Face

    public init(id: Int, face: Face) {
        self.id = id
        self.face = face
    }
}
