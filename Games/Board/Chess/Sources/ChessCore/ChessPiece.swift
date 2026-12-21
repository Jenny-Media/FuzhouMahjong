public enum ChessSide: String, Codable, Sendable, Hashable {
    case white, black

    public var opponent: Self { self == .white ? .black : .white }
    var forward: Int { self == .white ? -1 : 1 }
    var homeRow: Int { self == .white ? 7 : 0 }
}

public enum ChessKind: String, Codable, Sendable, Hashable {
    case king, queen, rook, bishop, knight, pawn
    public static let promotions: [Self] = [.queen, .rook, .bishop, .knight]
}

public struct ChessPiece: Hashable, Codable, Sendable {
    public let side: ChessSide
    public let kind: ChessKind

    public init(side: ChessSide, kind: ChessKind) {
        self.side = side
        self.kind = kind
    }
}

/// Zero-based squares as seen by White. a8 is (0, 0), h1 is (7, 7).
public struct ChessPoint: Hashable, Codable, Sendable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    init(index: Int) {
        self.init(row: index / 8, column: index % 8)
    }

    var index: Int? {
        guard (0..<8).contains(row), (0..<8).contains(column) else { return nil }
        return row * 8 + column
    }
}

public struct ChessMove: Hashable, Codable, Sendable {
    public let from: ChessPoint
    public let to: ChessPoint
    public let promotion: ChessKind?

    /// Castling uses the king's destination. Promotions require an explicit choice.
    public init(from: ChessPoint, to: ChessPoint, promotion: ChessKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }
}
