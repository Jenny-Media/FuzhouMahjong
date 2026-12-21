import BoardKit
import ChessCore
import SwiftUI

struct ChessStatus: View {
    let board: ChessGame

    var body: some View {
        Text(headline)
            .font(.title.bold())
            .accessibilityIdentifier(board.outcome == .playing ? "chess-turn" : "chess-outcome")
        if let reason {
            Text(reason).font(.subheadline.bold())
                .accessibilityIdentifier("chess-reason")
        }
    }

    private var headline: LocalizedStringKey {
        switch board.outcome {
        case .playing: board.turn == .white ? "白方走棋" : "黑方走棋"
        case .draw: "和棋"
        case .resigned, .won: board.winner == .white ? "白方获胜" : "黑方获胜"
        }
    }

    private var reason: LocalizedStringKey? {
        switch board.finish {
        case .checkmate: "将死"
        case .stalemate: "困毙"
        case .repetition: "三次重复局面"
        case .fiftyMove: "五十回合规则"
        case .insufficientMaterial: "子力不足"
        case .agreedDraw: "双方同意和棋"
        case .resignation: "认输"
        case nil: board.inCheck ? "将军" : board.specialMove
        }
    }
}

private extension ChessGame {
    var specialMove: LocalizedStringKey? {
        guard let move = lastMove, let piece = piece(at: move.to) else { return nil }
        let distance = abs(move.from.column - move.to.column)
        if piece.kind == .king && distance == 2 { return "王车易位" }
        if piece.kind == .pawn && distance == 1 &&
            replay(through: moves.count - 1).enPassantTarget == move.to { return "吃过路兵" }
        return nil
    }
}

struct ChessReplay: View {
    let game: ChessGame
    @State private var replay: BoardReplay<ChessMove>
    @State private var flipped: Bool
    @Environment(\.dismiss) private var dismiss

    init(game: ChessGame, flipped: Bool) {
        self.game = game
        _flipped = State(initialValue: flipped)
        _replay = State(initialValue: BoardReplay(publicMoves: game.moves))
    }

    var body: some View {
        NavigationStack {
            let position = game.replay(through: replay.cursor)
            VStack(spacing: 12) {
                ChessBoard(game: position, flipped: flipped, allowsInput: false,
                           selection: .constant(ChessSelection())) { _ in }
                    .frame(maxWidth: 640)
                ReplayControls(replay: $replay, previous: "上一手", next: "下一手") { count, move in
                    VStack(spacing: 4) {
                        Text("第 \(count) 手").font(.headline)
                        if let move {
                            HStack {
                                Text(verbatim: "\(move.from.notation) → \(move.to.notation)")
                                if let special = position.specialMove { Text(special) }
                                if move.promotion != nil { position.piece(at: move.to)?.name }
                            }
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
