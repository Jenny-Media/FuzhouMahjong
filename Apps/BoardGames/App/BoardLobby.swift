import GoCore
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI
import JunqiCore

enum BoardJoinRequest {
    case browse(BoardTitle?), scan, code(String)

    /// Preserve Bonjour's ordering within each section. A code can identify
    /// a different game in the same group of friends.
    func groups(_ rooms: [NearbyService.Advertisement]) -> (preferred: [NearbyService.Advertisement],
                                                          others: [NearbyService.Advertisement]) {
        guard let preferredTitle else { return ([], rooms) }
        return (rooms.filter { $0.boardSetup.title == preferredTitle },
                rooms.filter { $0.boardSetup.title != preferredTitle })
    }

    var preferredTitle: BoardTitle? {
        if case .browse(let title) = self { return title }
        return nil
    }
}

/// A software keyboard can cover the entire lower pane in Tabletop.
/// Present the editor from outside the folding layout so it keeps focus when
/// the keyboard changes which panes fit. Other postures keep inline entry.
struct BoardInviteEntry: View {
    @Binding var code: String
    @Binding var editing: Bool
    let find: (String) -> Void
    var edited: () -> Void = {}
    @Environment(\.boardFold) private var fold

    var body: some View {
        if fold == .tabletop {
            Button { editing = true } label: {
                Label {
                    if code.isEmpty { Text("输入邀请码") }
                    else { Text("邀请码 \(code)") }
                } icon: { Image(systemName: "keyboard") }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("nearby-enter-code")
        } else {
            BoardInviteCode(code: $code, find: find, edited: edited)
                .accessibilityHidden(editing)
        }
    }
}

struct BoardInvitePrompt: ViewModifier {
    @Binding var code: String
    @Binding var editing: Bool
    let find: (String) -> Void
    @State private var draft = ""

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $editing) {
                NavigationStack {
                    VStack {
                        BoardInviteCode(code: $draft, focusOnAppear: true) { value in
                            code = value
                            editing = false
                            find(value)
                        }
                        .textFieldStyle(.roundedBorder)
                        Spacer()
                    }
                    .padding()
                    .navigationTitle("输入邀请码").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { editing = false } }
                    }
                }
                .onAppear { draft = code }
                .presentationDetents([.medium, .large])
            }
    }
}

struct BoardInviteCode: View {
    @Binding var code: String
    var focusOnAppear = false
    @FocusState private var typing: Bool
    let find: (String) -> Void
    var edited: () -> Void = {}

    var body: some View {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        HStack {
            TextField("4 位邀请码", text: $code)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($typing)
                .onAppear { if focusOnAppear { typing = true } }
                .accessibilityIdentifier("nearby-code")
                .onChange(of: code) { edited() }
                .onSubmit { if cleaned.count == 4 { find(cleaned) } }
            Button("查找") { find(cleaned) }
                .buttonStyle(.bordered)
                .disabled(cleaned.count != 4)
                .accessibilityIdentifier("nearby-code-join")
        }
    }
}

