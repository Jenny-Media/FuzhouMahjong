import BoardKit
import GomokuCore
import SwiftUI

/// Captured once on opening. Incoming turns continue to update the live table separately.
struct GomokuHistory: Identifiable {
    let id = UUID()
    let moves: [GomokuPoint]
    let flipped: Bool
}

struct GomokuReplay: View {
    @Environment(\.dismiss) private var dismiss
    @State private var replay: BoardReplay<GomokuPoint>
    @State private var flipped: Bool

    init(history: GomokuHistory) {
        _replay = State(initialValue: BoardReplay(publicMoves: history.moves))
        _flipped = State(initialValue: history.flipped)
    }

    private var position: GomokuGame {
        var game = GomokuGame()
        for point in replay.visibleMoves {
            guard let turn = game.turn, game.place(point, by: turn) else { break }
        }
        return game
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                GomokuBoard(game: position, enabled: false, flipped: flipped) { _ in }
                    .frame(maxWidth: 640)
                ReplayControls(replay: $replay, previous: "上一手", next: "下一手") { count, point in
                    VStack(spacing: 4) {
                        Text("第 \(count) 手").font(.headline)
                        if let point {
                            Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列")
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
