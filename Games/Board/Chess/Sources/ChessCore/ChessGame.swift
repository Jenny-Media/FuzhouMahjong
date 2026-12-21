public enum ChessOutcome: Equatable, Codable, Sendable {
    case playing
    case won(ChessSide)
    case draw
    /// The side that resigned.
    case resigned(ChessSide)
}

public enum ChessFinish: String, Codable, Sendable {
    case checkmate, stalemate, repetition, fiftyMove, insufficientMaterial, agreedDraw, resignation
}

public struct ChessGame: Equatable, Codable, Sendable {
    public private(set) var whiteSeat = 0
    public private(set) var moves: [ChessMove] = []
    public private(set) var outcome: ChessOutcome = .playing
    public private(set) var finish: ChessFinish?

    // positions[n] is the board after n half-moves. Index zero contains the opening.
    private var positions: [ChessPosition]
    var current: ChessPosition { positions[moves.count] }

    public init() {
        positions = [ChessPosition()]
    }

    init(start: ChessPosition) {
        positions = [start]
        detectEnd()
    }

    public var turn: ChessSide? { outcome == .playing ? current.side : nil }
    public var inCheck: Bool { current.inCheck }
    public var checkedSide: ChessSide? { inCheck ? current.side : nil }
    public var lastMove: ChessMove? { moves.last }
    public var halfmoveClock: Int { current.halfmoveClock }
    public var fullmoveNumber: Int { moves.count / 2 + 1 }
    public var enPassantTarget: ChessPoint? { current.enPassant.map(ChessPoint.init(index:)) }
    public var winner: ChessSide? {
        switch outcome {
        case .won(let side): side
        case .resigned(let side): side.opponent
        case .playing, .draw: nil
        }
    }

    /// Rights can survive even when the path is blocked or the king is in check.
    public func hasCastlingRight(for side: ChessSide, kingSide: Bool) -> Bool {
        current.hasCastlingRight(for: side, kingSide: kingSide)
    }

    public func piece(at point: ChessPoint) -> ChessPiece? { current.piece(at: point) }

    public func legalMoves(from point: ChessPoint) -> [ChessMove] {
        outcome == .playing ? current.legalMoves(from: point) : []
    }

    public var legalMoves: [ChessMove] { outcome == .playing ? current.legalMoves : [] }

    @discardableResult
    public mutating func play(_ move: ChessMove, by side: ChessSide) -> Bool {
        guard turn == side, current.legalMoves(from: move.from).contains(move) else { return false }
        playLegalMove(move)
        return true
    }

    /// Search and regular play use the same history and adjudication.
    mutating func playLegalMove(_ move: ChessMove) {
        let next = current.advancing(move)
        positions.append(next)
        moves.append(move)
        detectEnd()
    }

    private mutating func detectEnd() {
        if !current.hasLegalMove {
            let mate = inCheck
            outcome = mate ? .won(current.side.opponent) : .draw
            finish = mate ? .checkmate : .stalemate
        } else if current.insufficientMaterial {
            outcome = .draw
            finish = .insufficientMaterial
        } else if halfmoveClock >= 100 {
            outcome = .draw
            finish = .fiftyMove
        } else if isThirdOccurrence {
            outcome = .draw
            finish = .repetition
        }
    }

    private var isThirdOccurrence: Bool {
        // A pawn move or capture permanently rules out every earlier position.
        let span = min(moves.count, halfmoveClock)
        guard span >= 8 else { return false }
        var matches = 1
        for delta in stride(from: 4, through: span, by: 2) where current.repeats(positions[moves.count - delta]) {
            matches += 1
            if matches == 3 { return true }
        }
        return false
    }

    @discardableResult
    public mutating func resign(_ side: ChessSide) -> Bool {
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

    /// A resignation or agreed draw is a separate action.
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
        let nextSeat = 1 - whiteSeat
        self = Self()
        whiteSeat = nextSeat
        return true
    }
}

extension ChessGame {
    private enum CodingKeys: CodingKey { case whiteSeat, moves, resignedBy, agreedDraw }

    public func encode(to encoder: Encoder) throws {
        var data = encoder.container(keyedBy: CodingKeys.self)
        try data.encode(whiteSeat, forKey: .whiteSeat)
        try data.encode(moves, forKey: .moves)
        if case .resigned(let side) = outcome { try data.encode(side, forKey: .resignedBy) }
        if finish == .agreedDraw { try data.encode(true, forKey: .agreedDraw) }
    }

    /// Derive all rights, counters, turn, repetitions and forced endings from validated moves.
    public init(from decoder: Decoder) throws {
        self.init()
        let data = try decoder.container(keyedBy: CodingKeys.self)
        whiteSeat = try data.decode(Int.self, forKey: .whiteSeat)
        guard whiteSeat == 0 || whiteSeat == 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .whiteSeat, in: data, debugDescription: "Invalid seat for White"
            )
        }
        var history = try data.nestedUnkeyedContainer(forKey: .moves)
        while !history.isAtEnd {
            let move = try history.decode(ChessMove.self)
            guard let side = turn, play(move, by: side) else {
                throw DecodingError.dataCorruptedError(in: history, debugDescription: "Illegal chess move")
            }
        }
        if let side = try data.decodeIfPresent(ChessSide.self, forKey: .resignedBy), !resign(side) {
            throw DecodingError.dataCorruptedError(
                forKey: .resignedBy, in: data, debugDescription: "Resignation after chess game ended"
            )
        }
        if try data.decodeIfPresent(Bool.self, forKey: .agreedDraw) == true, !agreeDraw() {
            throw DecodingError.dataCorruptedError(
                forKey: .agreedDraw, in: data, debugDescription: "Draw after chess game ended"
            )
        }
    }
}
