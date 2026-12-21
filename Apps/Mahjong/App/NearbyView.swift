import CoreImage
import CoreImage.CIFilterBuiltins
import FuzhouAccess
import FuzhouCore
import FuzhouNearby
import SwiftUI
import UIKit

struct NearbyView: View {
    let session: NearbySession
    let initialRuleset: FuzhouRuleset?
    let customRulesetID: String
    let rememberedFuzhouRules: FuzhouRuleset
    @Environment(GameAccess.self) private var access
    @Environment(RulesetLibrary.self) private var rulesetLibrary
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var purchaseReason: AccessReason?

    @AppStorage(NearbyNickname.storageKey) private var nickname = ""
    @Environment(\.openURL) private var openURL
    @State private var showsNicknameEditor = false
    @State private var showsHostSetup = false
    @State private var hostRuleset: FuzhouRuleset?
    @State private var draftCustomRulesetID = ""
    @State private var revealsSettledHands = false
    @State private var showsInvite = false
    @State private var showsScanner = false
    @State private var confirmsLeave = false
    @State private var replacement: NearbySeatReplacement?
    @State private var inviteCode = ""
    @FocusState private var enteringInviteCode: Bool
    private var handReviewVersionRequirement: String {
        localizedString("公开手牌的牌桌只接受支持此功能的版本。")
    }

