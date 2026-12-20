public enum XiangqiSide: String, Codable, Sendable, Hashable {
    case red, black

    public var opponent: Self { self == .red ? .black : .red }

    var forward: Int { self == .red ? -1 : 1 }

    func hasCrossedRiver(row: Int) -> Bool {
        self == .red ? row < 5 : row >= 5
    }

    func palaceContains(_ point: XiangqiPoint) -> Bool {
        (3...5).contains(point.column) && (self == .red ? (7...9) : (0...2)).contains(point.row)
    }
}

public enum XiangqiKind: String, Codable, Sendable, Hashable {
    case general, advisor, elephant, horse, chariot, cannon, soldier
}

public struct XiangqiPiece: Codable, Sendable, Hashable {
    public let side: XiangqiSide
    public let kind: XiangqiKind

    public init(side: XiangqiSide, kind: XiangqiKind) {
        self.side = side
        self.kind = kind
    }
}

/// Zero-based intersections, with black along row zero.
public struct XiangqiPoint: Codable, Sendable, Hashable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    init(index: Int) {
        self.init(row: index / 9, column: index % 9)
    }

    var index: Int? {
        guard (0..<10).contains(row), (0..<9).contains(column) else { return nil }
        return row * 9 + column
    }
}

public struct XiangqiMove: Codable, Sendable, Hashable {
    public let from: XiangqiPoint
    public let to: XiangqiPoint

    public init(from: XiangqiPoint, to: XiangqiPoint) {
        self.from = from
        self.to = to
    }
}
