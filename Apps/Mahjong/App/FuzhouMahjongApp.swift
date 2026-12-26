import FuzhouAccess
import FuzhouCore
import FuzhouNearby
import SwiftUI

@main
struct FuzhouMahjongApp: App {
    var body: some Scene {
        WindowGroup { GameRoot() }
    }
}

private struct GameRoot: View {
    @AppStorage("appearance.mode") private var appearance = GameAppearance.system
    @Environment(\.locale) private var systemLocale
    @State private var language = GameLanguagePreference.shared
    @State private var incomingInvite: UUID?

    var body: some View {
        Group {
            if language.selection == nil {
                LanguageChooser(isOnboarding: true)
            } else {
                HomeView(incomingInvite: $incomingInvite)
            }
        }
        .environment(language)
        .environment(\.locale, language.locale(basedOn: systemLocale))
        .gameAppearance(appearance)
        .onOpenURL { url in
            if let id = RoomInvite.id(from: url) { incomingInvite = id }
        }
    }
}

@MainActor
private final class HomeGames: ObservableObject {
    let access: GameAccess
    let session: SoloMatch
    let nearby: NearbySession

    init() {
        NearbyNickname.prepareStoredName()
        let access = GameAccess()
        self.access = access
        session = SoloMatch(access: access)
        nearby = NearbySession(hostingAllowed: { access.authorizeHosting() })
    }
}

private struct MahjongWindowLayout: ViewModifier {
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.isiOSAppOnMac {
            // Keep the navigation controls aligned with the table on large displays.
            content
                .frame(maxWidth: TableLayout.macWindow.width, maxHeight: TableLayout.macWindow.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TeaTheme.canvas.ignoresSafeArea())
        } else {
            content
        }
    }
}

private struct HomeView: View {
    private enum Route: Hashable { case solo, nearby, rules }

    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(GameLanguagePreference.self) private var language
    @AppStorage("table.tileStyle") private var storedTileMaterial = TileMaterialStyle.automatic.rawValue
    @AppStorage(TileFaceStyle.storageKey) private var tileFaceStyle = TileFaceStyle.photoMatched
    @AppStorage(TileLabels.storageKey) private var tileLabels = TileLabels.automatic
    @AppStorage("table.boardStyle") private var boardStyle = BoardStyle.automatic
    @AppStorage(DefaultRulesetSetting.storageKey) private var defaultRuleset: FuzhouRuleset?
    @AppStorage("table.preferredRuleset") private var preferredRulesetID: String?
    @AppStorage("solo.ruleset") private var soloRulesetID: String?
    @AppStorage("nearby.ruleset") private var hostRulesetID: String?
    @AppStorage("solo.fuzhouScoring") private var savedSoloFuzhouScoring: FuzhouRuleset?
    @AppStorage("nearby.fuzhouScoring") private var savedHostFuzhouScoring: FuzhouRuleset?
    @AppStorage("solo.customRulesetID") private var customRulesetID = ""
    @AppStorage("nearby.customRulesetID") private var hostCustomRulesetID = ""
    @StateObject private var games = HomeGames()
    @Binding var incomingInvite: UUID?
    @State private var rulesetLibrary = RulesetLibrary()
    @State private var path: [Route] = []
    private enum HomeSheet: Identifiable {
        case settings, language, soloSetup, hostSetup(SavedMahjongTable?), purchase(AccessReason)
        var id: String {
            switch self {
            case .settings: "settings"
            case .language: "language"
            case .soloSetup: "solo-setup"
            case .hostSetup: "host-setup"
            case .purchase(let reason): reason.id
            }
        }
    }
    @State private var sheet: HomeSheet?
    @State private var showsGesturePractice = false
    @State private var pendingSaveChoice: SoloSaveSlot?
    @State private var replacingHost: SavedMahjongTable?
    @State private var endingHost: SavedMahjongTable?
    @State private var discardHost = false
    @State private var saveChoiceFailed = false
    @State private var opensSoloAfterSetup = false

