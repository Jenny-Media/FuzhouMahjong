import BigTwoCore
import CardKit
import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

@main
struct CardGamesApp: App {
    @State private var access = CardAccess.forApp()

    var body: some Scene {
        WindowGroup {
            GameLanguageHost(.cards) { invitation in
                CardGamesRoot(access: access, initialURL: invitation)
            }
        }
    }
}

extension CardAccess {
    static func forApp() -> CardAccess {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--isolated-practice"),
           let defaults = UserDefaults(suiteName: "CardGames.UITests." + UUID().uuidString) {
            return CardAccess(defaults: defaults, keychainService: nil)
        }
        #endif
        return CardAccess()
    }

    enum Practice {
        case fresh, saved(CardMatch), unreadable
        var resuming: Bool {
            if case .saved = self { return true }
            return false
        }
    }

    var practice: Practice {
        guard let data = archive.saves["big-two"] else { return .fresh }
        guard let match = try? JSONDecoder().decode(CardMatch.self, from: data),
              match.humanCount == 1 else { return .unreadable }
        return match.board.winner == nil ? .saved(match) : .fresh
    }
}

private enum Mode { case home, nearby, practice }

struct CardGamesRoot: View {
    let access: CardAccess
    var initialURL: URL? = nil
    @State private var mode = Mode.home
    @State private var local: CardMatch?
    @State private var session = CardSession.forCards(recovery: .keychain(
        service: (Bundle.main.bundleIdentifier ?? CardPolicy.productNamespace) + ".host",
        rulesVersion: "1"))
    @State private var invitation: UUID?
    @State private var queued: UUID?
    @State private var preview: CardInvitation?
    @State private var purchase = false
    @State private var showRules = false
    @State private var confirmLeave = false
    @State private var replacePractice = false
    @State private var failure: LocalizedStringKey?
    @State private var pending: MoveWindow<BigTwoMove, ComputerTurn>?
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    private var hostedTest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    private var online: Bool { mode == .nearby }
    private var position: CardPosition? {
        if online { return session.snapshot?.game }
        return mode == .practice ? local?.view(for: 0) : nil
    }

    private var ready: Bool {
        guard phase == .active, pending == nil, !confirmLeave, preview == nil, !showRules else { return false }
        return !online || (session.snapshot?.phase == .playing &&
            (session.isHost || session.status == .joined) && !session.pendingAction)
    }

