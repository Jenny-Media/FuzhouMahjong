import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

extension RoomSnapshot where View == GroupPosition {
    /// A disconnected member still owns their place. Leaving removes it permanently for this round.
    var heldSeats: [RoomSeat] {
        guard let unified, phase == .paused, let game else { return [] }
        return seats.prefix(unified.capacity).filter { $0.status == .open && game.membersBySeat.contains($0.id) }
    }

    var activePlayerLeft: Bool { !heldSeats.isEmpty }

    var viewerIsPlaying: Bool {
        (phase == .playing || phase == .paused) && game?.membersBySeat.contains(viewer) == true
    }

    var pauseMessage: LocalizedStringKey {
        guard activePlayerLeft else { return "棋局暂停，等待对方返回" }
        return viewer == 0 ? "棋手已离开，请在房间结束本局" : "棋手已离开，等待房主结束本局"
    }
}

/// Confirm the action the guest saw, even if the socket or round changes under the alert.
struct RoomExit: Equatable {
    enum Action { case end, leave, leavePlayer, offline }
    let room: UUID
    let epoch: UUID?
    let action: Action

    @MainActor init?(_ session: GroupSession) {
        guard let snapshot = session.snapshot, let state = snapshot.unified else { return nil }
        room = snapshot.roomID
        epoch = state.epoch
        if session.isHost { action = .end }
        else if session.status != .joined { action = .offline }
        else { action = snapshot.viewerIsPlaying ? .leavePlayer : .leave }
    }

    var label: LocalizedStringKey {
        switch action {
        case .end: "结束房间"
        case .offline: "返回首页"
        case .leave, .leavePlayer: "离开房间"
        }
    }

    var title: LocalizedStringKey {
        switch action {
        case .end: "结束房间？"
        case .offline: "离线返回首页？"
        case .leave, .leavePlayer: "离开房间？"
        }
    }
}

/// A transient connection loss keeps the same room reservation. Reusing
/// the seat in another membership must never reopen the previous viewer.
struct BoardWatchIdentity: Equatable {
    let room: UUID
    let member: UUID
    let round: UUID
}

extension RoomSnapshot where View == GroupPosition {
    var watchIdentity: BoardWatchIdentity? {
        guard let member = unified?.members[viewer], let round = game?.roundID else { return nil }
        return BoardWatchIdentity(room: roomID, member: member, round: round)
    }

    /// Only a live round offers Watch. An already open viewer may stay
    /// on its final position, but cannot carry over to a different round.
    func watchedPosition(for round: UUID) -> BoardPosition? {
        guard unified != nil, game?.roundID == round, game?.position == nil else { return nil }
        if phase == .finished {
            return game?.spectator ?? publicResult?.position
        }
        return watchableRound == round ? game?.spectator : nil
    }

    var roundResult: Text {
        let roster = resultSeats ?? seats
        let name: (Int) -> String = { id in
            roster.first { $0.id == id }.map { BoardNickname.label(for: $0, among: roster) } ?? "—"
        }
        return switch unified?.outcome {
        case .won(let ids): Text("\(ids.map(name).joined(separator: " · ")) 获胜")
        case .resigned(let id): Text("\(name(id)) 认输")
        case .draw: Text("和棋")
        case nil: Text("本局结束")
        }
    }

    var watchableRound: UUID? {
        guard unified != nil, phase == .playing || phase == .paused,
              !viewerIsPlaying, game?.spectator != nil else { return nil }
        return game?.roundID
    }
}

struct UnifiedRoomHall: View {
    let session: GroupSession
    let access: BoardAccess
    let exit: () -> Void
    var fromTable = false
    @Environment(\.dismiss) private var dismiss
    @Binding var history: BoardHistory?
    @State private var roundUI = RoundPresentation()
    @State private var watching: UUID?
    @State private var leaving: RoomExit?
    @State private var stopping: UUID?
    @State private var release: Reservation?
    @State private var failed = false

    private struct Reservation: Identifiable {
        let id: UUID
        let seat: Int
        let label: String
        let revision: Int
    }

    var body: some View {
        Group {
            if let watching, let position = session.snapshot?.watchedPosition(for: watching) {
                BoardSpectator(session: session, access: access, position: position) { self.watching = nil }
                    .id(watching)
            } else {
                hall
            }
        }
        .modifier(RoundSheets(session: session, access: access, presentation: roundUI))
        .onChange(of: session.snapshot?.watchIdentity) { watching = nil }
    }

