import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

struct VacancyControls: View {
    let session: CardSession

    var body: some View {
        if let snapshot = session.snapshot, let counts = snapshot.game?.visible.counts {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(snapshot.seats) { seat in
                        if (seat.status == .disconnected || seat.status == .open), counts.indices.contains(seat.id) {
                            VStack(spacing: 6) {
                                Text("座位 \(seat.id + 1) · 剩余 \(counts[seat.id]) 张").bold()
                                if let name = seat.name { Text(verbatim: name) }
                                NearbySeatControls(session: session, seatID: seat.id, labels: cardLobbyLabel)
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("座位 \(seat.id + 1) · 剩余 \(counts[seat.id]) 张")
                            Divider()
                        }
                    }
                }
            }
            .frame(maxHeight: 150)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

func cardLobbyLabel(_ label: LobbyLabel) -> LocalizedStringResource {
    var resource: LocalizedStringResource = switch label {
    case .nickname: "你的昵称"
    case .nicknamePlaceholder: "牌友"
    case .host: "创建牌局"
    case .hostHint: "在所有设备上打开无线局域网，无需连接互联网。"
    case .hostFailed: "无法创建牌局，请检查本地网络权限。"
    case .joinSection: "加入朋友的牌局"
    case .codePlaceholder: "4 位邀请码"
    case .join: "加入"
    case .invalidCode: "请确认邀请码，或从列表中选择牌局。"
    case .joinFailed: "无法加入牌局，请重试。"
    case .searchingNearby: "正在查找附近的牌局…"
    case .receivedInvite: "收到邀请"
    case .roomCode(let code): "牌局 \(code)"
    case .searchingInvite: "正在查找牌局…"
    case .inviteUnavailable: "未找到这局牌，请确认房主仍在附近。"
    case .searchAgain: "重新查找"
    case .dismissInvite: "取消邀请"
    case .connecting: "正在连接牌局…"
    case .awaitingApproval: "等待房主同意接替空位"
    case .replacementNumber(let number): "接替申请 \(number)"
    case .cancel: "取消"
    case .ended: "房主已结束牌局。"
    case .rejected: "牌局已满或原座位已被替换。"
    case .connectionFailed: "暂时无法连接到牌局。"
    case .browse: "返回附近牌局"
    case .localNetworkHint: "请打开无线局域网，并在设置中允许访问本地网络。"
    case .openSettings: "打开设置"
    case .reconnect: "重新连接"
    case .reconnecting: "正在重新连接…"
    case .players: "牌友"
    case .emptySeat: "空位"
    case .offline: "已离线"
    case .you: "你"
    case .start: "开始牌局"
    case .startFailed: "请等待其他牌友加入。"
    case .waitingForHost: "等待房主开始"
    case .releaseOfflineSeat: "释放离线座位"
    case .releaseWarning: "原牌友将无法自动回到这个座位。"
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
    case .qrCode: "牌局邀请二维码"
    case .qrHint: "请好友扫码加入牌局。"
    case .qrFailed: "无法生成邀请二维码"
    case .scan: "扫描邀请二维码"
    case .openingCamera: "正在打开相机…"
    case .viewfinder: "二维码取景框"
    case .scanHint: "请将相机对准好友的牌局邀请二维码。"
    case .invalidInvite: "这不是有效的牌局邀请，请重新扫描。"
    case .close: "关闭"
    case .cameraDenied: "未允许访问相机"
    case .cameraDeniedHint: "请在“设置”中允许访问相机，或输入邀请码加入牌局。"
    case .cameraUnavailable: "无法使用相机"
    case .cameraUnavailableHint: "请返回并输入好友的邀请码加入牌局。"
    }
    resource.locale = GameLanguage.current.locale
    return resource
}