struct BoardLobby: View {
    let session: GroupSession
    @Binding var invitation: UUID?
    var request: BoardJoinRequest = .browse(nil)
    @State private var handledRequest = false
    let authorizeHost: @MainActor () -> Bool
    let exit: () -> Void
    @AppStorage(BoardNickname.storageKey) private var nickname = ""
    @State private var previewName: String?
    @State private var checked: BoardJoinPreview?
    @State private var joining: (id: UUID, setup: GroupSetup)?
    @State private var endLegacy = false
    @State private var editName = false
    @State private var code = ""
    @State private var editingCode = false
    @State private var filterCode: String?
    @State private var finding = false
    @State private var scanning = false
    @State private var lookup = InvitationLookup<NearbyService.Advertisement>()
    @State private var problem: LobbyLabel?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            Group {
                if session.status == .browsing || session.status == .idle {
                    discovery
                } else {
                    // Existing reservations and checkpoints retain their original lobby.
                    NearbyLobby(session: session, nickname: $nickname, invitation: $invitation,
                                labels: boardLobbyLabel, inviteURL: { URL(string: BoardInvite.url(for: $0)) },
                                parseInvite: BoardInvite.id, roomDetails: { $0.boardSetup.summary },
                                previewBeforeJoining: true, waitingLabel: "等候中",
                                host: nil, authorizeStart: authorizeHost, join: join) {
                        if session.snapshot != nil {
                            Text("旧版房间沿用原有规则。结束后可创建新房间。").font(.footnote)
                        }
                        if let joining, session.status == .failed, session.error == .joinRejected {
                            // Reopen the same invitation for fresh identity and rules checks.
                            // A changed advertisement must never imply consent to the new game.
                            Button("重新查看房间") {
                                session.cancelAndBrowse()
                                invitation = joining.id
                            }
                            .accessibilityIdentifier("retry-room-preview")
                        } else if let setup = legacySetup {
                            Text(setup.summary).font(.headline)
                            Text(setup.title.rules)
                            setup.details
                        }
                    }
                }
            }
            .navigationTitle("加入房间").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("返回") {
                        if session.isHost { endLegacy = true } else { exit() }
                    }.accessibilityIdentifier("nearby-leave")
                }
            }
        }
        .alert("结束房间？", isPresented: $endLegacy) {
            Button("结束房间", role: .destructive, action: exit)
            Button("取消", role: .cancel) {}
        } message: { Text("离开会结束所有人的棋局。") }
        .modifier(BoardInvitePrompt(code: $code, editing: $editingCode, find: findCode))
        .sheet(isPresented: $editName) {
            BoardNicknameEditor(nickname: $nickname, language: .current)
        }
        .onAppear {
            if session.status == .idle { session.browse() }
            guard !handledRequest, invitation == nil else { return }
            handledRequest = true
            switch request {
            case .browse: break
            case .scan: scanning = true
            case .code(let input):
                code = input
                filterCode = input
                finding = true
            }
        }
        .task(id: finding) {
            guard finding else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            finding = false
        }
        .onChange(of: invitation, initial: true) {
            editingCode = false
            problem = nil
            checked = nil
            if let invitation {
                scanning = false
                editName = false
                previewName = BoardNickname.clean(nickname)
                lookup.begin(roomID: invitation)
                resolve()
            } else {
                lookup.cancel()
                previewName = nil
            }
        }
        .onChange(of: session.rooms.map(\.id)) { resolve() }
        .onChange(of: phase) { resolve() }
        .onChange(of: session.status) { resolve() }
    }

    private var legacySetup: GroupSetup? {
        if let id = session.snapshot?.lobbyTitle ?? session.hostRoom?.game.advertisedTitle {
            return GroupSetup(advertisement: id)
        }
        return joining?.setup
    }

    private func findCode(_ cleaned: String) {
        filterCode = cleaned
        if matches.count == 1 { invitation = matches.first?.id }
    }

    private func resolve() {
        guard phase == .active, session.status == .browsing else { lookup.pause(); return }
        _ = lookup.resolve(in: session.rooms, needsPreview: true)
    }

    private var discovery: some View {
        BoardLists {
            if let invitation {
                Section("收到邀请") {
                    Text("棋局 \(NearbyService.shortCode(for: invitation))")
                    if let room = lookup.destination(in: session.rooms), room.id == invitation {
                        BoardInviteIdentity(room: room, nickname: previewName ?? BoardNickname.clean(nickname), checked: $checked)
                        Text(room.boardSetup.summary).font(.headline)
                        Text(room.boardSetup.title.rules)
                        room.boardSetup.details
                    }
                }
            } else {
                Section {
                    Button { editName = true } label: {
                        HStack {
                            Label(BoardNickname.clean(nickname), systemImage: "person.circle")
                            Spacer()
                            Text("更改昵称").font(.subheadline)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("我的昵称")
                    .accessibilityValue(Text(verbatim: BoardNickname.clean(nickname)))
                    .accessibilityIdentifier("board-nickname")
                    Button { scanning = true } label: {
                        Label("扫描邀请二维码", systemImage: "qrcode.viewfinder")
                    }
                    .accessibilityIdentifier("nearby-scan")
                    BoardInviteEntry(code: $code, editing: $editingCode, find: findCode) {
                        guard code != filterCode else { return }
                        filterCode = nil
                        finding = false
                    }
                }
            }
        } details: {
            if let invitation {
                Section {
                    if let room = lookup.destination(in: session.rooms), room.id == invitation {
                        if let hint = room.admission?.lobbyHint { Text(boardLobbyLabel(hint)) }
                        Button("加入房间") {
                            do { try join(room) } catch { problem = .joinFailed }
                        }
                        .disabled(checked?.permits(room) != true)
                        .accessibilityIdentifier("join-preview")
                    } else if lookup.state == .unavailable {
                        Text(boardLobbyLabel(.inviteUnavailable))
                        Button("重新查找") { lookup.retry(); resolve() }
                    } else {
                        ProgressView("正在查找棋局…")
                    }
                    Button("取消邀请") { self.invitation = nil }.accessibilityIdentifier("cancel-invite-search")
                }
            } else {
                if filterCode != nil {
                    Button("显示所有房间") {
                        code = ""
                        filterCode = nil
                        finding = false
                    }
                    .accessibilityIdentifier("nearby-clear-code")
                }
                if let preferredTitle = request.preferredTitle, !matches.isEmpty {
                    let (preferred, others) = request.groups(matches)
                    if !preferred.isEmpty {
                        Section(preferredTitle.name) { rows(preferred) }
                    }
                    if !others.isEmpty {
                        Section("其他棋类") { rows(others) }
                    }
                } else {
                    Section("加入朋友的棋局") {
                        if matches.isEmpty {
                            if filterCode != nil && !finding { Text(boardLobbyLabel(.invalidCode)) }
                            else { ProgressView("正在查找附近的棋局…") }
                        }
                        rows(matches)
                    }
                }
            }
            if let problem { Text(boardLobbyLabel(problem)).foregroundStyle(.secondary) }
            if session.error == .unavailable {
                Text(boardLobbyLabel(.localNetworkHint))
                if let url = URL(string: UIApplication.openSettingsURLString) { Link("打开设置", destination: url) }
            }
        }
        .sheet(isPresented: $scanning) {
            InvitationScanner(labels: boardLobbyLabel) { address in
                guard let id = BoardInvite.id(from: address) else { return false }
                invitation = id
                return true
            }
        }
    }

    private func rows(_ rooms: [NearbyService.Advertisement]) -> some View {
        ForEach(rooms) { room in
            Button { invitation = room.id } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: room.name).font(.headline)
                        Text(room.boardSetup.summary).foregroundStyle(.secondary)
                        if room.acceptsWaiters { Text("对弈中 · 新成员等候下一局").font(.footnote) }
                        if let hint = room.admission?.lobbyHint { Text(boardLobbyLabel(hint)).font(.footnote) }
                    }
                    Spacer()
                    Text(verbatim: NearbyService.shortCode(for: room.id)).monospaced()
                }
            }
        }
    }

    private var matches: [NearbyService.Advertisement] {
        guard let filterCode else { return session.rooms }
        return session.rooms.filter { NearbyService.shortCode(for: $0.id) == filterCode }
    }

    private func join(_ preview: NearbyService.Advertisement) throws {
        guard phase == .active, session.status == .browsing, invitation == preview.id,
              let room = session.rooms.first(where: { $0.id == preview.id && $0.publicKey == preview.publicKey }),
              room.record["game"] == preview.record["game"], room.record["phase"] == preview.record["phase"],
              let checked, checked.permits(room),
              let previewName, let name = checked.joinName(newMember: previewName) else { throw NearbyRoomError.joinRejected }
        try session.join(room, name: name, token: BoardReservation.token(for: room),
                         expectedMembership: checked.seat?.membershipID)
        joining = (room.id, room.boardSetup)
        invitation = nil
        problem = nil
    }
}

