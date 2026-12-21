public enum GoSize: Int, CaseIterable, Codable, Sendable {
    case nine = 9, thirteen = 13, nineteen = 19
    public var label: String { "\(rawValue)×\(rawValue)" }
}

public enum GoSide: UInt8, Codable, Sendable {
    case black, white
    public var opponent: Self { self == .black ? .white : .black }
}

public enum GoMove: Equatable, Codable, Sendable {
    case place(Int), pass, mark(Int), accept, resume
}

public struct GoScore: Equatable, Sendable {
    public static let komi = 7.5
    public let black: Int
    public let white: Double
    public let territory: [GoSide?]
    public var winner: GoSide { Double(black) > white ? .black : .white }
}

/// Intersections are indexed in row-major order. Only the starting seat,
/// size, confirmed actions and resignation travel over the wire.
public struct GoGame: Equatable, Codable, Sendable {
    public let size: GoSize
    public private(set) var blackSeat = 0
    public private(set) var moves: [GoMove] = []
    public private(set) var stones: [GoSide?]
    public private(set) var winner: GoSide?
    public private(set) var resigned: GoSide?
    public private(set) var dead = Set<Int>()
    public private(set) var acceptedBy: GoSide?
    public private(set) var lastCaptures = Set<Int>()
    private var next = GoSide.black
    private var resumeSide: GoSide?
    private var seen: Set<[GoSide?]>
    public var turn: GoSide? { winner == nil ? next : nil }
    public var scoring: Bool { resumeSide != nil && winner == nil }
    public var hasScore: Bool { resumeSide != nil && resigned == nil }
    public var passed: Bool { moves.last == .pass && !hasScore }
    public var canUndo: Bool {
        guard winner == nil, !scoring, let last = moves.last else { return false }
        switch last {
        case .place, .pass: return true
        default: return false
        }
    }

    public init() { self.init(size: .nine) }

    public init(size: GoSize) {
        self.size = size
        stones = Array(repeating: nil, count: size.rawValue * size.rawValue)
        seen = [stones]
    }

    func neighbors(_ p: Int) -> [Int] {
        let n = size.rawValue
        var points: [Int] = []
        if p >= n { points.append(p - n) }
        if p + n < stones.count { points.append(p + n) }
        if p % n > 0 { points.append(p - 1) }
        if p % n < n - 1 { points.append(p + 1) }
        return points
    }

    /// Flood fill for stones or an empty region. For stones, the empty
    /// boundary is the set of distinct liberties shared by the whole chain.
    func chain(_ p: Int, on board: [GoSide?]) -> (group: Set<Int>, boundary: Set<Int>) {
        var group: Set<Int> = [p], pending = [p], boundary = Set<Int>()
        while let cell = pending.popLast() {
            for adjacent in neighbors(cell) {
                if board[cell] != board[adjacent] { boundary.insert(adjacent) }
                else if group.insert(adjacent).inserted { pending.append(adjacent) }
            }
        }
        return (group, boundary)
    }

    func placement(_ p: Int, by side: GoSide) -> (board: [GoSide?], captured: Set<Int>)? {
        guard stones.indices.contains(p), stones[p] == nil else { return nil }
        var placed = stones
        placed[p] = side
        var captured = Set<Int>()
        for q in neighbors(p) where placed[q] == side.opponent {
            let enemy = chain(q, on: placed)
            if !enemy.boundary.contains(where: { placed[$0] == nil }) {
                captured.formUnion(enemy.group)
                for cell in enemy.group { placed[cell] = nil }
            }
        }
        // Test suicide after removing captures. Superko applies to placements only.
        guard !seen.contains(placed),
              !captured.isEmpty || chain(p, on: placed).boundary.contains(where: { placed[$0] == nil })
        else { return nil }
        return (placed, captured)
    }

    public func canPlace(_ index: Int) -> Bool {
        turn != nil && !scoring && placement(index, by: next) != nil
    }

    @discardableResult
    public mutating func play(_ move: GoMove, by side: GoSide) -> Bool {
        guard turn == side else { return false }
        var captures = Set<Int>()
        switch move {
        case .place(let point):
            guard !scoring, let result = placement(point, by: side) else { return false }
            stones = result.board
            seen.insert(stones)
            captures = result.captured
            next = side.opponent
        case .pass:
            guard !scoring else { return false }
            next = side.opponent
            if passed { resumeSide = next }
        case .mark(let point):
            guard scoring, stones.indices.contains(point), stones[point] != nil else { return false }
            dead.formSymmetricDifference(chain(point, on: stones).group)
            acceptedBy = nil
        case .accept:
            guard scoring else { return false }
            if acceptedBy == side.opponent { winner = score.winner }
            else { acceptedBy = side; next = side.opponent }
        case .resume:
            guard let resumeSide else { return false }
            next = resumeSide
            self.resumeSide = nil
            dead.removeAll()
            acceptedBy = nil
        }
        lastCaptures = captures
        moves.append(move)
        return true
    }

    /// A score approval belongs to the two people who reviewed it. Rewind
    /// just the unanswered acceptance so a restored room also asks again.
    public mutating func cancelScoreApproval() {
        guard scoring, let side = acceptedBy, moves.last == .accept else { return }
        moves.removeLast()
        acceptedBy = nil
        next = side
    }

    public var score: GoScore {
        var board = stones
        for p in dead { board[p] = nil }
        var territory = [GoSide?](repeating: nil, count: board.count)
        var visited = Set<Int>()
        for p in board.indices where board[p] == nil && !visited.contains(p) {
            let region = chain(p, on: board)
            visited.formUnion(region.group)
            let sides = Set(region.boundary.compactMap { board[$0] })
            if sides.count == 1 {
                for point in region.group { territory[point] = sides.first }
            }
        }
        var black = 0, white = 0
        for p in board.indices {
            switch board[p] ?? territory[p] {
            case .black: black += 1
            case .white: white += 1
            case nil: break
            }
        }
        return GoScore(black: black, white: Double(white) + GoScore.komi, territory: territory)
    }

    public mutating func resign(_ side: GoSide) -> Bool {
        guard winner == nil else { return false }
        resigned = side
        winner = side.opponent
        return true
    }

    public mutating func undo() -> Bool {
        guard canUndo else { return false }
        self = replay(through: moves.count - 1)
        return true
    }

    public func replay(through count: Int) -> Self {
        if count >= moves.count { return self }
        var copy = Self(size: size)
        copy.blackSeat = blackSeat
        for move in moves.prefix(max(0, count)) { copy.play(move, by: copy.next) }
        return copy
    }

    public mutating func rematch() -> Bool {
        guard winner != nil else { return false }
        let other = 1 - blackSeat
        self = Self(size: size)
        blackSeat = other
        return true
    }

    private enum CodingKeys: CodingKey { case size, blackSeat, moves, resigned }
    private enum Invalid: Error { case history }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        self.init(size: try data.decode(GoSize.self, forKey: .size))
        blackSeat = try data.decode(Int.self, forKey: .blackSeat)
        guard (0...1).contains(blackSeat) else { throw Invalid.history }
        var history = try data.nestedUnkeyedContainer(forKey: .moves)
        while !history.isAtEnd {
            guard play(try history.decode(GoMove.self), by: next) else { throw Invalid.history }
        }
        if let side = try data.decodeIfPresent(GoSide.self, forKey: .resigned), !resign(side) {
            throw Invalid.history
        }
    }
}