    private var access: GameAccess { games.access }
    private var session: SoloMatch { games.session }
    private var nearby: NearbySession { games.nearby }
    private var preferredRuleset: FuzhouRuleset? { preferredRulesetID.flatMap(FuzhouRuleset.init(rawValue:)) }
    private var savedSoloRuleset: FuzhouRuleset? { soloRulesetID.flatMap(FuzhouRuleset.init(rawValue:)) }
    private var savedHostRuleset: FuzhouRuleset? { hostRulesetID.flatMap(FuzhouRuleset.init(rawValue:)) }
    private var soloFuzhouScoring: FuzhouRuleset? { fuzhouScoring(of: savedSoloRuleset) ?? savedSoloFuzhouScoring }
    private var hostFuzhouScoring: FuzhouRuleset? { fuzhouScoring(of: savedHostRuleset) ?? savedHostFuzhouScoring }
    private var soloSetupRuleset: FuzhouRuleset { setupRuleset(lastUsed: savedSoloRuleset) }
    private var hostRuleset: FuzhouRuleset { setupRuleset(lastUsed: savedHostRuleset) }
    private var usesStandardFuzhouDefault: Bool { defaultRuleset?.isFuzhou == true }
    private var hasNoRulesetHistory: Bool {
        preferredRuleset == nil && savedSoloRuleset == nil && savedHostRuleset == nil &&
        customRulesetID.isEmpty && hostCustomRulesetID.isEmpty && !session.canResume && session.savedTableChoices.isEmpty
    }
    private var needsFirstRulesetChoice: Bool { defaultRuleset == nil && hasNoRulesetHistory }

    private func setupRuleset(lastUsed: FuzhouRuleset?) -> FuzhouRuleset {
        (defaultRuleset ?? lastUsed ?? preferredRuleset ?? .pureSuit).newTableSelection
    }

    private func setupFuzhouScoring(_ rememberedScoring: FuzhouRuleset?) -> FuzhouRuleset {
        rememberedScoring ?? fuzhouScoring(of: preferredRuleset) ?? .pureSuit
    }

    private func fuzhouScoring(of ruleset: FuzhouRuleset?) -> FuzhouRuleset? {
        guard let ruleset, ruleset.isFuzhou else { return nil }
        return ruleset.newTableSelection
    }

