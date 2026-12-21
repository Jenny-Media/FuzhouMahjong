import GoCore
import BoardKit
import SwiftUI
import XiangqiCore

struct BoardHistory: Identifiable {
    let id = UUID()
    let position: BoardPosition
    let flipped: Bool
    let orientation: Int

    @MainActor @ViewBuilder var replay: some View {
        switch position {
        case .gomoku(let view):
            GomokuReplay(history: GomokuHistory(moves: view.board.moves, flipped: flipped))
        case .go(let match):
            GoReplay(game: match.board, flipped: flipped)
        case .chess(let match):
            ChessReplay(game: match.board, flipped: flipped)
        case .junqi(let view):
            JunqiReplay(view: view, flipped: flipped)
        case .star(let match):
            StarReplay(game: match.board, orientation: orientation)
        case .xiangqi(let match):
            XiangqiReplay(game: match.board, flipped: flipped)
        }
    }
}

private struct XiangqiReplay: View {
    let game: XiangqiGame
    @State private var replay: BoardReplay<XiangqiMove>
    @State private var flipped: Bool
    @Environment(\.dismiss) private var dismiss

    init(game: XiangqiGame, flipped: Bool) {
        self.game = game
        _flipped = State(initialValue: flipped)
        _replay = State(initialValue: BoardReplay(publicMoves: game.moves))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                XiangqiBoard(game: game.replay(through: replay.cursor), flipped: flipped,
                             allowsInput: false, selection: .constant(XiangqiSelection())) { _ in }
                    .frame(maxWidth: 640)
                ReplayControls(replay: $replay, previous: "上一手", next: "下一手") { count, move in
                    VStack {
                        Text("第 \(count) 手").font(.headline)
                        if let move {
                            Text("第 \(move.to.row + 1) 行，第 \(move.to.column + 1) 列")
                                .font(.subheadline)
                        }
                    }
                }
                .frame(maxWidth: 540)
            }
            .padding()
            .navigationTitle("复盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { flipped.toggle() } label: {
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
