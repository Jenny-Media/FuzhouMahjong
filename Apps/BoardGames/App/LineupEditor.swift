import BoardKit
import GoCore
import JunqiCore
import PlayTogetherKit
import StarCore
import SwiftUI

struct LineupEditor: View {
    let session: GroupSession
    let mode: LineupMode
    let authorize: @MainActor () -> Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let room = session.hostRoom, let initial = LineupDraft(room: room, mode: mode) {
                    LineupSheet(session: session, room: room, authorize: authorize,
                                choosingGame: room.phase == .lobby && mode == .game, draft: initial)
                } else {
                    Text("房间状态已改变，请重新选择棋手。")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("lineup-cancel")
                }
            }
        }
    }
}

private struct LineupSheet: View {
    let session: GroupSession
    let room: GameRoom<BoardGroup>
    let authorize: @MainActor () -> Bool
    // Only a rules sheet opened from the lobby hides seats. The player editor
    // must keep its private picks and vacancies when inspecting other games.
    let choosingGame: Bool
    @State var draft: LineupDraft
    @State private var failed = false
    @State private var committed = false
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if draft.applies(to: room) {
            BoardPanes {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        settings
                        if !choosingGame { seats }
                    }
                    .frame(maxWidth: 560)
                    .padding()
                    .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { footer(displayed: draft) }
            } first: { _ in
                BoardPaneScroll { _ in
                    if choosingGame { HomeGameGrid(selection: draft.title) { draft.choose($0) } }
                    else { settings }
                }
            } second: { _ in
                BoardPaneScroll { _ in
                    if choosingGame { options }
                    else { seats }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { footer(displayed: draft) }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(title)
            .onChange(of: LineupMember.roster(room), initial: true) { _, latest in draft.reconcile(latest) }
        } else {
            Text("房间状态已改变，请重新选择棋手。")
        }
    }

    @ViewBuilder private var settings: some View {
        if draft.mode == .game {
            HomeGameGrid(selection: draft.title) { draft.choose($0) }
        }
        options
    }

    private func rules(_ selection: LineupDraft) -> GroupSetup {
        // A stopped round may have used computers. Choose bots only when selecting players.
        guard choosingGame else { return selection.setup }
        return GroupSetup(selection.title, players: selection.starPlayers, group: true,
                          variant: selection.variant, goSize: selection.goSize)
    }

