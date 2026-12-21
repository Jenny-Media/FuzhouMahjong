import BoardKit

/// One turn starts with the occupied origin, followed by every landing in order.
public struct StarMove: Sendable, Equatable, Codable {
    public let path: [StarPoint]

    public init(path: [StarPoint]) {
        self.path = path
    }

    // A six-seat match can run for hundreds of turns. Keep the room snapshot
    // compact with one hole index per point, in increasing (r, q) order.
    private static let holes = StarPoint.all.sorted { ($0.r, $0.q) < ($1.r, $1.q) }
    private static let index = Dictionary(uniqueKeysWithValues: holes.enumerated().map { ($0.element, $0.offset) })

    public func encode(to encoder: Encoder) throws {
        var coordinates = encoder.unkeyedContainer()
        for point in path {
            guard let id = Self.index[point] else {
                throw EncodingError.invalidValue(point, .init(codingPath: encoder.codingPath,
                                                            debugDescription: "Unknown star point"))
            }
            try coordinates.encode(id)
        }
    }

    public init(from decoder: Decoder) throws {
        var coordinates = try decoder.unkeyedContainer()
        var points = [StarPoint]()
        while !coordinates.isAtEnd {
            let index = try coordinates.decode(Int.self)
            guard Self.holes.indices.contains(index), points.count < Self.holes.count else {
                throw DecodingError.dataCorruptedError(in: coordinates, debugDescription: "Invalid route")
            }
            points.append(Self.holes[index])
        }
        path = points
    }
}

/// Keep a preview on the selecting player's screen. Only the confirmed move goes to the host.
public struct StarSelection: Sendable, Equatable {
    public private(set) var path: [StarPoint] = []
    public var move: StarMove? { path.count >= 2 ? StarMove(path: path) : nil }

    public init() {}

    /// Select an origin, extend a route or return to an earlier landing.
    /// The caller cancels the preview when the active position changes.
    public mutating func tap(_ point: StarPoint, in game: StarGame) {
        guard let seat = game.turn else { cancel(); return }
        if point == path.first {
            cancel()
        } else if game.piece(at: point) == seat {
            path = [point]
        } else if let previous = path.firstIndex(of: point) {
            path.removeSubrange((previous + 1)...)
        } else if game.legalDestinations(after: path).contains(point) {
            path.append(point)
        }
    }

    public mutating func stepBack() { _ = path.popLast() }

    public mutating func cancel() { path.removeAll() }
}
