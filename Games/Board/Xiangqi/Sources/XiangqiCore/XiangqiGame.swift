public enum XiangqiOutcome: Codable, Sendable, Equatable {
    case playing
    case won(XiangqiSide)
    case draw
    /// The side that resigned.
    case resigned(XiangqiSide)
}

public enum XiangqiFinish: String, Codable, Sendable {
    case checkmate, stalemate, repeatedCheck, repeatedChase
    case repetition, noCapture, agreedDraw, resignation
}

public struct XiangqiGame: Codable, Sendable, Equatable {
    public private(set) var redSeat = 0
    public private(set) var moves: [XiangqiMove] = []
    public private(set) var outcome: XiangqiOutcome = .playing
    public private(set) var finish: XiangqiFinish?

    // positions[n] is the board after n moves, including the opening at index zero.
    private var positions: [XiangqiPosition]
    var current: XiangqiPosition { positions[moves.count] }

    public init() {
        self.init(start: XiangqiPosition())
    }

    init(start: XiangqiPosition) {
        positions = [start]
        detectEnd()
    }

    public var turn: XiangqiSide? { outcome == .playing ? current.side : nil }
    public var inCheck: Bool { current.inCheck }
    public var checkedSide: XiangqiSide? { inCheck ? current.side : nil }
    public var lastMove: XiangqiMove? { moves.last }
    public var winner: XiangqiSide? {
        switch outcome {
        case .playing, .draw: nil
        case .won(let side): side
        case .resigned(let side): side.opponent
        }
    }

    public func piece(at point: XiangqiPoint) -> XiangqiPiece? {
        current.piece(at: point)
    }

    public func legalMoves(from point: XiangqiPoint) -> [XiangqiMove] {
        outcome == .playing ? current.legalMoves(from: point) : []
    }

    public var legalMoves: [XiangqiMove] { outcome == .playing ? current.legalMoves : [] }

    @discardableResult
    public mutating func play(_ move: XiangqiMove, by side: XiangqiSide) -> Bool {
        guard turn == side, let next = current.after(move) else { return false }
        moves.append(move)
        positions.append(next)
        detectEnd()
        return true
    }

    private mutating func detectEnd() {
        if !current.hasLegalMove {
            outcome = .won(current.side.opponent)
            finish = current.inCheck ? .checkmate : .stalemate
            return
        }

        // Captures irreversibly change the material, so no earlier position can recur.
        var repeats = 0
        for index in moves.indices.reversed() {
            if positions[index].piece(at: moves[index].to) != nil { break }
            if positions[index] == current {
                repeats += 1
                if repeats == 2 {
                    resolveRepetition(since: index)
                    return
                }
            }
            if moves.count - index == 120 {
                outcome = .draw
                finish = .noCapture
                return
            }
        }
    }

    private mutating func resolveRepetition(since start: Int) {
        let interval = start..<moves.count
        let checkers = [XiangqiSide.red, .black].filter { side in
            interval.allSatisfy { positions[$0].side != side || positions[$0 + 1].inCheck }
        }
        if checkers.count == 1 {
            outcome = .won(checkers[0].opponent)
            finish = .repeatedCheck
            return
        }
        if checkers.isEmpty {
            let chasers = [XiangqiSide.red, .black].filter { chasesContinuously($0, in: interval) }
            if chasers.count == 1 {
                outcome = .won(chasers[0].opponent)
                finish = .repeatedChase
                return
            }
        }
        outcome = .draw
        finish = .repetition
    }

    private func chasesContinuously(_ side: XiangqiSide, in interval: Range<Int>) -> Bool {
        // No captures are possible inside a repeated position. Follow each unit by
        // its original square, even if identical units switch places.
        var identity = Array(0..<90)
        var common = Set(identity)
        for index in interval {
            let move = moves[index]
            guard let source = move.from.index, let target = move.to.index else { return false }
            identity.swapAt(source, target)
            if positions[index].side == side {
                let chased = positions[index + 1].chasedIndices(from: move.to)
                common.formIntersection(chased.map { identity[$0] })
                if common.isEmpty { return false }
            }
        }
        return !common.isEmpty
    }

    @discardableResult
    public mutating func resign(_ side: XiangqiSide) -> Bool {
        guard outcome == .playing else { return false }
        outcome = .resigned(side)
        finish = .resignation
        return true
    }

    @discardableResult
    public mutating func agreeDraw() -> Bool {
        guard outcome == .playing else { return false }
        outcome = .draw
        finish = .agreedDraw
        return true
    }

    /// Reverse one action. A resignation or agreed draw is a separate action.
    @discardableResult
    public mutating func undo() -> Bool {
        if finish != .resignation && finish != .agreedDraw {
            guard moves.popLast() != nil else { return false }
            positions.removeLast()
        }
        outcome = .playing
        finish = nil
        return true
    }

    /// The opening is ply zero. Reaching the end also includes any off-board result.
    public func replay(through ply: Int) -> Self {
        let count = min(moves.count, max(0, ply))
        guard count < moves.count else { return self }
        var copy = self
        copy.moves.removeLast(moves.count - count)
        copy.positions.removeLast(moves.count - count)
        copy.outcome = .playing
        copy.finish = nil
        return copy
    }

    @discardableResult
    public mutating func rematch() -> Bool {
        guard outcome != .playing else { return false }
        let nextRedSeat = 1 - redSeat
        self = Self()
        redSeat = nextRedSeat
        return true
    }
}

extension XiangqiGame {
    private enum CodingKeys: CodingKey {
        case redSeat, moves, resignedBy, agreedDraw
    }

    public func encode(to encoder: Encoder) throws {
        var data = encoder.container(keyedBy: CodingKeys.self)
        try data.encode(redSeat, forKey: .redSeat)
        try data.encode(moves, forKey: .moves)
        if case .resigned(let side) = outcome { try data.encode(side, forKey: .resignedBy) }
        if finish == .agreedDraw { try data.encode(true, forKey: .agreedDraw) }
    }

    /// Derive every board, turn and forced result by validating the ordered moves.
    public init(from decoder: Decoder) throws {
        self.init()
        let data = try decoder.container(keyedBy: CodingKeys.self)
        redSeat = try data.decode(Int.self, forKey: .redSeat)
        guard redSeat == 0 || redSeat == 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .redSeat, in: data, debugDescription: "Invalid seat for red"
            )
        }
        var history = try data.nestedUnkeyedContainer(forKey: .moves)
        while !history.isAtEnd {
            let move = try history.decode(XiangqiMove.self)
            guard let side = turn, play(move, by: side) else {
                throw DecodingError.dataCorruptedError(in: history, debugDescription: "Illegal Xiangqi move")
            }
        }
        if let side = try data.decodeIfPresent(XiangqiSide.self, forKey: .resignedBy), !resign(side) {
            throw DecodingError.dataCorruptedError(
                forKey: .resignedBy, in: data, debugDescription: "Resignation after the game ended"
            )
        }
        if try data.decodeIfPresent(Bool.self, forKey: .agreedDraw) == true, !agreeDraw() {
            throw DecodingError.dataCorruptedError(
                forKey: .agreedDraw, in: data, debugDescription: "Draw after the game ended"
            )
        }
    }
}
