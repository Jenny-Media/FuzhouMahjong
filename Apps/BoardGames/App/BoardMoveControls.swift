import SwiftUI

/// This preference belongs to one player. It never changes a room's rules.
enum BoardMoveMode: String, CaseIterable {
    case instant, confirm

    static let key: String = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--isolated-practice") {
            let run = ProcessInfo.processInfo.environment["BOARD_MODE_TEST"] ?? UUID().uuidString
            return "board.moveMode.test." + run
        }
        #endif
        return "board.moveMode"
    }()

    var label: LocalizedStringKey {
        switch self {
        case .instant: "直接落子"
        case .confirm: "确认落子"
        }
    }
}

struct BoardMovePicker: View {
    @AppStorage(BoardMoveMode.key) private var mode = BoardMoveMode.instant

    var body: some View {
        Picker("落子方式", selection: $mode) {
            ForEach(BoardMoveMode.allCases, id: \.self) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("board-move-mode")
    }
}

/// Only the visible confirmation button for the same position can consume a
/// draft. There is no clock and nothing to resume when a room reconnects.
struct BoardMoveDraft<Context: Equatable> {
    let id = UUID()
    let move: BoardMove
    let turn: Context

    static func take(_ slot: inout Self?, id: UUID?, turn: Context, adjusting: Bool = false) -> BoardMove? {
        guard !adjusting, let draft = slot, draft.id == id else { return nil }
        slot = nil
        return draft.turn == turn ? draft.move : nil
    }
}

/// Stable slots depend only on available space and the game, never on the text,
/// pending move, connection status or player names.
struct BoardTableLayout {
    let header: CGFloat
    let board: CGFloat

    init(size: CGSize, aspect: CGFloat, online: Bool, compactTitle: Bool = false) {
        let height = max(0, size.height)
        header = min(online ? 156 : (compactTitle ? 86 : 116), height * (online ? 0.24 : 0.20))
        let footer = min(174, height * 0.25)
        board = max(0, min(size.width / aspect, height - header - footer - 16))
    }
}

struct BoardConfirmationBar: View {
    let revealing: Bool
    let enabled: Bool
    let cancel: () -> Void
    let confirm: () -> Void
    var flanking = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: cancel) {
                Label("取消", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: flanking ? 60 : .infinity)
            .accessibilityIdentifier("cancel-move")
            if flanking { Spacer(minLength: 0) }
            Button(action: confirm) {
                Label(revealing ? "确认翻棋" : "确认落子", systemImage: "checkmark")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: flanking ? 60 : .infinity)
            .accessibilityIdentifier("confirm-move")
        }
        .font(.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .disabled(!enabled)
    }
}
