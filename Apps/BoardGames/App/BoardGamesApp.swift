import GomokuCore
import PlayTogetherAccess
import PlayTogetherKit
import SwiftUI
import XiangqiCore
import StarCore
import JunqiCore
import ChessCore

@main
struct BoardGamesApp: App {
    @State private var access = BoardAccess.forApp()

    var body: some Scene {
        WindowGroup { BoardGamesRoot(access: access) }
    }
}

enum MatchMode: Hashable {
    case computer, local, nearby

    var label: LocalizedStringKey {
        switch self {
        case .computer: "电脑陪练"
        case .local: "同屏对弈"
        case .nearby: "附近对弈"
        }
    }
}

extension Color {
    static let jade = Color(red: 0.07, green: 0.39, blue: 0.33)
}

struct BoardGamesRoot: View {
    let access: BoardAccess
    @State private var showPurchase = false
    @State private var replacePractice = false
    @State private var mode: MatchMode?
    @State private var invitation: UUID?
    @State private var pending: BoardInvitation?
    @State private var queuedInvitation: UUID?
    @State private var players = 2
    @State private var variant: JunqiVariant = .flip
    @State private var selected: BoardTitle = .gomoku
    @State private var nearby = GroupSession.forGroups(
        recovery: .keychain(service: (Bundle.main.bundleIdentifier ?? BoardPolicy.productNamespace) + ".host",
                            rulesVersion: "1")
    )
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    private var hostedTest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            switch mode {
            case .none:
                BoardHome(title: $selected, players: $players, variant: $variant,
                          savedSeats: access.practice(selected, variant: variant)?.seatCount,
                          purchase: { showPurchase = true }) { choice in
                    guard choice == .computer else { mode = choice; return }
                    switch access.practiceState(selected, variant: variant) {
                    case .fresh: beginPractice()
                    case .saved: mode = .computer
                    case .unreadable: replacePractice = true
                    }
                }
            case .nearby:
                if let state = nearby.snapshot?.game {
                    if state.position != nil {
                        table(.nearby)
                            .id(state.roundID)
                    } else {
                        GroupWaiting(session: nearby, exit: goHome)
                    }
                } else {
                    BoardLobby(session: nearby, invitation: $invitation, title: $selected, players: $players,
                               variant: variant, authorizeHost: authorizeHosting, exit: goHome)
                }
            case .local, .computer:
                if let mode { table(mode) }
            }
        }
        .tint(scheme == .dark ? .mint : .jade)
        .alert("无法读取陪练存档", isPresented: $replacePractice) {
            Button("开始新棋局", role: .destructive, action: beginPractice)
            Button("取消", role: .cancel) {}
        } message: {
            Text("新棋局会替换原存档，并按当前方案计入陪练次数。")
        }
        .sheet(isPresented: $showPurchase, onDismiss: presentInvitation) {
            BoardPurchaseView(access: access)
        }
        .onChange(of: replacePractice) { _, showing in
            if !showing { presentInvitation() }
        }
        .onChange(of: access.busy) { _, busy in
            if !busy { presentInvitation() }
        }
        .task {
            guard !hostedTest else { return }
            await access.start()
        }
        .onChange(of: phase) { _, new in
            if new == .active {
                nearby.foreground()
                access.refreshClock()
                if !hostedTest { Task { await access.refreshEntitlements() } }
            }
            if new == .background { nearby.background() }
        }
        .onOpenURL { url in
            guard let id = BoardInvite.id(from: url), id != nearby.snapshot?.roomID else { return }
            queuedInvitation = id
            presentInvitation()
        }
        .sheet(item: $pending) { invitation in
            BoardInvitePreview(id: invitation.id, endsRoom: nearby.isHost) {
                guard invitation.id == pending?.id, invitation.id != nearby.snapshot?.roomID else { return }
                openInvite(invitation.id)
            }
            .id(invitation.id)
            .presentationDetents([.medium, .large])
        }
    }

    private func table(_ mode: MatchMode) -> some View {
        let title = mode == .nearby ? nearby.snapshot?.game?.position?.title ?? selected : selected
        return BoardTable(title: title, mode: mode, players: players, variant: variant, nearby: nearby, access: access,
                          purchase: { showPurchase = true }, exit: goHome)
            .id(title)
            .onAppear { selected = title }
    }

    private func authorizeHosting() -> Bool {
        guard access.authorizeHosting() else {
            showPurchase = true
            return false
        }
        return true
    }

    private func presentInvitation() {
        guard !access.busy, !replacePractice, let id = queuedInvitation else { return }
        if showPurchase {
            showPurchase = false
            return
        }
        queuedInvitation = nil
        guard id != nearby.snapshot?.roomID else { return }
        if mode == nil || (mode == .nearby && nearby.status == .browsing) {
            openInvite(id)
        } else {
            pending = BoardInvitation(id: id)
        }
    }

    private func openInvite(_ id: UUID) {
        guard nearby.leave() else { return }
        invitation = id
        mode = .nearby
        nearby.browse()
    }

    private func beginPractice() {
        let round = selected.newRound(players: players, computers: players - 1, variant: variant)
        if access.beginRound(round) { mode = .computer }
        else { showPurchase = true }
    }

    private func goHome() {
        guard nearby.leave() else { return }
        invitation = nil
        mode = nil
    }
}

