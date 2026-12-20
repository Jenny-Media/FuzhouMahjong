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
    private let seatLabel: String
    private let labels: LobbyLabels
    @State private var confirm = false
    @State private var approval: NearbyReplacementRequest?
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(session: NearbyRoomSession<Game>, seatID: Int, labels: @escaping LobbyLabels,
                seatLabel: String? = nil) {
        self.session = session
        self.seatID = seatID
        self.seatLabel = seatLabel ?? "#\(seatID + 1)"
        self.labels = labels
    }

    public var body: some View {
        if session.isHost, let room = session.snapshot, let seat = room.seats.first(where: { $0.id == seatID }) {
            if seat.status == .disconnected {
                let identity = seat.name.map { "\(seatLabel) · \($0)" } ?? seatLabel
                Button(labels(.releaseOfflineSeat), role: .destructive) { confirm = true }
                    .accessibilityValue(Text(verbatim: identity))
                    .confirmationDialog(labels(.releaseWarning), isPresented: $confirm, titleVisibility: .visible) {
                        Button(labels(.release), role: .destructive) {
                            do { try session.openSeat(at: seatID); failed = false }
                            catch { failed = true }
                        }
                    } message: {
                        Text(verbatim: identity)
                    }
            } else if seat.status == .open && room.phase == .paused {
                Text(labels(.inviteCode(NearbyService.shortCode(for: room.roomID))))
                VStack(spacing: 6) {
                    ForEach(session.replacementRequests) { request in
                        Text(verbatim: request.name)
                        replacementActions(request)
                    }
                }
                .confirmationDialog(Text(labels(.approve)), isPresented: Binding(
                    get: { approval != nil }, set: { if !$0 { approval = nil } }
                ), titleVisibility: .visible, presenting: approval) { request in
                    Button(labels(.approve)) {
                        do { try session.admitReplacement(request.id, at: seatID); failed = false }
                        catch { failed = true }
                    }
                } message: { request in
                    Text(verbatim: "\(seatLabel) · \(request.name)")
                }
            }
            if failed { Text(labels(.seatChanged)) }
        }
    }

    private func replacementActions(_ request: NearbyReplacementRequest) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        let identity = Text(verbatim: "\(seatLabel) · \(request.name)")
        return layout {
            Button(labels(.approve)) { approval = request }
                .accessibilityValue(identity)
            Button(labels(.decline)) { session.rejectReplacement(request.id) }
                .accessibilityValue(identity)
        }
        .buttonStyle(.bordered)
    }
}
