import CardKit
import XCTest

final class CardKitTests: XCTestCase {
    func testStandardDeckHasOneOfEveryRankInEachSuit() throws {
        let cards = PlayingCard.standardDeck
        XCTAssertEqual(cards.count, 52)
        XCTAssertEqual(Set(cards).count, 52)
        XCTAssertEqual(Set(cards.map(\.id)), Set(0..<52))
        XCTAssertEqual(Set(cards.map(\.label)).count, 52)
        for suit in CardSuit.allCases {
            XCTAssertEqual(cards.filter { $0.suit == suit }.map(\.rank), CardRank.allCases)
        }
        XCTAssertEqual(CardSuit.allCases.filter(\.isRed), [.diamonds, .hearts])
        XCTAssertEqual(PlayingCard(rank: .ten, suit: .clubs).label, "10♣")
        XCTAssertEqual(PlayingCard(rank: .queen, suit: .spades).label, "Q♠")
        XCTAssertEqual(try roundTrip(CardDeck<PlayingCard>.standard).cards, cards)
    }

    func testUnseededShuffleDealsEveryCardExactlyOnce() throws {
        let deal = try CardDeck<PlayingCard>.standard.shuffled().deal(players: 4, cardsEach: 13)
        XCTAssertEqual(deal.hands.map(\.count), [13, 13, 13, 13])
        XCTAssertEqual(Set(deal.hands.flatMap { $0 }), Set(PlayingCard.standardDeck))
        XCTAssertTrue(deal.stock.isEmpty)
        XCTAssertEqual(try roundTrip(deal), deal)
    }

    func testSeededFixtureAndRoundRobinDealAreReproducible() throws {
        let deck = CardDeck(Array(0..<12))
        let fixture = deck.shuffled(seed: 2026)
        XCTAssertEqual(fixture.cards, [8, 9, 4, 6, 3, 11, 2, 5, 10, 7, 1, 0])
        XCTAssertEqual(deck.shuffled(seed: 2026), fixture)
        XCTAssertNotEqual(deck.shuffled(seed: 2027), fixture)
        let deal = try fixture.deal(players: 3, cardsEach: 3)
        XCTAssertEqual(deal.hands, [[8, 6, 2], [9, 3, 5], [4, 11, 10]])
        XCTAssertEqual(deal.stock, [7, 1, 0])
    }

    func testCustomDeckWithTwoCopiesOfTheSameFace() throws {
        enum Face: String, Codable, Sendable { case sun, moon }
        let deck = CardDeck(faces: [Face.sun, .moon, .sun, .moon])
        let cards = deck.cards
        var deal = try deck.deal(players: 2, cardsEach: 2)
        var hand = CardHand(deal.hands[0])
        hand.toggle(cards[2])
        try deal.play(hand.selected, from: 0)
        XCTAssertEqual(deal.hands[0], [cards[0]])
        XCTAssertEqual(deal.piles.first?.cards, [cards[2]])
        XCTAssertEqual(try roundTrip(deal), deal)
    }

    func testCustomIdentityKeepsAuthoritativeFace() throws {
        struct Token: Codable, Hashable {
            let id: Int
            let value: String
            static func == (a: Self, b: Self) -> Bool { a.id == b.id }
            func hash(into hasher: inout Hasher) { hasher.combine(id) }
        }
        let actual = Token(id: 7, value: "blue")
        let changed = Token(id: 7, value: "red")
        var deal = try CardDeal(hands: [[actual]])
        var hand = CardHand([changed])
        hand.toggle(changed)
        hand.update(deal.view(for: 0).hand)
        XCTAssertEqual(hand.selected.first?.value, actual.value)
        try deal.play([changed], from: 0)
        XCTAssertEqual(deal.piles.first?.cards.first?.value, actual.value)
    }