    var body: some View {
        Group {
            if let table = session.table {
                MatchView(session: session, incomingRoomInvitationID: session.roomSwitch?.id)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                if session.isHost, let roomID = session.roomID {
                                    ForEach(session.players.filter { !$0.connected }) { player in
                                        let choice = NearbySeatReplacement(roomID: roomID, player: player,
                                                                          wind: table.wind(for: player.seat))
                                        Button("让电脑接替\(choice.seatLabel)") { replacement = choice }
                                    }
                                }
                                Button("离开牌桌", role: .destructive) { confirmsLeave = true }
                            } label: {
                                Label("牌桌操作", systemImage: "ellipsis.circle")
                            }
                        }
                    }
            } else {
                lobby
                    .navigationTitle("附近联机")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if let offer = session.roomSwitch {
                    switchPrompt(offer)
                }
                if let prior = session.unconfirmedDeparture {
                    HStack {
                        Text("未收到\(prior)的离桌确认。旧牌桌可能还在等你。需要时，请联系原房主。")
                            .font(.subheadline)
                        Spacer()
                        Button("关闭", systemImage: "xmark") { session.dismissUnconfirmedDeparture() }
                            .labelStyle(.iconOnly)
                            .frame(minWidth: TeaTheme.hitTarget, minHeight: TeaTheme.hitTarget)
                    }
                    .padding(.horizontal, TeaTheme.gutter)
                    .teaPanel(corner: 0)
                }
                if let issue = session.seatStorageIssue {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text(issue.message).font(.subheadline)
                        Button("重试") { session.retrySeatStorage() }
                    }
                    .padding(8)
                    .teaPanel(corner: 0)
                }
                if let recovery = session.recovery { recoveryBar(recovery) }
            }
        }
        .task { session.browse() }
        .onDisappear {
            if let round = session.openingRound { session.finishOpening(round) }
            if !session.isInRoom { session.stopBrowsing() }
            session.setInviteJoiningDeferred(false)
        }
        .sheet(isPresented: $showsNicknameEditor, onDismiss: {
            session.setInviteJoiningDeferred(false)
        }) {
            NearbyNicknameEditor(nickname: $nickname)
        }
        .sheet(item: $purchaseReason) { PurchaseSheet(reason: $0) }
        .sheet(isPresented: $showsHostSetup) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 16) {
                        if let selection = Binding($hostRuleset) {
                            RulesetPicker(title: "新牌桌的玩法", selection: selection, selectedCustomID: $draftCustomRulesetID,
                                          rememberedFuzhouRules: rememberedFuzhouRules)
                            hostTableOptions
                        } else {
                            FirstRulesetPicker { hostRuleset = $0 }
                        }
                    }
                    .padding(TeaTheme.gutter)
                    .frame(maxWidth: TeaTheme.contentWidth)
                    .frame(maxWidth: .infinity)
                }
                .modifier(HingeSafeContent())
                .teaBackdrop()
                .navigationTitle("创建牌桌")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showsHostSetup = false }
                            .accessibilityIdentifier("cancel-host-setup")
                    }
                }
            }
        }
        .sheet(isPresented: $showsInvite) {
            if let id = session.roomID {
                InviteView(id: id, usesRegionalRules: session.update?.ruleset.isFuzhou == false)
            }
        }
        .sheet(isPresented: $showsScanner) {
            InviteScanner { id in
                showsScanner = false
                session.joinInvite(id, name: { NearbyNickname.storedName }, previewsRules: true)
            }
        }
        .confirmationDialog("离开当前牌桌？", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("离开牌桌", role: .destructive) { session.leave() }
            Button("继续对局", role: .cancel) {}
        } message: {
            Text(session.isHost ? "离开后，所有人的牌局都会结束。" : "离开后，你的位置会由电脑接替。")
        }
        .alert("让电脑接替这位牌友？", isPresented: Binding(
            get: { replacement != nil }, set: { if !$0 { replacement = nil } }
        ), presenting: replacement) { choice in
            Button("取消", role: .cancel) {}
            Button("让电脑接替\(choice.seatLabel)", role: .destructive) {
                if session.roomID == choice.roomID { session.substitute(choice.player.seat) }
            }
        } message: { choice in
            Text("电脑将接替\(choice.seatLabel)。该牌友将无法回到这张牌桌。")
        }
        .onChange(of: session.players) {
            if let replacement, !session.players.contains(replacement.player) { self.replacement = nil }
        }
        .onChange(of: session.latestInvitationID) {
            showsInvite = false
            showsScanner = false
            if session.roomSwitch != nil { showsNicknameEditor = false }
            showsHostSetup = false
            purchaseReason = nil
            confirmsLeave = false
            replacement = nil
        }
    }

    private func invitePreview(_ id: UUID, room: DiscoveredRoom) -> some View {
        let destination = "\(room.name) · \(room.code)"
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            Text("收到牌桌邀请：\(destination)").font(.headline)
            inviteRuleSummary(room)
            layout {
                Button("取消") { session.cancelInviteSearch() }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityIdentifier("invite-preview-cancel")
                Button("加入") { session.confirmInvite(id, previewedRoom: room) }
                    .buttonStyle(TeaButtonStyle())
                    .accessibilityIdentifier("invite-preview-join")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TeaTheme.gutter)
        .padding(14)
        .teaPanel()
    }

    private func inviteRuleSummary(_ room: DiscoveredRoom) -> some View {
        Label(advertisedRuleTitle(room) ?? variantText("variant.invite.rulesUnavailable"),
              systemImage: "list.bullet.rectangle")
            .font(.subheadline)
            .accessibilityIdentifier("invite-rules-preview")
    }

    private func advertisedRuleTitle(_ room: DiscoveredRoom) -> String? {
        guard let rules = room.advertisedRuleset else { return nil }
        if !rules.isFuzhou { return rules.title }
        let variant = variantText("variant.fuzhou")
        if rules == .legacy { return variant }
        let title = room.advertisesCustomRules ? localizedString("自定义规则") : rules.title
        return localizedString("\(variant) · \(title)")
    }

    private func switchPrompt(_ offer: NearbySession.RoomSwitch) -> some View {
        let source = [session.roomName, String(offer.from.uuidString.prefix(4))].compactMap { $0 }.joined(separator: " · ")
        let room = session.inviteDestination
        let unavailable = session.inviteSearch == .switchUnavailable
        let destination = room.map { "\($0.name) · \($0.code)" } ?? String(offer.to.uuidString.prefix(4))
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            Text("收到牌桌邀请：\(destination)").font(.headline)
            if let room {
                inviteRuleSummary(room)
            } else if session.inviteNeedsRulesPreview {
                let notice: NearbySession.Notice = unavailable ? .invitedRoomUnavailable : .searchingForInvite
                Text(notice.message).font(.subheadline)
            }
            if session.isInRoom {
                Text(session.isHost
                     ? localizedString("切换后，当前牌桌（\(source)）将对所有人关闭。")
                     : localizedString("切换后，你将离开当前牌桌（\(source)）。"))
                    .font(.subheadline)
            }
            if session.table != nil, session.notice == .hostUnverified {
                Text(NearbySession.Notice.hostUnverified.message).font(.subheadline)
            }
            layout {
                Button(session.isInRoom ? localizedString("留在这桌") : localizedString("留在大厅")) {
                    session.respond(to: offer, switchTables: false)
                }
                    .buttonStyle(TeaButtonStyle()).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("invite-stay")
                if unavailable && room == nil {
                    Button("重新查找邀请牌桌") { session.retryInviteSearch() }
                        .buttonStyle(TeaButtonStyle(prominent: false))
                        .accessibilityIdentifier("invite-switch-retry")
                } else {
                    Button(session.isInRoom ? localizedString("切换牌桌") : localizedString("加入"),
                           role: session.isInRoom ? .destructive : nil) {
                        session.respond(to: offer, switchTables: true, previewedRoom: room)
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .disabled(session.inviteNeedsRulesPreview && room == nil)
                    .accessibilityIdentifier("invite-switch")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TeaTheme.gutter)
        .padding(.vertical, 8)
        .teaPanel(corner: 0)
    }

    private func recoveryBar(_ state: NearbySession.Recovery) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if state == .reconnecting {
                Label("正在重新连接房主…", systemImage: "wifi.exclamationmark")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("暂时连不上房主").font(.subheadline.weight(.semibold))
                Text("牌桌可能已关闭。你可以重试，或返回大厅。")
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
            }
            HStack(spacing: 8) {
                if state == .unavailable {
                    Button("重试") { session.retryRecovery() }.buttonStyle(TeaButtonStyle())
                }
                Button("返回大厅") { session.returnToLobby() }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityIdentifier("recovery-lobby")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TeaTheme.gutter)
        .padding(.vertical, 8)
        .teaPanel(corner: 0)
    }

    private var lobby: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(session.isInRoom
                         ? (session.isHost ? "你的牌桌" : "\(session.roomName ?? NearbyNickname.fallbackName)的牌桌")
                         : "与牌友同桌")
                        .font(TeaTheme.display)
                        .accessibilityAddTraits(.isHeader)
                    Label("无需连接互联网", systemImage: "dot.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TeaTheme.brass)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Felt(inlaid: true))

                if let notice = session.notice {
                    Text(notice.message).font(.subheadline).foregroundStyle(TeaTheme.muted)
                    if notice.offersLocalNetworkSettings {
                        Button("打开设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(TeaButtonStyle(prominent: false))
                    }
                }
                if let search = session.inviteSearch, search == .searching || search == .unavailable {
                    HStack(spacing: 8) {
                        if search == .unavailable {
                            Button("重新查找邀请牌桌") { session.retryInviteSearch() }
                                .buttonStyle(TeaButtonStyle())
                        }
                        Button("取消查找") { session.beginLobbyChoice() }
                            .buttonStyle(TeaButtonStyle(prominent: false))
                            .accessibilityIdentifier("cancel-invite-search")
                    }
                }

                if session.needsHandReviewConfirmation {
                    handReviewConfirmation
                } else if session.inviteSearch == .confirmJoin,
                          let id = session.latestInvitationID, let room = session.inviteDestination {
                    invitePreview(id, room: room)
                } else if session.isInRoom && !session.automaticallyReturning {
                    roster
                } else {
                    discovery
                }
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: TeaTheme.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .modifier(HingeSafeContent())
        .teaBackdrop()
    }

    private var handReviewConfirmation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("本桌会公开手牌")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("每局结束时，同桌玩家都能查看你的手牌。你也可以查看他们的手牌。")
                .font(.subheadline)
            Button("同意并加入") { session.confirmHandReview() }
                .buttonStyle(TeaButtonStyle())
                .accessibilityIdentifier("confirm-room-hand-review")
            Button("取消加入") { session.declineHandReview() }
                .buttonStyle(TeaButtonStyle(prominent: false))
        }
        .padding(TeaTheme.gutter)
        .teaPanel()
    }

    private var discovery: some View {
        Group {
            NearbyNicknameButton(nickname: nickname) {
                session.setInviteJoiningDeferred(true)
                showsNicknameEditor = true
            }
            .padding(.horizontal, 12)
            .teaPanel(corner: TeaTheme.controlCorner)

            if let previous = session.lastRoomName {
                HStack {
                    Button("返回上次牌桌 · \(previous)") { session.resumeLastRoom() }
                        .buttonStyle(TeaButtonStyle(prominent: false))
                        .disabled(session.inviteSearch == .searching)
                    Menu {
                        ForEach(session.earlierRooms, id: \.id) { room in
                            Button("返回\(room.name)的牌桌 · \(room.id.uuidString.prefix(4))") {
                                session.joinInvite(room.id, name: { NearbyNickname.storedName })
                            }
                        }
                        Button("忘记上次牌桌", role: .destructive) { session.forgetLastRoom() }
                    } label: { Label("上次牌桌选项", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("加入附近牌桌")
                    .font(.headline).foregroundStyle(TeaTheme.brass)
                    .accessibilityAddTraits(.isHeader)
                Text("加入牌友的牌桌始终免费。").font(.footnote).foregroundStyle(TeaTheme.muted)
                Button {
                    session.beginLobbyChoice()
                    showsScanner = true
                } label: {
                    Label("扫码加入", systemImage: "qrcode.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TeaButtonStyle())
                .accessibilityIdentifier("scan-invite")
                ForEach(session.rooms) { room in
                    Button {
                        session.join(room, name: nickname)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(room.name)的牌桌").font(.headline)
                                if let title = advertisedRuleTitle(room) {
                                    Text(title)
                                        .font(.footnote).foregroundStyle(TeaTheme.muted)
                                }
                                Text(room.code).font(.caption.monospaced()).foregroundStyle(TeaTheme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                }
                let codeLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                codeLayout {
                    TextField("4 位邀请码", text: $inviteCode)
                        .focused($enteringInviteCode)
                        .onChange(of: enteringInviteCode) { if enteringInviteCode { session.beginLobbyChoice() } }
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 10)
                        .frame(minHeight: TeaTheme.hitTarget)
                        .background(TeaTheme.canvas, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("nearby-invite-code")
                    Button("加入") {
                        if let room = inviteRoom { session.join(room, name: nickname) }
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .disabled(inviteRoom == nil)
                }

                if let title = inviteRoom.flatMap(advertisedRuleTitle) {
                    Text(title)
                        .font(.footnote).foregroundStyle(TeaTheme.muted)
                }
                if !inviteCode.isEmpty, inviteCode.count == 4, inviteRoom == nil {
                    Text("还未找到唯一匹配的牌桌。请核对邀请码，或扫描房主的二维码。")
                        .font(.footnote).foregroundStyle(TeaTheme.muted)
                }
                if session.rooms.isEmpty {
                    HStack {
                        if session.isBrowsing && session.notice == nil {
                            Label("正在查找附近牌桌…", systemImage: "wifi")
                                .font(.footnote).foregroundStyle(TeaTheme.muted)
                        }
                        Spacer()
                        Button("重新查找") { session.stopBrowsing(); session.browse() }
                            .disabled(session.inviteSearch == .searching)
                    }
                }
                Text("请靠近房主，并打开 Wi-Fi。")
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .teaPanel()

            Button {
                session.beginLobbyChoice()
                if access.authorizeHosting() {
                    hostRuleset = initialRuleset
                    draftCustomRulesetID = customRulesetID
                    revealsSettledHands = false
                    showsHostSetup = true
                } else {
                    purchaseReason = .hosting
                }
            } label: { Label("创建牌桌", systemImage: "plus").frame(maxWidth: .infinity) }
            .buttonStyle(TeaButtonStyle(prominent: false))
            .accessibilityIdentifier("host-create")
        }
    }

    @ViewBuilder
    private var hostTableOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("结算后公开手牌", isOn: $revealsSettledHands)
                .accessibilityIdentifier("room-reveal-hands-toggle")
            Text("开启后，每局结束时，同桌玩家都能查看公开的手牌。\(handReviewVersionRequirement)")
                .font(.footnote).foregroundStyle(TeaTheme.muted)
                .accessibilityIdentifier("room-hand-review-setup-note")
        }
        .padding(12)
        .teaPanel()
        Button {
            guard let ruleset = hostRuleset?.newTableSelection else { return }
            let houseRules = ruleset.isFuzhou ? rulesetLibrary.preset(for: draftCustomRulesetID) : nil
            session.create(name: nickname, ruleset: ruleset, houseRules: houseRules,
                           revealsSettledHands: revealsSettledHands)
            showsHostSetup = false
        } label: { Text("确认创建").frame(maxWidth: .infinity) }
        .buttonStyle(TeaButtonStyle())
        .accessibilityIdentifier("confirm-host-create")
    }

    private var inviteRoom: DiscoveredRoom? {
        let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = session.rooms.filter { $0.code.caseInsensitiveCompare(code) == .orderedSame }
        return matches.count == 1 ? matches[0] : nil
    }

    private var roster: some View {
        Group {
            if let update = session.update {
                let revealsHands = update.revealsSettledHands == true
                let handReviewStatus = revealsHands ? localizedString(.init("setting.on", defaultValue: "开启"))
                    : localizedString(.init("setting.off", defaultValue: "关闭"))
                Label("玩法 · \(update.houseRules?.name ?? update.ruleset.title)", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("room-ruleset")
                if let printing = update.handListPrinting {
                    Text(printing).font(.footnote)
                }
                RulesetDetailsButton(ruleset: update.ruleset, houseRules: update.houseRules,
                                     resetsStreakOnPassingDraw: update.resetsStreakOnPassingDraw)
                    .id(session.roomSwitch?.id)
                Label("结算后公开手牌 · \(handReviewStatus)",
                      systemImage: "rectangle.on.rectangle")
                    .font(.subheadline)
                    .accessibilityIdentifier("room-reveal-hands-rule")
                Text(revealsHands ? handReviewVersionRequirement
                     : localizedString("旧版玩家在结算前可能看不到别人的暗杠。建议同桌都更新到最新版。"))
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
                    .accessibilityIdentifier("room-version-note")
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(session.players) { player in
                    HStack {
                        SeatBadge(seat: player.seat, highlighted: player.seat == .east)
                        Text(player.name)
                        Spacer()
                        Text(player.seat == .east ? "房主" : player.connected ? "已入座" : "已断开，等待重连")
                            .font(.caption).foregroundStyle(TeaTheme.muted)
                    }
                    .frame(minHeight: TeaTheme.hitTarget)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .teaPanel()
            if session.isHost {
                Text(session.canStart ? "开局时，空位会由电脑补上。" : "至少有一位牌友入座后才可以开局。")
                    .font(.footnote).foregroundStyle(TeaTheme.muted)
                Button {
                    if access.authorizeHosting() { session.startMatch() }
                    else { purchaseReason = .hosting }
                } label: { Text(access.canHost ? "开始对局" : "解锁并开始对局").frame(maxWidth: .infinity) }
                    .buttonStyle(TeaButtonStyle())
                    .disabled(!session.canStart)
                    .accessibilityIdentifier("host-start")
                Button("分享邀请") { showsInvite = true }
                    .buttonStyle(TeaButtonStyle(prominent: false))
            } else if session.connected {
                Text("等待房主开局").font(.footnote).foregroundStyle(TeaTheme.muted)
            }
            Button("离开牌桌") { session.leave() }
                .buttonStyle(TeaButtonStyle(prominent: false))
        }
    }
}

struct NearbySeatReplacement {
    let roomID: UUID
    let player: RoomPlayer
    let wind: Seat

    @MainActor var seatLabel: String { localizedString("\(wind.localizedWindName)风 · \(player.name)") }
}

@MainActor
private extension NearbySession.Notice {
    var message: String {
        switch self {
        case .discoveryWaiting: localizedString("请确认 Wi-Fi 已开启，并在设置中允许本地网络访问。")
        case .discoveryFailed: localizedString("无法查找附近牌桌。请检查 Wi-Fi 和本地网络权限。")
        case .hostingLocked: localizedString("开启免费体验或解锁完整版后，可以创建牌桌。加入牌友的牌桌免费。")
        case .hostUnverified: localizedString("无法确认原来的房主，请向房主确认牌桌。")
        case .joining: localizedString("正在加入牌桌…")
        case .searchingForInvite: localizedString("正在查找牌友邀请你加入的牌桌…")
        case .invitedRoomUnavailable: localizedString("没找到这张牌桌。请打开 Wi-Fi，并确认房主在附近，牌桌还没关闭。")
        case .startLocked: localizedString("当前无法开局。解锁完整版后可以继续做房主。")
        case .leaveUnconfirmed: localizedString("未收到房主的离桌确认。可返回上次牌桌查看座位。")
        case .hostingWaiting: localizedString("请确认 Wi-Fi 已开启，并允许本地网络访问。")
        case .hostingFailed: localizedString("无法创建牌桌。请在设置中检查本地网络访问权限。")
        case .roomUnreachable: localizedString("连不上这张牌桌。请在列表中重新选择。")
        case .seatReleased: localizedString("原来的座位已释放。请让房主新建牌桌后再邀请你。")
        case .roomFullOrStarted: localizedString("牌桌已满或对局已开始。")
        case .incompatibleRules: variantText("variant.incompatible")
        case .hostClosed: localizedString("房主已结束牌桌。")
        case .joinFailed: localizedString("没能加入牌桌。请检查 Wi-Fi，再试一次。")
        }
    }

    var offersLocalNetworkSettings: Bool {
        switch self {
        case .discoveryWaiting, .discoveryFailed, .hostingWaiting, .hostingFailed: true
        default: false
        }
    }
}

@MainActor
private extension NearbySession.SeatStorageIssue {
    var message: String {
        switch self {
        case .readFailed: localizedString("暂时无法读取已保存的座位。请重试后再加入牌桌。")
        case .clearFailed: localizedString("未能清除上次的座位记录。")
        case .saveFailed: localizedString("未能保存座位记录。")
        }
    }
}

@MainActor
enum NearbyNickname {
    static let storageKey = "nearby.nickname"
    static var storedName: String { UserDefaults.standard.string(forKey: storageKey) ?? "" }
    static var fallbackName: String { localizedString("牌友") }

    private static let simplifiedNames = [
        "安", "宝", "彬", "晨", "川", "春", "丹", "冬", "东", "芳", "菲", "飞", "峰", "福", "海", "禾",
        "红", "华", "欢", "杰", "晶", "静", "凯", "康", "兰", "岚", "乐", "林", "琳", "龙", "梅", "米",
        "明", "敏", "楠", "宁", "鹏", "平", "萍", "青", "晴", "秋", "蓉", "荣", "松", "涛", "桃", "田",
        "文", "夏", "晓", "星", "雪", "阳", "宜", "英", "雨", "月", "远", "悦", "云", "珍", "竹", "卓",
    ].flatMap { ["阿\($0)", "小\($0)"] } + [
        "安安", "白白", "冰冰", "晨晨", "东东", "朵朵", "果果", "佳佳", "晶晶", "乐乐", "林林", "玲玲",
        "米米", "明明", "宁宁", "妞妞", "平平", "青青", "晴晴", "双双", "甜甜", "星星", "圆圆", "云云",
    ]

    private static let simplifiedFamily = [
        "哥哥", "姐姐", "弟弟", "妹妹", "爸爸", "妈妈", "爷爷", "奶奶", "外公", "外婆", "姥爷", "姥姥",
        "伯伯", "伯母", "叔叔", "婶婶", "阿姨", "姨妈", "姨父", "舅舅", "舅妈", "姑姑", "姑父", "姑妈",
        "表哥", "表姐", "表弟", "表妹", "堂哥", "堂姐", "堂弟", "堂妹",
    ]
    private static let traditionalNames = [
        "阿安", "阿寶", "阿晨", "阿東", "阿華", "阿傑", "阿凱", "阿蘭", "阿樂", "阿龍", "阿梅", "阿寧",
        "阿晴", "阿榮", "阿文", "阿陽", "阿雲", "小彬", "小春", "小芳", "小飛", "小玲", "小敏", "小雪",
        "安安", "朵朵", "佳佳", "樂樂", "米米", "妞妞", "青青", "甜甜", "星星", "圓圓",
    ]
    private static let traditionalFamily = [
        "哥哥", "姊姊", "弟弟", "妹妹", "爸爸", "媽媽", "爺爺", "奶奶", "外公", "外婆",
        "伯伯", "伯母", "叔叔", "嬸嬸", "阿姨", "姨丈", "舅舅", "舅媽", "姑姑", "姑丈",
        "表哥", "表姊", "表弟", "表妹", "堂哥", "堂姊", "堂弟", "堂妹",
    ]
    private static let englishNames = [
        "Alex", "Ari", "Ash", "Casey", "Charlie", "Dani", "Ellie", "Finn", "Frankie", "Jamie", "Jules", "Kai",
        "Leo", "Max", "Mia", "Nico", "Quinn", "Remy", "Riley", "Robin", "Sam", "Sasha", "Scout", "Theo", "Zoe",
    ]
    private static let spanishNames = [
        "Ale", "Ana", "Beto", "Cami", "Cata", "Dani", "Fede", "Gabi", "Isa", "Javi", "Juan", "Leo",
        "Lola", "Luci", "Lupe", "Luz", "Majo", "Mati", "Nico", "Paco", "Rafa", "Santi", "Sofi", "Tere", "Vale",
    ]

    private static var simpleNames: [String] {
        switch GameLanguagePreference.shared.activeLanguage {
        case .traditionalChinese: traditionalNames
        case .english: englishNames
        case .spanish: spanishNames
        case .simplifiedChinese, .device: simplifiedNames
        }
    }

    static var familyTitles: [String] {
        switch GameLanguagePreference.shared.activeLanguage {
        case .traditionalChinese: traditionalFamily
        case .english: ["Mom", "Dad", "Grandma", "Grandpa", "Nana", "Papa", "Sis", "Bro", "Auntie", "Uncle", "Cousin"]
        case .spanish: ["Mamá", "Papá", "Abuela", "Abuelo", "Abue", "Hermana", "Hermano", "Tía", "Tío", "Prima", "Primo"]
        case .simplifiedChinese, .device: simplifiedFamily
        }
    }

    static func prepareStoredName(in defaults: UserDefaults = .standard) {
        let stored = defaults.string(forKey: storageKey) ?? ""
        guard NearbyMatch.normalizedName(stored, fallback: "").isEmpty else { return }
        if let suggestion = (simpleNames + familyTitles).randomElement() {
            defaults.set(suggestion, forKey: storageKey)
        }
    }

    static func randomSuggestions(excluding excluded: Set<String>) -> [String] {
        Array(simpleNames.filter { !excluded.contains($0) }.shuffled().prefix(6))
    }
}

struct NearbyNicknameButton: View {
    let nickname: String
    let edit: () -> Void

    var body: some View {
        let displayName = NearbyMatch.normalizedName(nickname, fallback: NearbyNickname.fallbackName)
        Button(action: edit) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("我的昵称").font(.caption).foregroundStyle(TeaTheme.muted)
                    Text(displayName).font(.headline).foregroundStyle(TeaTheme.ink)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Label("更改", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TeaTheme.brass)
            }
            .padding(.vertical, 8)
            .frame(minHeight: TeaTheme.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("我的昵称")
        .accessibilityValue(displayName)
        .accessibilityHint("更改附近联机时使用的昵称")
        .accessibilityIdentifier("nearby-nickname")
    }
}

struct NearbyNicknameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var nickname: String
    @State private var draft: String
    @State private var suggestions: [String] = []
    @FocusState private var editing: Bool
    @ScaledMetric(relativeTo: .body) private var nameWidth: CGFloat = 86

    init(nickname: Binding<String>) {
        _nickname = nickname
        _draft = State(initialValue: nickname.wrappedValue)
    }

    private var cleaned: String { NearbyMatch.normalizedName(draft, fallback: "") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("输入昵称", text: $draft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($editing)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("nearby-nickname-input")
                } header: {
                    Text("昵称")
                } footer: {
                    Text("最多 12 个字符。创建或加入新牌桌时，牌友会看到这个昵称。")
                }
                .listRowBackground(TeaTheme.surface)

                Section("随机昵称") {
                    nameChoices(suggestions, identifierPrefix: "nearby-nickname-suggestion")
                    Button("换一批", systemImage: "shuffle", action: refreshSuggestions)
                        .accessibilityIdentifier("nearby-nickname-random")
                }
                .listRowBackground(TeaTheme.surface)

                Section("家庭称呼") {
                    nameChoices(NearbyNickname.familyTitles, identifierPrefix: "nearby-nickname-family")
                }
                .listRowBackground(TeaTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .modifier(HingeSafeContent())
            .teaBackdrop()
            .navigationTitle("更改昵称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(cleaned.isEmpty)
                        .accessibilityIdentifier("nearby-nickname-save")
                }
            }
            .onAppear {
                if suggestions.isEmpty { refreshSuggestions() }
            }
        }
        .presentationDetents([.large])
    }

    private func nameChoices(_ names: [String], identifierPrefix: String) -> some View {
        let selectedName = cleaned
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: nameWidth), spacing: 8)], spacing: 8) {
            ForEach(names, id: \.self) { name in
                let selected = name == selectedName
                Button {
                    draft = name
                    editing = false
                } label: {
                    Text(name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(TeaTheme.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget)
                        .teaPanel(corner: 8, emphasized: selected)
                        .overlay(alignment: .trailing) {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(TeaTheme.brass)
                                    .padding(.trailing, 6)
                                    .accessibilityHidden(true)
                                    .allowsHitTesting(false)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix)-\(name)")
            }
        }
        .padding(.vertical, 4)
    }

    private func refreshSuggestions() {
        suggestions = NearbyNickname.randomSuggestions(excluding: Set(suggestions).union([cleaned]))
    }

    private func save() {
        guard !cleaned.isEmpty else { return }
        nickname = cleaned
        dismiss()
    }
}

private struct InviteView: View {
    let id: UUID
    let usesRegionalRules: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let png = qrImage {
                        Image(uiImage: png)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 190)
                            .padding(16)
                            .background(.white, in: RoundedRectangle(cornerRadius: TeaTheme.controlCorner))
                            .accessibilityLabel("牌桌邀请二维码")
                    }
                    Text(id.uuidString.prefix(4))
                        .font(TeaTheme.display.monospaced()).foregroundStyle(TeaTheme.brass)
                    Text("请牌友打开「附近联机」，扫描二维码，或输入上方的 4 位邀请码。")
                        .font(.subheadline).multilineTextAlignment(.center)
                    if usesRegionalRules {
                        Text(variantText("variant.invite.regionalVersion"))
                            .font(.footnote)
                            .foregroundStyle(TeaTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(18)
                .frame(maxWidth: 360)
                .teaPanel()
                .padding(TeaTheme.gutter)
                .frame(maxWidth: .infinity)
            }
            .modifier(HingeSafeContent())
            .teaBackdrop()
            .navigationTitle("邀请牌友")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }

    private var qrImage: UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(RoomInvite.url(for: id, usesRegionalRules: usesRegionalRules).utf8)
        guard let output = filter.outputImage,
              let rendered = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: rendered)
    }
}
