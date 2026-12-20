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
        WindowGroup { CardGamesRoot(access: access) }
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
    @State private var resultNames: [String]?
    @State private var failure: LocalizedStringKey?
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
        guard phase == .active, !confirmLeave, preview == nil, !showRules else { return false }
        return !online || (session.snapshot?.phase == .playing &&
            (session.isHost || session.status == .joined) && !session.pendingAction)
    }

    private var names: [String] {
        if online, let snapshot = session.snapshot {
            if snapshot.phase == .finished, let resultNames { return resultNames }
            return snapshot.seats.map { seat in
                if seat.id == snapshot.viewer { return String(localized: "你") }
                if seat.status == .computer, let count = snapshot.game?.humanCount {
                    return String(localized: "电脑 \(seat.id - count + 1)")
                }
                return CardNickname.label(for: seat, among: snapshot.seats)
            }
        }
        return [String(localized: "你")] + (1...3).map { String(localized: "电脑 \($0)") }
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
        .onChange(of: session.snapshot?.phase) {
            if session.snapshot?.phase == .finished { resultNames = names }
            else { resultNames = nil }
        }
        .alert("无法读取陪练存档", isPresented: $replacePractice) {
            Button("开始新牌局", role: .destructive) { begin(CardMatch(humanCount: 1)) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("你可以更新应用后重试。新牌局会替换原存档，并按当前方案计入陪练次数。")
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
        }
        .onChange(of: access.busy) { if !access.busy { presentInvitation() } }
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
                    if online && view.winner == nil { confirmLeave = true }
                    else { leave() }
                } label: { Label("返回", systemImage: "chevron.left") }
                    .accessibilityIdentifier("card-leave")
                Spacer()
                Text("大老二").font(.headline)
                Spacer()
                Button { showRules = true } label: {
                    Label("玩法", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("card-rules")
            }
            .frame(minHeight: 44).padding(.horizontal)
            if online {
                connection
            }
            BigTwoTable(view: view, names: names, canPlay: ready && view.canAct) { move in
                guard ready && view.canAct, self.position == position else { return }
                submit(move)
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
    }

    @ViewBuilder private var connection: some View {
        if session.canRetry || session.status == .reconnecting {
            if session.error == .checkpointFailed {
                Text("存档不可用。请解锁设备并重试。")
            }
            NearbyReconnectControls(session: session, labels: cardLobbyLabel)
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

    private var botJob: ComputerTurn? {
        guard ready, !online || session.isHost, let position,
              let seat = position.visible.turn, seat >= position.humanCount else { return nil }
        return ComputerTurn(room: session.snapshot?.roomID, revision: session.snapshot?.revision ?? 0,
                            hand: position.visible.handNumber, move: position.visible.moveCount, seat: seat)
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
        case .fresh: begin(CardMatch(humanCount: 1))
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
        guard session.leave() else { failure = "存档不可用。请解锁设备并重试。"; return }
        invitation = nil
        local = nil
        mode = .home
    }

    private func presentInvitation() {
        guard let id = queued, !access.busy else { return }
        if purchase { purchase = false; return }
        if showRules { showRules = false; return }
        confirmLeave = false
        replacePractice = false
        queued = nil
        if mode == .home || (online && session.status == .browsing) { open(id) }
        else { preview = CardInvitation(id: id) }
    }

    private func open(_ id: UUID) {
        guard session.leave() else { failure = "存档不可用。请解锁设备并重试。"; return }
        invitation = id
        local = nil
        mode = .nearby
        session.browse()
    }
}
