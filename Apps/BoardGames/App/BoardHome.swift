import GoCore
import BoardKit
import JunqiCore
import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

enum BoardWebsite: String, CaseIterable {
    case support, privacy

    func url(for language: GameLanguage) -> URL {
        let suffix: String = switch language {
        case .simplified: ""
        case .traditional: "zh-hant/"
        case .english: "en/"
        case .spanish: "es/"
        }
        return URL(string: "https://board.jenny.media/\(rawValue)/\(suffix)")!
    }
}

extension BoardTitle {
    var difficultyKey: String { rawValue + ".difficulty" }
}

struct DifficultyPicker: View {
    let title: BoardTitle
    @AppStorage private var difficulty: BoardDifficulty

    init(title: BoardTitle) {
        self.title = title
        _difficulty = AppStorage(wrappedValue: .medium, title.difficultyKey)
    }

    var body: some View {
        Picker("陪练难度", selection: $difficulty) {
            ForEach(BoardDifficulty.allCases, id: \.self) { level in
                Text(level.homeName).tag(level)
            }
        }
        .accessibilityIdentifier(title.rawValue + "-difficulty")
    }
}

extension BoardDifficulty {
    var homeName: LocalizedStringKey {
        switch self {
        case .easy: "入门"
        case .medium: "标准"
        case .hard: "进阶"
        }
    }
}

extension HomeRules {
    var summary: LocalizedStringKey {
        switch title {
        case .go: "围棋 · \(goSize.label)"
        case .junqi: variant.boardName
        case .star: "跳棋 · \(players) 人"
        default: title.summary
        }
    }
}

extension Color {
    static let homePaper = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.114, blue: 0.114, alpha: 1)
            : UIColor(red: 0.961, green: 0.965, blue: 0.949, alpha: 1)
    })
    static let homeTile = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.176, blue: 0.176, alpha: 1) : .white
    })
}

struct BoardHome: View {
    @Binding var title: BoardTitle
    @Binding var players: Int
    @Binding var variant: JunqiVariant
    @Binding var goSize: GoSize
    @Binding var mode: MatchMode
    let hostSave: BoardHostSave
    let resumeRoom: (BoardHostSave) -> Void
    let discardRoom: (BoardHostSave) -> Void
    @State private var pendingDiscard: BoardHostSave?
    let create: () -> Void
    let access: BoardAccess
    let purchase: () -> Void
    let join: (BoardJoinRequest) -> Void
    @State private var inviteCode = ""
    @State private var editingCode = false
    let launch: (MatchMode, BoardRound) -> Void
    // The root retains this while the room browser temporarily replaces Home.
    @Binding var setup: Bool

