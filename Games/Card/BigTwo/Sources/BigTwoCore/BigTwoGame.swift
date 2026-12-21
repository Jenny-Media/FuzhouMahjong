import CardKit

/// Contains all four hands. Persist it only on the host and send each player their own view.
public struct BigTwoGame: Sendable, Codable, Equatable {
    private var deal: CardDeal<PlayingCard>
    private var round: BigTwoRound

    public var turn: Int? { round.turn }
    public var winner: Int? { round.winner }
    public var scores: [Int] { round.scores }
    public var scoreChanges: [Int] { round.scoreChanges }
    public var handNumber: Int { round.handNumber }
    public var moveCount: Int { round.moves.count }

    public init() { self.init(seed: nil, handNumber: 1, scores: [0, 0, 0, 0]) }

    /// For reproducible tests. Use the unseeded initializer at a real table.
    public init(seed: UInt64) { self.init(seed: seed, handNumber: 1, scores: [0, 0, 0, 0]) }

    private init(seed: UInt64?, handNumber: Int, scores: [Int]) {
        let deck = CardDeck<PlayingCard>.standard
        let shuffled = seed.map { deck.shuffled(seed: $0) } ?? deck.shuffled()
        guard let deal = try? shuffled.deal(players: 4, cardsEach: 13),
              let first = deal.hands.firstIndex(where: { $0.contains(BigTwoRules.openingCard) }) else {
            preconditionFailure("A standard deck must give four players 13 cards including the three of diamonds")
        }
        self.deal = deal
        round = BigTwoRound(first: first, handNumber: handNumber, scores: scores)
    }

    public func view(for seat: Int?) -> BigTwoView {
        let player = deal.view(for: seat)
        return BigTwoView(round: round, viewer: player.seat, hand: BigTwoRules.sorted(player.hand))
    }

    public func computerMove() -> BigTwoMove? { view(for: turn).computerMove() }

    /// The caller resolves the acting seat from the authenticated room connection.
    @discardableResult
    public mutating func play(_ move: BigTwoMove, by seat: Int) -> Bool {
        guard seat == turn else { return false }
        var next = round
        guard next.apply(move) else { return false }
        if case .play = move, let play = next.lastPlay {
            do { try deal.play(play.cards, from: seat) }
            catch { return false }
        }
        round = next
        return true
    }

    public func nextRound(seed: UInt64? = nil) -> Self? {
        guard winner != nil, handNumber < BigTwoRound.maximumHandNumber else { return nil }
        return Self(seed: seed, handNumber: handNumber + 1, scores: scores)
    }

    /// Keep the current cards and trick. A replacement never inherits earlier hands.
    public mutating func startNewSeries() {
        guard winner == nil else { return }
        round.resetPreviousScores()
    }

    private enum CodingKeys: CodingKey { case round, hands }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(round, forKey: .round)
        try values.encode(deal.hands, forKey: .hands)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        round = try values.decode(BigTwoRound.self, forKey: .round)
        let hands = try values.decode([[PlayingCard]].self, forKey: .hands)
        guard hands.map(\.count) == round.counts,
              !round.moves.isEmpty || hands[round.first].contains(BigTwoRules.openingCard) else {
            throw CardError.invalidDeal
        }
        // The reconstructed piles and remaining hands must partition the 52 distinct cards.
        deal = try CardDeal(hands: hands, piles: round.piles)
    }
}

/// Only public plays, passes and hand sizes are stored here. The starting seat is public.
struct BigTwoRound: Sendable, Codable, Equatable {
    let first: Int
    private(set) var handNumber: Int
    private var prior: [Int]
    private(set) var moves = [BigTwoMove]()
    private(set) var turn: Int?
    private(set) var winner: Int?
    private(set) var counts = [13, 13, 13, 13]
    private(set) var passes = 0
    private(set) var lastPlay: BigTwoPlay?
    private(set) var lead: BigTwoPlay?
    var scoreChanges: [Int] { BigTwoRules.scoreChanges(counts: counts) }
    var scores: [Int] { zip(prior, scoreChanges).map(+) }

    mutating func resetPreviousScores() {
        handNumber = 1
        prior = [0, 0, 0, 0]
    }

    var piles: [CardPile<PlayingCard>] {
        moves.enumerated().compactMap { index, move in
            guard case .play(let cards) = move else { return nil }
            return CardPile(seat: (first + index) % 4, cards: cards)
        }
    }

    init(first: Int, handNumber: Int, scores: [Int]) {
        self.first = first
        self.turn = first
        self.handNumber = handNumber
        self.prior = scores
    }

    func accepts(_ play: BigTwoPlay) -> Bool {
        guard play.seat == turn, play.cards.count <= counts[play.seat] else { return false }
        if moves.isEmpty { return play.cards.contains(BigTwoRules.openingCard) }
        return lead.map { play.beats($0) } ?? true
    }

    mutating func apply(_ move: BigTwoMove) -> Bool {
        guard let seat = turn else { return false }
        switch move {
        case .pass:
            guard lead != nil else { return false }
            moves.append(.pass)
            passes += 1
            if passes == 3 {
                lead = nil
                passes = 0
            }
        case .play(let cards):
            guard let play = BigTwoPlay(cards, by: seat), accepts(play) else { return false }
            moves.append(.play(play.cards))
            lead = play
            lastPlay = play
            passes = 0
            counts[seat] -= play.cards.count
            if counts[seat] == 0 { winner = seat }
        }
        // A play followed by three passes returns the lead to the same seat.
        turn = winner == nil ? (seat + 1) % 4 : nil
        return true
    }

    // Scores are bounded even for a malformed save. A player can gain at most 117 points
    // per hand. Leave headroom for summing four scores while validating the previous total.
    static let maximumHandNumber = Int.max / (4 * 117)

    private enum CodingKeys: CodingKey { case version, first, handNumber, prior, moves }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(BigTwoRules.version, forKey: .version)
        try values.encode(first, forKey: .first)
        try values.encode(handNumber, forKey: .handNumber)
        try values.encode(prior, forKey: .prior)
        try values.encode(moves, forKey: .moves)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let first = try values.decode(Int.self, forKey: .first)
        let number = try values.decode(Int.self, forKey: .handNumber)
        let prior = try values.decode([Int].self, forKey: .prior)
        guard try values.decode(Int.self, forKey: .version) == BigTwoRules.version,
              (0..<4).contains(first), (1...Self.maximumHandNumber).contains(number),
              prior.count == 4, prior.allSatisfy({ (-39 * (number - 1)...117 * (number - 1)).contains($0) }),
              prior.reduce(0, +) == 0 else { throw CardError.invalidDeal }
        self.init(first: first, handNumber: number, scores: prior)
        let moves = try values.decode([BigTwoMove].self, forKey: .moves)
        guard moves.count <= 52 * 4 else { throw CardError.invalidPlay }
        var played = Set<PlayingCard>()
        for move in moves {
            guard apply(move) else { throw CardError.invalidPlay }
            if case .play(let cards) = move {
                guard played.isDisjoint(with: cards) else { throw CardError.duplicateCard }
                played.formUnion(cards)
            }
        }
    }
}
