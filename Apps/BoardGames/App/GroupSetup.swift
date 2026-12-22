import GoCore
import Foundation
import JunqiCore
import PlayTogetherKit
import StarCore
import SwiftUI

/// A guest sees the advertised rules and seating before committing to a room.
struct GroupSetup {
    let title: BoardTitle
    let players: Int
    let computers: Int
    let group: Bool
    let variant: JunqiVariant
    let goSize: GoSize

    init(_ title: BoardTitle, players: Int = 2, computers: Int = 0, group: Bool = false,
         variant: JunqiVariant = .flip, goSize: GoSize = .nine) {
        self.goSize = goSize
        self.variant = variant
        self.title = title
        self.players = title == .junqi ? variant.seatCount :
            (title == .star && StarGame.supportedSeatCounts.contains(players) ? players : 2)
        self.computers = title == .star ? min(max(0, computers), self.players - 1) : 0
        self.group = title == .star || title == .junqi || group
    }

    init?(advertisement: String) {
        let fields = advertisement.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let group = fields.first == "party" || fields.first == "room"
        let values = Array(fields.dropFirst(group ? 1 : 0))
        guard let raw = values.first, let title = BoardTitle(rawValue: raw) else { return nil }
        if title == .go {
            guard values.count == 2, let size = GoSize.allCases.first(where: { String($0.rawValue) == values[1] })
            else { return nil }
            self.init(.go, group: group, goSize: size)
        } else if title == .junqi {
            guard group, values.count == 2, let variant = JunqiVariant(rawValue: values[1]) else { return nil }
            self.init(title, variant: variant)
        } else if title == .star {
            guard group, values.count == 3, let count = Int(values[1]),
                  StarGame.supportedSeatCounts.contains(count),
                  let bots = Int(values[2]), (0..<count).contains(bots),
                  fields.first != "room" || count - bots >= 2 else { return nil }
            self.init(title, players: count, computers: bots)
        } else {
            guard values.count == 1 else { return nil }
            self.init(title, group: group)
        }
    }

    var round: BoardRound { title.newRound(players: players, computers: computers, variant: variant, goSize: goSize) }
    var unifiedTitle: String {
        switch title {
        case .star: "room.star.\(players).\(computers)"
        case .go: "room.go.\(goSize.rawValue)"
        case .junqi: "room.junqi." + variant.rawValue
        default: "room." + title.rawValue
        }
    }

    var summary: LocalizedStringKey {
        if title == .go { return "围棋 · \(goSize.label)" }
        if title == .junqi { return variant.boardName }
        if title == .star { return "跳棋 · \(players) 人" }
        return title.summary
    }

    @MainActor @ViewBuilder var details: some View {
        if title == .junqi { Text(variant.instructions) }
        if computers > 0 {
            Text("真人 \(players - computers) 人，电脑 \(computers) 人。加入和重新连接免费。")
        } else if group {
            Text("全员真人。空闲棋友可在房间内等候下一局。")
        } else {
            Text("双方都是真人，无电脑棋手。加入和重新连接免费。")
        }
    }

    func room(host: String, computerName: String) throws -> GameRoom<BoardGroup> {
        let table = try group ? BoardGroup.party(round: round, membersBySeat: Array(0..<players)) : .direct(round)
        var room = try GameRoom(game: table, hostName: host, allowsComputers: computers > 0)
        for index in (players - computers)..<players {
            try room.addComputer(at: index, name: "\(computerName) \(index - (players - computers) + 1)")
        }
        return room
    }
}

extension NearbyService.Advertisement {
    var boardSetup: GroupSetup {
        GroupSetup(advertisement: record["game"] ?? "") ?? GroupSetup(.gomoku)
    }
}

extension GroupPosition {
    var roundID: UUID? {
        if case .party(let info) = self { return info.base.roundID }
        return nil
    }
}

struct PlayerCountControl: View {
    @Binding var players: Int
    var body: some View {
        Picker("对弈人数", selection: $players) {
            ForEach(StarGame.supportedSeatCounts, id: \.self) { count in
                Text("\(count) 人").tag(count)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("player-count")
    }
}
