import BoardKit

/// Host state. Keep this value on the host. Send each player only view(for:).
public struct JunqiGame: Equatable, Codable, Sendable {
    public static let movesPerSeat = 120
    private var state: JunqiView
    private let deck: [JunqiPiece]
    private var actions: [JunqiMove] = []

    public var variant: JunqiVariant { state.variant }
    public var seatCount: Int { variant.seatCount }
    public var startingSeat: Int { state.startingSeat }
    public var turn: Int? { state.turn }
    public var deploying: Bool { state.deploying }
    public var moveCount: Int { state.moveCount }
    public var result: JunqiResult? { state.result }

    public init(variant: JunqiVariant = .flip, startingSeat: Int = 0) {
        self.init(variant: variant, startingSeat: startingSeat,
                  deck: variant == .flip ? Self.flipArmy.shuffled() : [])
    }

    static let flipArmy: [JunqiPiece] = [0, 1].flatMap { owner in
        JunqiRank.armySet.map { JunqiPiece(owner: owner, rank: $0) }
    }

    init(variant: JunqiVariant, startingSeat: Int, deck: [JunqiPiece]) {
        let seat = (0..<variant.seatCount).contains(startingSeat) ? startingSeat : 0
        state = JunqiView(variant: variant, startingSeat: seat)
        self.deck = deck
    }

    public func view(for seat: Int?) -> JunqiView {
        state.projected(for: seat)
    }

    public func nextRound() -> Self {
        Self(variant: variant, startingSeat: (startingSeat + 1) % seatCount)
    }

    @discardableResult
    public mutating func play(_ move: JunqiMove, by seat: Int) -> Bool {
        guard turn == seat else { return false }
        switch move {
        case .deploy(let ranks):
            guard deploying, state.board.valid(ranks, for: seat) else { return false }
            state.deploy(ranks, for: seat)
        case .resign:
            state.append(JunqiStep(event: .resigned(seat)))
            state.result = .win((seat + 1) % seatCount)
        case .flip(let point):
            guard variant == .flip,
                  let index = (state.board.home(for: 0) + state.board.home(for: 1)).firstIndex(of: point),
                  deck.indices.contains(index), let piece = state.pieces[point], piece.owner == nil else { return false }
            state.append(JunqiStep(event: .flipped(point), flipped: deck[index]))
        case .move(let from, let to):
            guard !deploying, state.board.targets(from: from, for: seat, pieces: state.pieces).contains(to),
                  let attacker = state.pieces[from]?.rank else { return false }
            let defender = state.pieces[to]
            let battle = defender?.rank.map { JunqiBattle.resolve(attacker, against: $0) }
            var step = JunqiStep(event: .moved(from: from, to: to, battle: battle))
            if variant != .flip {
                if attacker == .commander && (battle == .defenderWins || battle == .bothRemoved) {
                    revealFlag(of: seat, in: &step)
                }
                if let defender, defender.rank == .commander, let owner = defender.owner,
                   battle == .attackerWins || battle == .bothRemoved {
                    revealFlag(of: owner, in: &step)
                }
            }
            state.append(step)
            if battle == .flagCaptured { state.result = .win(seat) }
        }
        actions.append(move)
        if !deploying, let next = turn {
            if !state.canPlay(next) {
                state.result = .win((next + 1) % seatCount)
            } else if moveCount >= seatCount * Self.movesPerSeat {
                state.result = .draw
            }
        }
        return true
    }

    private func revealFlag(of owner: Int, in step: inout JunqiStep) {
        if let flag = state.pieces.firstIndex(of: JunqiPiece(owner: owner, rank: .flag)) {
            step.flags.append(flag)
        }
    }

    public func computerMove(difficulty: BoardDifficulty = .medium) -> JunqiMove? {
        guard let turn else { return nil }
        return view(for: turn).computerMove(difficulty: difficulty)
    }

    private enum CodingKeys: CodingKey { case variant, startingSeat, deck, actions }

    public func encode(to encoder: Encoder) throws {
        var data = encoder.container(keyedBy: CodingKeys.self)
        try data.encode(variant, forKey: .variant)
        try data.encode(startingSeat, forKey: .startingSeat)
        try data.encode(deck, forKey: .deck)
        try data.encode(actions, forKey: .actions)
    }

    /// Revalidate the shuffled army, deployment constraints and turn log on host recovery.
    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        let variant = try data.decode(JunqiVariant.self, forKey: .variant)
        let seat = try data.decode(Int.self, forKey: .startingSeat)
        guard (0..<variant.seatCount).contains(seat) else {
            throw DecodingError.dataCorruptedError(forKey: .startingSeat, in: data, debugDescription: "Invalid opener")
        }
        let deck = try data.decode([JunqiPiece].self, forKey: .deck)
        let expected = variant == .flip ? Self.flipArmy : []
        guard deck.count == expected.count,
              Dictionary(grouping: deck, by: { $0 }).mapValues(\.count) ==
              Dictionary(grouping: expected, by: { $0 }).mapValues(\.count) else {
            throw DecodingError.dataCorruptedError(forKey: .deck, in: data, debugDescription: "Invalid armies")
        }
        self.init(variant: variant, startingSeat: seat, deck: deck)
        var actions = try data.nestedUnkeyedContainer(forKey: .actions)
        while !actions.isAtEnd {
            let action = try actions.decode(JunqiMove.self)
            guard let turn, play(action, by: turn) else {
                throw DecodingError.dataCorruptedError(in: actions, debugDescription: "Invalid move")
            }
        }
    }
}
