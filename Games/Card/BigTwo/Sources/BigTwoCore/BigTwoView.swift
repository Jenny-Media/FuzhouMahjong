import CardKit

/// Self-contained snapshot for one player. Spectators have no hand and cannot act.
public struct BigTwoView: Sendable, Codable, Equatable {
    private let round: BigTwoRound
    public let viewer: Int?
    public let hand: [PlayingCard]

    public var counts: [Int] { round.counts }
    public var turn: Int? { round.turn }
    public var winner: Int? { round.winner }
    public var scores: [Int] { round.scores }
    public var scoreChanges: [Int] { round.scoreChanges }
    public var handNumber: Int { round.handNumber }
    public var moveCount: Int { round.moves.count }
    public var isOpening: Bool { moveCount == 0 }
    public var lead: BigTwoPlay? { round.lead }
    public var lastPlay: BigTwoPlay? { round.lastPlay }
    public var passes: Int { round.passes }
    public var lastPassedSeat: Int? {
        guard case .pass = round.moves.last, let turn else { return nil }
        return (turn + 3) % 4
    }
    public var canAct: Bool { viewer != nil && viewer == turn }
    public var canPass: Bool { canAct && lead != nil }

    public func canPlay(_ cards: [PlayingCard]) -> Bool {
        guard let viewer, canAct, let play = BigTwoPlay(cards, by: viewer) else { return false }
        return round.accepts(play) && Set(cards).isSubset(of: hand)
    }

    init(round: BigTwoRound, viewer: Int?, hand: [PlayingCard]) {
        self.round = round
        self.viewer = viewer
        self.hand = hand
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        round = try values.decode(BigTwoRound.self, forKey: .round)
        viewer = try values.decodeIfPresent(Int.self, forKey: .viewer)
        hand = try values.decode([PlayingCard].self, forKey: .hand)
        if let viewer {
            guard round.counts.indices.contains(viewer), hand.count == round.counts[viewer],
                  hand == BigTwoRules.sorted(hand), Set(hand).count == hand.count,
                  Set(hand).isDisjoint(with: round.piles.flatMap(\.cards)),
                  !round.moves.isEmpty || hand.contains(BigTwoRules.openingCard) == (viewer == round.first)
            else { throw CardError.invalidDeal }
        } else if !hand.isEmpty { throw CardError.invalidDeal }
    }

    /// Deterministic practice and hint policy. Only public information and this player's
    /// cards are available. Shed a long combination when leading and answer as cheaply
    /// as possible. There are at most 1,287 distinct five-card subsets in a full hand.
    public func computerMove() -> BigTwoMove? {
        guard let viewer, canAct else { return nil }
        let sizes = lead.map { [$0.cards.count] } ?? [5, 3, 2, 1]
        for size in sizes where size <= hand.count {
            var selection = [PlayingCard]()
            var best: BigTwoPlay?
            func visit(_ offset: Int) {
                let needed = size - selection.count
                if needed == 0 {
                    guard let play = BigTwoPlay(sorted: selection, seat: viewer), round.accepts(play) else { return }
                    if best?.beats(play) ?? true { best = play }
                    return
                }
                for index in offset...(hand.count - needed) {
                    selection.append(hand[index])
                    visit(index + 1)
                    selection.removeLast()
                }
            }
            visit(0)
            if let best { return .play(best.cards) }
        }
        return canPass ? .pass : nil
    }
}