extension BoardTitle {
    var name: LocalizedStringKey {
        switch self {
        case .gomoku: "五子棋"
        case .star: "跳棋"
        case .junqi: "军棋"
        case .chess: "国际象棋"
        case .xiangqi: "中国象棋"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .gomoku: "五子棋 · 2 人"
        case .star: "跳棋"
        case .junqi: "军棋"
        case .chess: "国际象棋 · 2 人"
        case .xiangqi: "中国象棋 · 2 人"
        }
    }

    var rules: LocalizedStringKey {
        switch self {
        case .chess: "白方先行，不计时。将死获胜。无子可动且未被将军、子力不足、三次重复局面或触发五十回合规则时和棋。"
        case .junqi: "沿公路走一步，铁路可直行多步，工兵可转弯。炸弹同归于尽，工兵可排雷。夺旗获胜。"
        case .gomoku: "15 × 15，自由规则。黑棋先行，五子或以上连线即胜。"
        case .star: "相邻移一步，或跳过相邻棋子，可连续跳。确认后轮到下一位。先把十枚棋子全部移到对面营地者获胜。"
        case .xiangqi: "红方先行。将死或困毙对手即胜。三次重复局面时，单方长将或长捉判负，否则和棋。连续 120 手未吃子也判和。"
        }
    }
}

private struct BoardHome: View {
    @Binding var title: BoardTitle
    @Binding var players: Int
    @Binding var variant: JunqiVariant
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("chess.difficulty") private var difficulty = ChessDifficulty.medium
    @AppStorage("board.sounds") private var sounds = true
    let savedSeats: Int?
    let purchase: () -> Void
    let select: (MatchMode) -> Void

