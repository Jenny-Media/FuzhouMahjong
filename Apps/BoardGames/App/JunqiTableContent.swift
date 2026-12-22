import BoardKit
import JunqiCore
import SwiftUI

/// Drafts stay on this device. The session receives only a completed deployment
/// or a legal move. All displayed positions come from this player's view.
struct JunqiTableContent: View {
    let view: JunqiView
    let canAct: Bool
    var flipped = false
    var queuedPoint: Int? = nil
    var holdToFlip = false
    @Binding var draft: JunqiDraft?
    @Binding var pick: JunqiPick
    let submit: (JunqiMove) -> Void

    @Environment(\.scenePhase) private var phase

    private var editingSeat: Int? {
        guard view.deploying, view.turn == view.viewer else { return nil }
        return view.viewer
    }

    var body: some View {
        let position = JunqiDisplay(view: view, draft: draft, pick: pick, canAct: canAct)
        JunqiRailBoard(position: position, flipped: flipped, queuedPoint: queuedPoint,
                       holdToFlip: holdToFlip, drop: { from, to in
            apply(position.action(at: to, dragging: from))
        }) { point in
            apply(position.action(at: point))
        }
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
        .onChange(of: editingSeat, initial: true) { _, seat in
            if draft?.seat != seat {
                draft = seat.map { JunqiDraft(seat: $0, ranks: view.board.deployment(for: $0)) }
                pick = JunqiPick()
            }
        }
        .onChange(of: canAct) { pick = JunqiPick() }
        .onChange(of: view.moveCount) { pick = JunqiPick() }
        .onChange(of: flipped) { pick = JunqiPick() }
        .onChange(of: phase) { pick = JunqiPick() }
        .sensoryFeedback(.selection, trigger: pick) { _, next in next != JunqiPick() }
    }

    private func apply(_ action: JunqiInput?) {
        guard canAct, phase == .active, let action else { return }
        switch action {
        case .select(let origin):
            pick = JunqiPick(origin: origin)
        case .swap(let next):
            draft = next
            pick = JunqiPick()
        case .play(let move):
            pick = JunqiPick()
            submit(move)
        }
    }
}

struct JunqiControls: View {
    let view: JunqiView
    let canAct: Bool
    let holdToFlip: Bool
    @Binding var draft: JunqiDraft?
    @Binding var pick: JunqiPick
    let submit: (JunqiMove) -> Void
    @Environment(\.scenePhase) private var phase

    private var editingSeat: Int? {
        view.deploying && view.turn == view.viewer ? view.viewer : nil
    }

    var body: some View {
        let position = JunqiDisplay(view: view, draft: draft, pick: pick, canAct: canAct)
        VStack(spacing: 8) {
            if let battle = position.battle {
                Text(battle).font(.headline).accessibilityIdentifier("jq-battle")
            }
            if canAct {
                Text(holdToFlip && view.variant == .flip && pick.origin == nil ? "按住暗子，松手翻棋。拖动可走棋。" : position.hint).font(.callout).multilineTextAlignment(.center)
                    .foregroundStyle(.secondary).accessibilityIdentifier("jq-instruction")
                if let seat = editingSeat, let draft, draft.seat == seat {
                    controls(for: draft, board: position.board)
                }
            }
        }
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
    }

