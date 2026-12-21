import Foundation

/// Public results use room numbers from the frozen result roster, never private game views.
public enum RoomOutcome: Codable, Sendable, Equatable {
    case won([Int])
    case resigned(Int)
    case draw
}

/// A guest may change only their own availability or suggestion. Wait order is host-owned.
public struct RoomPreference: Codable, Equatable, Sendable {
    public internal(set) var wantsSeat = false
    public internal(set) var resting = false
    public internal(set) var suggestion: String?
    public internal(set) var waited = 0

    public init() {}

    mutating func waitOneRound() {
        if !resting { waited = min(waited, 1_000_000) + 1 }
    }
}

public enum RoomWish: Codable, Sendable {
    case play(Bool)
    case rest(Bool)
    case suggest(String?)
}

/// Optional so existing rooms keep their original wire format and seating rules.
/// Only the first capacity slots are memberships. Remaining slots are round-local computers.
public struct UnifiedRoomState: Codable, Sendable {
    public let capacity: Int
    public internal(set) var members: [Int: UUID] = [0: UUID()]
    public internal(set) var preferences: [Int: RoomPreference] = [:]
    public internal(set) var epoch = UUID()
    public internal(set) var playRevision = 0
    public internal(set) var turnMember: Int?
    public internal(set) var outcome: RoomOutcome?
    public internal(set) var stopped = false

    func valid(seats: [RoomSeat], revision: Int) -> Bool {
        let occupied = seats.prefix(capacity).filter { $0.status != .open }
        return Set(members.keys) == Set(occupied.map(\.id)) &&
            Set(members.values).count == members.count &&
            occupied.allSatisfy { $0.status != .computer } &&
            seats.dropFirst(capacity).allSatisfy { $0.status == .open || $0.status == .computer } &&
            (0...revision).contains(playRevision) &&
            preferences.allSatisfy { members[$0.key] != nil && (0...1_000_001).contains($0.value.waited) }
    }
}
