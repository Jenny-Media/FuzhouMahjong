/// Each step is public information. Ranks of casualties never enter the replay stream.
struct JunqiStep: Equatable, Codable, Sendable {
    let event: JunqiEvent
    var flipped: JunqiPiece?
    var flags: [Int] = []
}

public struct JunqiView: Equatable, Codable, Sendable {
    public let variant: JunqiVariant
    public let startingSeat: Int
    public private(set) var viewer: Int?
    public private(set) var pieces: [JunqiPiece?]
    public internal(set) var result: JunqiResult?
    private var deployments = 0
    private var opening: [JunqiPiece?]
    private var history: [JunqiStep] = []

    public var board: JunqiBoard { JunqiBoard(variant: variant) }
    public var seatCount: Int { variant.seatCount }
    public var moveCount: Int { history.count }
    public var lastMove: JunqiEvent? {
        history.last?.event ?? (deployments > 0 ? .deployed : nil)
    }
    public var deploying: Bool { result == nil && !ready }
    public var turn: Int? {
        result == nil ? (startingSeat + deployments + moveCount) % seatCount : nil
    }

    private var ready: Bool { variant == .flip || deployments == seatCount }

    init(variant: JunqiVariant, startingSeat: Int) {
        self.variant = variant
        self.startingSeat = startingSeat
        let geometry = JunqiBoard(variant: variant)
        var position = Array<JunqiPiece?>(repeating: nil, count: geometry.rows * geometry.columns)
        if variant == .flip {
            for seat in 0..<variant.seatCount {
                for point in geometry.home(for: seat) {
                    position[point] = JunqiPiece(owner: nil, rank: nil)
                }
            }
        }
        opening = position
        pieces = position
    }

    mutating func deploy(_ ranks: [JunqiRank], for seat: Int) {
        for (point, rank) in zip(board.home(for: seat), ranks) {
            pieces[point] = JunqiPiece(owner: seat, rank: rank)
        }
        opening = pieces
        deployments += 1
    }

    private func seesRanks(of owner: Int) -> Bool {
        if ready && variant == .open { return true }
        guard let viewer else { return false }
        return owner == viewer || (ready && variant == .teamOpen && owner % 2 == viewer % 2)
    }

    /// Mask both the replay's opening and today's board independently. Public events
    /// reveal only what became visible on the turn in question.
    func projected(for seat: Int?) -> Self {
        var copy = self
        copy.viewer = seat.flatMap { (0..<seatCount).contains($0) ? $0 : nil }
        guard variant != .flip, !(ready && variant == .open) else { return copy }
        func mask(_ piece: JunqiPiece?) -> JunqiPiece? {
            guard let owner = piece?.owner else { return nil }
            if copy.seesRanks(of: owner) { return piece }
            return JunqiPiece(owner: owner, rank: nil)
        }
        copy.opening = opening.map(mask)
        copy.pieces = pieces.map(mask)
        for step in history {
            for flag in step.flags where pieces[flag]?.rank == .flag {
                copy.pieces[flag] = pieces[flag]
            }
        }
        return copy
    }

    public func targets(from start: Int) -> [Int] {
        guard let viewer, viewer == turn, !deploying else { return [] }
        return board.targets(from: start, for: viewer, pieces: pieces)
    }

    public func canFlip(_ point: Int) -> Bool {
        guard variant == .flip, let viewer, viewer == turn,
              pieces.indices.contains(point), let piece = pieces[point] else { return false }
        return piece.owner == nil
    }

    func canPlay(_ seat: Int) -> Bool {
        if variant == .flip && pieces.contains(where: { $0 != nil && $0?.owner == nil }) { return true }
        let geometry = board
        return geometry.points.contains { point in
            pieces[point]?.owner == seat && !geometry.targets(from: point, for: seat, pieces: pieces).isEmpty
        }
    }

    mutating func append(_ step: JunqiStep) {
        history.append(step)
        switch step.event {
        case .flipped(let point):
            pieces[point] = step.flipped
        case .moved(let from, let to, let battle):
            switch battle {
            case nil, .attackerWins, .flagCaptured: pieces[to] = pieces[from]
            case .bothRemoved: pieces[to] = nil
            case .defenderWins: break
            }
            pieces[from] = nil
            for point in step.flags {
                pieces[point] = JunqiPiece(owner: pieces[point]?.owner, rank: .flag)
            }
        case .deployed, .resigned: break
        }
    }

