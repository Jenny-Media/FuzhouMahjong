import PlayTogetherKit
import PlayTogetherUI
import SwiftUI

struct TableSetup {
    let people: Int

    init(people: Int) { self.people = people }

    init?(advertisement: String) {
        guard let count = (2...4).first(where: { advertisement == "big-two.\($0)" }) else { return nil }
        people = count
    }

    var summary: LocalizedStringKey {
        if people == 4 { return "大老二 · 4 位牌友" }
        return "大老二 · \(people) 位牌友，\(4 - people) 位电脑"
    }

    static var rules: LocalizedStringKey {
        "每人 13 张，首手必须包含 ♦3。点数从 3 到 2，同点数时 ♦ < ♣ < ♥ < ♠。可出单张、对子、三张或五张牌。连续三家不出后重新领出。"
    }
}

extension NearbyService.Advertisement {
    var cardSetup: TableSetup {
        TableSetup(advertisement: record["game"] ?? "") ?? TableSetup(people: 4)
    }
}

struct CardLobby: View {
    let session: CardSession
    @Binding var invitation: UUID?
    let authorize: @MainActor () -> Bool
    let exit: () -> Void
    let rules: () -> Void
    @AppStorage("card.nickname") private var nickname = ""
    @State private var people = 4
    @State private var problem: LocalizedStringKey?
    @State private var joining: TableSetup?

    private var active: TableSetup {
        if let id = session.snapshot?.lobbyTitle, let setup = TableSetup(advertisement: id) { return setup }
        if let room = session.rooms.first(where: { $0.id == invitation }) { return room.cardSetup }
        if session.status != .browsing, let joining { return joining }
        return TableSetup(people: people)
    }

    var body: some View {
        NavigationStack {
            NearbyLobby(session: session, nickname: $nickname, invitation: $invitation,
                        labels: cardLobbyLabel, inviteURL: { URL(string: CardInvite.url(for: $0)) },
                        parseInvite: CardInvite.id, roomDetails: { $0.cardSetup.summary },
                        previewBeforeJoining: true, host: host, authorizeStart: authorize, join: join) {
                Section {
                    Label(active.summary, systemImage: "suit.spade.fill").font(.headline)
                    Text(TableSetup.rules).font(.subheadline)
                    Button("查看玩法与计分", action: rules).accessibilityIdentifier("card-lobby-rules")
                    Text("加入和重新连接免费。只有自己可以看到手牌。").font(.footnote)
                        .foregroundStyle(.secondary)
                    if let problem { Text(problem) }
                }
                if session.status == .browsing && invitation == nil {
                    CardHostRestore(session: session, authorizeHost: authorize)
                    Section {
                        Picker("真人数量", selection: $people) {
                            ForEach(2...4, id: \.self) { n in Text("\(n) 人").tag(n) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("card-people")
                    }
                }
            }
            .navigationTitle("附近牌局").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("返回", action: exit).accessibilityIdentifier("card-leave-lobby")
                }
            }
        }
    }

    private func host() throws {
        problem = nil
        guard authorize() else { return }
        let name = CardNickname.clean(nickname)
        let table = try CardMatch.room(host: name, humanCount: people, computerName: String(localized: "电脑"))
        do { try session.host(table, name: name) }
        catch NearbyRoomError.checkpointExists { problem = "请先恢复或放弃上次的牌局。" }
        catch NearbyRoomError.checkpointFailed { problem = "存档不可用。请解锁设备并重试。" }
    }

    private func join(_ room: NearbyService.Advertisement) throws {
        let token = try CardReservation.token(for: room)
        try session.join(room, name: CardNickname.clean(nickname), token: token)
        joining = room.cardSetup
    }
}
