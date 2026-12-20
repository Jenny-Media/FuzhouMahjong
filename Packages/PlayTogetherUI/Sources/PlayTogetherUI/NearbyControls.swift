import PlayTogetherKit
import SwiftUI

/// Shared by the waiting room and the in-game connection status.
public struct NearbyReconnectControls<Game: RoomGame>: View {
    private let session: NearbyRoomSession<Game>
    private let labels: LobbyLabels

    public init(session: NearbyRoomSession<Game>, labels: @escaping LobbyLabels) {
        self.session = session
        self.labels = labels
    }

    public var body: some View {
        if session.canRetry {
            Button(labels(.reconnect), action: session.retryConnection)
                .accessibilityIdentifier("nearby-reconnect")
        } else if session.status == .reconnecting {
            Label(labels(.reconnecting), systemImage: "wifi.exclamationmark")
        }
    }
}

/// The host chooses which seat to release or fill. A paused match requires explicit approval.
public struct NearbySeatControls<Game: RoomGame>: View {
    private let session: NearbyRoomSession<Game>
    private let seatID: Int
    private let labels: LobbyLabels
    @State private var confirm = false
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(session: NearbyRoomSession<Game>, seatID: Int, labels: @escaping LobbyLabels) {
        self.session = session
        self.seatID = seatID
        self.labels = labels
    }

    public var body: some View {
        if session.isHost, let room = session.snapshot, let seat = room.seats.first(where: { $0.id == seatID }) {
            if seat.status == .disconnected {
                Button(labels(.releaseOfflineSeat), role: .destructive) { confirm = true }
                    .accessibilityValue(Text(verbatim: seat.name ?? ""))
                    .confirmationDialog(labels(.releaseWarning), isPresented: $confirm, titleVisibility: .visible) {
                        Button(labels(.release), role: .destructive) {
                            do { try session.openSeat(at: seatID); failed = false }
                            catch { failed = true }
                        }
                    }
            } else if seat.status == .open && room.phase == .paused {
                Text(labels(.inviteCode(NearbyService.shortCode(for: room.roomID))))
                ForEach(session.replacementRequests) { request in
                    Text(verbatim: request.name)
                    replacementActions(request)
                }
            }
            if failed { Text(labels(.seatChanged)) }
        }
    }

    private func replacementActions(_ request: NearbyReplacementRequest) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Button(labels(.approve)) {
                do { try session.admitReplacement(request.id, at: seatID); failed = false }
                catch { failed = true }
            }
            .accessibilityValue(Text(verbatim: request.name))
            Button(labels(.decline)) { session.rejectReplacement(request.id) }
                .accessibilityValue(Text(verbatim: request.name))
        }
        .buttonStyle(.bordered)
    }
}
