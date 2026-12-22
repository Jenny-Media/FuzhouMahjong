import BoardKit
import PlayTogetherKit
import StarCore
import SwiftUI

struct StarStatus: View {
    let match: StarMatch
    let mode: MatchMode
    let snapshot: RoomSnapshot<GroupPosition>?
    let canPlay: Bool

    var body: some View {
        VStack(spacing: 8) {
            switch match.board.outcome {
            case .playing:
                if let seat = match.board.turn {
                    HStack {
                        StarSeatBadge(seat: seat)
                        if mode.isLocalPlayer(seat, in: snapshot) {
                            if canPlay { Text("轮到你了") } else { name(seat) }
                        } else {
                            name(seat)
                            Text("走棋")
                        }
                    }
                    .font(.title2.bold())
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("star-turn")
                }
            case .won(let seat):
                HStack {
                    StarSeatBadge(seat: seat)
                    if mode.isLocalPlayer(seat, in: snapshot) {
                        Text("你赢了")
                    } else {
                        name(seat)
                        Text("获胜")
                    }
                }
                .font(.title2.bold()).accessibilityElement(children: .combine)
            case .resigned(let seat):
                HStack { name(seat); Text("认输") }.font(.title2.bold()).accessibilityElement(children: .combine)
            case .draw: Text("和棋").font(.title2.bold())
            }
            Text("第 \(match.board.moves.count) 手").foregroundStyle(.secondary)
                .monospacedDigit().accessibilityIdentifier("star-move-count")
            if mode == .nearby {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 94))]) {
                    ForEach(0..<match.seatCount, id: \.self) { seat in
                        HStack { StarSeatBadge(seat: seat); name(seat) }.font(.caption)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func name(_ seat: Int) -> Text {
        if mode == .nearby, let label = snapshot?.boardPlayerLabel(at: seat) {
            return Text(verbatim: label)
        } else if mode == .computer {
            return seat == 0 ? Text("你") : Text("电脑 \(seat)")
        }
        return Text("棋手 \(seat + 1)")
    }
}

struct StarReplay: View {
    let game: StarGame
    @State private var replay: BoardReplay<StarMove>
    @State private var orientation: Int
    @Environment(\.dismiss) private var dismiss

    init(game: StarGame, orientation: Int) {
        self.game = game
        _orientation = State(initialValue: orientation)
        _replay = State(initialValue: BoardReplay(publicMoves: game.moves))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                StarBoardView(game: game.replay(through: replay.cursor), orientation: orientation,
                              allowsInput: false, selection: .constant(StarSelection()))
                    .frame(maxWidth: 640)
                ReplayControls(replay: $replay, previous: "上一手", next: "下一手") { count, _ in
                    Text("第 \(count) 手").font(.headline)
                }
                .frame(maxWidth: 540)
            }
            .padding()
            .navigationTitle("复盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { orientation = (orientation + 1) % 6 } label: {
                        Label("翻转棋盘", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("close-replay")
                }
            }
        }
    }
}