    private var names: [String] {
        if online, let snapshot = session.snapshot {
            let roster = snapshot.resultSeats ?? snapshot.seats
            return roster.map { seat in
                if seat.id == snapshot.viewer { return GameLanguage.text("你") }
                if seat.status == .computer, let count = snapshot.game?.humanCount {
                    return GameLanguage.text("电脑 \(seat.id - count + 1)")
                }
                return CardNickname.label(for: seat, among: roster)
            }
        }
        return [GameLanguage.text("你")] + (1...3).map { GameLanguage.text("电脑 \($0)") }
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            if let position {
                table(position)
            } else if online {
                CardLobby(session: session, invitation: $invitation, authorize: authorize,
                          exit: leave, rules: { showRules = true })
            } else {
                CardHome(resuming: access.practice.resuming,
                         nearby: { mode = .nearby },
                         practice: start,
                         purchase: { purchase = true },
                         rules: { showRules = true })
            }
        }
        .tint(scheme == .dark ? .mint : Color.tableGreen)
        .sheet(isPresented: $purchase, onDismiss: presentInvitation) { CardPurchaseView(access: access) }
        .sheet(isPresented: $showRules, onDismiss: presentInvitation) { CardRules() }
        .sheet(item: $preview) { item in
            CardInvitePreview(id: item.id, endsRoom: session.isHost) {
                guard item.id == preview?.id, session.snapshot?.roomID != item.id else { return }
                open(item.id)
            }
            .id(item.id)
            .presentationDetents([.medium, .large])
        }
        .alert("无法读取陪练存档", isPresented: $replacePractice) {
            Button("开始新牌局", role: .destructive) { begin(CardMatch(humanCount: 1)) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("新牌局会替换原存档，并按当前方案计入陪练次数。")
        }
        .alert("离开牌局？", isPresented: $confirmLeave) {
            Button("离开", role: .destructive, action: leave)
            Button("取消", role: .cancel) {}
        } message: {
            if session.isHost { Text("离开会结束所有人的牌局。") }
            else { Text("离开后你的座位可能被替换。") }
        }
        .alert("操作未完成", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("关闭") { failure = nil }
        } message: {
            if let failure { Text(failure) }
        }
        .task { if !hostedTest { await access.start() } }
        .onChange(of: phase) {
            if phase == .active {
                session.foreground()
                access.refreshClock()
                if !hostedTest { Task { await access.refreshEntitlements() } }
            } else if phase == .background {
                session.background()
            }
            if phase != .active { pending = nil }
        }
        .onChange(of: session.snapshot?.revision) { if online { pending = nil } }
        .onChange(of: session.status) { if online && !session.isHost && session.status != .joined { pending = nil } }
        .onChange(of: access.busy) { if !access.busy { presentInvitation() } }
        .onChange(of: initialURL, initial: true) { _, url in
            guard let url, let id = CardInvite.id(from: url), id != session.snapshot?.roomID else { return }
            queued = id
            presentInvitation()
        }
        .onOpenURL { url in
            guard let id = CardInvite.id(from: url), session.snapshot?.roomID != id else { return }
            queued = id
            presentInvitation()
        }
    }

