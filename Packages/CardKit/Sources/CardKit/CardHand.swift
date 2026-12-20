/// A player's local arrangement. Never place this presentation state in a room action.
public struct CardHand<Card: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var cards: [Card] = []
    private var selection: Set<Card> = []

    public init(_ cards: [Card] = []) { update(cards) }

    public var selected: [Card] { cards.filter(selection.contains) }
    public func isSelected(_ card: Card) -> Bool { selection.contains(card) }

    /// Keep surviving cards in the player's order. Append new cards in the order received.
    /// Start a new hand with a fresh CardHand, even if the same cards are dealt.
    @discardableResult
    public mutating func update(_ incoming: [Card]) -> Bool {
        var received = Set(incoming)
        guard incoming.count == received.count else { return false }
        selection.formIntersection(received)
        cards = cards.compactMap { received.remove($0) }
        cards.append(contentsOf: incoming.filter(received.contains))
        return true
    }

    public mutating func toggle(_ card: Card) {
        guard cards.contains(card) else { return }
        if !selection.insert(card).inserted { selection.remove(card) }
    }

    public mutating func clearSelection() { selection.removeAll() }

    public mutating func sort(by ordered: (Card, Card) -> Bool) {
        cards.sort(by: ordered)
    }

    /// Both indices refer to visible positions. The moved card ends at destination.
    @discardableResult
    public mutating func move(from source: Int, to destination: Int) -> Bool {
        guard cards.indices.contains(source), cards.indices.contains(destination) else { return false }
        let card = cards.remove(at: source)
        cards.insert(card, at: destination)
        return true
    }
}