    private func controls(for setup: JunqiDraft, board: JunqiBoard) -> some View {
        HStack {
            Button("随机布阵") {
                draft = JunqiDraft(seat: setup.seat, ranks: board.deployment(for: setup.seat))
                pick = JunqiPick()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("jq-shuffle")
            Button("确认布阵") {
                guard canAct, setup.seat == editingSeat, board.valid(setup.ranks, for: setup.seat) else { return }
                pick = JunqiPick()
                submit(.deploy(setup.ranks))
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("jq-deploy")
        }
        .controlSize(.large)
    }
}

enum JunqiInput: Equatable {
    case select(Int?)
    case swap(JunqiDraft)
    case play(JunqiMove)
}

struct JunqiDraft: Equatable {
    let seat: Int
    var ranks: [JunqiRank]

    func exchanging(_ a: Int, _ b: Int, on board: JunqiBoard) -> Self? {
        let home = board.home(for: seat)
        guard a != b, let x = home.firstIndex(of: a), let y = home.firstIndex(of: b),
              ranks.count == home.count else { return nil }
        var copy = self
        copy.ranks.swapAt(x, y)
        return board.valid(copy.ranks, for: seat) ? copy : nil
    }
}

struct JunqiPick: Equatable {
    var origin: Int?
}

/// Both VoiceOver and the drawing use the same local projection.
struct JunqiDisplay {
    let board: JunqiBoard
    let viewer: Int?
    let pick: JunqiPick
    let deploying: Bool
    private(set) var targets: Set<Int> = []
    let pieces: [JunqiPiece?]
    let event: JunqiEvent?
    private let active: Int?
    private let view: JunqiView
    private let draft: JunqiDraft?

    init(view: JunqiView, draft: JunqiDraft? = nil, pick: JunqiPick = .init(), canAct: Bool = false) {
        let board = view.board
        self.board = board
        viewer = view.viewer
        deploying = view.deploying
        active = canAct && view.viewer == view.turn ? view.turn : nil
        event = view.lastMove
        self.view = view
        self.draft = draft
        self.pick = canAct ? pick : JunqiPick()
        var pieces = view.pieces
        if deploying, let draft, draft.seat == view.viewer, draft.seat == view.turn {
            let home = board.home(for: draft.seat)
            for (point, rank) in zip(home, draft.ranks) where pieces.indices.contains(point) {
                pieces[point] = JunqiPiece(owner: draft.seat, rank: rank)
            }
        }
        self.pieces = pieces
        if let source = self.pick.origin { targets = destinations(from: source) }
    }

    var canFlip: Bool { active != nil && view.variant == .flip }

    func canReveal(_ point: Int) -> Bool {
        canFlip && view.canFlip(point)
    }

    func enabled(_ point: Int) -> Bool {
        guard let active else { return false }
        if targets.contains(point) { return true }
        guard pieces.indices.contains(point), let piece = pieces[point] else { return false }
        if deploying { return active == viewer && piece.owner == active && piece.rank != nil }
        return piece.owner == active || view.canFlip(point)
    }

    func canDrag(_ source: Int) -> Bool {
        guard let active, pieces.indices.contains(source) else { return false }
        return pieces[source]?.owner == active
    }

    func destinations(from source: Int) -> Set<Int> {
        guard canDrag(source) else { return [] }
        if deploying {
            guard let draft, draft.seat == active else { return [] }
            return Set(board.home(for: draft.seat).filter { draft.exchanging(source, $0, on: board) != nil })
        }
        return Set(view.targets(from: source))
    }

    /// Invalid drops never select, reveal a covered piece or submit a partial setup.
    func action(at point: Int, dragging source: Int? = nil) -> JunqiInput? {
        guard active != nil else { return nil }
        if let from = source ?? pick.origin, canDrag(from) {
            let legal = source == nil ? targets : destinations(from: from)
            if legal.contains(point) {
                if deploying {
                    guard let next = draft?.exchanging(from, point, on: board) else { return nil }
                    return .swap(next)
                }
                return .play(.move(from: from, to: point))
            }
        }
        guard source == nil, enabled(point) else { return nil }
        if view.canFlip(point) { return .play(.flip(point)) }
        return .select(pick.origin == point ? nil : point)
    }

    var hint: LocalizedStringKey {
        if deploying { return "点击两枚棋子交换位置，确认后完成布阵。" }
        if pick.origin != nil && targets.isEmpty { return "这枚棋子暂时不能移动。" }
        if view.variant == .flip && pick.origin == nil { return "轻点暗子，再点“确认翻棋”。" }
        return "轻点棋子再点目标，或直接拖动。"
    }

    var battle: LocalizedStringKey? {
        guard case .moved(_, _, let battle?) = event else { return nil }
        switch battle {
        case .attackerWins: return "进攻方获胜"
        case .defenderWins: return "防守方获胜"
        case .bothRemoved: return "双方阵亡"
        case .flagCaptured: return "夺得军旗"
        }
    }
}

struct JunqiReplay: View {
    let view: JunqiView
    @State private var replay: BoardReplay<Int>
    @State private var flipped: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    init(view: JunqiView, flipped: Bool) {
        self.view = view
        _flipped = State(initialValue: flipped)
        _replay = State(initialValue: BoardReplay(publicMoves: Array(0..<view.moveCount)))
    }

    var body: some View {
        NavigationStack {
            if let frame = view.replay(at: replay.cursor) {
                let position = JunqiDisplay(view: frame)
                VStack {
                    JunqiRailBoard(position: position, flipped: flipped) { _ in }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("junqi-replay-board")
                    ReplayControls(replay: $replay, previous: "上一手", next: "下一手") { count, _ in
                        Text("第 \(count) 手").font(.headline)
                        if let battle = position.battle { Text(battle).font(.subheadline) }
                    }
                }
                .frame(maxWidth: 540)
                .padding()
                .privacySensitive()
                .opacity(phase == .active ? 1 : 0)
                .accessibilityHidden(phase != .active)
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
}