    var body: some View {
        NavigationStack(path: $path) {
            home
            .modifier(HingeSafeContent())
            .teaBackdrop()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("语言", systemImage: "globe") { sheet = .language }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("home-language")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("玩法教程", systemImage: "book") { path.append(.rules) }
                            .accessibilityIdentifier("rules-entry")
                        Button("设置", systemImage: "gearshape") { sheet = .settings }
                            .accessibilityIdentifier("home-settings-entry")
                    } label: {
                        Label("更多", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("home-more")
                }
            }
            .sheet(item: $sheet, onDismiss: openPreparedSoloGame) { destination in
                switch destination {
                case .settings:
                    SettingsView(access: access).mahjongPresentationLanguage()
                case .language:
                    LanguageChooser().mahjongPresentationLanguage()
                case .soloSetup:
                    SoloSetup(access: access, ruleset: needsFirstRulesetChoice ? nil : soloSetupRuleset,
                              customID: usesStandardFuzhouDefault ? "" : customRulesetID,
                              rememberedFuzhouRules: setupFuzhouScoring(soloFuzhouScoring),
                              replacesUnfinishedGame: session.table?.matchFinished == false,
                              offersGesturePractice: !session.canResume,
                              start: prepareSoloGame)
                        .environment(rulesetLibrary)
                        .mahjongPresentationLanguage()
                case .hostSetup(let replacing):
                    HostSetup(session: nearby, rememberedFuzhouRules: setupFuzhouScoring(hostFuzhouScoring)) { rules in
                        sheet = nil
                        openTable(rules, replacing: replacing)
                    }
                    .environment(rulesetLibrary)
                    .mahjongPresentationLanguage()
                case .purchase(let reason): PurchaseSheet(reason: reason, access: access)
                }
            }
            .fullScreenCover(isPresented: $showsGesturePractice) { GesturePractice() }
            .alert("保留这张牌桌？", isPresented: Binding(
                get: { pendingSaveChoice != nil }, set: { if !$0 { pendingSaveChoice = nil } }
            ), presenting: pendingSaveChoice) { slot in
                Button("保留这桌", role: .destructive) {
                    saveChoiceFailed = !session.keepSavedTable(slot)
                }
                .accessibilityIdentifier("confirm-save-choice")
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text("确认后会清除另一张单机牌桌的进度。")
            }
            .alert("恢复上次牌桌？", isPresented: Binding(
                get: { replacingHost != nil }, set: { if !$0 { replacingHost = nil } }
            ), presenting: replacingHost) { saved in
                Button("恢复上次牌桌") { resume(saved) }
                Button("结束原桌并新建", role: .destructive) { createTable(replacing: saved) }
                    .accessibilityIdentifier("replace-host")
                Button("取消", role: .cancel) {}
            } message: { saved in
                Text("新建后，原桌 \(saved.code) 的进度会丢失，牌友无法再返回原座位。")
            }
            .alert("结束原牌桌？", isPresented: Binding(
                get: { endingHost != nil }, set: { if !$0 { endingHost = nil } }
            ), presenting: endingHost) { saved in
                Button("删除牌桌", role: .destructive) { nearby.discardSavedHost(saved) }
                    .accessibilityIdentifier("confirm-end-saved-table")
                Button("取消", role: .cancel) {}
            } message: { _ in Text("删除后，原牌桌和所有座位都无法恢复。") }
            .alert("删除无法恢复的牌桌？", isPresented: $discardHost) {
                Button("删除牌桌", role: .destructive) { nearby.discardUnreadableHost() }
                Button("取消", role: .cancel) {}
            } message: { Text("删除后，原牌桌和所有座位都无法恢复。") }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .solo: MatchView(session: session, access: access, incomingRoomInvitationID: nearby.roomSwitch?.id)
                case .nearby:
                    NearbyView(session: nearby, access: access, rememberedFuzhouRules: setupFuzhouScoring(hostFuzhouScoring),
                               rememberedCustomRules: usesStandardFuzhouDefault ? nil : rulesetLibrary.preset(for: hostCustomRulesetID))
                case .rules:
                    let guideRuleset = (savedSoloRuleset ?? preferredRuleset ?? .pureSuit).newTableSelection
                    let houseRules = guideRuleset.isFuzhou ? rulesetLibrary.preset(for: customRulesetID) : nil
                    RuleGuide(ruleset: guideRuleset, houseRules: houseRules)
                }
            }
        }
        .modifier(MahjongWindowLayout())
        .environment(rulesetLibrary)
        .environment(\.boardStyle, boardStyle.resolved(for: colorScheme))
        .environment(\.tileMaterial, TileMaterialStyle(storedValue: storedTileMaterial).resolved(for: colorScheme))
        .environment(\.tileFaceStyle, tileFaceStyle)
        .environment(\.showsTileLabels, tileLabels.isVisible(for: language.activeLanguage))
        .tint(TeaTheme.brass)
        .foregroundStyle(TeaTheme.ink)
        .task {
            await access.start()
            while !Task.isCancelled {
                access.refreshClock()
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
        .onChange(of: phase) { _, updated in
            if updated == .background { nearby.setBackgrounded(true) }
            else if updated == .active {
                nearby.setBackgrounded(false)
                nearby.refreshSavedHost()
                access.refreshClock()
                Task { await access.refreshEntitlements() }
            }
        }
        .onChange(of: nearby.readyHostedRoomID == nil ? nil : nearby.selectedHostRules) { _, rules in
            guard let rules else { return }
            rememberHostRuleset(rules.selection, houseRules: rules.houseRules)
        }
        .onChange(of: incomingInvite, initial: true) { _, updated in
            guard let id = updated else { return }
            incomingInvite = nil
            sheet = nil
            showsGesturePractice = false
            pendingSaveChoice = nil
            replacingHost = nil
            endingHost = nil
            discardHost = false
            opensSoloAfterSetup = false
            path = [.nearby]
            nearby.joinInvite(id, name: { NearbyNickname.storedName }, previewsRules: true)
        }
    }

    private var home: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 580 && geometry.size.width > geometry.size.height
                && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: 22))
            ScrollView {
                layout {
                    homeHero(wide: wide)
                    playModes
                }
                .frame(maxWidth: wide ? 860 : 500)
                .padding([.horizontal, .bottom], TeaTheme.gutter)
                .padding(.top, wide ? TeaTheme.gutter : 28)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: wide ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var playModes: some View {
        VStack(spacing: 12) {
            if session.savedTableChoices.isEmpty {
                if let table = session.table { savedSoloEntry(table) }
                Button { sheet = .soloSetup } label: {
                    modeRow("开始新牌局", detail: session.canResume ? nil : localizedString("和三位电脑玩家一起打牌"),
                            icon: "plus")
                }
                .buttonStyle(TeaButtonStyle(prominent: !session.canResume, verticalPadding: 13))
                .accessibilityIdentifier(session.canResume ? "new-solo-game" : "practice-entry")
            } else {
                soloSaveChoices
            }

            tableActions

            Button { showsGesturePractice = true } label: {
                Label("手势练习", systemImage: "hand.draw")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TeaTheme.brass)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-gesture-practice")

            Button { sheet = .purchase(.settings) } label: {
                Label(access.soloAllowanceText, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(TeaTheme.muted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget, alignment: .leading)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("solo-remaining")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private var usualRules: TableRules {
        let preset = usesStandardFuzhouDefault ? nil : rulesetLibrary.preset(for: hostCustomRulesetID)
        return TableRules(hostRuleset, houseRules: preset)
    }

    private func createTable(replacing saved: SavedMahjongTable? = nil) {
        guard access.authorizeHosting() else { sheet = .purchase(.hosting); return }
        if needsFirstRulesetChoice { sheet = .hostSetup(saved) }
        else { openTable(usualRules, replacing: saved) }
    }

    private func openTable(_ rules: TableRules, replacing saved: SavedMahjongTable?) {
        nearby.create(name: NearbyNickname.storedName, ruleset: rules.selection, houseRules: rules.houseRules,
                      revealsSettledHands: rules.reveal, replacing: saved)
        if nearby.isHost { path = [.nearby] }
        else if nearby.notice == .hostingLocked { sheet = .purchase(.hosting) }
    }

    private func resume(_ saved: SavedMahjongTable) {
        nearby.resumeHost(saved)
        if nearby.isHost { path = [.nearby] }
        else if nearby.notice == .hostingLocked { sheet = .purchase(.hosting) }
    }

    @ViewBuilder private var tableActions: some View {
        if nearby.isInRoom {
            Button { path = [.nearby] } label: {
                modeRow("返回附近牌桌", detail: nearby.roomName.map { localizedString("\($0)的牌桌") },
                        icon: "person.2.fill")
            }
            .buttonStyle(TeaButtonStyle())
            .accessibilityIdentifier("nearby-return")
        } else {
            if let saved = nearby.savedHost {
                HStack {
                    Button { resume(saved) } label: {
                        let rules = saved.ruleset.displayTitle(houseRules: saved.houseRules)
                        let status = saved.round.map { localizedString("第 \($0) 局") } ?? localizedString("等待开局")
                        modeRow("恢复上次牌桌", detail: "\(saved.code) · \(rules) · \(status)", icon: "arrow.counterclockwise")
                    }
                    .buttonStyle(TeaButtonStyle())
                    .accessibilityIdentifier("resume-host")
                    Menu {
                        Button("结束原牌桌", role: .destructive) { endingHost = saved }
                            .accessibilityIdentifier("end-saved-table")
                    } label: {
                        Label("牌桌操作", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: TeaTheme.hitTarget, minHeight: TeaTheme.hitTarget)
                    }
                    .accessibilityIdentifier("saved-table-options")
                }
            }
            if let error = nearby.hostSaveError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error.message).font(.subheadline)
                    HStack {
                        Button("重试") { nearby.refreshSavedHost() }
                        if error == .invalid || error == .incompatible {
                            Button("删除牌桌", role: .destructive) { discardHost = true }
                        }
                    }
                }
                .padding(12).teaPanel()
            }
            if let previous = nearby.lastRoomName {
                HStack {
                    Button("返回上次牌桌 · \(previous)") {
                        nearby.resumeLastRoom()
                        path = [.nearby]
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityIdentifier("resume-guest")
                    Menu {
                        ForEach(nearby.earlierRooms, id: \.id) { room in
                            Button("返回\(room.name)的牌桌 · \(room.id.uuidString.prefix(4))") {
                                nearby.joinInvite(room.id, name: { NearbyNickname.storedName })
                                path = [.nearby]
                            }
                        }
                        Button("忘记上次牌桌", role: .destructive) { nearby.forgetLastRoom() }
                    } label: { Label("上次牌桌选项", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                    .frame(minWidth: TeaTheme.hitTarget, minHeight: TeaTheme.hitTarget)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("附近联机").font(.headline).foregroundStyle(TeaTheme.brass)
                if nearby.savedHost == nil {
                    if needsFirstRulesetChoice {
                        Text("首次开桌时选择玩法").font(.footnote).foregroundStyle(TeaTheme.muted)
                    } else {
                        let rules = usualRules.selection.displayTitle(houseRules: usualRules.houseRules)
                        Text("常用玩法 · \(rules)").font(.footnote).foregroundStyle(TeaTheme.muted)
                    }
                }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button {
                        nearby.refreshSavedHost()
                        guard nearby.hostSaveError == nil else { return }
                        if let saved = nearby.savedHost { replacingHost = saved }
                        else { createTable() }
                    } label: {
                        Label(nearby.savedHost == nil ? "创建牌桌" : "创建新牌桌", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(TeaButtonStyle(prominent: nearby.savedHost == nil, verticalPadding: 13))
                    .accessibilityIdentifier("host-create")
                    Button {
                        nearby.beginLobbyChoice()
                        path = [.nearby]
                    } label: {
                        Label("加入牌桌", systemImage: "person.2.fill").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false, verticalPadding: 13))
                    .accessibilityIdentifier("nearby-entry")
                }
                Text("加入牌友的牌桌始终免费。").font(.footnote).foregroundStyle(TeaTheme.muted)
            }
            .padding(14).teaPanel()
        }
    }

    private func savedSoloEntry(_ table: TableState) -> some View {
        VStack(spacing: 0) {
            Button { path.append(.solo) } label: {
                let rules = table.ruleset.displayTitle(houseRules: table.houseRules)
                modeRow("继续单机", detail: localizedString("本桌规则 · \(rules)"),
                        icon: "arrow.counterclockwise")
            }
            .buttonStyle(TeaButtonStyle(verticalPadding: 13))
            .accessibilityIdentifier("practice-entry")
            RulesetDetailsButton(ruleset: table.ruleset, houseRules: table.houseRules,
                                 resetsStreakOnPassingDraw: table.resetsStreakOnPassingDraw == true,
                                 title: localizedString("本桌规则详情"), subtitle: table.localizedHandTitle,
                                 identifier: "saved-solo-rules")
                .padding(.horizontal, 14)
        }
        .teaPanel(corner: TeaTheme.controlCorner)
    }

    private var soloSaveChoices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择保留的单机牌局")
                .font(.headline).foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            if saveChoiceFailed {
                Text("暂时无法保留牌局，请重试。")
                    .font(.footnote).foregroundStyle(TeaTheme.loss)
            }
            ForEach(session.savedTableChoices) { saved in
                let table = saved.table
                let title = table.ruleset.displayTitle(houseRules: table.houseRules)
                let score = table.players.first { $0.seat == table.viewer }?.score ?? 0
                Button { pendingSaveChoice = saved.slot } label: {
                    modeRow(saved.slot == .first ? "保留第一桌" : "保留第二桌",
                            detail: localizedString("\(title) · \(table.localizedHandTitle) · \(score)分"),
                            icon: "rectangle.on.rectangle")
                }
                .buttonStyle(TeaButtonStyle(prominent: false, verticalPadding: 13))
                .accessibilityIdentifier(saved.slot == .first ? "keep-first-solo" : "keep-second-solo")
            }
        }
        .padding(12)
        .teaPanel(corner: TeaTheme.controlCorner)
    }

    private func prepareSoloGame(_ ruleset: FuzhouRuleset, _ customID: String) -> Bool {
        let ruleset = ruleset.newTableSelection
        let houseRules = ruleset.isFuzhou ? rulesetLibrary.preset(for: customID) : nil
        let isFirstChoice = hasNoRulesetHistory
        guard session.startNew(ruleset: ruleset, houseRules: houseRules) else { return false }
        if isFirstChoice { preferredRulesetID = ruleset.rawValue }
        // Preserve the previous Fuzhou choice before replacing the mode's last-used ruleset.
        savedSoloFuzhouScoring = fuzhouScoring(of: ruleset) ?? soloFuzhouScoring
        soloRulesetID = ruleset.rawValue
        if ruleset.isFuzhou { customRulesetID = houseRules?.id.uuidString ?? "" }
        opensSoloAfterSetup = true
        return true
    }

    private func rememberHostRuleset(_ ruleset: FuzhouRuleset, houseRules: FuzhouHouseRules?) {
        if hasNoRulesetHistory { preferredRulesetID = ruleset.rawValue }
        savedHostFuzhouScoring = fuzhouScoring(of: ruleset) ?? hostFuzhouScoring
        hostRulesetID = ruleset.rawValue
        if ruleset.isFuzhou { hostCustomRulesetID = houseRules?.id.uuidString ?? "" }
    }

    private func openPreparedSoloGame() {
        if opensSoloAfterSetup {
            opensSoloAfterSetup = false
            path.append(.solo)
        }
    }

    private func homeHero(wide: Bool) -> some View {
        VStack(spacing: wide ? 10 : 20) {
            HStack(spacing: -7) {
                TileFace(kind: TileKind(.bamboo, 1))
                    .frame(width: wide ? 55 : 68, height: wide ? 77 : 95)
                    .rotationEffect(.degrees(-16))
                    .offset(y: 9)
                TileFace(kind: TileKind(.circles, 5), gold: true)
                    .frame(width: wide ? 62 : 77, height: wide ? 86 : 107)
                    .rotationEffect(.degrees(-4))
                    .zIndex(1)
                TileFace(kind: TileKind(.characters, 8))
                    .frame(width: wide ? 55 : 68, height: wide ? 77 : 95)
                    .rotationEffect(.degrees(14))
                    .offset(y: 9)
            }
            .padding(.vertical, 9)
            .shadow(color: .black.opacity(0.55), radius: 12, y: 10)
            .accessibilityHidden(true)
            VStack(spacing: 7) {
                Text(.init("app.brand.title", defaultValue: "同桌麻将"))
                    .font(TeaTheme.display)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(.init("app.brand.tagline", defaultValue: "单机练习，好友同桌"))
                    .font(.subheadline)
                    .foregroundStyle(TeaTheme.brass)
            }
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, wide ? 19 : 30)
        .frame(maxWidth: .infinity)
        .modifier(Felt(inlaid: true))
    }

    private func modeRow(_ title: LocalizedStringKey, detail: String?, icon: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(minWidth: 38, minHeight: 38)
                .background(.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.footnote).opacity(0.85) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SoloSetup: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let access: GameAccess
    @Environment(RulesetLibrary.self) private var library
    @AppStorage("solo.gesturePracticeSeen") private var hasSeenGesturePractice = false
    @State var ruleset: FuzhouRuleset?
    @State var customID: String
    let rememberedFuzhouRules: FuzhouRuleset
    let replacesUnfinishedGame: Bool
    let offersGesturePractice: Bool
    let start: (FuzhouRuleset, String) -> Bool
    @State private var confirmsRestart = false
    @State private var showsPurchase = false
    @State private var showsGesturePractice = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let selection = Binding($ruleset) {
                        if offersGesturePractice && !hasSeenGesturePractice {
                            practiceButton
                        }
                        RulesetPicker(title: "选择规则", selection: selection,
                                      selectedCustom: Binding(get: { library.preset(for: customID) },
                                                              set: { customID = $0?.id.uuidString ?? "" }),
                                      rememberedFuzhouRules: rememberedFuzhouRules)
                        Button(action: requestStart) {
                            Text("开局").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TeaButtonStyle(verticalPadding: 16))
                        .accessibilityIdentifier("start-solo-setup")
                    } else {
                        FirstRulesetPicker { ruleset = $0 }
                    }
                }
                .padding(TeaTheme.gutter)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .teaBackdrop()
            .modifier(HingeSafeContent())
            .navigationTitle("开始新牌局")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .accessibilityIdentifier("cancel-solo-setup")
                }
            }
            .alert("开始新的单机牌局？", isPresented: $confirmsRestart) {
                Button("重新开始", role: .destructive, action: begin)
                    .accessibilityIdentifier("confirm-new-solo-game")
                Button("取消", role: .cancel) {}
            } message: {
                if let ruleset {
                    let houseRules = ruleset.isFuzhou ? library.preset(for: customID) : nil
                    let title = ruleset.displayTitle(houseRules: houseRules)
                    Text("新牌局采用「\(title)」，从东一局开始。当前单机牌局的进度会被清除。")
                }
            }
            .sheet(isPresented: $showsPurchase) { PurchaseSheet(reason: .solo, access: access) }
            .fullScreenCover(isPresented: $showsGesturePractice) { GesturePractice() }
        }
        .presentationDetents(typeSize.isAccessibilitySize || ruleset == nil ? [.large] : [.medium, .large])
    }

    private var practiceButton: some View {
        Button { showsGesturePractice = true } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Label("手势练习", systemImage: "hand.draw")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("试一下")
                    .foregroundStyle(TeaTheme.brass)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(TeaButtonStyle(prominent: false))
        .accessibilityIdentifier("solo-gesture-practice")
    }

    private func requestStart() {
        access.refreshClock()
        if !access.canBeginSoloHand { showsPurchase = true }
        else if replacesUnfinishedGame { confirmsRestart = true }
        else { begin() }
    }

    private func begin() {
        guard let ruleset else { return }
        if start(ruleset, customID) {
            hasSeenGesturePractice = true
            dismiss()
        } else {
            showsPurchase = true
        }
    }
}

