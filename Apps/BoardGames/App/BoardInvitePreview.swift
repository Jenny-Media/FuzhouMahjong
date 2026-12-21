import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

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
                        Text(verbatim: room.name)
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
