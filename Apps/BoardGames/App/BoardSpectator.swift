import BoardKit
import ChessCore
import GoCore
import GomokuCore
import JunqiCore
import PlayTogetherKit
import PlayTogetherUI
import StarCore
import SwiftUI
import XiangqiCore

/// One-based coordinates as seen from the current side of the board.
struct BoardCoordinate: Equatable {
    let row: Int
    let column: Int

    var label: Text { Text("第 \(row) 行，第 \(column) 列") }
}

struct BoardRecentMoves: View {
    let position: BoardPosition
    let through: Int
    var starOrientation = 0
    var flipped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("最近落子").font(.subheadline.bold()).foregroundStyle(.secondary)
            ForEach(0..<3, id: \.self) { offset in
                let index = max(0, through - 3) + offset
                HStack {
                    if index < through {
                        Text(verbatim: "#\(index + 1)").foregroundStyle(.secondary)
                        Spacer()
                        description(index)
                    } else {
                        Text(verbatim: "—").foregroundStyle(.secondary).accessibilityHidden(true)
                        Spacer()
                    }
                }
                .font(.subheadline.monospacedDigit())
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("recent-moves")
    }

    private func route(_ start: BoardCoordinate, _ end: BoardCoordinate) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { start.label; Text("→"); end.label }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .trailing, spacing: 2) {
                start.label
                HStack(spacing: 4) { Text("→"); end.label }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("从 \(start.label) 到 \(end.label)"))
    }

    @ViewBuilder private func description(_ index: Int) -> some View {
        switch position {
        case .gomoku(let game):
            let point = game.board.moves[index]
            Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列")
        case .xiangqi(let game):
            let point = game.board.moves[index].to
            Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列")
        case .chess(let game):
            let move = game.board.moves[index]
            Text(verbatim: "\(move.from.notation) → \(move.to.notation)")
        case .go(let game):
            switch game.board.moves[index] {
            case .pass: Text("停一手")
            case .accept: Text("确认计分")
            case .resume: Text("继续对弈")
            case .mark: Text("死子")
            case .place(let i):
                let n = game.board.size.rawValue
                Text("第 \(i / n + 1) 行，第 \(i % n + 1) 列")
            }
        case .star(let game):
            let path = game.board.moves[index].path
            if let first = path.first, let last = path.last {
                route(first.coordinate(orientation: starOrientation), last.coordinate(orientation: starOrientation))
            }
        case .junqi(let view):
            let rotation = view.board.displayRotation(viewer: view.viewer, flipped: flipped)
            let coordinate = { view.board.coordinate(at: $0, rotation: rotation) }
            switch view.replay(at: index + 1)?.lastMove {
            case .flipped(let point): HStack { Text("翻棋"); coordinate(point).label }
            case .moved(let from, let to, _): route(coordinate(from), coordinate(to))
            case .resigned: Text("认输")
            default: Text("布阵")
            }
        }
    }
}

/// Receives only the public projection. The history cursor is local to this
/// viewer and round. There is deliberately no move submission closure here.
struct BoardSpectator: View {
    let session: GroupSession
    let access: BoardAccess
    let position: BoardPosition
    let exit: () -> Void
    @AppStorage(BoardMoveMode.key + ".tabletop.watch") private var placement = TabletopPlacement.automatic
    @Environment(\.scenePhase) private var phase
    @State private var roundUI = RoundPresentation()
    @State private var review: Int?

    private var finished: Bool { session.snapshot?.phase == .finished }
    private var cursor: Int { min(review ?? position.moveCount, position.moveCount) }

