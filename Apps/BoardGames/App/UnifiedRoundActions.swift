import PlayTogetherAccess
import PlayTogetherKit
import SwiftUI

/// Keep the host's private editor and purchase sheet anchored above
/// ArrangementView so switching panes doesn't discard an in-progress draft.
@MainActor @Observable
final class RoundPresentation {
    var editing: LineupMode?
    var purchase = false
    var failed = false

    func authorize(_ access: BoardAccess) -> Bool {
        guard access.authorizeHosting() else { purchase = true; return false }
        failed = false
        return true
    }
}

struct RoundSheets: ViewModifier {
    let session: GroupSession
    let access: BoardAccess
    @Bindable var presentation: RoundPresentation

    func body(content: Content) -> some View {
        content
            .sheet(item: $presentation.editing) { mode in
                LineupEditor(session: session, mode: mode) { presentation.authorize(access) }
                    .sheet(isPresented: $presentation.purchase) { BoardPurchaseView(access: access) }
            }
            .sheet(isPresented: Binding(get: { presentation.purchase && presentation.editing == nil },
                                        set: { presentation.purchase = $0 })) {
                BoardPurchaseView(access: access)
            }
    }
}

/// Shared by seated players after a result and members waiting in the hall.
struct UnifiedRoundActions: View {
    let session: GroupSession
    let access: BoardAccess
    let presentation: RoundPresentation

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
            if presentation.failed { Text("房间状态已改变，请重新安排棋手。").font(.footnote) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func hostActions(_ room: GameRoom<BoardGroup>) -> some View {
        let finished = room.phase == .finished
        if finished {
            let returning = room.returningPlayers
            Button("再来一局") {
                guard let returning, let setup = GroupSetup(advertisement: room.game.advertisedTitle),
                      presentation.authorize(access) else { return }
                do {
                    try session.startUnified(setup: setup, members: returning, expected: room)
                    presentation.failed = false
                } catch { presentation.failed = true }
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
        Button(finished ? "换棋手" : "安排棋手") { presentation.editing = .players }
            .accessibilityIdentifier("room-players")
        Button("换个游戏") { presentation.editing = .game }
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
        do { try session.sendWish(wish, epoch: epoch); presentation.failed = false }
        catch { presentation.failed = true }
    }
}
