public enum Suit: Int, CaseIterable, Codable, Sendable {
    case characters, circles, bamboo, wind, dragon, flower, season, animal, face, fei
    case emperorFlower, empressFlower, khung, americanJoker

    public var isBonus: Bool { self == .flower || self == .season || self == .animal || self == .face || self == .emperorFlower || self == .empressFlower }

    var rankCount: Int {
        switch self {
        case .characters, .circles, .bamboo: 9
        case .dragon: 3
        case .wind, .flower, .season, .animal, .face, .emperorFlower, .empressFlower: 4
        case .fei: 1
        case .khung: 8
        case .americanJoker: 1
        }
    }
}

public struct TileKind: Hashable, Comparable, Codable, Sendable {
    public let suit: Suit
    public let rank: Int

    private enum CodingKeys: String, CodingKey {
        case suit, rank
    }

    public init(_ suit: Suit, _ rank: Int) {
        precondition((1...suit.rankCount).contains(rank))
        self.suit = suit
        self.rank = rank
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let suit = try values.decode(Suit.self, forKey: .suit)
        let rank = try values.decode(Int.self, forKey: .rank)
        guard (1...suit.rankCount).contains(rank) else {
            throw DecodingError.dataCorruptedError(forKey: .rank, in: values,
                debugDescription: "Tile rank is outside the range for its suit.")
        }
        self.init(suit, rank)
    }

    public var isFlower: Bool { suit.rawValue > Suit.bamboo.rawValue }

    var suitedIndex: Int? {
        isFlower ? nil : suit.rawValue * 9 + rank - 1
    }

    public func matchesGold(_ indicator: TileKind) -> Bool {
        indicator.suit.isBonus ? suit.isBonus : self == indicator
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.suit.rawValue, lhs.rank) < (rhs.suit.rawValue, rhs.rank)
    }
}

public struct Tile: Hashable, Identifiable, Codable, Sendable {
    public let id: Int
    public let kind: TileKind

    // A draw can move into a rack on discard. Each physical tile needs a distinct ID.
    static func haveUniqueRackIDs(_ hands: [[Tile]], drawn: Tile?) -> Bool {
        var ids = Set<Tile.ID>()
        if let drawn { ids.insert(drawn.id) }
        return hands.joined().allSatisfy { ids.insert($0.id).inserted }
    }

    public static let fullSet: [Tile] = {
        var result: [Tile] = []
        for suit in Suit.allCases where suit.rawValue <= Suit.season.rawValue {
            for rank in 1...suit.rankCount {
                for _ in 0..<(suit.isBonus ? 1 : 4) {
                    result.append(Tile(id: result.count, kind: TileKind(suit, rank)))
                }
            }
        }
        return result
    }()

    static let singaporeSet = fullSet + (1...Suit.animal.rankCount).map {
        Tile(id: fullSet.count + $0 - 1, kind: TileKind(.animal, $0))
    }
}
