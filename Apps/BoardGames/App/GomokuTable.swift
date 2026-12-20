import BoardKit
import GomokuCore
import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

struct GomokuTable: View {
    let mode: MatchMode
    let nearby: NearbyRoomSession<GomokuMatch>
    let access: BoardAccess
    let purchase: () -> Void
    let exit: () -> Void

    @State private var local: GomokuMatch

    init(mode: MatchMode, nearby: NearbyRoomSession<GomokuMatch>, access: BoardAccess,
         purchase: @escaping () -> Void, exit: @escaping () -> Void) {
        self.mode = mode
        self.nearby = nearby
        self.access = access
        self.purchase = purchase
        self.exit = exit
        _local = State(initialValue: mode == .computer ? access.unfinishedPractice ?? GomokuMatch() : GomokuMatch())
    }

    @State private var prompt: Prompt?
    @State private var resignRevision: Int?
    @State private var moveFailed = false
    @State private var flipped = false
    @State private var history: GomokuHistory?
    @Environment(\.scenePhase) private var scenePhase

    private enum Prompt { case leave, resign }
    private var online: Bool { mode == .nearby }
    private var board: GomokuGame { online ? nearby.snapshot?.game?.board ?? GomokuGame() : local.board }
    private var proposal: BoardAgreement.Proposal? { online ? nearby.snapshot?.game?.proposal : local.proposal }
    private var supportsUndo: Bool {
        guard online else { return true }
        return nearby.isHost ? nearby.allGuestsSupport(GomokuMatch.undoFeature) :
            nearby.snapshot?.game?.supportsUndo == true
    }
    private var activeSeat: Int? {
        guard let color = board.turn else { return nil }
        return color == .black ? board.blackSeat : 1 - board.blackSeat
    }
    private var computerTurn: Bool { mode == .computer && activeSeat == 1 }
    private var finished: Bool { board.outcome != .playing }
    private var connected: Bool {
        !online || ((nearby.isHost || nearby.status == .joined) && nearby.snapshot?.phase == .playing)
    }
    private var canPlay: Bool {
        guard !finished, connected, !computerTurn, history == nil else { return false }
        return !online || (nearby.snapshot?.canAct == true && !nearby.pendingAction)
    }

