import GoCore
import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI
import JunqiCore

@main
struct BoardGamesApp: App {
    @State private var access = BoardAccess.forApp()

    var body: some Scene {
        WindowGroup {
            GameLanguageHost(.board) { invitation in
                BoardGamesRoot(access: access, initialURL: invitation)
            }
        }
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
    var initialURL: URL? = nil
    @State private var showPurchase = false
    @State private var replacePractice = false
    @State private var mode: MatchMode?
    @State private var invitation: UUID?
    @State private var pending: BoardInvitation?
    @State private var queuedInvitation: UUID?
    @State private var players = 2
    @AppStorage("go.size") private var goSize = GoSize.nine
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
                BoardHome(title: $selected, players: $players, variant: $variant, goSize: $goSize,
                          savedSeats: access.practice(selected, variant: variant, goSize: goSize)?.seatCount,
                          purchase: { showPurchase = true }) { choice in
                    guard choice == .computer else { mode = choice; return }
                    switch access.practiceState(selected, variant: variant, goSize: goSize) {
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
                               variant: variant, goSize: goSize, authorizeHost: authorizeHosting, exit: goHome)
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
        .onChange(of: initialURL, initial: true) { _, url in
            guard let url, let id = BoardInvite.id(from: url), id != nearby.snapshot?.roomID else { return }
            queuedInvitation = id
            presentInvitation()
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
        return BoardTable(title: title, mode: mode, players: players, variant: variant, goSize: goSize, nearby: nearby, access: access,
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
        let round = selected.newRound(players: players, computers: players - 1, variant: variant, goSize: goSize)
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
        case .go: "围棋"
        case .chess: "国际象棋"
        case .xiangqi: "中国象棋"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .gomoku: "五子棋 · 2 人"
        case .star: "跳棋"
        case .junqi: "军棋"
        case .go: "围棋 · 2 人"
        case .chess: "国际象棋 · 2 人"
        case .xiangqi: "中国象棋 · 2 人"
        }
    }

    var rules: LocalizedStringKey {
        switch self {
        case .go: "黑先，白贴 7.5 目。气尽的棋子会被提走，禁止自杀和重复棋形。双方连续停一手后，点选整块死子，双方确认后按活子和围空计分。有争议可继续对弈。"
        case .chess: "白方先行，不计时。将死获胜。无子可动且未被将军、子力不足、三次重复局面或触发五十回合规则时和棋。"
        case .junqi: "沿公路走一步，铁路可直行多步，工兵可转弯。炸弹同归于尽，工兵可排雷。夺旗获胜。"
        case .gomoku: "15 × 15，自由规则。黑棋先行，五子或以上连线即胜。"
        case .star: "相邻移一步，或跳过相邻棋子。选择落点即可连跳。先把十枚棋子全部移到对面营地者获胜。"
        case .xiangqi: "红方先行。将死或困毙对手即胜。三次重复局面时，单方长将或长捉判负，否则和棋。连续 120 手未吃子也判和。"
        }
    }
}

#Preview { BoardGamesRoot(access: BoardAccess(keychainService: nil)) }
