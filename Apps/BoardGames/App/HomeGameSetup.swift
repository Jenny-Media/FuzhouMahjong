import GoCore
import JunqiCore
import PlayTogetherAccess
import SwiftUI

/// Home and the post-game picker share the same rules, saves and launch path.
/// A post-game picker stays in the current mode until the player returns home.
struct HomeGameSetup: View {
    @Binding var title: BoardTitle
    @Binding var players: Int
    @Binding var variant: JunqiVariant
    @Binding var goSize: GoSize
    @Binding var mode: MatchMode
    let access: BoardAccess
    var changingFrom: BoardRound? = nil
    let cancel: () -> Void
    let purchase: () -> Void
    var join: (() -> Void)? = nil
    let launch: (MatchMode, BoardRound) -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showingRules = false
    @State private var replacement: Replacement?
    @State private var failure = false

    private struct Replacement {
        let old: HomePractice
        let new: HomeRules
    }

    private var rules: HomeRules {
        HomeRules(title, players: players, variant: variant, goSize: goSize, mode: mode)
    }

    var body: some View {
        let entry = mode == .computer ? access.practiceEntry(rules) : nil
        BoardPanes {
            standard(entry)
        } first: { fold in
            BoardPaneScroll { size in
                navigation
                HomeGameGrid(selection: title, wide: fold == .tabletop, book: fold == .book,
                             artHeight: fold.tileHeight(in: size)) { title = $0 }
            }
        } second: { _ in
            BoardPaneScroll { _ in
                options(entry)
                actions(entry)
            }
        }
        .background(Color.homePaper.ignoresSafeArea())
        .sheet(isPresented: $showingRules) {
            HomeRuleBook(rules: rules)
        }
        .alert("替换存档？", isPresented: Binding(get: { replacement != nil },
                                                set: { if !$0 { replacement = nil } }),
               presenting: replacement) { request in
            Button("替换并开始", role: .destructive) {
                start(request.new, replacing: request.old)
            }
            .accessibilityIdentifier("setup-replace")
            Button("保留原存档", role: .cancel) {}
        } message: { request in
            if let moves = request.old.moves {
                Text("新开的\(Text(request.new.summary))将替换\(Text(request.old.rules.summary))的第 \(moves) 手存档。使用免费次数时将扣除一次。")
            } else {
                Text("无法读取陪练存档。新开的\(Text(request.new.summary))将替换原存档。使用免费次数时将扣除一次。")
            }
        }
        .alert("无法打开棋局", isPresented: $failure) {
            Button("关闭", role: .cancel) {}
        } message: {
            Text("存档已变更或暂时不可用，请重新选择。")
        }
        .onOpenURL { _ in
            showingRules = false
            replacement = nil
            failure = false
        }
    }

