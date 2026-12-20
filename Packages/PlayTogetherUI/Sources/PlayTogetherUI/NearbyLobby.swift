import PlayTogetherKit
import SwiftUI

/// A list for the app's navigation stack. The header can include game rules, options or
/// recovery actions. The app validates links, authorizes hosting and supplies guest credentials.
public struct NearbyLobby<Game: RoomGame, Header: View>: View {
    private let session: NearbyRoomSession<Game>
    @Binding private var nickname: String
    @Binding private var invitation: UUID?
    private let labels: LobbyLabels
    private let inviteURL: @MainActor (UUID) -> URL?
    private let parseInvite: @MainActor (URL) -> UUID?
    private let roomDetails: (@MainActor (NearbyService.Advertisement) -> LocalizedStringKey)?
    private let previewBeforeJoining: Bool
    private let waitingLabel: LocalizedStringKey?
    private let host: (@MainActor () throws -> Void)?
    private let authorizeStart: @MainActor () -> Bool
    private let join: @MainActor (NearbyService.Advertisement) throws -> Void
    private let header: Header

    @State private var code = ""
    @State private var message: LobbyLabel?
    @State private var scanning = false
    @State private var lookup = InvitationLookup<NearbyService.Advertisement>()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase

    /// Pass nil for host when creating a new game is unavailable.
    public init(session: NearbyRoomSession<Game>, nickname: Binding<String>, invitation: Binding<UUID?>,
                labels: @escaping LobbyLabels,
                inviteURL: @escaping @MainActor (UUID) -> URL?,
                parseInvite: @escaping @MainActor (URL) -> UUID?,
                roomDetails: (@MainActor (NearbyService.Advertisement) -> LocalizedStringKey)? = nil,
                previewBeforeJoining: Bool = false,
                waitingLabel: LocalizedStringKey? = nil,
                host: (@MainActor () throws -> Void)?,
                authorizeStart: @escaping @MainActor () -> Bool,
                join: @escaping @MainActor (NearbyService.Advertisement) throws -> Void,
                @ViewBuilder header: () -> Header) {
        self.session = session
        _nickname = nickname
        _invitation = invitation
        self.labels = labels
        self.inviteURL = inviteURL
        self.parseInvite = parseInvite
        self.roomDetails = roomDetails
        self.previewBeforeJoining = previewBeforeJoining
        self.waitingLabel = waitingLabel
        self.host = host
        self.authorizeStart = authorizeStart
        self.join = join
        self.header = header()
    }

    public var body: some View {
        List {
            header
            if let snapshot = session.snapshot {
                waitingRoom(snapshot)
            } else {
                switch session.status {
                case .connecting, .awaitingApproval, .reconnecting:
                    Section {
                        if session.status == .awaitingApproval {
                            Label(labels(.awaitingApproval), systemImage: "hourglass")
                            if let number = session.replacementNumber {
                                Text(labels(.replacementNumber(number)))
                                    .font(.headline.monospacedDigit())
                            }
                        } else {
                            LobbyProgress(title: labels(.connecting))
                        }
                        Button(labels(.cancel), action: session.cancelAndBrowse)
                    }
                case .failed, .closed:
                    Section {
                        if session.status == .closed { Text(labels(.ended)) }
                        else if session.error == .joinRejected { Text(labels(.rejected)) }
                        else { Text(labels(.connectionFailed)) }
                        NearbyReconnectControls(session: session, labels: labels)
                        Button(labels(.browse), action: session.cancelAndBrowse)
                    }
                default:
                    discovery
                }
            }
            if let message { Text(labels(message)).foregroundStyle(.secondary) }
            if session.error == .unavailable && !session.canRetry {
                Section {
                    LocalNetworkHelp(labels: labels)
                }
            }
        }
        .sheet(isPresented: $scanning) {
            InvitationScanner(labels: labels) { address in
                guard let id = parseInvite(address) else { return false }
                invitation = id
                return true
            }
        }
        .onAppear {
            if session.status == .idle { session.browse() }
        }
        .onChange(of: invitation, initial: true) {
            message = nil
            if let invitation {
                scanning = false
                code = ""
                lookup.begin(roomID: invitation)
                resolveInvitation()
            } else {
                lookup.cancel()
            }
        }
        .onChange(of: session.rooms.map(\.id)) { resolveInvitation() }
        .onChange(of: scenePhase) { resolveInvitation() }
        .onChange(of: session.status) {
            message = nil
            resolveInvitation()
        }
    }

    private func resolveInvitation() {
        guard scenePhase == .active, session.status == .browsing else {
            lookup.pause()
            return
        }
        // Preview every match, including a link that arrives before discovery starts.
        _ = lookup.resolve(in: session.rooms, needsPreview: true)
    }

