import GoCore
import PlayTogetherKit
import PlayTogetherUI
import SwiftUI
import JunqiCore

struct BoardLobby: View {
    let session: GroupSession
    @Binding var invitation: UUID?
    @Binding var title: BoardTitle
    @Binding var players: Int
    let variant: JunqiVariant
    let goSize: GoSize
    @State private var computers = 0
    @State private var group = false
    @State private var joining: GroupSetup?
    private var settings: GroupSetup { GroupSetup(title, players: players, computers: computers, group: group, variant: variant, goSize: goSize) }
    private var active: GroupSetup {
        if let id = session.snapshot?.lobbyTitle, let setup = GroupSetup(advertisement: id) { return setup }
        if let game = session.hostRoom?.game, let setup = GroupSetup(advertisement: game.advertisedTitle) { return setup }
        if let room = session.rooms.first(where: { $0.id == invitation }) { return room.boardSetup }
        if session.status != .browsing, let joining { return joining }
        return settings
    }
    let authorizeHost: @MainActor () -> Bool
    let exit: () -> Void
    @AppStorage("board.nickname") private var nickname = ""
    @State private var hostProblem: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            NearbyLobby(session: session, nickname: $nickname, invitation: $invitation,
                        labels: boardLobbyLabel, inviteURL: { URL(string: BoardInvite.url(for: $0)) },
                        parseInvite: BoardInvite.id, roomDetails: { $0.boardSetup.summary },
                        previewBeforeJoining: true, waitingLabel: "等候下一局",
                        host: host, authorizeStart: authorizeHost, join: join) {
                Section {
                    Label(active.summary, systemImage: "square.grid.3x3.square")
                        .font(.headline)
                    Text(active.title.rules)
                        .foregroundStyle(.secondary)
                    active.details
                        .font(.footnote).foregroundStyle(.secondary)
                    if session.error == .checkpointFailed {
                        Text("存档操作失败，棋局已暂停。请解锁设备后重试。")
                    }
                }
                if invitation == nil && session.status == .browsing {
                    Section {
                        if title == .star {
                            Stepper("电脑棋手 \(computers) 人", value: $computers, in: 0...max(0, players - 2))
                                .disabled(players == 2)
                                .accessibilityIdentifier("group-computers")
                            if computers > 0 { DifficultyPicker(title: .star) }
                        } else if title != .junqi {
                            Toggle("允许棋友等候下一局", isOn: $group)
                                .accessibilityIdentifier("group-room")
                        }
                    }
                    BoardHostRestore(session: session, authorizeHost: authorizeHost)
                    if let hostProblem { Text(hostProblem).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("附近对弈").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("返回", action: exit).accessibilityIdentifier("nearby-leave")
                }
            }
        }
    }

    private func host() throws {
        hostProblem = nil
        guard authorizeHost() else { return }
        let name = BoardNickname.clean(nickname)
        let room = try settings.room(host: name, computerName: GameLanguage.text("电脑"))
        do {
            try session.host(room, name: name)
        } catch NearbyRoomError.checkpointExists {
            hostProblem = "请先恢复或放弃上次的棋局。"
        } catch NearbyRoomError.checkpointFailed {
            hostProblem = "存档不可用。请解锁设备后重试。"
        }
    }

    private func join(_ room: NearbyService.Advertisement) throws {
        let token = try BoardReservation.token(for: room)
        try session.join(room, name: BoardNickname.clean(nickname), token: token)
        joining = room.boardSetup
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
        let role = playerSeat.map { GameLanguage.text("棋手 \($0 + 1)") } ?? GameLanguage.text("等候下一局")
        return "\(member) · \(role)"
    }
}

extension RoomSnapshot where View == GroupPosition {
    var boardVacancies: [BoardVacancy] {
        guard viewer == 0, let game else { return [] }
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
    case .rejected: "棋局已满或原座位已被替换。"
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
