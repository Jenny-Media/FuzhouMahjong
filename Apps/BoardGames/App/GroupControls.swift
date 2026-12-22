import GoCore
import PlayTogetherKit
import PlayTogetherUI
import StarCore
import JunqiCore
import SwiftUI

extension BoardNickname {
    static func label(for member: RoomSeat, among seats: [RoomSeat]) -> String {
        let number = member.membershipID == nil ? GameLanguage.text("房间座位 \(member.id + 1)") : "#\(member.id + 1)"
        guard let name = member.name, !name.isEmpty else { return number }
        guard seats.contains(where: { $0.id != member.id && $0.name == name }) else { return name }
        return "\(number) · \(name)"
    }
}

extension MatchMode {
    func isLocalPlayer(_ seat: Int, in snapshot: RoomSnapshot<GroupPosition>?) -> Bool {
        switch self {
        case .computer: return seat == 0
        case .local: return false
        case .nearby:
            guard let snapshot else { return false }
            return snapshot.game?.playerSeat(for: snapshot.viewer) == seat
        }
    }
}

extension RoomSnapshot where View == GroupPosition {
    /// Game seats can rotate between rounds. A guest can leave while others still read the result.
    func boardPlayerLabel(at seat: Int) -> String? {
        guard let members = game?.membersBySeat, members.indices.contains(seat) else { return nil }
        let id = members[seat]
        let roster = resultSeats ?? seats
        guard let player = roster.first(where: { $0.id == id }) else { return nil }
        if id == viewer, player.membershipID == seats.first(where: { $0.id == viewer })?.membershipID {
            return GameLanguage.text("你")
        }
        return BoardNickname.label(for: player, among: roster)
    }
}

struct GroupWaiting: View {
    let session: GroupSession
    let exit: () -> Void

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.3").font(.largeTitle).foregroundStyle(.tint)
            if case .party(let info) = session.snapshot?.game,
               let title = BoardTitle(rawValue: info.base.gameID) {
                Text(title.name).font(.title.bold())
            }
            Text("你正在等候下一局").font(.headline)
            ForEach(session.snapshot?.game?.membersBySeat ?? [], id: \.self) { member in
                if let seats = session.snapshot?.seats, let seat = seats.first(where: { $0.id == member }) {
                    Text(verbatim: BoardNickname.label(for: seat, among: seats))
                }
            }
            NearbyReconnectControls(session: session, labels: boardLobbyLabel)
            Button("离开", action: exit).buttonStyle(.bordered)
        }
        .padding()
        .accessibilityIdentifier("waiting-for-round")
    }
}

/// Keep the host in seat zero. Connected people take priority over bots.
/// When the next game needs more people, fill the earliest vacant seats in the lobby.
struct NextGroupRound {
    let game: BoardRound
    let members: [Int]

    init?(room: GameRoom<BoardGroup>, title: BoardTitle, players: Int = 2, opponent: Int? = nil,
          variant: JunqiVariant = .flip, goSize: GoSize = .nine) {
        let humans = room.seats.filter { $0.status == .connected }.map(\.id)
        let free = room.seats.filter { $0.status == .open }.map(\.id)
        let bots = room.seats.filter { $0.status == .computer }.map(\.id)
        if title == .junqi {
            guard case .party = room.game else { return nil }
            let seats = ([0] + humans + free).prefix(variant.seatCount)
            guard seats.count == variant.seatCount else { return nil }
            members = Array(seats)
            game = title.newRound(variant: variant)
        } else if title == .star {
            guard StarGame.supportedSeatCounts.contains(players), room.seats.count >= players else { return nil }
            let attending = [0] + humans.prefix(players - 1)
            let ai = min(bots.count, players - max(2, attending.count))
            let remaining = players - attending.count - ai
            guard free.count >= remaining else { return nil }
            members = Array(attending) + Array(free.prefix(remaining)) + Array(bots.prefix(ai))
            game = title.newRound(players: players, computers: ai)
        } else {
            guard let next = opponent ?? humans.first ?? free.first,
                  humans.contains(next) || (opponent == nil && free.first == next) else { return nil }
            members = [0, next]
            game = title.newRound(goSize: goSize)
        }
    }
}