    @ViewBuilder private var discovery: some View {
        Section(labels(.nickname)) {
            TextField(labels(.nicknamePlaceholder), text: $nickname, prompt: nil)
                .autocorrectionDisabled()
                .accessibilityIdentifier("nearby-name")
        }
        if let invitation {
            Section(labels(.receivedInvite)) {
                Text(labels(.roomCode(NearbyService.shortCode(for: invitation))))
                if let room = lookup.destination(in: session.rooms), room.id == invitation {
                    joinButton(room)
                } else if lookup.state == .unavailable {
                    Text(labels(.inviteUnavailable))
                    Button(labels(.searchAgain)) {
                        lookup.retry()
                        resolveInvitation()
                    }
                } else {
                    LobbyProgress(title: labels(.searchingInvite))
                }
                Button(labels(.dismissInvite)) { self.invitation = nil }
                    .accessibilityIdentifier("cancel-invite-search")
            }
        } else {
            Section(labels(.joinSection)) {
                Button { scanning = true } label: {
                    Label(labels(.scan), systemImage: "qrcode.viewfinder")
                }
                .accessibilityIdentifier("nearby-scan")
                codeEntry
                if session.rooms.isEmpty { LobbyProgress(title: labels(.searchingNearby)) }
                ForEach(session.rooms) { room in joinButton(room) }
            }
            if let host {
                Section {
                    Button {
                        do { try host(); message = nil }
                        catch { message = .hostFailed }
                    } label: {
                        Label(labels(.host), systemImage: "plus.circle.fill")
                    }
                    .accessibilityIdentifier("nearby-host")
                } footer: {
                    Text(labels(.hostHint))
                }
            }
        }
    }

    private var codeEntry: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            TextField(labels(.codePlaceholder), text: $code, prompt: nil)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityIdentifier("nearby-code")
            Button(labels(.join)) {
                if let room = NearbyService.room(for: code, in: session.rooms) {
                    joinRoom(room)
                } else {
                    message = .invalidCode
                }
            }
            .buttonStyle(.bordered)
            .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).count != 4)
            .accessibilityIdentifier("nearby-code-join")
        }
    }

    private func joinButton(_ room: NearbyService.Advertisement) -> some View {
        Button { joinRoom(room) } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(verbatim: room.name)
                    if let roomDetails {
                        Text(roomDetails(room)).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let hint = room.admission?.lobbyHint {
                        Text(labels(hint)).font(.footnote)
                    }
                }
                Spacer()
                Text(verbatim: NearbyService.shortCode(for: room.id))
                    .monospaced().fixedSize().speechSpellsOutCharacters()
                if invitation == room.id && room.admission != .full { Text(labels(.join)).fontWeight(.semibold) }
            }
        }
        .disabled(room.admission == .full)
    }

    private func joinRoom(_ room: NearbyService.Advertisement) {
        guard room.admission != .full else { message = .full; return }
        // A short code and a row selection both lead to the same rules preview as a QR scan.
        if previewBeforeJoining && invitation != room.id {
            invitation = room.id
            return
        }
        do {
            try join(room)
            invitation = nil
            message = nil
        } catch { message = .joinFailed }
    }

    @ViewBuilder private func waitingRoom(_ snapshot: RoomSnapshot<Game.View>) -> some View {
        Section(labels(.players)) {
            ForEach(snapshot.seats) { seat in
                HStack {
                    if let name = seat.name { Text(verbatim: name) } else { Text(labels(.emptySeat)) }
                    Spacer()
                    if let waitingLabel, snapshot.waitingSeats?.contains(seat.id) == true {
                        Text(waitingLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    if seat.status == .disconnected { Text(labels(.offline)).foregroundStyle(.secondary) }
                    if seat.id == snapshot.viewer { Text(labels(.you)).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                if session.isHost && seat.status == .disconnected {
                    NearbySeatControls(session: session, seatID: seat.id, labels: labels)
                }
            }
            NearbyReconnectControls(session: session, labels: labels)
            if session.isHost {
                Button(labels(.start)) {
                    guard authorizeStart() else { return }
                    do { try session.start() } catch { message = .startFailed }
                }
                .disabled(session.status != .hosting || snapshot.seats.contains { seat in
                    (seat.status == .open || seat.status == .disconnected) &&
                        session.hostRoom?.game.requiresPlayer(at: seat.id) != false
                })
                .accessibilityIdentifier("nearby-start")
            } else if !session.canRetry && session.status != .reconnecting {
                Text(labels(.waitingForHost))
            }
        }
        if session.isHost {
            Section(labels(.invite)) {
                VStack(spacing: 12) {
                    Text(verbatim: NearbyService.shortCode(for: snapshot.roomID))
                        .font(.largeTitle.monospaced().bold())
                        .textSelection(.enabled)
                        .speechSpellsOutCharacters()
                    if let url = inviteURL(snapshot.roomID) {
                        InvitationQRCode(url: url, labels: labels).frame(maxWidth: 196)
                        ShareLink(item: url) { Label(labels(.share), systemImage: "square.and.arrow.up") }
                    } else {
                        Label(labels(.qrFailed), systemImage: "exclamationmark.triangle")
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
