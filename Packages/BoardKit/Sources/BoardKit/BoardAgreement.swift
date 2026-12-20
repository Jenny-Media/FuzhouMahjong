import Foundation

/// Store on the host alongside the rules engine. Apply the returned effect
/// through that engine before committing the change to the room.
public struct BoardAgreement: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case undo, draw }

    public enum Action: Equatable, Codable, Sendable {
        case request(Kind)
        case accept(UUID)
        case decline(UUID)
        case resign
    }

    public enum Effect: Equatable, Sendable {
        case none
        case undo
        case draw
        case resign(Int)
    }

    public enum Invalid: Error { case unavailable, stale, alreadyApproved }

    public struct Proposal: Equatable, Codable, Sendable {
        public let id: UUID
        public let kind: Kind
        public let requester: Int
        public let moveCount: Int
        public let seatCount: Int
        public fileprivate(set) var approvals: Set<Int>
    }

    public private(set) var pending: Proposal?

    public init() {}

    /// Call after every successful board change, including an undo or a rematch.
    public mutating func positionChanged() {
        pending = nil
    }

    /// The room supplies the acting seat and checks the action revision.
    /// The proposal ID also guards against stale replies at the same move count.
    public mutating func apply(_ action: Action, by seat: Int, moveCount: Int, playing: Bool,
                               permitted: Set<Kind>, seatCount: Int = 2) throws -> Effect {
        guard playing, moveCount >= 0, seatCount >= 2, (0..<seatCount).contains(seat) else {
            throw Invalid.unavailable
        }
        switch action {
        case .request(let kind):
            guard pending == nil, permitted.contains(kind), kind != .undo || moveCount > 0 else {
                throw Invalid.unavailable
            }
            pending = Proposal(id: UUID(), kind: kind, requester: seat, moveCount: moveCount,
                               seatCount: seatCount, approvals: [seat])
            return .none
        case .accept(let id), .decline(let id):
            guard var offer = pending, offer.id == id, offer.moveCount == moveCount,
                  offer.seatCount == seatCount else {
                throw Invalid.stale
            }
            if case .decline = action {
                // The requester may withdraw, and any other player may decline.
                pending = nil
                return .none
            }
            guard permitted.contains(offer.kind) else { throw Invalid.unavailable }
            guard offer.approvals.insert(seat).inserted else { throw Invalid.alreadyApproved }
            if offer.approvals.count == seatCount {
                pending = nil
                return offer.kind == .undo ? .undo : .draw
            }
            pending = offer
            return .none
        case .resign:
            pending = nil
            return .resign(seat)
        }
    }
}
