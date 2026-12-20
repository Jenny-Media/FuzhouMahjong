/// The game supplies legality at every input event. Cancel on a turn, board,
/// or orientation change, or when waiting for the host to acknowledge a move.
public struct BoardSelection<Point: Equatable & Sendable>: Equatable, Sendable {
    public private(set) var preview: Point?
    private var dragging = false

    public init() {}

    /// Tap once to preview, then tap the same legal position again to commit.
    public mutating func tap(_ point: Point, allowed: Bool) -> Point? {
        let confirmed = allowed && !dragging && point == preview
        cancel()
        if confirmed { return point }
        if allowed { preview = point }
        return nil
    }

    public mutating func drag(over point: Point?, allowed: Bool) {
        dragging = true
        preview = allowed ? point : nil
    }

    /// Never place at an unpreviewed location or commit a canceled drag.
    public mutating func endDrag(at point: Point?, allowed: Bool) -> Point? {
        defer { cancel() }
        guard dragging, allowed, point == preview else { return nil }
        return point
    }

    public mutating func cancel() {
        preview = nil
        dragging = false
    }
}
