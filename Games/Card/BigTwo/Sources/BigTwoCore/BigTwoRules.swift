import CardKit

public enum BigTwoKind: String, CaseIterable, Codable, Sendable {
    case single, pair, triple, straight, flush, fullHouse, fourOfAKind, straightFlush
}

public enum BigTwoMove: Codable, Sendable, Equatable {
    case play([PlayingCard])
    case pass
}

public enum BigTwoRules {
    public static let openingCard = PlayingCard(rank: .three, suit: .diamonds)
    public static let version = 1

    public static func sorted(_ cards: [PlayingCard]) -> [PlayingCard] {
        cards.sorted { $0.strength < $1.strength }
    }

    public static func kind(of cards: [PlayingCard]) -> BigTwoKind? {
        BigTwoPlay(cards, by: 0)?.kind
    }

    static func scoreChanges(counts: [Int]) -> [Int] {
        guard let winner = counts.firstIndex(of: 0) else { return [0, 0, 0, 0] }
        var scores = counts.map { -$0 * ($0 == 13 ? 3 : $0 >= 8 ? 2 : 1) }
        scores[winner] = -scores.reduce(0, +)
        return scores
    }
}

private extension PlayingCard {
    // CardKit ranks start at ace. Big Two starts at three, then wraps after king.
    var order: Int { rank.rawValue < 3 ? rank.rawValue + 13 : rank.rawValue }
    var strength: Int { 4 * order + suit.rawValue }
}

/// A play is always in canonical order, regardless of the order of selection.
public struct BigTwoPlay: Sendable, Equatable {
    public let seat: Int
    public let cards: [PlayingCard]
    public let kind: BigTwoKind
    private let strength: [Int]

    public init?(_ cards: [PlayingCard], by seat: Int) {
        guard (0..<4).contains(seat), [1, 2, 3, 5].contains(cards.count),
              Set(cards).count == cards.count else { return nil }
        self.init(sorted: BigTwoRules.sorted(cards), seat: seat)
    }

    // Also used when enumerating distinct subsets from a sorted hand.
    init?(sorted cards: [PlayingCard], seat: Int) {
        guard let first = cards.first, let high = cards.last else { return nil }
        self.seat = seat
        self.cards = cards
        switch cards.count {
        case 1:
            kind = .single
            strength = [high.strength]
        case 2, 3:
            guard first.rank == high.rank else { return nil }
            kind = cards.count == 2 ? .pair : .triple
            strength = [cards.count == 2 ? high.strength : high.order]
        case 5:
            let flush = cards.allSatisfy { $0.suit == first.suit }
            let straight = high.rank != .two && (1...4).allSatisfy { cards[$0].order == first.order + $0 }
            if straight {
                kind = flush ? .straightFlush : .straight
                strength = [flush ? 4 : 0, high.strength]
            } else if flush {
                kind = .flush
                strength = [1] + cards.reversed().map(\.order) + [high.suit.rawValue]
            } else if first.rank == cards[3].rank || high.rank == cards[1].rank {
                kind = .fourOfAKind
                strength = [3, cards[2].order]
            } else if first.rank == cards[1].rank && high.rank == cards[3].rank &&
                        (cards[2].rank == first.rank || cards[2].rank == high.rank) {
                kind = .fullHouse
                strength = [2, cards[2].order]
            } else {
                return nil
            }
        default:
            return nil
        }
    }

    public func beats(_ previous: BigTwoPlay) -> Bool {
        cards.count == previous.cards.count && previous.strength.lexicographicallyPrecedes(strength)
    }
}
