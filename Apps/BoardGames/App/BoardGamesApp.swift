import GomokuCore
import PlayTogetherKit
import SwiftUI

@main
struct BoardGamesApp: App {
    var body: some Scene {
        WindowGroup { BoardGamesRoot() }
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
    @State private var mode: MatchMode?
    @State private var invitation: UUID?
    @State private var pending: UUID?
    @State private var nearby = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            switch mode {
            case .none:
                BoardHome { mode = $0 }
            case .nearby:
                if let snapshot = nearby.snapshot, snapshot.game != nil {
                    GomokuTable(mode: .nearby, nearby: nearby, exit: goHome)
                } else {
                    BoardLobby(session: nearby, invitation: $invitation, exit: goHome)
                }
            case .local, .computer:
                if let mode { GomokuTable(mode: mode, nearby: nearby, exit: goHome) }
            }
        }
        .tint(scheme == .dark ? .mint : .jade)
        .onChange(of: phase) { _, new in
            if new == .active { nearby.foreground() }
            if new == .background { nearby.background() }
        }
        .onOpenURL { url in
            guard let id = BoardInvite.id(from: url), id != nearby.snapshot?.roomID else { return }
            if mode == nil || (mode == .nearby && nearby.status == .browsing) {
                openInvite(id)
            } else {
                pending = id
            }
        }
        .confirmationDialog("离开当前棋局，查看新邀请？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { id in
            Button("离开并查看", role: .destructive) { openInvite(id) }
            Button("留在这里", role: .cancel) {}
        }
    }

    private func openInvite(_ id: UUID) {
        nearby.leave()
        invitation = id
        mode = .nearby
        nearby.browse()
    }

    private func goHome() {
        nearby.leave()
        invitation = nil
        mode = nil
    }
}

private struct BoardHome: View {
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
                }
                BoardCover()
                VStack(spacing: 12) {
                    action(.nearby, icon: "person.2.wave.2", hint: "扫码或输入邀请码", id: "nearby")
                    action(.local, icon: "person.2", hint: "两个人轮流落子", id: "local")
                    action(.computer, icon: "cpu", hint: "独自练习，随时开局", id: "computer")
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

#Preview { BoardGamesRoot() }