    private var practiceHint: LocalizedStringKey {
        guard let savedSeats else { return "独自练习，随时开局" }
        if title == .star { return "继续上次的 \(savedSeats) 人棋局" }
        return "继续上次的棋局"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.3x3.square")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("同桌棋院").font(.title3.weight(.semibold))
                    Spacer()
                    Button(action: purchase) {
                        Text("完整版")
                            .font(.subheadline.bold())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("board-access")
                }
                let picker = Picker("选择棋类", selection: $title) {
                    ForEach(BoardTitle.allCases, id: \.self) { game in
                        Text(game.name).tag(game).accessibilityIdentifier("choose-" + game.rawValue)
                    }
                }
                .accessibilityIdentifier("board-picker")
                if locale.language.languageCode?.identifier == "zh" && !textSize.isAccessibilitySize {
                    picker.pickerStyle(.segmented)
                } else {
                    LabeledContent("选择棋类") { picker.labelsHidden().pickerStyle(.menu) }
                }
                BoardCover(title: title)
                    .allowsHitTesting(false)
                if title == .star { PlayerCountControl(players: $players) }
                if title == .junqi { JunqiChoice(variant: $variant) }
                if title == .chess {
                    Picker("陪练难度", selection: $difficulty) {
                        Text("入门").tag(ChessDifficulty.easy)
                        Text("标准").tag(ChessDifficulty.medium)
                        Text("进阶").tag(ChessDifficulty.hard)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("chess-difficulty")
                }
                VStack(spacing: 12) {
                    action(.nearby, icon: "person.2.wave.2", hint: "扫码或输入邀请码", id: "nearby")
                    if title != .junqi || variant == .flip {
                        action(.local, icon: "person.2", hint: title == .star || title == .junqi ? "大家轮流走棋" : "两个人轮流落子", id: "local")
                    }
                    action(.computer, icon: "cpu", hint: practiceHint, id: "computer")
                }
                Text(title == .gomoku ?
                     "黑棋先行，首手不限位置。横、竖或斜线连成五子或以上即胜，无禁手。棋盘下满仍未分胜负则和棋。再来一局时交换黑白。" : title.rules)
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
                Toggle("落子音效", isOn: $sounds)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("board-sounds")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func action(_ mode: MatchMode, icon: String, hint: LocalizedStringKey, id: String) -> some View {
        Button { select(mode) } label: {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.title2).frame(width: 32)
                    .foregroundStyle(mode == .nearby ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.label).font(.headline)
                    Text(hint).font(.subheadline).opacity(0.78)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).opacity(0.65)
            }
            .foregroundStyle(mode == .nearby ? Color.white : .primary)
            .padding(.horizontal, 20).padding(.vertical, 15)
            .background(mode == .nearby ? Color.jade : Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode-" + id)
    }
}

private struct BoardCover: View {
    let title: BoardTitle
    private var subtitle: LocalizedStringKey {
        switch title {
        case .gomoku: "15 × 15   ·   自由规则"
        case .xiangqi: "九路十行   ·   家庭规则"
        case .star: "六角星盘   ·   2 至 6 人"
        case .chess: "八行八列   ·   白方先行"
        case .junqi: "铁路布阵   ·   2 或 4 人"
        }
    }
    private static let example: GomokuGame = {
        var value = GomokuGame()
        for (r, c) in [(7, 7), (8, 7), (6, 6), (6, 8), (8, 8), (9, 9), (5, 5), (4, 4), (7, 6)] {
            if let color = value.turn { value.place(.init(row: r, column: c), by: color) }
        }
        return value
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.name).font(.system(.largeTitle, design: .serif).bold())
            Text(subtitle).font(.callout.weight(.medium))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .padding(22)
        .background {
            LinearGradient(stops: [.init(color: Color(red: 0.04, green: 0.19, blue: 0.16), location: 0.22),
                                   .init(color: .clear, location: 0.84)], startPoint: .leading, endPoint: .trailing)
        }
        .background(alignment: .trailing) {
            Group {
                if title == .gomoku {
                    GomokuBoard(game: Self.example, enabled: false, place: { _ in })
                } else if title == .chess {
                    ChessBoard(game: ChessGame(), flipped: false, allowsInput: false,
                               selection: .constant(ChessSelection())) { _ in }
                } else if title == .junqi {
                    JunqiCoverBoard()
                } else if title == .star {
                    StarBoardView(game: StarGame(seatCount: 6) ?? StarGame(), orientation: 0,
                                  allowsInput: false, selection: .constant(StarSelection()), showsCampNumbers: false)
                } else {
                    XiangqiBoard(game: XiangqiGame(), flipped: false, allowsInput: false,
                                 selection: .constant(XiangqiSelection())) { _ in }
                }
            }
                .frame(width: 380, height: 380).scaleEffect(1.18).rotationEffect(.degrees(-14))
                .offset(x: 115, y: title == .chess ? -114 : 0)
                .allowsHitTesting(false).accessibilityHidden(true)
                .overlay(LinearGradient(colors: [.clear, Color.black.opacity(0.08)], startPoint: .top, endPoint: .bottom))
        }
        .background(Color(red: 0.05, green: 0.20, blue: 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

#Preview { BoardGamesRoot(access: BoardAccess(keychainService: nil)) }