struct SettingsView: View {
    let access: GameAccess
    @Environment(GameLanguagePreference.self) private var language
    @Environment(\.dismiss) private var dismiss
    @AppStorage("practice.haptics.enabled") private var hapticsEnabled = true
    @AppStorage("table.sound.enabled") private var soundEnabled = true
    @AppStorage("table.sound.nearbyOwnMovesOnly") private var nearbyOwnMovesOnly = true
    @AppStorage(NearbyNickname.storageKey) private var nickname = ""
    @AppStorage("appearance.mode") private var appearance = GameAppearance.system
    @AppStorage("table.boardStyle") private var boardStyle = BoardStyle.automatic
    @AppStorage("table.tileStyle") private var storedTileMaterial = TileMaterialStyle.automatic.rawValue
    @AppStorage(TileFaceStyle.storageKey) private var tileFaceStyle = TileFaceStyle.photoMatched
    @AppStorage(TileLabels.storageKey) private var tileLabels = TileLabels.automatic
    private enum Sheet: Identifiable {
        case language, nickname
        var id: Self { self }
    }
    @State private var sheet: Sheet?

    private var tileMaterial: Binding<TileMaterialStyle> {
        Binding(get: { TileMaterialStyle(storedValue: storedTileMaterial) },
                set: { storedTileMaterial = $0.rawValue })
    }

