import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

extension NearbyService.Advertisement {
    var roundInProgress: Bool { record["phase"] == "playing" || record["phase"] == "paused" }
}

struct BoardInviteIdentity: View {
    let room: NearbyService.Advertisement
    let nickname: String
    @State private var existing: RoomSeat?
    @State private var lookup: NearbyChannel?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("房主 · #1 · \(room.name)").font(.headline)
            if let existing, let name = existing.name {
                Text("你 · #\(existing.id + 1) · \(name)")
            } else {
                Text("新加入时的昵称 · \(nickname)")
            }
            if room.roundInProgress { Text("对弈中 · 新成员等候下一局").foregroundStyle(.secondary) }
        }
        .onChange(of: room.record, initial: true) {
            lookup?.close()
            existing = nil
            guard room.record["phase"] != nil, let token = try? NearbySeatHistory.board.savedToken(for: room) else { return }
            lookup = try? GroupSession.inspectReservation(in: room, token: token) { existing = $0 }
        }
        .onDisappear { lookup?.close(); lookup = nil }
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
                            UserDefaults.standard.string(forKey: BoardNickname.storageKey) ?? ""))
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
        return NearbySeatHistory.board.canSwitch(to: room)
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
