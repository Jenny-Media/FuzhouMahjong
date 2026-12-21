import PlayTogetherAccess
import PlayTogetherKit
import SwiftUI

/// Shared by seated players after a result and members waiting in the hall.
struct UnifiedRoundActions: View {
    let session: GroupSession
    let access: BoardAccess
    @State private var editing: LineupMode?
    @State private var purchase = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 10) {
            if let room = session.hostRoom {
                if room.phase == .finished || room.phase == .lobby {
                    hostActions(room)
                        .disabled(session.status != .hosting)
                }
            } else if let snapshot = session.snapshot, let state = snapshot.unified {
                guestActions(state.preferences[snapshot.viewer] ?? RoomPreference(), epoch: state.epoch)
                    .disabled(session.status != .joined)
            }
            if failed { Text("房间状态已改变，请重新安排棋手。").font(.footnote) }
        }
        .frame(maxWidth: .infinity)
        .sheet(item: $editing) { mode in
            LineupEditor(session: session, mode: mode, authorize: authorize)
                .sheet(isPresented: $purchase) { BoardPurchaseView(access: access) }
        }
        .sheet(isPresented: Binding(get: { purchase && editing == nil }, set: { purchase = $0 })) {
            BoardPurchaseView(access: access)
        }
    }

    @ViewBuilder private func hostActions(_ room: GameRoom<BoardGroup>) -> some View {
        let finished = room.phase == .finished
        if finished {
            let returning = room.returningPlayers
            Button("再来一局") {
                guard let returning, let setup = GroupSetup(advertisement: room.game.advertisedTitle),
                      authorize() else { return }
                do {
                    try session.startUnified(setup: setup, members: returning, expected: room)
                    failed = false
                } catch { failed = true }
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(returning == nil)
            .accessibilityIdentifier(room.game.round.title.rawValue + "-rematch")
            if returning == nil { Text("原阵容暂不可用，请换棋手或等待棋友返回。").font(.footnote) }
        }
        ViewThatFits(in: .horizontal) {
            HStack { editorButtons(finished) }
            VStack { editorButtons(finished) }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private func editorButtons(_ finished: Bool) -> some View {
        Button(finished ? "换棋手" : "安排棋手") { editing = .players }
            .accessibilityIdentifier("room-players")
        Button("换个游戏") { editing = .game }
            .accessibilityIdentifier("room-change-game")
    }

    @ViewBuilder private func guestActions(_ preference: RoomPreference, epoch: UUID) -> some View {
        if !preference.resting {
            Button(preference.wantsSeat ? "撤回上场请求" : "下局想上场") {
                send(.play(!preference.wantsSeat), epoch)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("room-want")
        }
        HStack {
            Button(preference.resting ? "结束休息" : "暂时休息") { send(.rest(!preference.resting), epoch) }
                .accessibilityIdentifier("room-rest")
            Menu {
                ForEach(BoardTitle.allCases, id: \.self) { title in
                    Button(title.name) { send(.suggest(title.rawValue), epoch) }
                }
                if preference.suggestion != nil {
                    Button("撤回建议") { send(.suggest(nil), epoch) }
                }
            } label: {
                if let suggestion = preference.suggestion.flatMap(BoardTitle.init(rawValue:)) {
                    Label(suggestion.name, systemImage: "lightbulb.fill")
                } else { Text("建议游戏") }
            }
            .accessibilityIdentifier("room-suggest")
        }
        .buttonStyle(.bordered)
        if preference.resting { Text("结束休息后才可上场。").font(.footnote) }
    }

    private func send(_ wish: RoomWish, _ epoch: UUID) {
        do { try session.sendWish(wish, epoch: epoch); failed = false }
        catch { failed = true }
    }

    private func authorize() -> Bool {
        guard access.authorizeHosting() else { purchase = true; return false }
        failed = false
        return true
    }
}
