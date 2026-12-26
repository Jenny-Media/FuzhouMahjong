import PlayTogetherAccess
import PlayTogetherKit
import SwiftUI

/// Keep the host's private editor and purchase sheet anchored above
/// ArrangementView so switching panes doesn't discard an in-progress draft.
@MainActor @Observable
final class RoundPresentation {
    // The controls move between lists as a Duo folds. Keep the choice in the hall,
    // and apply it only to the same two memberships in the same round.
    struct OpeningPair: Equatable {
        let epoch: UUID?
        let members: [UUID]

        init(room: GameRoom<BoardGroup>, draft: LineupDraft) {
            epoch = room.unified?.epoch
            members = draft.selected.map(\.id)
        }
    }

    func isSwapped(_ opening: OpeningPair) -> Bool {
        opening.members.count == 2 && swapped == opening
    }

    var swapped: OpeningPair?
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
                guestActions(state.preferences[snapshot.viewer] ?? RoomPreference(), epoch: state.epoch,
                             playingNext: snapshot.lobbyDraft?.canStartDirectly == true)
                    .disabled(session.status != .joined)
            }
            if presentation.failed { Text("房间状态已改变，请重新选择棋手。").font(.footnote) }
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
            if returning == nil { Text("原阵容暂不可用，请更换棋手或等待棋友返回。").font(.footnote) }
            editorChoices("更换棋手")
        } else if let draft = LineupDraft(room: room, mode: .players) {
            if draft.canStartDirectly {
                directStart(draft, room)
                if draft.title == .star && draft.setup.players > 2 {
                    editorChoices("更换棋手")
                } else {
                    changeGame.buttonStyle(.bordered)
                }
            } else if draft.vacancies > 0 && !draft.canAddComputer {
                Text("还缺 \(draft.vacancies) 位棋手").font(.subheadline).foregroundStyle(.secondary)
                changeGame.buttonStyle(.bordered)
            } else {
                editorChoices(draft.teamGame ? "确认分队" : "选择棋手")
            }
        }
    }

    private func directStart(_ draft: LineupDraft, _ room: GameRoom<BoardGroup>) -> some View {
        let opening = RoundPresentation.OpeningPair(room: room, draft: draft)
        let reverse = presentation.isSwapped(opening)
        let ordered = reverse ? Array(draft.selected.reversed()) : draft.selected
        return VStack(spacing: 8) {
            if opening.members.count == 2 {
                Button {
                    presentation.swapped = reverse ? nil : opening
                } label: {
                    Label("先手：\(ordered[0].label) · 交换先后手", systemImage: "arrow.left.arrow.right")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("room-swap")
            } else {
                Text(verbatim: ordered.map(\.label).joined(separator: " · ")).font(.subheadline)
            }
            Button {
                guard let current = session.hostRoom, current.id == room.id, current.revision == room.revision,
                      let members = draft.readyMembers(current: LineupMember.roster(current),
                                                       compatible: session.canSwitchGame(to: draft.setup.unifiedTitle)),
                      presentation.authorize(access) else { return }
                do {
                    try session.startUnified(setup: draft.setup, members: reverse ? Array(members.reversed()) : members,
                                             expected: room)
                    presentation.failed = false
                } catch { presentation.failed = true }
            } label: {
                Text("开始对弈").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("room-start")
        }
        .onChange(of: opening) { presentation.swapped = nil }
    }

    private func editorChoices(_ title: LocalizedStringKey) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { editorButtons(title) }
            VStack { editorButtons(title) }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private func editorButtons(_ title: LocalizedStringKey) -> some View {
        Button(title) { presentation.editing = .players }
            .accessibilityIdentifier("room-players")
        changeGame
    }

    private var changeGame: some View {
        Button("更换游戏") { presentation.editing = .game }
            .accessibilityIdentifier("room-change-game")
    }

    @ViewBuilder private func guestActions(_ preference: RoomPreference, epoch: UUID, playingNext: Bool) -> some View {
        if playingNext && !preference.resting && !preference.wantsSeat {
            Text("等待房主开始对弈").font(.subheadline).foregroundStyle(.secondary)
        } else if !preference.resting {
            Button(preference.wantsSeat ? "撤回上场请求" : "申请上场") {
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
