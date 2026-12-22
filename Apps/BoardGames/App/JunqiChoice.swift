import JunqiCore
import PlayTogetherKit
import SwiftUI

extension JunqiVariant {
    var boardName: LocalizedStringKey {
        switch self {
        case .flip: "军棋 · 翻棋"
        case .hidden: "军棋 · 暗棋"
        case .open: "军棋 · 明棋"
        case .teamHidden: "四国军棋 · 四暗"
        case .teamOpen: "四国军棋 · 双明"
        }
    }

    var instructions: LocalizedStringKey {
        switch self {
        case .flip: "两人轮流翻棋或移动己方棋子。翻开的棋子双方可见。"
        case .hidden: "两人各自布阵，敌方军衔保密。交战时自动裁定。"
        case .open: "两人各自布阵，双方确认后公开全部棋子。"
        case .teamHidden: "四人各自布阵，对座为队友。只能看见自己的军衔。"
        case .teamOpen: "四人各自布阵，对座为队友。全部确认后可见队友的军衔。"
        }
    }
}

struct JunqiChoice: View {
    @Binding var variant: JunqiVariant

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("军棋玩法", selection: $variant) {
                ForEach(JunqiVariant.allCases, id: \.self) { choice in
                    Text(choice.boardName).tag(choice)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("junqi-variant")
            Text(variant.instructions)
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct JunqiStatus: View {
    let view: JunqiView
    let mode: MatchMode
    let snapshot: RoomSnapshot<GroupPosition>?
    let canPlay: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                if case .win(let seat) = view.result {
                    if view.seatCount == 2 && mode.isLocalPlayer(seat, in: snapshot) {
                        StarSeatBadge(seat: seat)
                        Text("你赢了")
                    } else {
                        player(seat)
                        if view.seatCount == 4 { player((seat + 2) % 4) }
                        Text("获胜")
                    }
                } else if let seat = view.turn {
                    if mode.isLocalPlayer(seat, in: snapshot) {
                        if canPlay {
                            StarSeatBadge(seat: seat)
                            Text(view.deploying ? "请布阵" : "轮到你了")
                        } else {
                            player(seat)
                        }
                    } else {
                        player(seat)
                        Text(view.deploying ? "正在布阵" : "走棋")
                    }
                } else {
                    Text("和棋")
                }
            }
            .font(.title2.bold())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(view.result == nil ? "junqi-turn" : "junqi-outcome")
            HStack {
                Text(view.variant.boardName)
                if !view.deploying { Text("第 \(view.moveCount) 手").monospacedDigit() }
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func player(_ seat: Int) -> some View {
        StarSeatBadge(seat: seat)
        if mode == .nearby {
            Text(verbatim: snapshot?.boardPlayerLabel(at: seat) ?? "—")
        } else if mode == .computer {
            if seat == 0 { Text("你") } else { Text("电脑 \(seat)") }
        } else {
            Text("棋手 \(seat + 1)")
        }
    }
}