/// The member ID stays fixed when the host rotates opponents. The game seat
/// determines which pieces a replacement will see and control.
struct BoardVacancy: Identifiable {
    let id: Int
    let playerSeat: Int?
    let name: String?

    var label: String {
        let member = GameLanguage.text("房间座位 \(id + 1)")
        let role = playerSeat.map { GameLanguage.text("棋手 \($0 + 1)") } ?? GameLanguage.text("等候中")
        return "\(member) · \(role)"
    }
}

extension RoomSnapshot where View == GroupPosition {
    var boardVacancies: [BoardVacancy] {
        guard unified == nil, viewer == 0, let game else { return [] }
        return seats.compactMap { member in
            let player = game.playerSeat(for: member.id)
            guard member.status == .disconnected ||
                    (member.status == .open && phase == .paused && player != nil) else { return nil }
            return BoardVacancy(id: member.id, playerSeat: player, name: member.name)
        }
    }
}

struct VacancyControls: View {
    let session: GroupSession

    var body: some View {
        ForEach(session.snapshot?.boardVacancies ?? []) { vacancy in
            VStack(spacing: 6) {
                Text(verbatim: vacancy.label).font(.subheadline.bold())
                if let name = vacancy.name { Text(verbatim: name) }
                NearbySeatControls(session: session, seatID: vacancy.id, labels: boardLobbyLabel,
                                   seatLabel: vacancy.label)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("board-vacancy-\(vacancy.id)")
        }
    }
}

func boardLobbyLabel(_ label: LobbyLabel) -> LocalizedStringResource {
    var resource: LocalizedStringResource = switch label {
    case .nickname: "你的昵称"
    case .nicknamePlaceholder: "棋友"
    case .host: "创建棋局"
    case .hostHint: "在两台设备上打开无线局域网，无需连接互联网。"
    case .hostFailed: "无法创建棋局，请检查本地网络权限。"
    case .joinSection: "加入朋友的棋局"
    case .codePlaceholder: "4 位邀请码"
    case .join: "加入"
    case .invalidCode: "请确认邀请码，或从列表中选择棋局。"
    case .joinFailed: "无法加入棋局，请重试。"
    case .searchingNearby: "正在查找附近的棋局…"
    case .receivedInvite: "收到邀请"
    case .roomCode(let code): "棋局 \(code)"
    case .searchingInvite: "正在查找棋局…"
    case .inviteUnavailable: "未找到这局棋，请确认房主仍在附近。"
    case .searchAgain: "重新查找"
    case .dismissInvite: "取消邀请"
    case .connecting: "正在连接棋局…"
    case .awaitingApproval: "等待房主同意接替空位"
    case .replacementNumber(let number): "接替申请 \(number)"
    case .cancel: "取消"
    case .ended: "房主已结束棋局。"
    case .rejected: "未能加入。房间可能已满，或玩法、座位已有变化。"
    case .connectionFailed: "暂时无法连接到棋局。"
    case .browse: "返回附近棋局"
    case .localNetworkHint: "请打开无线局域网，并在设置中允许访问本地网络。"
    case .openSettings: "打开设置"
    case .reconnect: "重新连接"
    case .reconnecting: "正在重新连接…"
    case .players: "棋手"
    case .emptySeat: "空位"
    case .offline: "已离线"
    case .you: "你"
    case .start: "开始对弈"
    case .startFailed: "请等待对方加入。"
    case .waitingForHost: "等待房主开始"
    case .releaseOfflineSeat: "释放离线座位"
    case .releaseWarning: "原棋手将无法自动回到这个座位。"
    case .release: "释放座位"
    case .inviteCode(let code): "邀请码 \(code)"
    case .approve: "同意接替"
    case .decline: "拒绝"
    case .seatChanged: "座位已变化，请重试。"
    case .full: "房间已满，暂时无法加入。"
    case .returningOnly: "仅限原玩家返回。"
    case .approvalRequired: "替补加入需要房主同意。"
    case .invite: "邀请好友"
    case .share: "分享邀请"
    case .qrCode: "棋局邀请二维码"
    case .qrHint: "请好友扫码加入棋局。"
    case .qrFailed: "无法生成邀请二维码"
    case .scan: "扫描邀请二维码"
    case .openingCamera: "正在打开相机…"
    case .viewfinder: "二维码取景框"
    case .scanHint: "请将相机对准好友的棋局邀请二维码。"
    case .invalidInvite: "这不是有效的棋局邀请，请重新扫描。"
    case .close: "关闭"
    case .cameraDenied: "未允许访问相机"
    case .cameraDeniedHint: "请在“设置”中允许访问相机，或输入邀请码加入棋局。"
    case .cameraUnavailable: "无法使用相机"
    case .cameraUnavailableHint: "请返回并输入好友的邀请码加入棋局。"
    }
    resource.locale = GameLanguage.current.locale
    return resource
}
