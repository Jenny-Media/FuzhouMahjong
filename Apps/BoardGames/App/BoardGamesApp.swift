import BoardKit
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
    @State private var preferredMode = MatchMode.computer
    @State private var setup = false
    @State private var joinRequest = BoardJoinRequest.browse(nil)
    @State private var initialRound: BoardRound?
    @State private var history: BoardHistory?
    @State private var localID = UUID()
    private struct RoomRequest: Identifiable {
        let id = UUID()
        let round: BoardRound
    }
    @State private var roomRequest: RoomRequest?
    @State private var hostSave = BoardHostSave()
    @State private var hostError: LocalizedStringKey?
    @State private var purchaseAfterRecovery = false
    @AppStorage(BoardTitle.star.difficultyKey) private var level = BoardDifficulty.medium
    @State private var mode: MatchMode?
    @State private var invitation: UUID?
    @State private var pending: BoardInvitation?
    @State private var queuedInvitation: UUID?
    @State private var players = 2
    @AppStorage("go.size") private var goSize = GoSize.nine
    @State private var variant: JunqiVariant = .flip
    // A reused UI test install can already have a host preference and a recoverable room.
    private static let hostTestSuffix: String = {
        #if DEBUG
        if let run = ProcessInfo.processInfo.environment["BOARD_HOST_TEST"] { return ".test." + run }
        #endif
        return ""
    }()
    @AppStorage("board.lastHostedTitle" + BoardGamesRoot.hostTestSuffix)
    private var lastHostedTitle = BoardTitle.gomoku
    @State private var selected: BoardTitle = .gomoku
    @State private var nearby = GroupSession.forGroups(
        recovery: .keychain(
            service: (Bundle.main.bundleIdentifier ?? BoardPolicy.productNamespace) + ".host" + BoardGamesRoot.hostTestSuffix,
            rulesVersion: "1"
        )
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
                          mode: $preferredMode, hostSave: hostSave, resumeRoom: resumeRoom, discardRoom: discardRoom,
                          create: { createRoom(defaultHostedRound) }, access: access,
                          purchase: { showPurchase = true }, join: joinRoom, launch: launch, setup: $setup)
                    .onAppear { if !hostedTest { hostSave.refresh(nearby) } }
            case .nearby:
                if let snapshot = nearby.snapshot, snapshot.unified != nil, snapshot.game?.position == nil {
                    UnifiedRoomHall(session: nearby, access: access, exit: goHome, history: $history)
                } else if let state = nearby.snapshot?.game {
                    if state.position != nil {
                        table(.nearby)
                            .id(state.roundID)
                    } else {
                        GroupWaiting(session: nearby, exit: goHome)
                    }
                } else {
                    BoardLobby(session: nearby, invitation: $invitation, request: joinRequest,
                               authorizeHost: authorizeHosting, exit: goHome)
                }
            case .local, .computer:
                if let mode { table(mode).id(localID) }
            }
        }
        .tint(scheme == .dark ? .mint : .jade)
        .task(id: botJob) { await runComputer() }
        // Keep the sheet and its scroll position above both the table and the waiting hall.
        .sheet(item: $history) { $0.replay }
        .onChange(of: nearby.snapshot?.game?.roundID) {
            if nearby.snapshot?.game?.position != nil { history = nil }
        }
        // Includes restored rooms and game changes. Guests never have a hostRoom.
        .onChange(of: nearby.hostRoom?.game.round.title) { _, title in
            if let title { lastHostedTitle = title }
        }
        .onChange(of: nearby.snapshot?.roomID) {
            history = nil
            if nearby.snapshot != nil {
                setup = false
                joinRequest = .browse(nil)
            }
        }
        .sheet(item: $roomRequest, onDismiss: {
            if mode == nil { hostSave.refresh(nearby) }
            if purchaseAfterRecovery {
                purchaseAfterRecovery = false
                showPurchase = true
            }
            presentInvitation()
        }) { request in
            recovery(request)
        }
        .alert(hostError ?? "无法打开棋局", isPresented: Binding(
            get: { hostError != nil }, set: { if !$0 { hostError = nil } }
        )) {
            Button("关闭", role: .cancel) {}
        }
        .sheet(isPresented: $showPurchase, onDismiss: presentInvitation) {
            BoardPurchaseView(access: access)
        }
        .onChange(of: access.busy) { _, busy in
            if !busy { presentInvitation() }
        }
        .task {
            guard !hostedTest, !BoardAccess.isolatedHostFixture else { return }
            await access.start()
        }
        .onChange(of: phase) { _, new in
            if new == .active {
                nearby.foreground()
                if mode == nil && roomRequest == nil && !hostedTest { hostSave.refresh(nearby) }
                access.refreshClock()
                if !hostedTest && !BoardAccess.isolatedHostFixture { Task { await access.refreshEntitlements() } }
            }
            if new == .background { nearby.background() }
        }
        .onChange(of: initialURL, initial: true) { _, url in
            if !hostedTest { BoardNickname.prepareStoredName() }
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
            BoardInvitePreview(id: invitation.id, inRoom: nearby.snapshot != nil) {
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
                          initialRound: mode == .nearby ? nil : initialRound, launch: launch, history: $history,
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
        guard !access.busy, let id = queuedInvitation else { return }
        if roomRequest != nil {
            roomRequest = nil
            return
        }
        if showPurchase {
            showPurchase = false
            return
        }
        queuedInvitation = nil
        guard id != nearby.snapshot?.roomID else { return }
        history = nil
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

    private func joinRoom(_ request: BoardJoinRequest) {
        joinRequest = request
        mode = .nearby
        nearby.browse()
    }

    private func launch(_ choice: MatchMode, _ round: BoardRound) {
        guard mode != .nearby else { return }
        preferredMode = choice
        if choice == .nearby { createRoom(round); return }
        setup = false
        let rules = HomeRules(round)
        selected = round.title
        if selected == .go { goSize = rules.goSize }
        if selected == .star { players = rules.players }
        if selected == .junqi && choice != .local { variant = rules.variant }
        initialRound = round
        localID = UUID()
        mode = choice
    }

    private var defaultHostedRound: BoardRound {
        GroupSetup(lastHostedTitle, players: players, variant: variant, goSize: goSize).round
    }

    private func discardRoom(_ preview: BoardHostSave) {
        guard hostSave.matches(preview, in: nearby) else {
            hostError = "存档已变更或暂时不可用，请重新选择。"
            return
        }
        do {
            try nearby.discardSavedHost()
            hostSave.refresh(nearby)
        } catch {
            hostSave.failed(error)
            hostError = "存档已变更或暂时不可用，请重新选择。"
        }
    }

    private func resumeRoom(_ preview: BoardHostSave) {
        if preview.issue != nil {
            hostSave.refresh(nearby)
            if hostSave.issue != nil { roomRequest = RoomRequest(round: defaultHostedRound) }
            return
        }
        guard hostSave.matches(preview, in: nearby) else {
            hostError = "存档已变更或暂时不可用，请重新选择。"
            return
        }
        guard hostSave.canResume(authorizeHost: authorizeHosting) else { return }
        do {
            try nearby.restoreHost()
            mode = .nearby
        } catch {
            hostSave.failed(error)
            roomRequest = RoomRequest(round: defaultHostedRound)
        }
    }

    private func createRoom(_ round: BoardRound) {
        // Resuming a game or viewing a result remains free after hosting access expires.
        hostSave.refresh(nearby)
        if hostSave.needsReview {
            roomRequest = RoomRequest(round: round)
            return
        }
        guard authorizeHosting() else { return }
        startRoom(round, replacing: false)
    }

    private func startRoom(_ round: BoardRound, replacing: Bool) {
        let name = BoardNickname.clean(UserDefaults.standard.string(forKey: BoardNickname.storageKey) ?? "")
        do {
            let room = try GameRoom<BoardGroup>.gathering(round, host: name)
            if replacing {
                try nearby.replaceSavedHost(room, name: name)
            } else {
                try nearby.host(room, name: name)
            }
            roomRequest = nil
            mode = .nearby
        } catch NearbyRoomError.checkpointExists where !replacing {
            hostSave.refresh(nearby)
            roomRequest = RoomRequest(round: round)
        } catch {
            if roomRequest != nil {
                hostSave.failed(error)
            } else if error as? NearbyRoomError == .checkpointFailed {
                hostError = "存档不可用。请解锁设备后重试。"
            } else {
                hostError = "无法创建棋局，请检查本地网络权限。"
            }
        }
    }

    private func recovery(_ request: RoomRequest) -> some View {
        let rules = HomeRules(request.round)
        return NavigationStack {
            List {
                BoardHostRestore(session: nearby, state: $hostSave, authorizeHost: {
                    guard access.authorizeHosting() else {
                        purchaseAfterRecovery = true
                        roomRequest = nil
                        return false
                    }
                    return true
                }, replacement: rules, resumed: {
                    roomRequest = nil
                    mode = .nearby
                }, create: { startRoom(request.round, replacing: $0) })
            }
            .navigationTitle("上次创建的房间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { roomRequest = nil }.accessibilityIdentifier("cancel-host-recovery")
                }
            }
            .onChange(of: phase) { if phase == .active { hostSave.refresh(nearby) } }
        }
        .tint(scheme == .dark ? .mint : .jade)
        .presentationDetents([.height(440), .large])
        .presentationBackground(Color.homePaper)
    }

    /// The host runs computer turns even while both human players are guests.
    private struct BotJob: Equatable {
        let epoch: UUID
        let revision: Int
        let seat: Int
        let level: BoardDifficulty
    }

    private var botJob: BotJob? {
        guard phase == .active, nearby.status == .hosting, let room = nearby.hostRoom,
              let state = room.unified, room.phase == .playing, case .player(let member) = room.game.turn,
              room.seats[member].status == .computer, let seat = room.game.membersBySeat.firstIndex(of: member)
        else { return nil }
        return BotJob(epoch: state.epoch, revision: state.playRevision, seat: seat, level: level)
    }

    private func runComputer() async {
        guard let job = botJob, let game = nearby.hostRoom?.game.round else { return }
        do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
        let decision = await Task.detached(priority: .userInitiated) { game.computerMove(difficulty: job.level) }.value
        guard !Task.isCancelled, job == botJob, let decision else { return }
        // A failed checkpoint puts the session into its recoverable paused state.
        try? nearby.submitBoardComputer(decision, at: job.seat, revision: job.revision)
    }

    private func goHome() {
        guard nearby.leave() else { return }
        if joinRequest.preferredTitle == nil { setup = false }
        joinRequest = .browse(nil)
        invitation = nil
        initialRound = nil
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
        case .go: "黑先，白贴 7.5 目。气尽的棋子会被提走，禁止自杀和重复棋形。双方连续停一手后开始计分。点选整块死子，再点可取消。每颗活子和每个仅由己方围住的空点各计 1 目，双方共有的空点不计分。白棋已加 7.5 目。双方确认后结束，有争议可继续对弈。"
        case .chess: "白方先行，不计时。将死获胜。无子可动且未被将军、子力不足、三次重复局面或触发五十回合规则时和棋。"
        case .junqi: "沿公路走一步，铁路可直行多步，工兵可转弯。炸弹同归于尽，工兵可排雷。夺旗获胜。"
        case .gomoku: "15 × 15，自由规则。黑棋先行，五子或以上连线即胜。"
        case .star: "相邻移一步，或跳过相邻棋子。选择落点即可连跳。先把十枚棋子全部移到对面营地者获胜。"
        case .xiangqi: "红方先行。将死或困毙对手即胜。三次重复局面时，单方长将或长捉判负，否则和棋。连续 120 手未吃子也判和。"
        }
    }
}

#Preview { BoardGamesRoot(access: BoardAccess(keychainService: nil)) }