    private func standard(_ entry: HomePractice?) -> some View {
        GeometryReader { proxy in
            let spacious = proxy.size.width >= 690 && !textSize.isAccessibilitySize
            let wide = spacious && proxy.size.width >= proxy.size.height
            let dockActions = !spacious && proxy.size.height >= 585 && textSize <= .xLarge
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                              : AnyLayout(VStackLayout(spacing: 14))
            ScrollView {
                VStack(spacing: 12) {
                    navigation
                    layout {
                        HomeGameGrid(selection: title, artHeight: spacious ? (wide ? 116 : 165) : 53) { title = $0 }
                        VStack(spacing: 12) {
                            options(entry)
                            if wide { actions(entry) }
                        }
                    }
                    if !wide && !dockActions {
                        actions(entry)
                    }
                }
                .frame(maxWidth: wide ? 1020 : (spacious ? 800 : 540),
                       minHeight: spacious ? max(0, proxy.size.height - 24) : nil)
                .padding(.horizontal, 17).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if dockActions {
                    actions(entry)
                        .frame(maxWidth: 540)
                        .padding(.horizontal, 17).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(Color.homePaper)
                }
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button("取消", action: cancel)
                .frame(minHeight: 44)
                .accessibilityIdentifier("setup-cancel")
            Spacer(minLength: 0)
            Text(changingFrom == nil ? "对局设置" : "换个游戏")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { showingRules = true } label: {
                Label("玩法", systemImage: "book").frame(minHeight: 44)
            }
            .accessibilityIdentifier("board-rules")
        }
        .font(.subheadline.weight(.medium))
    }

    private func options(_ entry: HomePractice?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title.name)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Text(mode == .nearby ? "同一房间 · 最多 6 人" : mode.label)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if changingFrom == nil { modes }
            gameOptions
            if mode == .computer {
                VStack(alignment: .leading, spacing: 6) {
                    Text("陪练难度").font(.subheadline)
                    if textSize.isAccessibilitySize {
                        DifficultyPicker(title: title).id(title).pickerStyle(.menu)
                    } else {
                        DifficultyPicker(title: title).id(title).pickerStyle(.segmented)
                    }
                }
            }
            if mode == .nearby {
                Divider()
                LabeledContent("你的昵称") { BoardNicknameButton() }
            }
            if let entry {
                if let moves = entry.moves {
                    Label("已有存档 · \(Text(entry.rules.summary)) · 第 \(moves) 手", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.tint)
                        .accessibilityIdentifier("setup-saved")
                } else {
                    Label("无法读取陪练存档", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.homeTile, in: RoundedRectangle(cornerRadius: 18))
    }

    private var modes: some View {
        let row = textSize > .xLarge ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        return row {
            modeButton(.computer, id: "computer")
            modeButton(.local, id: "local")
            modeButton(.nearby, id: "nearby")
        }
        .padding(3)
        .background(Color.homePaper, in: RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("对弈方式")
    }

    private func modeButton(_ choice: MatchMode, id: String) -> some View {
        let selected = choice == mode
        return Button { mode = choice } label: {
            Text(choice.label)
                .font(.subheadline.weight(selected ? .bold : .medium))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.83)
                .padding(.horizontal, 2).padding(.vertical, 3)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.homeTile)
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode-" + id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var gameOptions: some View {
        switch title {
        case .go:
            VStack(alignment: .leading, spacing: 6) {
                Text("棋盘大小").font(.subheadline)
                Picker("棋盘大小", selection: $goSize) {
                    ForEach(GoSize.allCases, id: \.self) { size in
                        Text(verbatim: size.label).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("go-size")
            }
        case .star:
            VStack(alignment: .leading, spacing: 6) {
                Text("对弈人数").font(.subheadline)
                PlayerCountControl(players: $players)
            }
        case .junqi:
            if mode == .local {
                LabeledContent("军棋玩法") { Text("仅支持翻棋") }
            } else {
                JunqiChoice(variant: $variant)
            }
        default:
            LabeledContent("对弈人数") { Text("\(2) 人") }
        }
    }

    private func actions(_ entry: HomePractice?) -> some View {
        let proposal = rules
        return VStack(spacing: 10) {
            if let entry, entry.game != nil {
                Button { resume(entry) } label: {
                    Label(entry.rules == proposal ? "继续棋局" : "继续 \(entry.rules.players) 人局",
                          systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("setup-resume")
            }
            let newGame = Button {
                if let entry {
                    replacement = Replacement(old: entry, new: proposal)
                } else {
                    start(proposal)
                }
            } label: {
                Label(startLabel(entry), systemImage: entry != nil ? "plus" : mode == .nearby ? "wifi" : "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .accessibilityIdentifier("setup-start")
            if mode == .nearby, changingFrom == nil, let join {
                let joinRoom = Button(action: join) {
                    Label("加入房间", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .accessibilityIdentifier("setup-join")
                NearbyActionLayout(stack: textSize > .xLarge) {
                    newGame
                    joinRoom
                }
                .buttonStyle(.borderedProminent)
            } else if entry?.game != nil {
                newGame.buttonStyle(.bordered)
            } else {
                newGame.buttonStyle(.borderedProminent)
            }
            Text(hint(entry)).font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .font(.headline)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 15))
    }

    private func startLabel(_ entry: HomePractice?) -> LocalizedStringKey {
        if entry != nil {
            return title == .star ? "新开 \(players) 人局" : "开始新棋局"
        }
        if let changingFrom, HomeRules(changingFrom) == rules { return "再来一局" }
        return switch mode {
        case .nearby: "创建房间"
        case .local: "开始对弈"
        case .computer: "开始陪练"
        }
    }

    private func hint(_ entry: HomePractice?) -> LocalizedStringKey {
        if entry?.game != nil { return "续局不消耗次数 · 新开会替换这份存档" }
        if entry != nil { return "新棋局会替换原存档，并按当前方案计入陪练次数。" }
        return switch mode {
        case .nearby: "免费加入 · 浏览附近房间、扫码或输入邀请码"
        case .local: "在同一台设备上轮流下棋"
        case .computer: rules.players > 2 ? "1 位真人 · \(rules.players - 1) 位电脑棋手" : "与电脑对弈 · 可随时续局"
        }
    }

    private func resume(_ entry: HomePractice) {
        guard mode == .computer, let round = access.resumePractice(entry) else { failure = true; return }
        launch(.computer, round)
    }

    private func start(_ proposal: HomeRules, replacing old: HomePractice? = nil) {
        guard rules == proposal, let round = try? proposal.round(mode: mode, after: changingFrom) else {
            failure = true
            return
        }
        if mode == .computer {
            guard access.startPractice(round, replacing: old) else {
                if access.canBeginPractice { failure = true } else { purchase() }
                return
            }
        }
        launch(mode, round)
    }
}

private struct HomeRuleBook: View {
    let rules: HomeRules
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BoardIllustration(game: rules.title)
                        .frame(height: 115)
                        .clipShape(RoundedRectangle(cornerRadius: 17))
                    Text(rules.title == .gomoku ?
                         "黑棋先行，首手不限位置。横、竖或斜线连成五子或以上即胜，无禁手。棋盘下满仍未分胜负则和棋。再来一局时交换黑白。" : rules.title.rules)
                    if rules.title == .junqi { Text(rules.variant.instructions) }
                }
                .lineSpacing(5)
                .padding(20)
            }
            .navigationTitle(rules.title.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Both buttons get the same width. The sum of their ideal widths can fit
/// even when half the row is too narrow for the longer localized label.
private struct NearbyActionLayout: Layout {
    let stack: Bool
    private let gap: CGFloat = 10

    private func frames(width: CGFloat?, buttons: Subviews) -> [CGRect] {
        let widest = buttons.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let required = widest.rounded(.up) * 2 + gap
        let available = width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? required
        let vertical = stack || available < required
        let width = vertical ? available : (available - gap) / 2
        let proposal = ProposedViewSize(width: width, height: nil)
        let height = buttons.map { $0.sizeThatFits(proposal).height }.max() ?? 0
        return buttons.indices.map { index in
            CGRect(x: vertical ? 0 : CGFloat(index) * (width + gap),
                   y: vertical ? CGFloat(index) * (height + gap) : 0, width: width, height: height)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let last = frames(width: proposal.width, buttons: subviews).last else { return .zero }
        return CGSize(width: last.maxX, height: last.maxY)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (button, frame) in zip(subviews, frames(width: bounds.width, buttons: subviews)) {
            button.place(at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY),
                         anchor: .center, proposal: ProposedViewSize(frame.size))
        }
    }
}
