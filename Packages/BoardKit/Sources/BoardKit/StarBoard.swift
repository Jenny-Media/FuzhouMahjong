#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Axial coordinates of the 121 holes on a six-pointed star.
public struct StarPoint: Hashable, Codable, Sendable {
    public private(set) var q: Int
    public private(set) var r: Int

    public init?(q: Int, r: Int) {
        // The union of two triangles in cube coordinates (q, r, -q-r).
        guard (-8...8).contains(q), (-8...8).contains(r),
              max(q, r, -q - r) <= 4 || min(q, r, -q - r) >= -4 else { return nil }
        self.q = q
        self.r = r
    }

    public static let all: [Self] = (-8...8).flatMap { row in
        (-8...8).compactMap { Self(q: $0, r: row) }
    }

    /// Positive steps rotate clockwise by 60° in a top-left-origin view.
    public func rotated(by steps: Int) -> Self {
        var point = self
        for _ in 0..<((steps % 6 + 6) % 6) {
            (point.q, point.r) = (-point.r, point.q + point.r)
        }
        return point
    }

    private enum CodingKeys: CodingKey { case q, r }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        guard let point = try Self(q: data.decode(Int.self, forKey: .q), r: data.decode(Int.self, forKey: .r)) else {
            throw DecodingError.dataCorruptedError(forKey: .q, in: data, debugDescription: "Outside the star")
        }
        self = point
    }
}

public struct StarBoard: Sendable {
    public let step: CGFloat
    private let origin: CGPoint
    private let rotation: Int
    private static let rowPitch = CGFloat(3).squareRoot() / 2

    public init(size: CGSize, clockwiseSteps: Int = 0) {
        rotation = clockwiseSteps
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            origin = .zero
            step = 0
            return
        }
        origin = CGPoint(x: size.width / 2, y: size.height / 2)
        // 12 horizontal steps and 16 staggered rows, plus half a step on each edge.
        step = min(size.width / 13, size.height / (16 * Self.rowPitch + 1))
    }

    public func center(_ point: StarPoint) -> CGPoint {
        let p = point.rotated(by: rotation)
        return CGPoint(x: origin.x + (CGFloat(p.q) + CGFloat(p.r) / 2) * step,
                       y: origin.y + CGFloat(p.r) * Self.rowPitch * step)
    }

    /// Circular targets touch their neighbors. Empty space between the arms
    /// must never snap to a distant hole.
    public func hitTest(_ location: CGPoint) -> StarPoint? {
        guard step > 0 else { return nil }
        return StarPoint.all.first { point in
            let hole = center(point)
            let dx = (location.x - hole.x) / step
            let dy = (location.y - hole.y) / step
            return dx * dx + dy * dy <= 0.25
        }
    }
}