    /// Move zero is the opening position. A replay never carries later turns or revelations.
    public func replay(at count: Int) -> JunqiView? {
        guard !deploying, (0...moveCount).contains(count) else { return nil }
        if count == moveCount { return self }
        var copy = self
        copy.pieces = opening
        copy.history = []
        copy.result = nil
        for step in history.prefix(count) {
            copy.append(step)
        }
        return copy
    }
}

extension JunqiView {
    // Transmit only the redacted opening and public events. Rebuild today's pieces
    // and reject malformed coordinates before any replay or display can use them.
    private enum CodingKeys: CodingKey { case variant, startingSeat, viewer, deployments, opening, history, result }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        self.init(variant: try data.decode(JunqiVariant.self, forKey: .variant),
                  startingSeat: try data.decode(Int.self, forKey: .startingSeat))
        viewer = try data.decodeIfPresent(Int.self, forKey: .viewer)
        deployments = try data.decode(Int.self, forKey: .deployments)
        let position = try data.decode([JunqiPiece?].self, forKey: .opening)
        guard (0..<seatCount).contains(startingSeat),
              viewer.map({ (0..<seatCount).contains($0) }) ?? true,
              validOpening(position) else {
            throw DecodingError.dataCorruptedError(forKey: .opening, in: data, debugDescription: "Invalid view")
        }
        pieces = position
        opening = position
        var steps = try data.nestedUnkeyedContainer(forKey: .history)
        while !steps.isAtEnd {
            let step = try steps.decode(JunqiStep.self)
            guard moveCount < JunqiGame.movesPerSeat * seatCount, accepts(step) else {
                throw DecodingError.dataCorruptedError(in: steps, debugDescription: "Invalid replay event")
            }
            append(step)
        }
        result = try data.decodeIfPresent(JunqiResult.self, forKey: .result)
        if case .win(let seat) = result, !(0..<seatCount).contains(seat) {
            throw DecodingError.dataCorruptedError(forKey: .result, in: data, debugDescription: "Invalid winner")
        }
    }

    private func validOpening(_ position: [JunqiPiece?]) -> Bool {
        guard position.count == pieces.count else { return false }
        if variant == .flip { return deployments == 0 && position == pieces }
        guard (0...seatCount).contains(deployments),
              position.compactMap({ $0 }).count == 25 * deployments else { return false }
        for offset in 0..<deployments {
            let owner = (startingSeat + offset) % seatCount
            let home = board.home(for: owner)
            guard home.allSatisfy({ position[$0]?.owner == owner }) else { return false }
            let ranks = home.compactMap { position[$0]?.rank }
            guard seesRanks(of: owner) ? board.valid(ranks, for: owner) : ranks.isEmpty else { return false }
        }
        return true
    }

    /// Guests can check event shape and public occupancy. Combat itself is host-only.
    private func accepts(_ step: JunqiStep) -> Bool {
        switch step.event {
        case .deployed: return false
        case .resigned(let seat): return seat == turn && step.flags.isEmpty && step.flipped == nil
        case .flipped(let point):
            guard variant == .flip, pieces.indices.contains(point), let piece = pieces[point],
                  let owner = step.flipped?.owner, step.flipped?.rank != nil else { return false }
            return piece.owner == nil && (0..<seatCount).contains(owner) && step.flags.isEmpty
        case .moved(let from, let to, let battle):
            guard ready, step.flipped == nil, pieces.indices.contains(from), pieces[from]?.owner == turn,
                  board.points.contains(to), (pieces[to] != nil) == (battle != nil) else { return false }
            if let defender = pieces[to] {
                guard let owner = defender.owner, let turn, owner % 2 != turn % 2 else { return false }
            }
            return step.flags.isEmpty || (variant != .flip && battle != nil && step.flags.count <= 2
                && step.flags.allSatisfy { board.headquarters.contains($0) && pieces[$0] != nil })
        }
    }
}
