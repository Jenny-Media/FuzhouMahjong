public enum GomokuStone: String, Codable, Sendable, Hashable {
    case black, white

    public var opponent: Self { self == .black ? .white : .black }
}

/// A zero-based board intersection. The game validates coordinates before use.
public struct GomokuPoint: Codable, Sendable, Hashable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    var index: Int? {
        let bounds = 0..<GomokuGame.size
        guard bounds.contains(row), bounds.contains(column) else { return nil }
        return row * GomokuGame.size + column
    }

    func offset(_ axis: (row: Int, column: Int), by distance: Int) -> Self {
        Self(row: row + axis.row * distance, column: column + axis.column * distance)
    }
}

public enum GomokuOutcome: Codable, Sendable, Equatable {
    case playing
    case won(GomokuStone)
    case draw
    /// The stone belonging to the player who resigned.
    case resigned(GomokuStone)
}

/// Freestyle Gomoku. Black opens and an unbroken line of five or more wins.
public struct GomokuGame: Codable, Sendable, Equatable {
    public static let size = 15
    static let axes: [(row: Int, column: Int)] = [(0, 1), (1, 0), (1, 1), (1, -1)]

    /// Seats are numbered 0 and 1. They swap colors for each rematch.
    public private(set) var blackSeat = 0
    public private(set) var moves: [GomokuPoint] = []
    public private(set) var outcome: GomokuOutcome = .playing
    public private(set) var winningLine: [GomokuPoint] = []
    private var board = [GomokuStone?](repeating: nil, count: Self.size * Self.size)

    public init() {}

    public var lastMove: GomokuPoint? { moves.last }

    public var turn: GomokuStone? {
        guard outcome == .playing else { return nil }
        return moves.count.isMultiple(of: 2) ? .black : .white
    }

    public var winner: GomokuStone? {
        switch outcome {
        case .playing, .draw: nil
        case .won(let stone): stone
        case .resigned(let stone): stone.opponent
        }
    }

    public func stone(at point: GomokuPoint) -> GomokuStone? {
        guard let index = point.index else { return nil }
        return board[index]
    }

    public func canPlace(at point: GomokuPoint) -> Bool {
        guard let index = point.index else { return false }
        return outcome == .playing && board[index] == nil
    }

    @discardableResult
    public mutating func place(_ point: GomokuPoint, by stone: GomokuStone) -> Bool {
        guard turn == stone, let index = point.index, board[index] == nil else { return false }
        board[index] = stone
        moves.append(point)
        winningLine = line(through: point, of: stone)
        if !winningLine.isEmpty {
            outcome = .won(stone)
        } else if moves.count == board.count {
            outcome = .draw
        }
        return true
    }

    private func line(through point: GomokuPoint, of color: GomokuStone) -> [GomokuPoint] {
        for axis in Self.axes {
            var first = 0
            var last = 0
            while stone(at: point.offset(axis, by: first - 1)) == color { first -= 1 }
            while stone(at: point.offset(axis, by: last + 1)) == color { last += 1 }
            if last - first + 1 >= 5 {
                return (first...last).map { point.offset(axis, by: $0) }
            }
        }
        return []
    }

    /// Either player may resign during a game, including on the opponent's turn.
    @discardableResult
    public mutating func resign(_ stone: GomokuStone) -> Bool {
        guard outcome == .playing else { return false }
        outcome = .resigned(stone)
        return true
    }

    /// Reverses one action. Undoing a resignation leaves all stones in place.
    @discardableResult
    public mutating func undo() -> Bool {
        if case .resigned = outcome {
            outcome = .playing
            return true
        }
        guard let point = moves.popLast(), let index = point.index else { return false }
        board[index] = nil
        outcome = .playing
        winningLine = []
        return true
    }

    @discardableResult
    public mutating func rematch() -> Bool {
        guard outcome != .playing else { return false }
        let nextBlackSeat = 1 - blackSeat
        self = Self()
        blackSeat = nextBlackSeat
        return true
    }
}

extension GomokuGame {
    private enum CodingKeys: CodingKey {
        case blackSeat, moves, resignedBy
    }

    public func encode(to encoder: Encoder) throws {
        var data = encoder.container(keyedBy: CodingKeys.self)
        try data.encode(blackSeat, forKey: .blackSeat)
        try data.encode(moves, forKey: .moves)
        if case .resigned(let stone) = outcome {
            try data.encode(stone, forKey: .resignedBy)
        }
    }

    /// Replay validates each action and derives the board, turn and result from history.
    public init(from decoder: Decoder) throws {
        self.init()
        let data = try decoder.container(keyedBy: CodingKeys.self)
        blackSeat = try data.decode(Int.self, forKey: .blackSeat)
        guard blackSeat == 0 || blackSeat == 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .blackSeat, in: data, debugDescription: "Invalid seat for black"
            )
        }
        var history = try data.nestedUnkeyedContainer(forKey: .moves)
        while !history.isAtEnd {
            let point = try history.decode(GomokuPoint.self)
            guard let stone = turn, place(point, by: stone) else {
                throw DecodingError.dataCorruptedError(
                    in: history, debugDescription: "Illegal Gomoku placement"
                )
            }
        }
        if let stone = try data.decodeIfPresent(GomokuStone.self, forKey: .resignedBy),
           !resign(stone) {
            throw DecodingError.dataCorruptedError(
                forKey: .resignedBy, in: data, debugDescription: "Resignation after the game ended"
            )
        }
    }
}
