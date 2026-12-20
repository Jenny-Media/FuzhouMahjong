import GomokuCore
import PlayTogetherAccess
import PlayTogetherKit
import SwiftUI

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
    @State private var mode: MatchMode?
    @State private var invitation: UUID?
    @State private var pending: BoardInvitation?
    @State private var queuedInvitation: UUID?
    @State private var nearby = NearbyRoomSession<GomokuMatch>(
        service: BoardInvite.service, gameID: "gomoku",
        hostRecovery: .keychain(service: (Bundle.main.bundleIdentifier ?? BoardPolicy.productNamespace) + ".host",
                                rulesVersion: "1"),
        features: [GomokuMatch.undoFeature]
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
                BoardHome(continuing: access.unfinishedPractice != nil, purchase: { showPurchase = true }) { choice in
                    if choice == .computer && access.unfinishedPractice == nil && !access.beginRound(GomokuMatch()) {
                        showPurchase = true
                        return
                    }
                    mode = choice
                }
            case .nearby:
                if let snapshot = nearby.snapshot, snapshot.game != nil {
                    table(.nearby)
                } else {
                    BoardLobby(session: nearby, invitation: $invitation, authorizeHost: authorizeHosting, exit: goHome)
                }
            case .local, .computer:
                if let mode { table(mode) }
            }
        }
        .tint(scheme == .dark ? .mint : .jade)
        .sheet(isPresented: $showPurchase, onDismiss: presentInvitation) {
            BoardPurchaseView(access: access)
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
        GomokuTable(mode: mode, nearby: nearby, access: access, purchase: { showPurchase = true }, exit: goHome)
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

    private func goHome() {
        guard nearby.leave() else { return }
        invitation = nil
        mode = nil
    }
}

private struct BoardHome: View {
    let continuing: Bool
    let purchase: () -> Void
    let select: (MatchMode) -> Void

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
                BoardCover()
                    .allowsHitTesting(false)
                VStack(spacing: 12) {
                    action(.nearby, icon: "person.2.wave.2", hint: "扫码或输入邀请码", id: "nearby")
                    action(.local, icon: "person.2", hint: "两个人轮流落子", id: "local")
                    action(.computer, icon: "cpu", hint: continuing ? "继续上次的棋局" : "独自练习，随时开局", id: "computer")
                }
                Text("黑棋先行，首手不限位置。横、竖或斜线连成五子或以上即胜，无禁手。棋盘下满仍未分胜负则和棋。再来一局时交换黑白。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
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
    private static let example: GomokuGame = {
        var value = GomokuGame()
        for (r, c) in [(7, 7), (8, 7), (6, 6), (6, 8), (8, 8), (9, 9), (5, 5), (4, 4), (7, 6)] {
            if let color = value.turn { value.place(.init(row: r, column: c), by: color) }
        }
        return value
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("五子棋").font(.system(.largeTitle, design: .serif).bold())
            Text("15 × 15   ·   自由规则").font(.callout.weight(.medium))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .padding(22)
        .background {
            LinearGradient(stops: [.init(color: Color(red: 0.04, green: 0.19, blue: 0.16), location: 0.22),
                                   .init(color: .clear, location: 0.84)], startPoint: .leading, endPoint: .trailing)
        }
        .background(alignment: .trailing) {
            GomokuBoard(game: Self.example, enabled: false, place: { _ in })
                .frame(width: 380, height: 380).scaleEffect(1.18).rotationEffect(.degrees(-14))
                .offset(x: 115).allowsHitTesting(false).accessibilityHidden(true)
                .overlay(LinearGradient(colors: [.clear, Color.black.opacity(0.08)], startPoint: .top, endPoint: .bottom))
        }
        .background(Color(red: 0.05, green: 0.20, blue: 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

#Preview { BoardGamesRoot(access: BoardAccess(keychainService: nil)) }