    var body: some View {
        MatchPanes(placement: placement, watching: true) {
            GeometryReader { proxy in
                let wide = proxy.size.width > proxy.size.height
                let layout = wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))
                layout {
                    board
                    controls(tabletop: false)
                        .frame(maxWidth: wide ? 380 : .infinity, maxHeight: wide ? .infinity : proxy.size.height * 0.46)
                }
                .padding(12)
            }
        } board: { fold in
            let adjacent = fold == .tabletop && !placement.boardFirst(watching: true)
            ZStack {
                board.padding(.horizontal, adjacent ? 72 : 0)
                if adjacent {
                    HStack {
                        previous
                        Spacer()
                        next
                    }.buttonStyle(.bordered)
                }
            }
        } controls: { fold in
            controls(tabletop: fold == .tabletop)
        }
        .onChange(of: finished) { review = nil }
        .onChange(of: position.moveCount) {
            if let review, review >= position.moveCount { self.review = nil }
        }
    }

    private var board: some View {
        FittedBoard(aspect: position.boardAspect) {
            BoardPublicFrame(position: position, cursor: cursor)
                .disabled(true).allowsHitTesting(false)
                .privacySensitive()
                .opacity(phase == .active ? 1 : 0)
                .accessibilityHidden(phase != .active)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("spectator-board")
        }
    }

    @ViewBuilder private func side(_ seat: Int) -> some View {
        let first = position.firstSeat == seat
        switch position.title {
        case .star, .junqi: StarSeatBadge(seat: seat)
        case .chess: Text(first ? "白方" : "黑方")
        case .xiangqi: Text(first ? "红方" : "黑方")
        case .go, .gomoku: Text(first ? "黑方" : "白方")
        }
    }

    private func controls(tabletop: Bool) -> some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: exit) { Label("房间", systemImage: "chevron.left") }
                    .frame(minHeight: 44).accessibilityIdentifier("watch-back")
                Spacer()
                Text(position.title.name).font(.headline)
                Spacer()
                if tabletop { TabletopPicker(placement: $placement) }
                else { Image(systemName: "eye").frame(width: 44) }
            }
            ScrollView {
                VStack(spacing: 12) {
                    if let snapshot = session.snapshot {
                        if session.error == .checkpointFailed {
                            Text("存档操作失败，棋局已暂停。请解锁设备后重试。")
                        } else if snapshot.phase == .paused {
                            Text(snapshot.pauseMessage)
                        }
                        NearbyReconnectControls(session: session, labels: boardLobbyLabel)
                        let layout = tabletop ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 12))
                        layout {
                            VStack(spacing: 6) {
                                if finished {
                                    snapshot.roundResult.font(.headline)
                                } else if session.status == .joined || session.status == .hosting {
                                    Text(review == nil ? "实时观战" : "回看").font(.headline)
                                }
                                ForEach(0..<(snapshot.game?.membersBySeat.count ?? 0), id: \.self) { seat in
                                    HStack {
                                        Image(systemName: "play.fill")
                                            .opacity(!finished && review == nil && seat == position.activeSeat ? 1 : 0)
                                        side(seat)
                                        Text(verbatim: snapshot.boardPlayerLabel(at: seat) ?? "—")
                                    }
                                }
                            }.frame(maxWidth: .infinity)
                            BoardRecentMoves(position: position, through: cursor)
                        }
                    }
                    if !finished && !session.isHost { UnifiedRoundActions(session: session, access: access, presentation: roundUI) }
                }
            }.scrollBounceBehavior(.basedOnSize)
            let adjacent = tabletop && !placement.boardFirst(watching: true)
            HStack {
                if !adjacent { previous }
                VStack {
                    Text(verbatim: "\(cursor) / \(position.moveCount)").monospacedDigit()
                    Button { review = nil } label: {
                        Text(finished ? "回到终局" : "回到实时").frame(minHeight: 32)
                    }
                    .disabled(review == nil).accessibilityIdentifier("watch-live")
                }.frame(maxWidth: .infinity)
                if !adjacent { next }
            }
            .buttonStyle(.bordered)
        }
    }

    private var previous: some View {
        Button { review = max(0, cursor - 1) } label: {
            Label("上一手", systemImage: "chevron.left").labelStyle(.iconOnly)
                .frame(width: 36, height: 40)
        }.disabled(cursor == 0).accessibilityIdentifier("watch-previous")
    }

    private var next: some View {
        Button { review = cursor + 1 < position.moveCount ? cursor + 1 : nil } label: {
            Label("下一手", systemImage: "chevron.right").labelStyle(.iconOnly)
                .frame(width: 36, height: 40)
        }.disabled(cursor >= position.moveCount).accessibilityIdentifier("watch-next")
    }
}

struct BoardPublicFrame: View {
    let position: BoardPosition
    let cursor: Int

    @ViewBuilder var body: some View {
        switch position {
        case .gomoku(let game):
            GomokuBoard(game: gomoku(game.board.moves), enabled: false, flipped: false) { _ in }
        case .go(let game):
            GoBoard(game: game.board.replay(through: cursor), flipped: false, enabled: false) { _ in }
        case .xiangqi(let game):
            XiangqiBoard(game: game.board.replay(through: cursor), flipped: false,
                         allowsInput: false, selection: .constant(XiangqiSelection())) { _ in }
        case .chess(let game):
            ChessBoard(game: game.board.replay(through: cursor), flipped: false,
                       allowsInput: false, selection: .constant(ChessSelection())) { _ in }
        case .star(let game):
            StarBoardView(game: game.board.replay(through: cursor), orientation: 0,
                          allowsInput: false, selection: .constant(StarSelection()))
        case .junqi(let view):
            if let frame = view.replay(at: cursor) {
                JunqiRailBoard(position: JunqiDisplay(view: frame), flipped: false) { _ in }
            }
        }
    }

    private func gomoku(_ moves: [GomokuPoint]) -> GomokuGame {
        var game = GomokuGame()
        for point in moves.prefix(cursor) {
            guard let turn = game.turn, game.place(point, by: turn) else { break }
        }
        return game
    }
}
