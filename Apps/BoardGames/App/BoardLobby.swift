import PlayTogetherKit
import SwiftUI

private typealias Room = NearbyService.Advertisement

struct BoardLobby: View {
    let session: NearbyRoomSession<GomokuMatch>
    @Binding var invitation: UUID?
    let authorizeHost: () -> Bool
    let exit: () -> Void
    @AppStorage("board.nickname") private var nickname = ""
    @State private var code = ""
    @State private var message: LocalizedStringKey?
    @State private var scanning = false
    @State private var lookup = InvitationLookup<Room>()

    private var name: String {
        BoardNickname.clean(nickname)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("五子棋 · 2 人", systemImage: "square.grid.3x3.square")
                        .font(.headline)
                    Text("15 × 15，自由规则。黑棋先行，五子或以上连线即胜。")
                        .foregroundStyle(.secondary)
                }
                if let snapshot = session.snapshot {
                    waitingRoom(snapshot)
                } else if [.connecting, .awaitingApproval, .reconnecting].contains(session.status) {
                    Section {
                        if session.status == .awaitingApproval {
                            Label("等待房主同意接替空位", systemImage: "hourglass")
                        } else {
                            ProgressView("正在连接棋局…")
                        }
                        Button("取消", action: session.cancelAndBrowse)
                    }
                } else if session.status == .failed || session.status == .closed {
                    Section {
                        if session.status == .closed { Text("房主已结束棋局。") }
                        else if session.error == .joinRejected { Text("棋局已满或原座位已被替换。") }
                        else { Text("暂时无法连接到棋局。") }
                        if session.canRetry { Button("重新连接", action: session.retryConnection) }
                        Button("返回附近棋局", action: session.cancelAndBrowse)
                    }
                } else {
                    discovery
                }
                if let message { Text(message).foregroundStyle(.secondary) }
                if session.error == .checkpointFailed {
                    Text("存档操作失败，棋局已暂停。请解锁设备后重试。")
                }
                if session.error == .unavailable {
                    Section {
                        Text("请打开无线局域网，并在设置中允许访问本地网络。")
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("打开设置", destination: url)
                        }
                    }
                }
            }
            .navigationTitle("附近对弈").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("返回", action: exit).accessibilityIdentifier("nearby-leave")
                }
            }
            .sheet(isPresented: $scanning) {
                BoardScanner { address in
                    guard let id = BoardInvite.id(from: address) else { return false }
                    invitation = id
                    return true
                }
            }
        }
        .onAppear {
            if session.status == .idle { session.browse() }
        }
        .onChange(of: invitation, initial: true) {
            if let invitation {
                code = ""
                lookup.begin(roomID: invitation)
                _ = lookup.resolve(in: session.rooms, needsPreview: true)
            } else {
                lookup.cancel()
            }
        }
        .onChange(of: session.rooms.map(\.id)) {
            _ = lookup.resolve(in: session.rooms, needsPreview: true)
        }
    }

    @ViewBuilder private var discovery: some View {
        Section("你的昵称") {
            TextField("棋友", text: $nickname).autocorrectionDisabled()
                .accessibilityIdentifier("nearby-name")
        }
        if let invitation {
            Section("收到邀请") {
                Text("棋局 \(NearbyService.shortCode(for: invitation))")
                if let room = lookup.destination(in: session.rooms) {
                    joinButton(room)
                } else if lookup.state == .unavailable {
                    Text("未找到这局棋，请确认房主仍在附近。")
                    Button("重新查找") {
                        lookup.retry()
                        _ = lookup.resolve(in: session.rooms, needsPreview: true)
                    }
                } else {
                    ProgressView("正在查找棋局…")
                }
                Button("取消邀请") { self.invitation = nil }
            }
        } else {
            BoardHostRestore(session: session)
            Section("加入朋友的棋局") {
                Button { scanning = true } label: {
                    Label("扫描邀请二维码", systemImage: "qrcode.viewfinder")
                }
                HStack {
                    TextField("4 位邀请码", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("nearby-code")
                    Button("加入") {
                        if let room = NearbyService.room(for: code, in: session.rooms) {
                            join(room)
                        } else {
                            message = "请确认邀请码，或从列表中选择棋局。"
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).count != 4)
                }
                if session.rooms.isEmpty {
                    ProgressView("正在查找附近的棋局…")
                }
                ForEach(session.rooms) { room in joinButton(room) }
            }
            Section {
                Button {
                    do {
                        guard authorizeHost() else { return }
                        let room = try GameRoom(game: GomokuMatch(), hostName: name)
                        try session.host(room, name: name)
                        message = nil
                    } catch NearbyRoomError.checkpointExists {
                        message = "请先恢复或放弃上次的棋局。"
                    } catch NearbyRoomError.checkpointFailed {
                        message = "存档不可用。请解锁设备后重试。"
                    } catch { message = "无法创建棋局，请检查本地网络权限。" }
                } label: {
                    Label("创建棋局", systemImage: "plus.circle.fill")
                }
                .accessibilityIdentifier("nearby-host")
            } footer: {
                Text("在两台设备上打开无线局域网，无需连接互联网。")
            }
        }
    }

    private func joinButton(_ room: Room) -> some View {
        Button { join(room) } label: {
            HStack {
                Text(verbatim: room.name)
                Spacer()
                Text(verbatim: NearbyService.shortCode(for: room.id)).monospaced()
            }
        }
    }

    private func join(_ room: Room) {
        do {
            let token = try BoardReservation.token(for: room)
            try session.join(room, name: name, token: token)
            invitation = nil
            message = nil
        } catch { message = "无法加入棋局，请重试。" }
    }

    @ViewBuilder private func waitingRoom(_ snapshot: RoomSnapshot<GomokuMatch.View>) -> some View {
        let address = BoardInvite.url(for: snapshot.roomID)
        Section("棋手") {
            ForEach(snapshot.seats) { seat in
                HStack {
                    if let name = seat.name { Text(verbatim: name) } else { Text("空位") }
                    Spacer()
                    if seat.status == .disconnected { Text("已离线").foregroundStyle(.secondary) }
                    if seat.id == snapshot.viewer { Text("你").foregroundStyle(.secondary) }
                }
            }
            if session.isHost {
                if session.canRetry { Button("重新连接", action: session.retryConnection) }
                if snapshot.seats[1].status == .disconnected { VacancyControls(session: session) }
                Button("开始对弈") {
                    do { try session.start() } catch { message = "请等待对方加入。" }
                }
                .disabled(snapshot.seats[1].status != .connected)
                .accessibilityIdentifier("nearby-start")
            } else if session.canRetry {
                Button("重新连接", action: session.retryConnection)
            } else {
                Text(session.status == .reconnecting ? "正在重新连接…" : "等待房主开始")
            }
        }
        if session.isHost {
            Section("邀请好友") {
                VStack(spacing: 12) {
                    Text(verbatim: NearbyService.shortCode(for: snapshot.roomID))
                        .font(.largeTitle.monospaced().bold()).textSelection(.enabled)
                    BoardQRCode(address: address).frame(width: 196, height: 196)
                    if let url = URL(string: address) {
                        ShareLink(item: url) { Label("分享邀请", systemImage: "square.and.arrow.up") }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct VacancyControls: View {
    let session: NearbyRoomSession<GomokuMatch>
    @State private var confirm = false
    @State private var failed = false

    var body: some View {
        if session.snapshot?.seats.last?.status == .disconnected {
            Button("释放离线座位", role: .destructive) { confirm = true }
                .confirmationDialog("原棋手将无法自动回到这个座位。", isPresented: $confirm, titleVisibility: .visible) {
                    Button("释放座位", role: .destructive) {
                        do { try session.openSeat(at: 1) } catch { failed = true }
                    }
                }
        } else if let room = session.snapshot, room.seats.last?.status == .open {
            Text("邀请码 \(NearbyService.shortCode(for: room.roomID))")
            ForEach(session.replacementRequests) { request in
                Text(verbatim: request.name)
                HStack {
                    Button("同意接替") {
                        do { try session.admitReplacement(request.id, at: 1) } catch { failed = true }
                    }
                    Button("拒绝") { session.rejectReplacement(request.id) }
                }
                .buttonStyle(.bordered)
            }
        }
        if failed { Text("座位已变化，请重试。") }
    }
}