    private func table(_ position: CardPosition) -> some View {
        let view = position.visible
        return VStack(spacing: 6) {
            HStack {
                Button {
                    pending = nil
                    if online && view.winner == nil { confirmLeave = true }
                    else { leave() }
                } label: { Label("返回", systemImage: "chevron.left") }
                    .accessibilityIdentifier("card-leave")
                Spacer()
                if let pending {
                    QuickUndoButton(pending) {
                        guard self.pending?.id == pending.id else { return }
                        self.pending = nil
                    }
                } else {
                    Text("大老二").font(.headline)
                }
                Spacer()
                Button { showRules = true } label: {
                    Label("玩法", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("card-rules")
                .disabled(pending != nil)
            }
            .frame(minHeight: 44).padding(.horizontal)
            if online {
                connection
            }
            BigTwoTable(view: view, names: names, canPlay: ready && view.canAct, pending: pending?.play) { move in
                guard ready && view.canAct, self.position == position, let currentTurn else { return }
                switch move {
                case .play(let cards): guard view.canPlay(cards) else { return }
                case .pass: guard view.canPass else { return }
                }
                pending = MoveWindow(move, context: currentTurn,
                                     duration: UIAccessibility.isVoiceOverRunning ? .seconds(5) : .milliseconds(2_500))
            }
            if view.winner != nil {
                if !online || session.isHost {
                    Button("下一局", action: rematch)
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .accessibilityIdentifier("card-rematch")
                } else { Text("等待房主发牌").foregroundStyle(.secondary) }
            }
        }
        .task(id: botJob) { await playComputer() }
        .task(id: pending?.id) {
            guard let saved = pending else { return }
            do { try await Task.sleep(until: saved.deadline, clock: .continuous) } catch { return }
            guard !Task.isCancelled, let move = MoveWindow.takeDue(&pending, id: saved.id, context: currentTurn),
                  ready, self.position?.visible.canAct == true else { return }
            submit(move)
        }
    }

    @ViewBuilder private var connection: some View {
        if session.canRetry || session.status == .reconnecting {
            if session.error == .checkpointFailed {
                Text("存档不可用。请解锁设备并重试。")
            }
            NearbyReconnectControls(session: session, labels: cardLobbyLabel)
            if session.isHost, session.error == .unavailable, session.snapshot?.phase == .paused,
               !session.replacementRequests.isEmpty {
                VacancyControls(session: session)
            }
        } else if session.snapshot?.phase == .paused {
            Text("牌局暂停，等待牌友返回。")
            if session.isHost { VacancyControls(session: session) }
        } else if session.pendingAction {
            Text("正在确认出牌…")
        } else if session.error == .moveRejected {
            Text("出牌未生效，请重试。")
        }
    }

    private struct ComputerTurn: Equatable {
        let room: UUID?
        let revision: Int
        let hand: Int
        let move: Int
        let seat: Int
    }

    private var currentTurn: ComputerTurn? {
        guard let position, let seat = position.visible.turn else { return nil }
        return ComputerTurn(room: session.snapshot?.roomID, revision: session.snapshot?.revision ?? 0,
                            hand: position.visible.handNumber, move: position.visible.moveCount, seat: seat)
    }

    private var botJob: ComputerTurn? {
        guard ready, !online || session.isHost, let position,
              let turn = currentTurn, turn.seat >= position.humanCount else { return nil }
        return turn
    }

    private func playComputer() async {
        guard let job = botJob, let match = online ? session.hostRoom?.game : local else { return }
        let hand = match.view(for: job.seat).visible
        do { try await Task.sleep(for: .milliseconds(440)) } catch { return }
        let move = await Task.detached(priority: .userInitiated) { hand.computerMove() }.value
        guard !Task.isCancelled, job == botJob, let move else { return }
        if online {
            do { try session.submitCardComputer(move, at: job.seat, revision: job.revision) }
            catch { failure = "出牌未生效，请重试。" }
        } else {
            submit(move)
        }
    }

    private func submit(_ move: BigTwoMove) {
        do {
            if online {
                try session.submit(move)
            } else if var match = local, let seat = match.board.turn {
                try match.apply(move, by: seat)
                access.savePractice(key: "big-two", save: try JSONEncoder().encode(match))
                local = match
            }
        } catch { failure = "出牌未生效，请重试。" }
    }

    private func start() {
        switch access.practice {
        case .saved(let saved):
            local = saved
            mode = .practice
        case .fresh:
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--isolated-practice"), args.contains("--opening-pair") {
                begin(CardMatch(practiceSeed: 6))
                return
            }
            #endif
            begin(CardMatch(humanCount: 1))
        case .unreadable: replacePractice = true
        }
    }

    private func begin(_ match: CardMatch) {
        guard let save = try? JSONEncoder().encode(match) else { failure = "存档不可用。请解锁设备并重试。"; return }
        guard access.beginPractice(key: "big-two", save: save) else { purchase = true; return }
        local = match
        mode = .practice
    }

    private func rematch() {
        do {
            if online, let room = session.hostRoom {
                guard authorize() else { return }
                try session.rematch(game: room.game.nextRound())
            } else if !online, let local {
                begin(try local.nextRound())
            }
        } catch { failure = "无法开始下一局，请确认所有人已连接。" }
    }

    private func authorize() -> Bool {
        guard access.authorizeHosting() else { purchase = true; return false }
        return true
    }

    private func leave() {
        pending = nil
        guard session.leave() else { failure = "存档不可用。请解锁设备并重试。"; return }
        invitation = nil
        local = nil
        mode = .home
    }

    private func presentInvitation() {
        guard let id = queued, !access.busy else { return }
        pending = nil
        if purchase { purchase = false; return }
        if showRules { showRules = false; return }
        confirmLeave = false
        replacePractice = false
        queued = nil
        if mode == .home || (online && session.status == .browsing) { open(id) }
        else { preview = CardInvitation(id: id) }
    }

    private func open(_ id: UUID) {
        pending = nil
        guard session.leave() else { failure = "存档不可用。请解锁设备并重试。"; return }
        invitation = id
        local = nil
        mode = .nearby
        session.browse()
    }
}
