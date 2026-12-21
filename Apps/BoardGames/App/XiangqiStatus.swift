import SwiftUI
import XiangqiCore

struct XiangqiStatus: View {
    let board: XiangqiGame

    var body: some View {
        Text(headline)
            .font(.title.bold())
            .accessibilityIdentifier(board.outcome == .playing ? "xiangqi-turn" : "xiangqi-outcome")
        if let reason {
            Text(reason).font(.subheadline.bold())
                .accessibilityIdentifier("xiangqi-reason")
        }
    }

    private var headline: LocalizedStringKey {
        switch board.outcome {
        case .playing: board.turn == .red ? "红方走棋" : "黑方走棋"
        case .draw: "和棋"
        case .resigned, .won: board.winner == .red ? "红方获胜" : "黑方获胜"
        }
    }

    private var reason: LocalizedStringKey? {
        switch board.finish {
        case .agreedDraw: "双方同意和棋"
        case .checkmate: "将死"
        case .noCapture: "连续 120 手未吃子"
        case .repeatedChase: "长捉判负"
        case .repeatedCheck: "长将判负"
        case .repetition: "三次重复局面"
        case .resignation: "认输"
        case .stalemate: "困毙"
        case nil: board.inCheck ? "将军" : nil
        }
    }
}