    private var hall: some View {
        NavigationStack {
            if let snapshot = session.snapshot, let state = snapshot.unified, let intent = RoomExit(session) {
                let host = session.isHost
                let live = snapshot.phase == .playing || snapshot.phase == .paused
                let members = snapshot.seats.prefix(state.capacity).filter { $0.status != .open }
                let held = snapshot.heldSeats
                let headerLabel: LocalizedStringKey = held.isEmpty
                    ? "房间成员 · \(members.count)/6" : "房间座位 · \(members.count + held.count)/6"
                let draft = snapshot.lobbyDraft
                BoardLists {
                    Section {
                        header(snapshot, state)
                        if session.error == .checkpointFailed {
                            Text("存档操作失败，棋局已暂停。请解锁设备后重试。")
                        }
                        NearbyReconnectControls(session: session, labels: boardLobbyLabel)
                        if host && snapshot.activePlayerLeft { stopButton(state.epoch) }
                        if !fromTable, let id = snapshot.watchableRound {
                            Button { watching = id } label: { Label("观战", systemImage: "eye") }
                                .disabled(session.status != .hosting && session.status != .joined)
                                .accessibilityIdentifier("room-watch")
                        }
                        if !fromTable {
                            UnifiedRoundActions(session: session, access: access, presentation: roundUI)
                                .buttonStyle(.borderless)
                        }
                        if let position = snapshot.publicResult?.position, position.moveCount > 0 {
                            Button("复盘") {
                                history = BoardHistory(position: position, flipped: false, orientation: 0)
                            }
                            .accessibilityIdentifier("room-replay")
                        }
                    }
                } details: {
                    if host, let url = URL(string: BoardInvite.url(for: snapshot.roomID)) {
                        Section {
                            ShareLink(item: url) { Label("分享邀请", systemImage: "square.and.arrow.up") }
                                .accessibilityIdentifier("room-share")
                            DisclosureGroup("棋局邀请二维码") {
                                InvitationQRCode(url: url, labels: boardLobbyLabel)
                                    .frame(maxWidth: 196).frame(maxWidth: .infinity)
                            }
                        }
                    }
                    Section(headerLabel) {
                        ForEach(held) { seat in
                            Label("#\(seat.id + 1) · 房主结束本局后开放", systemImage: "lock.fill")
                                .font(.subheadline)
                        }
                        ForEach(members) { member in
                            memberRow(member, snapshot, state, draft: draft)
                            if member.status == .disconnected, let id = member.membershipID, host, !live {
                                Button("释放离线座位", role: .destructive) {
                                    let label = BoardNickname.label(for: member, among: snapshot.seats)
                                    release = Reservation(id: id, seat: member.id, label: label, revision: snapshot.revision)
                                }
                                .accessibilityIdentifier("room-release-\(member.id)")
                            }
                        }
                        if snapshot.phase != .lobby {
                            ForEach(snapshot.seats.filter { $0.status == .computer }) { bot in
                                Label(bot.name ?? GameLanguage.text("电脑"), systemImage: "cpu")
                            }
                        }
                    }
                    if host && live && !snapshot.activePlayerLeft { stopButton(state.epoch) }
                    Button(intent.label, role: .destructive) { leaving = intent }
                        .accessibilityIdentifier("nearby-leave")
                }
                .navigationTitle("房间 \(NearbyService.shortCode(for: snapshot.roomID))")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if fromTable {
                        ToolbarItem(placement: .confirmationAction) { Button("返回") { dismiss() } }
                    }
                }
                .alert((leaving ?? intent).title, isPresented: Binding(get: { leaving != nil },
                       set: { if !$0 { leaving = nil } }), presenting: leaving) { target in
                    Button(target.label, role: .destructive) {
                        guard RoomExit(session) == target else { failed = true; return }
                        exit()
                    }
                    .accessibilityIdentifier("confirm-end-room")
                    Button("取消", role: .cancel) {}
                } message: { target in
                    switch target.action {
                    case .end: Text("房间内的 \(members.count - 1) 位棋友将断开连接。")
                    case .offline:
                        Text("当前已断线，无法通知房主。房主可能仍会保留你的座位并等你回来。要放弃座位，请先重新连接再离开。")
                    case .leavePlayer:
                        Text("房主收到离开请求后，本局将无法继续，需要房主结束本局。若连接中断，座位可能仍会保留。")
                    case .leave:
                        Text("房主收到离开请求后会释放你的座位。若连接中断，座位可能仍会保留。")
                    }
                }
            }
        }
        .alert("结束本局？", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
               presenting: stopping) { epoch in
            Button("结束本局", role: .destructive) {
                do { try session.stopUnifiedRound(epoch: epoch) } catch { failed = true }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("本局不计胜负。所有人留在房间，可重新选择棋手。") }
        .alert("释放离线座位", isPresented: Binding(get: { release != nil }, set: { if !$0 { release = nil } }),
               presenting: release) { reservation in
            Button("释放座位", role: .destructive) {
                guard let current = session.snapshot, current.revision == reservation.revision,
                      current.unified?.members[reservation.seat] == reservation.id else { failed = true; return }
                do { try session.openSeat(at: reservation.seat) } catch { failed = true }
            }
            Button("取消", role: .cancel) {}
        } message: { reservation in
            Text("\(reservation.label) 将无法自动回到这个座位。")
        }
        .alert("座位已变化，请重试。", isPresented: $failed) { Button("关闭") {} }
    }