    @ViewBuilder private var options: some View {
        if choosingGame {
            Text("所有人留在房间，选好游戏后再开始对弈。").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text("房间 \(NearbyService.shortCode(for: room.id)) · 仅你可见")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        gameOptions
        suggestions
        if choosingGame { DisclosureGroup("玩法") { Text(draft.title.rules).padding(.vertical, 8) } }
        if !choosingGame {
            ForEach(draft.notices.dropLast()) { notice in
                Text(notice.message).font(.footnote.bold())
            }
        }
        if compactFooter { feedback(draft, compatible: session.canSwitchGame(to: rules(draft).unifiedTitle)) }
    }

    @ViewBuilder private var seats: some View {
        LineupSeats(draft: $draft)
        if draft.people.count < 6, let url = URL(string: BoardInvite.url(for: room.id)) {
            ShareLink(item: url) { Label("邀请好友", systemImage: "person.badge.plus") }
                .frame(minHeight: 44)
                .accessibilityIdentifier("lineup-invite")
        }
        if draft.title == .star && draft.starPlayers > 2 { computers }
        DisclosureGroup("玩法") { Text(draft.title.rules).padding(.vertical, 8) }
    }

    private var title: LocalizedStringKey {
        if draft.mode == .game { return "更换游戏" }
        return room.phase == .lobby ? "选择棋手" : "更换棋手"
    }

    @ViewBuilder private var gameOptions: some View {
        if draft.mode == .game {
            switch draft.title {
            case .star:
                PlayerCountControl(players: Binding(get: { draft.starPlayers }, set: { draft.choosePlayers($0) }))
            case .go:
                Picker("棋盘大小", selection: $draft.goSize) {
                    ForEach(GoSize.allCases, id: \.self) { size in Text(verbatim: size.label).tag(size) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("go-size")
            case .junqi:
                JunqiChoice(variant: Binding(get: { draft.variant }, set: { draft.chooseVariant($0) }))
            default:
                Text(draft.setup.summary).font(.headline)
            }
        } else {
            HStack {
                Text(draft.setup.summary).font(.headline)
                Spacer()
                Button("更换游戏") { draft.choose(draft.title) }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("lineup-games")
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        ForEach(draft.people) { member in
            if let suggestion = member.suggestion {
                VStack(alignment: .leading) {
                    Text("\(member.label) 提议").font(.subheadline)
                    Button {
                        guard isCurrent, draft.people.contains(member) else { return }
                        draft.choose(suggestion)
                    } label: {
                        Label(suggestion.name, systemImage: "arrow.triangle.swap")
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("采用提议，保留合适的棋手")
                    .accessibilityIdentifier("lineup-suggestion-\(member.number)")
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private var computers: some View {
        VStack(alignment: .leading) {
            Stepper("电脑棋手 \(draft.starComputers) 人", value: Binding(
                get: { draft.starComputers }, set: { draft.setComputers($0) }
            ), in: 0...(draft.starComputers + (draft.canAddComputer ? 1 : 0)))
            .accessibilityIdentifier("lineup-computers")
            if draft.starComputers > 0 {
                Picker("陪练难度", selection: $draft.difficulty) {
                    Text("入门").tag(BoardDifficulty.easy)
                    Text("标准").tag(BoardDifficulty.medium)
                    Text("进阶").tag(BoardDifficulty.hard)
                }
                .accessibilityIdentifier("lineup-difficulty")
            }
            Text("跳棋至少需要 2 位真人棋手。").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var isCurrent: Bool {
        guard session.status == .hosting, let latest = session.hostRoom else { return false }
        return draft.applies(to: latest) && latest.revision == room.revision && !committed
    }

    // Keep the action reachable on short screens even with long names and accessibility text.
    private var compactFooter: Bool { height == .compact || textSize.isAccessibilitySize }

    @ViewBuilder private func feedback(_ displayed: LineupDraft, compatible: Bool) -> some View {
        if !choosingGame, let notice = displayed.notices.last {
            Text(notice.message).font(.footnote.bold())
        }
        if session.status != .hosting {
            Text("房间状态已改变，请重新选择棋手。").font(.footnote)
        } else if failed {
            Text(choosingGame ? "无法更换游戏，请重试。" : "未能开局。请检查房间状态后重试。").font(.footnote)
        }
        if !compatible {
            if let offline = displayed.people.first(where: \.offline) {
                Text("请等\(offline.label)重新连接，或使用原玩法。").font(.footnote)
            } else {
                Text("有棋友的版本不支持此玩法，请选择其他玩法。").font(.footnote)
            }
        } else if !choosingGame && displayed.selected.contains(where: \.offline) {
            Text("请等待棋手重新连接，或更换棋手。").font(.footnote)
        } else if !choosingGame && displayed.vacancies > 0 {
            Text("还缺 \(displayed.vacancies) 位棋手").font(.footnote)
        }
    }

    private func footer(displayed: LineupDraft) -> some View {
        let compatible = session.canSwitchGame(to: rules(displayed).unifiedTitle)
        let reviewing = !choosingGame && displayed.needsReview
        let blocked = !compatible || (!choosingGame && (displayed.vacancies > 0 || displayed.selected.contains { !$0.eligible }))
        return VStack(spacing: 8) {
            if !compactFooter { feedback(displayed, compatible: compatible) }
            Button {
                // Both operations use the rendered value. A late tap cannot confirm or start a newer draft.
                guard isCurrent, displayed == draft, !blocked,
                      displayed.people == LineupMember.roster(room) else { return }
                if choosingGame { configure(displayed) }
                else if reviewing { draft.confirm() }
                else { start(displayed) }
            } label: {
                Group {
                    if choosingGame { Text("完成") }
                    else if reviewing { Text("确认选择") }
                    else { Text("开始\(Text(displayed.title.name))") }
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .disabled(blocked || !isCurrent)
            .accessibilityIdentifier(choosingGame ? "lobby-apply" : reviewing ? "lineup-confirm" : "lineup-start")
        }
        .frame(maxWidth: 560)
        .padding(.horizontal).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func configure(_ displayed: LineupDraft) {
        let setup = rules(displayed)
        guard isCurrent, authorize() else { return }
        do {
            try session.configureLobby(setup, expected: room)
            committed = true
            if setup.title == .go { UserDefaults.standard.set(setup.goSize.rawValue, forKey: "go.size") }
            dismiss()
        } catch { failed = true }
    }

    private func start(_ displayed: LineupDraft) {
        guard isCurrent, let latest = session.hostRoom,
              let members = displayed.readyMembers(current: LineupMember.roster(latest),
                                                   compatible: session.canSwitchGame(to: displayed.setup.unifiedTitle)),
              authorize() else { return }
        do {
            try session.startUnified(setup: displayed.setup, members: members, expected: room)
            committed = true
            if displayed.setup.computers > 0 {
                UserDefaults.standard.set(displayed.difficulty.rawValue, forKey: BoardTitle.star.difficultyKey)
            }
            if displayed.title == .go { UserDefaults.standard.set(displayed.goSize.rawValue, forKey: "go.size") }
            dismiss()
        } catch { failed = true }
    }
}

private extension LineupDraft.Notice {
    var message: LocalizedStringKey {
        switch change {
        case .left: "\(person.label)已离开，请核对阵容。"
        case .resting: "\(person.label)想休息，请核对阵容。"
        case .disconnected: "\(person.label)已断线，请核对阵容。"
        case .returned: "\(person.label)已返回，请核对阵容。"
        case .joined: "\(person.label)已加入房间，请核对阵容。"
        case .added: "\(person.label)已加入阵容，请核对阵容。"
        }
    }
}
