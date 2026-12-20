import Foundation

/// An optional countdown owned by the host. Supply elapsed seconds from a
/// monotonic clock. Pause before saving or disconnecting and charge no time
/// while paused. The game decides what a timeout means.
public struct BoardClock: Equatable, Codable, Sendable {
    public private(set) var remaining: [TimeInterval]
    public private(set) var activeSeat: Int?
    public let increment: TimeInterval

    public init?(secondsPerPlayer: TimeInterval, increment: TimeInterval = 0, seatCount: Int = 2) {
        guard seatCount >= 2, secondsPerPlayer.isFinite, secondsPerPlayer > 0,
              increment.isFinite, increment >= 0 else { return nil }
        remaining = Array(repeating: secondsPerPlayer, count: seatCount)
        self.increment = increment
    }

    public var expiredSeat: Int? { remaining.firstIndex(of: 0) }

    @discardableResult
    public mutating func start(_ seat: Int) -> Bool {
        guard remaining.indices.contains(seat), activeSeat == nil, expiredSeat == nil else { return false }
        activeSeat = seat
        return true
    }

    public mutating func pause() {
        activeSeat = nil
    }

    public mutating func advance(by seconds: TimeInterval) {
        guard let seat = activeSeat, remaining.indices.contains(seat), seconds.isFinite, seconds > 0 else { return }
        remaining[seat] = max(0, remaining[seat] - seconds)
        if remaining[seat] == 0 { pause() }
    }

    /// Credit the increment only after the rules engine accepts a move.
    @discardableResult
    public mutating func finishTurn() -> Bool {
        guard let seat = activeSeat, remaining.indices.contains(seat), expiredSeat == nil else { return false }
        let balance = remaining[seat] + increment
        guard balance.isFinite else { return false }
        remaining[seat] = balance
        pause()
        return true
    }
}
