import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

extension NearbyService.Advertisement {
    var roundInProgress: Bool { record["phase"] == "playing" || record["phase"] == "paused" }
    var acceptsWaiters: Bool { roundInProgress && admission == .open }
}

struct BoardInviteIdentity: View {
    let room: NearbyService.Advertisement
    let nickname: String
    @Binding var checked: BoardJoinPreview?
    var historyDirectory: URL = .applicationSupportDirectory
    @State private var lookup: NearbyChannel?
    @State private var requestID = UUID()
    @State private var failed = false
    @State private var retries = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("房主 · #1 · \(room.name)").font(.headline)
            if failed {
                Button("重新查找", action: refresh)
            } else if checked == nil {
                ProgressView("正在查找棋局…")
            } else if let existing = checked?.seat, let name = existing.name {
                Text("你 · #\(existing.id + 1) · \(name)")
                if existing.status == .connected {
                    // The host can lose the previous socket without changing its discovery record.
                    if retries < 3 {
                        Text("正在等待原连接断开…")
                            .foregroundStyle(.secondary)
                            .task(id: requestID) { [requestID] in
                                do { try await Task.sleep(for: .seconds(1 << retries)) } catch { return }
                                guard !Task.isCancelled, requestID == self.requestID else { return }
                                retries += 1
                                inspect()
                            }
                    } else {
                        Button("重新查找", action: refresh)
                            .accessibilityIdentifier("refresh-reservation")
                    }
                }
            } else {
                Text("新加入时的昵称 · \(nickname)")
            }
            if room.acceptsWaiters && checked?.seat == nil { Text("对弈中 · 新成员等候下一局").foregroundStyle(.secondary) }
        }
        .onChange(of: room.record, initial: true) { refresh() }
        .onDisappear { requestID = UUID(); lookup?.close(); lookup = nil }
    }

    private func refresh() {
        retries = 0
        inspect()
    }

    private func inspect() {
        let id = UUID()
        requestID = id
        lookup?.close()
        failed = false
        checked = nil
        guard room.record["phase"] != nil,
              let token = try? NearbySeatHistory.board.savedToken(for: room, in: historyDirectory) else {
            checked = BoardJoinPreview(room, seat: nil)
            return
        }
        do {
            let channel = try GroupSession.inspectReservation(in: room, token: token) { seat in
                guard id == requestID else { return }
                checked = BoardJoinPreview(room, seat: seat)
            }
            channel.ended = { _ in
                if requestID == id && checked == nil { failed = true }
            }
            lookup = channel
        } catch { failed = true }
    }
}

/// The preview must belong to this host and this advertisement. A saved token alone
/// does not establish that the host still has a reservation for the returning player.
struct BoardJoinPreview {
    private let advertisement: NearbyService.Advertisement
    let seat: RoomSeat?

    init(_ room: NearbyService.Advertisement, seat: RoomSeat?) {
        advertisement = room
        self.seat = seat
    }

    /// The host already knows a returning member by the name in the preview.
    func joinName(newMember: String) -> String? {
        if let seat { return seat.name }
        return newMember
    }

    func permits(_ room: NearbyService.Advertisement, directory: URL = .applicationSupportDirectory) -> Bool {
        guard room.id == advertisement.id, room.record == advertisement.record,
              NearbySeatHistory.board.canSwitch(to: room, directory: directory) else { return false }
        if let seat, seat.name == nil { return false }
        if room.record["phase"] != nil && room.admission == .returning {
            return seat?.membershipID != nil && seat?.status == .disconnected
        }
        return seat == nil || seat?.status == .disconnected
    }
}

struct BoardInvitation: Identifiable {
    let id: UUID
}

/// Use a separate browser. Looking up a link must never cancel the live connection.
struct BoardInvitePreview: View {
    let id: UUID
    let inRoom: Bool
    let accept: () -> Void
    @State private var search = GroupSession.forGroups()
    @State private var checked: BoardJoinPreview?
    @State private var lookup = InvitationLookup<NearbyService.Advertisement>()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("棋局 \(NearbyService.shortCode(for: id))").font(.headline)
                    if let room = lookup.destination(in: search.rooms) {
                        BoardInviteIdentity(room: room, nickname: BoardNickname.clean(
                            UserDefaults.standard.string(forKey: BoardNickname.storageKey) ?? ""), checked: $checked)
                        if let hint = room.admission?.lobbyHint {
                            Text(boardLobbyLabel(hint)).font(.headline)
                        }
                        Text(room.boardSetup.summary).font(.headline)
                        Text(room.boardSetup.title.rules)
                        room.boardSetup.details
                    } else if lookup.state == .unavailable || search.error == .unavailable {
                        Text("未找到这局棋，请确认房主仍在附近。")
                        Button("重新查找", action: begin)
                    } else {
                        ProgressView("正在查找棋局…")
                    }
                }
                Section {
                    if inRoom { Text("请先返回当前房间并主动离开，再加入其他房间。") }
                    Button("离开并查看", role: .destructive) {
                        guard canSwitch else { return }
                        accept()
                        dismiss()
                    }
                    .disabled(!canSwitch)
                    .accessibilityIdentifier("switch-invite")
                    Button("留在这里") { dismiss() }
                        .accessibilityIdentifier("stay-in-game")
                }
            }
            .navigationTitle("收到邀请")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear(perform: begin)
        .onChange(of: search.rooms.map(\.id)) { resolve() }
        .onChange(of: phase) {
            if phase == .background {
                lookup.pause()
                search.background()
            } else if phase == .active {
                search.foreground()
                resolve()
            }
        }
        .onDisappear {
            lookup.cancel()
            search.leave()
        }
    }

    private var canSwitch: Bool {
        guard !inRoom, phase == .active, search.status == .browsing, search.error == nil,
              let room = lookup.destination(in: search.rooms), room.id == id else { return false }
        return checked?.permits(room) == true
    }

    private func begin() {
        search.browse()
        lookup.begin(roomID: id)
        resolve()
    }

    private func resolve() {
        _ = lookup.resolve(in: search.rooms, needsPreview: true)
    }
}