    private func documentationURL(_ page: String) -> URL {
        let code = language.activeLanguage
        let languagePath = code == .simplifiedChinese ? "" : "\(code.rawValue.lowercased())/"
        return URL(string: "https://mj.jenny.media/\(page)/\(languagePath)")!
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { sheet = .language } label: {
                        LabeledContent {
                            Text(verbatim: language.activeLanguage.name)
                        } label: {
                            Label("语言", systemImage: "globe").foregroundStyle(TeaTheme.ink)
                        }
                    }
                    .accessibilityHint("更改游戏语言")
                    .accessibilityIdentifier("app-language-settings")
                }
                .listRowBackground(TeaTheme.surface)
                Section("版本与购买") {
                    NavigationLink {
                        PurchaseView(reason: .settings, access: access)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(access.statusTitle)
                            Text(access.soloAllowanceText).font(.footnote).foregroundStyle(TeaTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("access-entry")
                }
                .listRowBackground(TeaTheme.surface)
                Section {
                    DefaultRulesetSetting()
                } header: {
                    Text(variantText("variant.default.gameplay"))
                }
                .listRowBackground(TeaTheme.surface)

                AppearanceSettings(appearance: $appearance, boardStyle: $boardStyle,
                                   tileMaterial: tileMaterial, tileFaceStyle: $tileFaceStyle,
                                   tileLabels: $tileLabels, hapticsEnabled: hapticsEnabled)

                Section("操作反馈") {
                    Toggle("触感", isOn: $hapticsEnabled)
                    Toggle("牌桌音效", isOn: $soundEnabled)
                    Toggle("联机时只播自己的音效", isOn: $nearbyOwnMovesOnly)
                        .disabled(!soundEnabled)
                    Text("开启后，附近联机时只会听到自己出牌、吃、碰、杠和胡牌的音效。")
                        .font(.footnote)
                }
                .listRowBackground(TeaTheme.surface)
                Section("附近联机") {
                    NearbyNicknameButton(nickname: nickname) { sheet = .nickname }
                }
                .listRowBackground(TeaTheme.surface)
                Section("支持与隐私") {
                    Link("使用帮助", destination: documentationURL("support"))
                    Link("隐私政策", destination: documentationURL("privacy"))
                }
                .listRowBackground(TeaTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .tint(TeaTheme.brass)
            .modifier(HingeSafeContent())
            .teaBackdrop()
            .navigationTitle(Text(verbatim: localizedString("设置")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .language: LanguageChooser().mahjongPresentationLanguage()
            case .nickname: NearbyNicknameEditor(nickname: $nickname)
            }
        }
        .gameAppearance(appearance)
    }
}
