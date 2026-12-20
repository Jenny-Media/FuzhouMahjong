#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Canonical, zero-based coordinates, independent of each viewer's orientation.
public struct BoardPoint: Hashable, Codable, Sendable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }
}

/// A centered grid with equal spacing along both axes. The rim belongs to the
/// nearest edge targets, including on an intersection board with a wide margin.
public struct BoardGrid: Sendable {
    public enum Style: Sendable { case intersections, squares }

    public let rows: Int
    public let columns: Int
    public let flipped: Bool
    public let frame: CGRect
    public let step: CGFloat
    public let inset: CGFloat

    public init(rows: Int, columns: Int, style: Style, size: CGSize, flipped: Bool = false) {
        precondition(rows > 0 && columns > 0)
        self.rows = rows
        self.columns = columns
        self.flipped = flipped
        let margin: CGFloat = style == .intersections ? 0.8 : 0.5
        let width = CGFloat(columns - 1) + 2 * margin
        let height = CGFloat(rows - 1) + 2 * margin
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            step = 0
            inset = 0
            frame = .zero
            return
        }
        let horizontal = size.width / width
        let vertical = size.height / height
        step = min(horizontal, vertical)
        inset = step * margin
        let fittedWidth = horizontal <= vertical ? size.width : width * step
        let fittedHeight = vertical <= horizontal ? size.height : height * step
        frame = CGRect(x: (size.width - fittedWidth) / 2, y: (size.height - fittedHeight) / 2,
                       width: fittedWidth, height: fittedHeight)
    }

    /// The 180-degree transform is its own inverse.
    public func oriented(_ point: BoardPoint) -> BoardPoint {
        precondition((0..<rows).contains(point.row) && (0..<columns).contains(point.column))
        guard flipped else { return point }
        return BoardPoint(row: rows - 1 - point.row, column: columns - 1 - point.column)
    }

    public func center(_ point: BoardPoint) -> CGPoint {
        let display = oriented(point)
        return CGPoint(x: frame.minX + inset + CGFloat(display.column) * step,
                       y: frame.minY + inset + CGFloat(display.row) * step)
    }

    /// Place accessibility buttons at the center of this rect. Edge targets
    /// can be wider than the distance between neighboring pieces.
    public func hitTarget(_ point: BoardPoint) -> CGRect {
        let display = oriented(point)
        let location = center(point)
        let left = display.column == 0 ? frame.minX : location.x - step / 2
        let right = display.column == columns - 1 ? frame.maxX : location.x + step / 2
        let top = display.row == 0 ? frame.minY : location.y - step / 2
        let bottom = display.row == rows - 1 ? frame.maxY : location.y + step / 2
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func hitTest(_ location: CGPoint) -> BoardPoint? {
        guard step > 0, location.x >= frame.minX, location.x <= frame.maxX,
              location.y >= frame.minY, location.y <= frame.maxY else { return nil }
        func index(_ offset: CGFloat, count: Int) -> Int {
            let nearest = ((offset - inset) / step).rounded()
            if nearest <= 0 { return 0 }
            if nearest >= CGFloat(count - 1) { return count - 1 }
            return Int(nearest)
        }
        return oriented(BoardPoint(row: index(location.y - frame.minY, count: rows),
                                   column: index(location.x - frame.minX, count: columns)))
    }
}
