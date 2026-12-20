import BoardKit

public enum StarOutcome: Equatable, Sendable, Codable {
    case playing
    case won(Int)
    case resigned(Int)
    case draw
}

public struct StarGame: Equatable, Sendable, Codable {
    public static let supportedSeatCounts = [2, 3, 4, 6]
    public static let turnsPerSeat = 120
    private let homes: [Int]
    public var seatCount: Int { homes.count }
    public private(set) var startingSeat = 0
    public private(set) var moves: [StarMove] = []
    public private(set) var outcome: StarOutcome = .playing
    private var agreedDraw = false
    private var current = 0
    private(set) var position: StarPosition

    public init() {
        self.init(homes: [0, 3])
    }

    public init?(seatCount: Int) {
        switch seatCount {
        case 2: self.init()
        case 3: self.init(homes: [0, 2, 4])
        case 4: self.init(homes: [0, 1, 3, 4])
        case 6: self.init(homes: [0, 1, 2, 3, 4, 5])
        default: return nil
        }
    }

    private init(homes: [Int]) {
        self.homes = homes
        position = StarPosition(homes: homes)
    }

    public var turn: Int? { outcome == .playing ? current : nil }
    public var lastMove: StarMove? { moves.last }
    public var winner: Int? {
        switch outcome {
        case .won(let seat): seat
        case .resigned(let seat) where seatCount == 2: 1 - seat
        default: nil
        }
    }

    /// Camp 0 is at the bottom, numbered clockwise. The central hexagon has no camp.
    public static func camp(at point: StarPoint) -> Int? {
        if point.r > 4 { return 0 }
        if point.q < -4 { return 1 }
        if point.q + point.r < -4 { return 2 }
        if point.r < -4 { return 3 }
        if point.q > 4 { return 4 }
        if point.q + point.r > 4 { return 5 }
        return nil
    }

    /// Supply the game seat, in 0..<seatCount. Negate this value for StarBoard.clockwiseSteps.
    public func homeCamp(for seat: Int) -> Int { homes[seat] }
    public func targetCamp(for seat: Int) -> Int { (homeCamp(for: seat) + 3) % 6 }
    public func piece(at point: StarPoint) -> Int? { position.marbles[point] }

    public func legalDestinations(after path: [StarPoint]) -> [StarPoint] {
        guard let turn else { return [] }
        return position.destinations(after: path, for: turn)
    }

    public func isLegal(_ move: StarMove) -> Bool {
        guard let turn else { return false }
        return position.isLegal(move, for: turn)
    }

    /// Validate the entire route before changing the board, history or turn.
    @discardableResult
    public mutating func play(_ move: StarMove, by seat: Int) -> Bool {
        guard turn == seat, position.play(move, by: seat) else { return false }
        moves.append(move)
        if position.occupies(targetCamp(for: seat), seat: seat) {
            outcome = .won(seat)
        } else if moves.count >= Self.turnsPerSeat * seatCount {
            outcome = .draw
        } else {
            for offset in 1...seatCount {
                let player = (seat + offset) % seatCount
                if position.canMove(player) {
                    current = player
                    return true
                }
            }
            outcome = .draw
        }
        return true
    }

    @discardableResult
    public mutating func resign(_ seat: Int) -> Bool {
        guard homes.indices.contains(seat), outcome == .playing else { return false }
        outcome = .resigned(seat)
        return true
    }

    @discardableResult
    public mutating func agreeDraw() -> Bool {
        guard outcome == .playing else { return false }
        agreedDraw = true
        outcome = .draw
        return true
    }

    /// Resignation and agreement are separate actions. Every jump in a route
    /// is undone together and the original mover regains the turn.
    @discardableResult
    public mutating func undo() -> Bool {
        if case .resigned = outcome {
            outcome = .playing
            return true
        }
        if agreedDraw {
            agreedDraw = false
            outcome = .playing
            return true
        }
        guard let move = moves.last, let seat = position.reverse(move) else { return false }
        moves.removeLast()
        current = seat
        outcome = .playing
        return true
    }

    /// The opening is move zero. At the last move include any off-board result.
    public func replay(through count: Int) -> Self {
        let end = max(0, count)
        var copy = self
        while copy.moves.count > end {
            guard copy.undo() else { break }
        }
        return copy
    }

    @discardableResult
    public mutating func rematch() -> Bool {
        guard outcome != .playing else { return false }
        let next = (startingSeat + 1) % seatCount
        self = Self(homes: homes)
        startingSeat = next
        current = next
        return true
    }
}

extension StarGame {
    private enum CodingKeys: CodingKey { case seatCount, startingSeat, moves, resignedBy, agreedDraw }

    public func encode(to encoder: Encoder) throws {
        var data = encoder.container(keyedBy: CodingKeys.self)
        try data.encode(seatCount, forKey: .seatCount)
        try data.encode(startingSeat, forKey: .startingSeat)
        try data.encode(moves, forKey: .moves)
        if case .resigned(let seat) = outcome { try data.encode(seat, forKey: .resignedBy) }
        if agreedDraw { try data.encode(true, forKey: .agreedDraw) }
    }

    /// Revalidate the moves instead of trusting a stored board or claimed result.
    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        guard let fresh = try Self(seatCount: data.decode(Int.self, forKey: .seatCount)) else {
            throw DecodingError.dataCorruptedError(forKey: .seatCount, in: data, debugDescription: "Unsupported seat count")
        }
        self = fresh
        startingSeat = try data.decode(Int.self, forKey: .startingSeat)
        guard homes.indices.contains(startingSeat) else {
            throw DecodingError.dataCorruptedError(forKey: .startingSeat, in: data, debugDescription: "Invalid opening seat")
        }
        current = startingSeat
        var history = try data.nestedUnkeyedContainer(forKey: .moves)
        while !history.isAtEnd {
            let move = try history.decode(StarMove.self)
            guard let turn, play(move, by: turn) else {
                throw DecodingError.dataCorruptedError(in: history, debugDescription: "Illegal route")
            }
        }
        if let seat = try data.decodeIfPresent(Int.self, forKey: .resignedBy), !resign(seat) {
            throw DecodingError.dataCorruptedError(forKey: .resignedBy, in: data, debugDescription: "Invalid resignation")
        }
        if try data.decodeIfPresent(Bool.self, forKey: .agreedDraw) == true, !agreeDraw() {
            throw DecodingError.dataCorruptedError(forKey: .agreedDraw, in: data, debugDescription: "Invalid agreed draw")
        }
    }
}