    private var toolbar: some View {
        HStack {
            Button {
                if mode == .computer || finished || (!online && board.moves.isEmpty) { exit() } else { prompt = .leave }
            } label: {
                Label("返回", systemImage: "chevron.left").frame(minHeight: 44)
            }
            .accessibilityIdentifier("match-leave")
            Spacer()
            Text(mode.label).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Spacer()
            Button { flipped.toggle() } label: {
                Label("翻转棋盘", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityIdentifier("flip-board")
            Button { history = GomokuHistory(moves: board.moves, flipped: flipped) } label: {
                Label("复盘", systemImage: "clock.arrow.circlepath")
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityIdentifier("review-board")
            .disabled(board.moves.isEmpty)
        }
    }

    private var singlePane: some View {
        VStack(spacing: 8) {
            toolbar
            GeometryReader { bounds in
                if bounds.size.width > bounds.size.height * 1.25 && bounds.size.width > 560 {
                    HStack(spacing: 20) {
                        surface.frame(maxWidth: min(bounds.size.width * 0.62, bounds.size.height))
                        ScrollView { VStack(spacing: 18) { status; actions }.padding(.vertical) }
                            .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            status
                            surface
                            actions
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: 700)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var layout: some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            GeometryReader { geometry in
                if geometry.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed).contains(where: { region in
                    guard region.isActive else { return false }
                    let bounds = CGRect(origin: .zero, size: geometry.size)
                    let split = region.frame.intersection(bounds)
                    guard !split.isEmpty else { return false }
                    if split.width > split.height {
                        return min(split.minY, bounds.maxY - split.maxY) >= 44
                    }
                    return min(split.minX, bounds.maxX - split.maxX) >= 44
                }) {
                    ArrangementView {
                        surface.padding(16)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("folded-board")
                    } secondary: {
                        ScrollView {
                            VStack(spacing: 18) {
                                toolbar
                                status
                                actions
                            }
                            .padding(16)
                        }
                        .accessibilityIdentifier("folded-controls")
                    }
                    .arrangementViewStyle(.split)
                } else {
                    singlePane
                }
            }
        } else {
            singlePane
        }
        #else
        singlePane
        #endif
    }

    var body: some View {
        layout
        .sheet(item: $history) { GomokuReplay(history: $0) }
        .onChange(of: nearby.snapshot?.revision) {
            if online && prompt == .resign { prompt = nil }
        }
        .onChange(of: board.lastMove) {
            guard UIAccessibility.isVoiceOverRunning, let point = board.lastMove else { return }
            let position = String(localized: "第 \(point.row + 1) 行，第 \(point.column + 1) 列")
            UIAccessibility.post(notification: .announcement, argument: position)
        }
        .alert("确认认输？", isPresented: showing(.resign)) {
            Button("认输", role: .destructive) {
                guard !finished, !online || nearby.snapshot?.revision == resignRevision else { return }
                play(.resign)
            }
            .accessibilityIdentifier("confirm-resign")
            Button("取消", role: .cancel) {}
        }
        .alert("离开棋局？", isPresented: showing(.leave)) {
            Button("离开", role: .destructive, action: exit)
            Button("取消", role: .cancel) {}
        } message: {
            if online && nearby.isHost { Text("离开会结束所有人的棋局。") }
            else { Text("离开后将无法继续这局棋。") }
        }
        .task(id: computerTurn && scenePhase == .active) {
            guard computerTurn, scenePhase == .active else { return }
            do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
            let start = local.board
            let decision = await Task.detached(priority: .userInitiated) { start.computerMove() }.value
            guard !Task.isCancelled, start == local.board, let decision else { return }
            play(.place(decision))
        }
    }

    private func showing(_ value: Prompt) -> Binding<Bool> {
        Binding { prompt == value } set: { if !$0 { prompt = nil } }
    }

    private var status: some View {
        VStack(spacing: 10) {
            Text("五子棋").font(.subheadline.bold()).foregroundStyle(.secondary)
            if finished {
                Text(result)
                    .font(.title.bold()).accessibilityIdentifier("gomoku-outcome")
                    .accessibilityValue(stoneName(board.winner))
            } else {
                Text(board.turn == .black ? "黑棋落子" : "白棋落子")
                    .font(.title.bold()).accessibilityIdentifier("gomoku-turn")
                    .accessibilityValue(stoneName(board.turn))
            }
            HStack(spacing: 16) {
                participant(.black)
                Text("第 \(board.moves.count) 手").monospacedDigit().foregroundStyle(.secondary)
                participant(.white)
            }
            .font(.subheadline)
            if online {
                if nearby.canRetry || nearby.status == .reconnecting {
                    if nearby.error == .checkpointFailed {
                        Text("存档操作失败，棋局已暂停。请解锁设备后重试。")
                    } else if !nearby.isHost && nearby.canRetry {
                        Text("未找到房主。请让房主在附近恢复棋局后重试。")
                    }
                    NearbyReconnectControls(session: nearby, labels: boardLobbyLabel)
                } else if nearby.snapshot?.phase == .paused {
                    Text("棋局暂停，等待对方返回")
                    if nearby.isHost { VacancyControls(session: nearby) }
                } else if !finished && nearby.pendingAction {
                    Text("正在确认落子…")
                } else if !finished {
                    Text(canPlay ? "轮到你了" : "等待对方落子")
                }
            }
            if moveFailed || (online && nearby.error == .moveRejected) {
                Text("操作未生效，请根据当前棋盘重试。").foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var result: LocalizedStringKey {
        switch board.outcome {
        case .won(let color): color == .black ? "黑棋获胜" : "白棋获胜"
        case .resigned(let color): color == .black ? "黑棋认输，白棋获胜" : "白棋认输，黑棋获胜"
        case .draw: "和棋"
        case .playing: "对弈中"
        }
    }

    private func stoneName(_ stone: GomokuStone?) -> Text {
        switch stone {
        case .black: Text("黑子")
        case .white: Text("白子")
        case nil: Text("和棋")
        }
    }

    private func participant(_ stone: GomokuStone) -> some View {
        let seat = stone == .black ? board.blackSeat : 1 - board.blackSeat
        return HStack(spacing: 6) {
            Circle().fill(stone == .black ? Color.black : .white)
                .overlay(Circle().stroke(.gray, lineWidth: 0.6))
                .frame(width: 15, height: 15)
                .accessibilityLabel(stoneName(stone))
            switch mode {
            case .nearby:
                if nearby.snapshot?.viewer == seat { Text("你") }
                else { Text(verbatim: nearby.snapshot?.seats.first { $0.id == seat }?.name ?? "—") }
            case .local: Text("棋手 \(seat + 1)")
            case .computer: Text(seat == 0 ? "你" : "电脑")
            }
        }
        .lineLimit(2)
        .fontWeight(board.turn == stone ? .bold : .regular)
        .accessibilityElement(children: .combine)
    }

    private var surface: some View {
        GomokuBoard(game: board, enabled: canPlay, flipped: flipped) { point in
            guard canPlay else { return }
            play(.place(point))
        }
        .shadow(color: .black.opacity(0.15), radius: 9, y: 5)
    }

    @ViewBuilder private var actions: some View {
        if finished {
            if !online || nearby.isHost {
                Button("再来一局") {
                    do {
                        if online, let game = nearby.hostRoom?.game {
                            guard access.authorizeHosting() else { purchase(); return }
                            try nearby.rematch(game: game.nextRound())
                        } else if !online {
                            let next = try local.nextRound()
                            if mode == .computer && !access.beginRound(next) { purchase(); return }
                            local = next
                        }
                        moveFailed = false
                    } catch { moveFailed = true }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("gomoku-rematch")
                Text("下一局交换黑白").font(.footnote).foregroundStyle(.secondary)
            } else if nearby.status == .joined {
                Text("等待房主再开一局").foregroundStyle(.secondary)
            }
        } else {
            Text(computerTurn ? "电脑思考中…" : "轻点选位，再点一次落子")
                .font(.callout).foregroundStyle(.secondary)
            let layout = proposal == nil ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout())
            layout {
                undoControls
                Button("认输", role: .destructive) {
                    resignRevision = nearby.snapshot?.revision
                    prompt = .resign
                }
                .accessibilityIdentifier("gomoku-resign")
            }
            .buttonStyle(.bordered).controlSize(.large)
            .disabled(!connected || (online && nearby.pendingAction))
        }
    }

    @ViewBuilder private var undoControls: some View {
        if mode == .computer {
            Button("悔棋") {
                do {
                    try local.undoPracticeTurn()
                    access.recordRound(local)
                    moveFailed = false
                } catch { moveFailed = true }
            }
            .disabled(computerTurn || board.moves.count < 2)
            .accessibilityIdentifier("undo-move")
        } else if let proposal {
            if online && nearby.snapshot?.viewer == proposal.requester {
                Button("撤回请求") { play(.agreement(.decline(proposal.id))) }
                    .accessibilityIdentifier("withdraw-undo")
            } else {
                Text("对方想撤回上一手。")
                HStack {
                    Button("同意悔棋") { play(.agreement(.accept(proposal.id))) }
                        .accessibilityIdentifier("accept-undo")
                    Button("拒绝") { play(.agreement(.decline(proposal.id))) }
                        .accessibilityIdentifier("decline-undo")
                }
            }
        } else if let activeSeat, supportsUndo {
            Button("请求悔棋") { play(.agreement(.request(.undo)), localSeat: 1 - activeSeat) }
                .disabled(board.moves.isEmpty || (online && nearby.snapshot?.viewer == activeSeat))
                .accessibilityIdentifier("request-undo")
        }
    }

    private func play(_ move: GomokuMatch.Move, localSeat: Int? = nil) {
        do {
            if online {
                try nearby.submit(move)
            } else if let activeSeat {
                if case .resign = move, mode == .computer {
                    try local.apply(move, by: 0)
                } else {
                    try local.apply(move, by: localSeat ?? activeSeat)
                }
                if mode == .computer { access.recordRound(local) }
            }
            moveFailed = false
        } catch { moveFailed = true }
    }
}

#Preview {
    GomokuTable(mode: .local, nearby: .init(service: BoardInvite.service, gameID: "gomoku"),
                access: BoardAccess(keychainService: nil), purchase: {}, exit: {})
}