    private func stopButton(_ epoch: UUID) -> some View {
        Button("结束本局", role: .destructive) { stopping = epoch }
            .accessibilityIdentifier("room-stop")
            .disabled(session.status != .hosting)
    }

    @ViewBuilder private func header(_ snapshot: RoomSnapshot<GroupPosition>, _ state: UnifiedRoomState) -> some View {
        if let setup = snapshot.lobbyTitle.flatMap(GroupSetup.init(advertisement:)) {
            HStack {
                BoardIllustration(game: setup.title).frame(width: 78, height: 66).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    Text(setup.summary).font(.headline)
                    switch snapshot.phase {
                    case .lobby:
                        if state.stopped { Text("本局已结束，不计胜负。") }
                        Text("邀请码：\(NearbyService.shortCode(for: snapshot.roomID))")
                            .monospacedDigit().textSelection(.enabled)
                    case .paused: Text(snapshot.pauseMessage)
                    case .playing:
                        if !fromTable { Text("你正在等候下一局") }
                        if let turn = state.turnMember, let player = snapshot.seats.first(where: { $0.id == turn }) {
                            Text("轮到 \(BoardNickname.label(for: player, among: snapshot.seats))")
                        } else { Text("正在布阵") }
                    case .finished: snapshot.roundResult
                    }
                }
                .font(.subheadline)
            }
        }
        if let active = snapshot.game?.membersBySeat {
            let roster = snapshot.resultSeats ?? snapshot.seats
            let players = active.compactMap { id in roster.first { $0.id == id } }
            Text(verbatim: players.map { BoardNickname.label(for: $0, among: roster) }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func memberRow(_ seat: RoomSeat, _ snapshot: RoomSnapshot<GroupPosition>,
                           _ state: UnifiedRoomState, draft: LineupDraft?) -> some View {
        let preference = state.preferences[seat.id] ?? RoomPreference()
        let playing = snapshot.game?.membersBySeat.contains(seat.id) == true &&
            (snapshot.phase == .playing || snapshot.phase == .paused)
        return HStack {
            Image(systemName: seat.id == 0 ? "crown.fill" : "person.fill")
                .foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading) {
                Text(verbatim: BoardNickname.label(for: seat, among: snapshot.seats)).font(.body.weight(.medium))
                HStack {
                    if seat.id == 0 { Text("房主") }
                    if seat.id == snapshot.viewer { Text("你") }
                    if let title = preference.suggestion.flatMap(BoardTitle.init(rawValue:)) {
                        Label(title.name, systemImage: "lightbulb")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Group {
                if seat.status == .disconnected { Text("已离线") }
                else if preference.resting { Text("休息中") }
                else if playing { Text("对弈中") }
                else if preference.wantsSeat { Text("已申请上场").foregroundStyle(.tint) }
                else if let draft, draft.selected.contains(where: { $0.number == seat.id }) {
                    Text(draft.canStartDirectly ? "本局对弈" : "建议上场").foregroundStyle(.tint)
                }
                else { Text("等候中") }
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

extension RoomSnapshot where View == GroupPosition {
    /// Show the same default picks on every phone without publishing the host's private edits.
    var lobbyDraft: LineupDraft? {
        guard phase == .lobby, let setup = lobbyTitle.flatMap(GroupSetup.init(advertisement:))
        else { return nil }
        let people = LineupMember.roster(seats: seats, state: unified)
        return LineupDraft(setup: setup, mode: .players, people: people)
    }
}
