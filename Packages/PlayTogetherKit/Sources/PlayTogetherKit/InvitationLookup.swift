import Foundation
import Observation

public enum InvitationState: Equatable, Sendable {
    case searching, unavailable, confirmJoin, confirmSwitch, switchUnavailable
}

/// A link can arrive before discovery, while a nickname is being edited, or during a game.
/// The app owns the player's consent and storage. This lookup never leaves an existing room.
@MainActor
@Observable
public final class InvitationLookup<Room: Identifiable> where Room.ID == UUID {
    public private(set) var state: InvitationState?
    private var roomID: UUID?
    private let timeout: Duration
    @ObservationIgnored private var deadline: Task<Void, Never>?

    public init(timeout: Duration = .seconds(15)) {
        self.timeout = timeout
    }

    public func begin(roomID: UUID, switching: Bool = false) {
        pause()
        self.roomID = roomID
        state = switching ? .confirmSwitch : .searching
    }

    public func retry() {
        guard let roomID, let state else { return }
        begin(roomID: roomID, switching: state == .confirmSwitch || state == .switchUnavailable)
    }

    public func destination(in rooms: [Room]) -> Room? {
        guard let roomID else { return nil }
        return rooms.first { $0.id == roomID }
    }

    public func pause() {
        deadline?.cancel()
        deadline = nil
    }

    public func cancel() {
        pause()
        roomID = nil
        state = nil
    }

    /// Re-evaluate whenever discovery, foreground status or a pending edit changes.
    /// Return a room only when the guest may initiate a connection.
    public func resolve(in rooms: [Room], needsPreview: Bool = false, deferred: Bool = false,
                        isApproved: (Room) -> Bool = { _ in false },
                        timedOut: @escaping @MainActor () -> Void = {}) -> Room? {
        switch state {
        case .confirmSwitch, .switchUnavailable:
            guard needsPreview else { return nil }
            if destination(in: rooms) != nil {
                pause()
                state = .confirmSwitch
            } else if state == .confirmSwitch {
                startDeadline(timedOut)
            }
            return nil
        case .searching, .confirmJoin:
            guard let room = destination(in: rooms) else {
                if state == .confirmJoin { state = .searching }
                startDeadline(timedOut)
                return nil
            }
            pause()
            if deferred { return nil }
            if needsPreview && !isApproved(room) {
                state = .confirmJoin
                return nil
            }
            return room
        case .unavailable, nil:
            return nil
        }
    }

    private func startDeadline(_ timedOut: @escaping @MainActor () -> Void) {
        guard deadline == nil else { return }
        deadline = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, !Task.isCancelled else { return }
            deadline = nil
            switch state {
            case .searching: state = .unavailable
            case .confirmSwitch: state = .switchUnavailable
            default: return
            }
            timedOut()
        }
    }
}