    func testBadDealSizesAndDuplicateCardsCannotBeRestored() {
        let deck = CardDeck([1, 2, 3, 4])
        for (players, each) in [(0, 1), (-1, 1), (2, 0), (1, -1), (3, 2), (Int.max, Int.max)] {
            XCTAssertThrowsError(try deck.deal(players: players, cardsEach: each))
        }
        XCTAssertThrowsError(try CardDeck([1, 2, 2]).deal(players: 2, cardsEach: 1))
        let duplicate = Data(#"{"hands":[[1],[2]],"stock":[3],"piles":[{"seat":1,"cards":[3]}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(CardDeal<Int>.self, from: duplicate))
        XCTAssertThrowsError(try CardDeal(hands: [[1]], piles: [CardPile(seat: 1, cards: [2])]))
        XCTAssertThrowsError(try CardDeal(hands: [[1]], piles: [CardPile(seat: 0, cards: [])]))
    }

    func testPublicPlaysAndPrivateDrawsAreAtomic() throws {
        var deal = try CardDeck(Array(1...10)).deal(players: 2, cardsEach: 3)
        let before = deal
        for invalid in [[], [1, 1], [1, 2], [7]] {
            XCTAssertThrowsError(try deal.play(invalid, from: 0))
        }
        XCTAssertThrowsError(try deal.play([1], from: -1))
        XCTAssertThrowsError(try deal.draw(1, for: 2))
        for count in [-1, 0, 5] { XCTAssertThrowsError(try deal.draw(count, for: 1)) }
        XCTAssertEqual(deal, before)
        try deal.play([5, 1], from: 0)
        try deal.draw(2, for: 1)
        XCTAssertEqual(deal.view(for: 0).hand, [3])
        XCTAssertEqual(deal.view(for: 1).hand, [2, 4, 6, 7, 8])
        XCTAssertEqual(deal.view(for: nil).counts, [1, 5])
        XCTAssertEqual(deal.view(for: nil).stockCount, 2)
        XCTAssertEqual(deal.view(for: nil).piles, [CardPile(seat: 0, cards: [5, 1])])
    }

    func testWireSnapshotsNeverIncludeOtherHandsOrStock() throws {
        var deal = try CardDeal(hands: [["north-secret", "north-play"], ["south-secret"]], stock: ["stock-secret"])
        try deal.play(["north-play"], from: 0)
        for seat: Int? in [0, 1, -1, 2, nil] {
            let view = deal.view(for: seat)
            let wire = String(decoding: try JSONEncoder().encode(view), as: UTF8.self)
            XCTAssertEqual(wire.contains("north-secret"), seat == 0)
            XCTAssertEqual(wire.contains("south-secret"), seat == 1)
            XCTAssertFalse(wire.contains("stock-secret"))
            XCTAssertTrue(wire.contains("north-play"))
            XCTAssertEqual(try roundTrip(view), view)
            if seat != 0 && seat != 1 {
                XCTAssertNil(view.seat)
                XCTAssertTrue(view.hand.isEmpty)
            }
        }
    }

    func testLocalSelectionAndOrderSurviveAReconnectWithoutAffectingPeers() throws {
        var deal = try CardDeck(Array(1...12)).deal(players: 2, cardsEach: 4)
        let host = deal
        let peer = deal.view(for: 1)
        var hand = CardHand(deal.view(for: 0).hand)
        hand.toggle(3)
        hand.toggle(7)
        hand.toggle(4)
        XCTAssertTrue(hand.move(from: 3, to: 0))
        XCTAssertEqual(hand.selected, [7, 3])
        XCTAssertTrue(hand.move(from: 1, to: 3))
        XCTAssertFalse(hand.move(from: -1, to: 0))
        XCTAssertFalse(hand.move(from: 0, to: 4))
        XCTAssertFalse(hand.update([1, 1]))
        XCTAssertEqual(hand.cards, [7, 3, 5, 1])
        XCTAssertEqual(host, deal)
        XCTAssertEqual(peer, deal.view(for: 1))
        try deal.play([7], from: 0)
        try deal.draw(1, for: 0)
        let restored = try roundTrip(deal)
        let view = try roundTrip(restored.view(for: 0))
        XCTAssertTrue(hand.update(view.hand))
        XCTAssertEqual(hand.cards, [3, 5, 1, 9])
        XCTAssertEqual(hand.selected, [3])
        hand.sort(by: <)
        XCTAssertEqual(hand.cards, [1, 3, 5, 9])
        XCTAssertTrue(hand.isSelected(3))
        hand.toggle(3)
        XCTAssertTrue(hand.selected.isEmpty)
        hand.toggle(5)
        hand.clearSelection()
        XCTAssertTrue(hand.selected.isEmpty)
        XCTAssertEqual(restored.view(for: 1).hand, peer.hand)
    }

    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }
}