struct GroupNextGame: View {
    let session: GroupSession
    let authorize: () -> Bool
    let failed: () -> Void
    private let duels: [BoardTitle] = [.gomoku, .xiangqi, .chess]

    var body: some View {
        if let room = session.hostRoom {
            switch room.game {
            case .direct(let current):
                ForEach(duels.filter { $0 != current.title && session.canSwitchGame(to: $0.rawValue) }, id: \.self) { title in
                    Button { choose(room, title: title) } label: {
                        Label(title.name, systemImage: "arrow.triangle.swap")
                    }
                    .accessibilityIdentifier("switch-to-" + title.rawValue)
                    .buttonStyle(.bordered)
                }
                goMenu(room, party: false)
            case .party:
                if !room.seats.contains(where: { $0.status == .disconnected }) {
                    Menu {
                        ForEach(duels.filter { session.canSwitchGame(to: "party." + $0.rawValue) }, id: \.self) { title in
                            let people = room.seats.filter { $0.status == .connected }
                            if people.count > 1 {
                                Menu {
                                    ForEach(people) { person in
                                        Button { choose(room, title: title, opponent: person.id) } label: {
                                            Text(verbatim: BoardNickname.label(for: person, among: room.seats))
                                        }
                                    }
                                } label: { Text(title.name) }
                            } else {
                                Button(title.name) { choose(room, title: title) }
                            }
                        }
                        goMenu(room, party: true)
                        ForEach(JunqiVariant.allCases, id: \.self) { variant in
                            if session.canSwitchGame(to: "party.junqi." + variant.rawValue),
                               let next = NextGroupRound(room: room, title: .junqi, variant: variant) {
                                Button(variant.boardName) { start(room, next) }
                            }
                        }
                        ForEach(StarGame.supportedSeatCounts, id: \.self) { count in
                            if let next = NextGroupRound(room: room, title: .star, players: count),
                               session.canSwitchGame(to: "party." + next.game.advertisedTitle) {
                                Button("跳棋 · \(count) 人") { start(room, next) }
                            }
                        }
                    } label: {
                        Label("换游戏或对手", systemImage: "arrow.triangle.swap")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("next-group-round")
                }
            }
        }
    }

    @ViewBuilder private func goMenu(_ room: GameRoom<BoardGroup>, party: Bool) -> some View {
        let prefix = party ? "party.go." : "go."
        let sizes = GoSize.allCases.filter {
            let id = prefix + String($0.rawValue)
            return (party || id != room.game.advertisedTitle) && session.canSwitchGame(to: id)
        }
        if !sizes.isEmpty {
            Menu("围棋") {
                ForEach(sizes, id: \.self) { size in
                    let people = room.seats.filter { $0.status == .connected }
                    if people.count > 1 {
                        Menu(size.label) {
                            ForEach(people) { person in
                                Button { choose(room, title: .go, opponent: person.id, goSize: size) } label: {
                                    Text(verbatim: BoardNickname.label(for: person, among: room.seats))
                                }
                            }
                        }
                    } else {
                        Button(size.label) { choose(room, title: .go, goSize: size) }
                    }
                }
            }
            .accessibilityIdentifier("switch-to-go")
        }
    }

    private func choose(_ room: GameRoom<BoardGroup>, title: BoardTitle, opponent: Int? = nil, goSize: GoSize = .nine) {
        guard let next = NextGroupRound(room: room, title: title, opponent: opponent, goSize: goSize) else { failed(); return }
        start(room, next)
    }

    private func start(_ room: GameRoom<BoardGroup>, _ next: NextGroupRound) {
        guard session.hostRoom?.revision == room.revision, session.hostRoom?.id == room.id else { failed(); return }
        guard authorize() else { return }
        do {
            try session.rematch(game: room.game.switching(to: next.game, membersBySeat: next.members))
        } catch { failed() }
    }
}