    private enum Panel: Int, Identifiable {
        case settings, saves
        var id: Int { rawValue }
    }
    @State private var panel: Panel?
    @State private var pendingPurchase = false
    @State private var resumeFailed = false
    @State private var pendingResumeFailure = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if setup {
            HomeGameSetup(title: $title, players: $players, variant: $variant, goSize: $goSize,
                          mode: $mode, access: access, cancel: { setup = false },
                          purchase: purchase, join: { join(.browse(title)) }, launch: launch)
        } else {
            BoardPanes {
                home
            } first: { fold in
                BoardPaneScroll { size in
                    header(wide: true, folded: true)
                    HomeGameGrid(selection: nil, wide: fold == .tabletop,
                                 artHeight: fold.tileHeight(in: size)) { choice in
                        title = choice
                        setup = true
                    }
                }
            } second: { _ in
                BoardPaneScroll { _ in
                    savedRoom
                    if let recent = access.practiceLibrary.first(where: { $0.playedAt != nil }) {
                        Button { resume(recent) } label: { HomeResumeCard(entry: recent).id(recent.id) }
                            .buttonStyle(.plain).accessibilityIdentifier("continue-practice")
                    }
                    if !access.practiceLibrary.isEmpty {
                        Button("全部存档 \(access.practiceLibrary.count)") { panel = .saves }
                            .frame(minHeight: 44).accessibilityIdentifier("all-practice")
                    }
                    HStack {
                        Text("附近对弈").font(.title2.bold())
                        Spacer()
                        BoardNicknameButton()
                    }
                    VStack(spacing: 14) {
                        roomActions
                        Divider()
                        Button { join(.scan) } label: {
                            Label("扫描邀请二维码", systemImage: "qrcode.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityIdentifier("nearby-scan")
                        BoardInviteEntry(code: $inviteCode, editing: $editingCode, find: { join(.code($0)) })
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(16)
                    .background(Color.homeTile, in: RoundedRectangle(cornerRadius: 18))
                }
            }
                .background(Color.homePaper.ignoresSafeArea())
                .modifier(BoardInvitePrompt(code: $inviteCode, editing: $editingCode) { join(.code($0)) })
                .sheet(item: $panel, onDismiss: {
                    if pendingPurchase {
                        pendingPurchase = false
                        purchase()
                    } else if pendingResumeFailure {
                        pendingResumeFailure = false
                        resumeFailed = true
                    }
                }) { panel in
                    switch panel {
                    case .settings:
                        HomeSettings {
                            pendingPurchase = true
                            self.panel = nil
                        }
                    case .saves: library
                    }
                }
                .onOpenURL { _ in
                    pendingPurchase = false
                    pendingResumeFailure = false
                    panel = nil
                }
                .alert("无法继续棋局", isPresented: $resumeFailed) {
                    Button("关闭", role: .cancel) {}
                } message: {
                    Text("存档已变更或暂时不可用，请重新选择。")
                }
        }
    }

    private var home: some View {
        let entries = access.practiceLibrary
        // An undated legacy save is always reachable in the list.
        let recent = entries.first { $0.playedAt != nil }
        return GeometryReader { proxy in
            let wide = proxy.size.width >= 680
            let dockActions = !wide && proxy.size.height >= 585 && textSize <= .xLarge
            let threeAcross = wide && proxy.size.width >= proxy.size.height
            let rows: CGFloat = threeAcross ? 2 : 3
            let available = proxy.size.height - (recent == nil ? 320 : 440)
            let tileHeight = min(wide ? (threeAcross ? 230 : 282) : 112, max(64, available / rows))
            ScrollView {
                VStack(spacing: wide ? 16 : 10) {
                    header(wide: wide)
                    savedRoom
                    if let recent {
                        Button { resume(recent) } label: {
                            HomeResumeCard(entry: recent).id(recent.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("continue-practice")
                    }
                    HStack {
                        Text("选择棋类").font(.headline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if entries.count > 1 || (recent == nil && !entries.isEmpty) {
                            Button { panel = .saves } label: {
                                HStack(spacing: 4) {
                                    Text("全部存档 \(entries.count)")
                                    Image(systemName: "chevron.forward").font(.caption.bold())
                                }
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("all-practice")
                        }
                    }
                    .frame(minHeight: 36)
                    HomeGameGrid(selection: nil, wide: threeAcross, artHeight: tileHeight) { choice in
                        title = choice
                        setup = true
                    }
                    if !dockActions { roomActions }
                }
                .frame(maxWidth: wide ? 960 : 540, minHeight: dockActions ? nil : max(0, proxy.size.height - 24))
                .padding(.horizontal, 17).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if dockActions {
                    roomActions
                        .frame(maxWidth: 540)
                        .padding(.horizontal, 17).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(Color.homePaper)
                }
            }
        }
        .background(Color.homePaper.ignoresSafeArea())
    }

    private func header(wide: Bool, folded: Bool = false) -> some View {
        let wrap = textSize > .xLarge || (!wide && !locale.identifier.hasPrefix("zh"))
        let layout = wrap ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                          : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            HStack(spacing: 8) {
                HomeBrand()
                Text("同桌棋院")
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
            }
            .layoutPriority(1)
            HStack(spacing: 0) {
                if !wrap { Spacer(minLength: 0) }
                if !folded { BoardNicknameButton() }
                if wrap { Spacer(minLength: 0) }
                GameLanguageButton()
                Button { panel = .settings } label: {
                    Label("设置", systemImage: "gearshape")
                        .labelStyle(.iconOnly).font(.title3)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("board-settings")
            }
        }
    }

    @ViewBuilder private var savedRoom: some View {
        if hostSave.needsReview {
            HStack(spacing: 4) {
                Button { resumeRoom(hostSave) } label: {
                    HStack(spacing: 12) {
                        if let saved = hostSave.saved, let setup = GroupSetup(advertisement: saved.gameID) {
                            BoardIllustration(game: setup.title)
                                .frame(width: 64, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hostSave.action).font(.headline).foregroundStyle(.tint)
                            if let saved = hostSave.saved, let setup = GroupSetup(advertisement: saved.gameID) {
                                Text("\(Text(setup.summary)) · 房间 \(NearbyService.shortCode(for: saved.id))")
                                    .font(.subheadline.monospacedDigit())
                            } else {
                                Text("上次创建的房间").font(.subheadline)
                            }
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-resume-room")
                if hostSave.canDiscard {
                    Menu {
                        Button("放弃存档", role: .destructive) { pendingDiscard = hostSave }
                            .accessibilityIdentifier("home-discard-room")
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("房间选项")
                    .accessibilityIdentifier("home-room-options")
                }
            }
            .padding(12).background(.background, in: RoundedRectangle(cornerRadius: 16))
            .alert("放弃后所有棋手都不能再继续这局棋。",
                   isPresented: Binding(get: { pendingDiscard != nil },
                                        set: { if !$0 { pendingDiscard = nil } }),
                   presenting: pendingDiscard) { target in
                Button("放弃存档", role: .destructive) { discardRoom(target) }
                    .accessibilityIdentifier("confirm-discard-room")
                Button("取消", role: .cancel) {}
            } message: { target in
                if let saved = target.saved {
                    Text("房间 \(NearbyService.shortCode(for: saved.id))")
                }
            }
        }
    }

    private var roomActions: some View {
        NearbyActionLayout(stack: textSize > .xLarge) {
            Button(action: create) {
                Label("创建房间", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .accessibilityIdentifier("board-create")
            Button { join(.browse(nil)) } label: {
                Label("加入房间", systemImage: "rectangle.portrait.and.arrow.right")
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .accessibilityIdentifier("board-join")
            .accessibilityHint("附近房间或邀请码")
        }
        .buttonStyle(.borderedProminent)
        .font(.headline)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 15))
    }

    private var library: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(access.practiceLibrary) { entry in
                        Button { resume(entry) } label: {
                            HStack(spacing: 12) {
                                if !textSize.isAccessibilitySize {
                                    BoardIllustration(game: entry.rules.title)
                                        .frame(width: 74, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.rules.summary).font(.headline)
                                    HomeProgress(entry: entry).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.forward").foregroundStyle(.tint)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("resume-" + entry.id)
                    }
                } footer: {
                    Text("继续已保存的棋局不消耗陪练次数。")
                }
            }
            .navigationTitle("陪练存档")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { panel = nil } }
            }
        }
    }

    private func resume(_ entry: HomePractice) {
        guard let round = access.resumePractice(entry) else {
            if panel == .saves {
                pendingResumeFailure = true
                panel = nil
            } else {
                resumeFailed = true
            }
            return
        }
        panel = nil
        launch(.computer, round)
    }
}

extension BoardFold {
    func tileHeight(in size: CGSize) -> CGFloat {
        let rows: CGFloat = self == .tabletop ? 2 : 3
        return max(48, min(138, (size.height - 112) / rows - 40))
    }
}

struct HomeGameGrid: View {
    let selection: BoardTitle?
    var idPrefix = "choose-"
    var wide = false
    var book = false
    var artHeight: CGFloat = 53
    let choose: (BoardTitle) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    private var compact: Bool { selection != nil }
    private let order: [BoardTitle] = [.gomoku, .go, .star, .xiangqi, .chess, .junqi]

    var body: some View {
        let count = textSize.isAccessibilitySize ? 1 : (!book && (compact || wide) && textSize <= .xLarge ? 3 : 2)
        let gap: CGFloat = wide ? 14 : 9
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: gap), count: count), spacing: gap) {
            ForEach(order, id: \.self) { game in
                tile(game)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("选择棋类")
    }

    private func seats(_ game: BoardTitle) -> LocalizedStringKey {
        switch game {
        case .star: "2/3/4/6 人"
        case .junqi: "2 / 4 人"
        default: "\(2) 人"
        }
    }

    private func tile(_ game: BoardTitle) -> some View {
        let selected = selection == game
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Button { choose(game) } label: {
            VStack(spacing: 0) {
                BoardIllustration(game: game)
                    .frame(height: artHeight)
                    .clipped()
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.title3)
                                .symbolRenderingMode(.palette).foregroundStyle(.white, Color.jade)
                                .background(.white, in: Circle()).padding(6)
                        }
                    }
                let name = Text(game.name).font(compact ? .subheadline.bold() : .callout.bold())
                if compact {
                    name
                        .minimumScaleFactor(0.83)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .padding(.horizontal, 4)
                } else {
                    let count = Text(seats(game)).font(.caption).foregroundStyle(.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { name; Spacer(minLength: 0); count }
                        VStack(alignment: .leading, spacing: 1) { name; count }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
            }
            .background(Color.homeTile)
            .clipShape(shape)
            .overlay { if selected { shape.strokeBorder(.tint, lineWidth: 2.5) } }
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(game.name))
        .accessibilityValue(Text(seats(game)))
        .accessibilityIdentifier(idPrefix + game.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HomeResumeCard: View {
    let entry: HomePractice
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label {
                Text("\(Text(entry.rules.summary)) · \(Text(MatchMode.computer.label))")
            } icon: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .font(.footnote.weight(.medium)).opacity(0.9)
            HStack(spacing: 6) {
                Text("继续棋局").font(.system(.title, design: .serif, weight: .bold))
                Image(systemName: "chevron.forward").font(.headline.bold())
            }
            HomeProgress(entry: entry).opacity(0.95)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .padding(.leading, 16).padding(.vertical, 12)
        .padding(.trailing, textSize.isAccessibilitySize ? 16 : 115)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background {
            if !textSize.isAccessibilitySize {
                GeometryReader { proxy in
                    BoardIllustration(game: entry.rules.title, hero: true)
                        .frame(width: proxy.size.width * 0.45)
                        .mask(LinearGradient(colors: [.clear, .white], startPoint: .leading,
                                             endPoint: UnitPoint(x: 0.6, y: 0.5)))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .background(Color(red: 0.04, green: 0.34, blue: 0.29))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

private struct HomeProgress: View {
    let entry: HomePractice
    @AppStorage private var difficulty: BoardDifficulty

    init(entry: HomePractice) {
        self.entry = entry
        _difficulty = AppStorage(wrappedValue: .medium, entry.rules.title.difficultyKey)
    }

    var body: some View {
        Text("第 \(entry.moves ?? 0) 手 · \(Text(difficulty.homeName))")
            .font(.subheadline).monospacedDigit()
    }
}

private struct HomeSettings: View {
    let purchase: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("board.sounds") private var sounds = true

    var body: some View {
        let language = GameLanguage(rawValue: locale.identifier) ?? .current
        NavigationStack {
            Form {
                Section {
                    LabeledContent("你的昵称") { BoardNicknameButton() }
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("落子方式")
                        BoardMovePicker()
                    }
                    BoardLoupeToggle()
                    Toggle("落子音效", isOn: $sounds)
                        .accessibilityIdentifier("board-sounds")
                } header: {
                    Text("对弈偏好")
                } footer: {
                    Text("军棋不使用落点放大镜。")
                }
                Section {
                    Button(action: purchase) {
                        Label("完整版", systemImage: "heart")
                    }
                    .accessibilityIdentifier("board-access")
                    Link("帮助与支持", destination: BoardWebsite.support.url(for: language))
                        .accessibilityIdentifier("board-support")
                    Link("隐私政策", destination: BoardWebsite.privacy.url(for: language))
                        .accessibilityIdentifier("board-privacy")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("settings-close")
                }
            }
        }
    }
}
