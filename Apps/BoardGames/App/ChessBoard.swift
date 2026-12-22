import BoardKit
import ChessCore
import SwiftUI

/// Selection and promotion are local previews. Only a single fully resolved
/// legal move can be submitted, even if the position changes during a choice.
struct ChessSelection: Equatable {
    private(set) var origin: ChessPoint?
    private(set) var promotionChoices: [ChessMove] = []
    var destination: ChessPoint? { promotionChoices.first?.to }

    // Render the rules engine's whole move, including any secondary squares.
    static func projection(_ move: ChessMove?, in game: ChessGame) -> ChessGame? {
        var copy = game
        guard let move, let side = game.turn, copy.play(move, by: side) else { return nil }
        return copy
    }

    mutating func cancel() { self = Self() }

    /// Call only for a legal destination of the selected piece. En passant
    /// captures a pawn on an adjacent square while landing on an empty one.
    func captures(at point: ChessPoint, from source: ChessPoint? = nil, in game: ChessGame) -> Bool {
        if game.piece(at: point) != nil { return true }
        guard let from = source ?? origin, game.piece(at: from)?.kind == .pawn else { return false }
        return game.enPassantTarget == point
    }

    mutating func tap(_ point: ChessPoint, in game: ChessGame) -> ChessMove? {
        guard let turn = game.turn else { cancel(); return nil }
        guard promotionChoices.isEmpty else { return nil }
        if game.piece(at: point)?.side == turn {
            origin = origin == point ? nil : point
            return nil
        }
        guard let origin else { return nil }
        return drop(from: origin, to: point, in: game)
    }

    mutating func drop(from source: ChessPoint, to point: ChessPoint, in game: ChessGame) -> ChessMove? {
        guard promotionChoices.isEmpty else { return nil }
        cancel()
        let choices = game.legalMoves(from: source).filter { $0.to == point }
        if choices.first?.promotion != nil {
            origin = source
            promotionChoices = choices
            return nil
        }
        return choices.first
    }

    mutating func promote(_ kind: ChessKind, in game: ChessGame) -> ChessMove? {
        defer { cancel() }
        guard let move = promotionChoices.first(where: { $0.promotion == kind }),
              game.legalMoves(from: move.from).contains(move) else { return nil }
        return move
    }
}

struct ChessBoard: View {
    let game: ChessGame
    let flipped: Bool
    let allowsInput: Bool
    @Binding var selection: ChessSelection
    var pendingMove: ChessMove? = nil
    let play: (ChessMove) -> Void
    @GestureState private var contact: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var drag: BoardDrag?

    private func cancelInput() {
        drag = nil
        selection.cancel()
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let boardSize = side * 8 / 8.64
            let grid = BoardGrid(rows: 8, columns: 8, style: .squares,
                                 size: CGSize(width: boardSize, height: boardSize), flipped: flipped)
            let origin = allowsInput ? (drag.flatMap { drag -> ChessPoint? in
                let source = ChessPoint(drag.source)
                return game.piece(at: source)?.side == game.turn ? source : nil
            } ?? selection.origin) : nil
            let target = drag?.target.map { ChessPoint($0) } ?? selection.destination ?? pendingMove?.to
            let legal = origin.map { Set(game.legalMoves(from: $0).map(\.to)) } ?? []
            let projection = drag == nil ? ChessSelection.projection(pendingMove, in: game) : nil
            let checked = game.checkedSide
            let focus = drag == nil ? contact : drag?.target.map(grid.center)
            BoardWithLoupe(focus: focus, cell: CGSize(width: grid.step, height: grid.step),
                           valid: drag == nil || target == origin || target.map(legal.contains) == true) { layer in
                ZStack {
                    ForEach(0..<64, id: \.self) { index in
                        let square = ChessPoint(row: index / 8, column: index % 8)
                        let cell = ChessCell(
                            point: square, piece: game.piece(at: square), checkedSide: checked,
                            last: game.lastMove, origin: origin, legal: legal.contains(square),
                            capture: legal.contains(square) && selection.captures(at: square, from: origin, in: game),
                            immobile: legal.isEmpty, preview: target == square && legal.contains(square)
                        )
                        squareView(cell, projection: projection, grid: grid, layer: layer)
                    }
                    if layer == .normal, let drag, let origin, let piece = game.piece(at: origin), target != nil {
                        ChessToken(piece: piece)
                            .frame(width: grid.step, height: grid.step)
                            .opacity(0.82)
                            .position(drag.liftedLocation(in: grid))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: boardSize, height: boardSize)
                // Keep the notation rim outside the eight playable files.
                .background {
                    ChessSurface(grid: grid)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .onChange(of: proxy.size) {
                // Only the drag depends on screen coordinates. A queued
                // move still refers to the same squares after a resize.
                drag = nil
                if pendingMove == nil { selection.cancel() }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chess-board")
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: phase) { cancelInput() }
        .onChange(of: game) { cancelInput() }
        .onChange(of: allowsInput) { cancelInput() }
        .onChange(of: flipped) { cancelInput() }
        .sensoryFeedback(.selection, trigger: selection) { _, next in next.origin != nil }
        .sensoryFeedback(.selection, trigger: drag?.source) { _, next in next != nil }
        .sheet(isPresented: Binding(
            get: { allowsInput && !selection.promotionChoices.isEmpty },
            set: { if !$0 && !selection.promotionChoices.isEmpty { selection.cancel() } }
        )) { promotionPicker }
    }

    @ViewBuilder private func squareView(_ cell: ChessCell, projection: ChessGame?, grid: BoardGrid, layer: BoardDrawingLayer) -> some View {
        let point = cell.point
        let position = BoardPoint(row: point.row, column: point.column)
        let area = grid.hitTarget(position)
        let own = game.turn != nil && cell.piece?.side == game.turn
        let enabled = allowsInput && phase == .active && selection.promotionChoices.isEmpty && (cell.legal || own)
        let projected = projection?.piece(at: point)
        let changed = projection != nil && projected != cell.piece
        cell.artwork(step: grid.step)
            .frame(width: grid.step, height: grid.step)
            .opacity(changed ? 0.18 : drag != nil && cell.selected ? 0.45 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selection)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .position(x: area.midX, y: area.midY)
        if changed, let projected {
            ChessToken(piece: projected)
                .frame(width: grid.step, height: grid.step)
                .opacity(0.78)
                .position(grid.center(position))
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        if layer != .lens {
            Button {
                guard enabled, drag == nil else { return }
                if let move = selection.tap(point, in: game) { play(move) }
            } label: {
                Color.clear.frame(width: area.width, height: area.height).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityIdentifier("chess-point-\(point.row)-\(point.column)")
            .accessibilityLabel(Text(verbatim: point.notation))
            .accessibilityValue(cell.value)
            .accessibilityHint(enabled ? cell.hint : Text(""))
            .accessibilityAddTraits(cell.selected || cell.preview ? .isSelected : [])
            .accessibilityHidden(cell.piece == nil && !cell.legal && !cell.lastFrom)
            .boardDragSource(position, grid: grid, enabled: enabled, drag: $drag) { target in
                guard allowsInput, phase == .active,
                      let source = own ? point : selection.origin,
                      let move = selection.drop(from: source, to: ChessPoint(target), in: game) else { return }
                play(move)
            }
            .boardContact(at: grid.center(position), enabled: enabled, contact: $contact)
            .position(x: area.midX, y: area.midY)
        }
    }

    private var promotionPicker: some View {
        NavigationStack {
            List(ChessKind.promotions, id: \.self) { kind in
                if let side = game.turn {
                    let piece = ChessPiece(side: side, kind: kind)
                    Button {
                        guard allowsInput, let move = selection.promote(kind, in: game) else { return }
                        play(move)
                    } label: {
                        HStack(spacing: 16) {
                            ChessToken(piece: piece).frame(width: 44, height: 44)
                            piece.name
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("chess-promote-" + kind.rawValue)
                }
            }
            .navigationTitle("选择升变棋子")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { selection.cancel() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension ChessPoint {
    fileprivate init(_ point: BoardPoint) { self.init(row: point.row, column: point.column) }

    static let files = ["a", "b", "c", "d", "e", "f", "g", "h"]
    var notation: String {
        guard Self.files.indices.contains(column), (0..<8).contains(row) else { return "–" }
        return Self.files[column] + String(8 - row)
    }
}

private struct ChessCell {
    let point: ChessPoint
    let piece: ChessPiece?
    let checkedSide: ChessSide?
    let last: ChessMove?
    let origin: ChessPoint?
    let legal: Bool
    let capture: Bool
    let immobile: Bool
    let preview: Bool

    var selected: Bool { point == origin }
    var lastFrom: Bool { point == last?.from }
    private var checked: Bool { piece?.kind == .king && piece?.side == checkedSide }

    var hint: Text {
        if selected { return Text("轻点两下取消选择") }
        if legal { return capture ? Text("轻点两下吃子") : Text("轻点两下走棋") }
        return Text("轻点两下选择棋子")
    }

    var value: Text {
        var label = piece?.name ?? Text("空位")
        if lastFrom { label = Text("上一手起点") }
        if point == last?.to { label = Text("\(label)，最后一手") }
        if checked { label = Text("\(label)，被将军") }
        if selected && immobile { label = Text("\(label)，无合法走法") }
        if legal { label = capture ? Text("\(label)，可吃") : Text("\(label)，可走") }
        if preview { label = Text("\(label)，已预选") }
        return label
    }

    func artwork(step: CGFloat) -> some View {
        let jade = Color(red: 0.00, green: 0.33, blue: 0.26)
        let indigo = Color(red: 0.16, green: 0.18, blue: 0.43)
        let red = Color(red: 0.75, green: 0.10, blue: 0.03)
        return ZStack {
            if lastFrom || point == last?.to {
                Color.yellow.opacity(0.42)
                if lastFrom {
                    Circle().stroke(indigo, style: StrokeStyle(lineWidth: step * 0.05, dash: [step * 0.1]))
                        .frame(width: step * 0.48, height: step * 0.48)
                }
            }
            if let piece { ChessToken(piece: piece) }
            if point == last?.to {
                Rectangle().fill(indigo).overlay { Rectangle().stroke(.white, lineWidth: step * 0.025) }
                    .frame(width: step * 0.16, height: step * 0.16)
                    .rotationEffect(.degrees(45)).offset(x: step * 0.35, y: step * 0.35)
            }
            if selected || preview || capture {
                let border = RoundedRectangle(cornerRadius: step * 0.14)
                border.strokeBorder(.white, lineWidth: step * 0.095)
                border.strokeBorder(legal && !preview ? red : jade, lineWidth: step * 0.065)
            } else if legal {
                Circle().fill(jade).overlay { Circle().stroke(.white, lineWidth: step * 0.045) }
                    .frame(width: step * 0.28, height: step * 0.28)
            }
            if checked {
                badge("exclamationmark.circle.fill", color: red, step: step)
                    .offset(x: step * 0.31, y: -step * 0.31)
            }
            if preview || (selected && immobile) {
                badge(preview ? "checkmark.circle.fill" : "xmark.circle.fill", color: preview ? jade : red, step: step)
                    .offset(x: -step * 0.31, y: -step * 0.31)
            }
        }
    }

    private func badge(_ symbol: String, color: Color, step: CGFloat) -> some View {
        Image(systemName: symbol).resizable()
            .symbolRenderingMode(.palette).foregroundStyle(.white, color)
            .frame(width: step * 0.33, height: step * 0.33)
            .background(.white, in: Circle().inset(by: -step * 0.025))
    }
}

extension ChessPiece {
    var name: Text {
        switch kind {
        case .king:   side == .white ? Text("白方王") : Text("黑方王")
        case .queen:  side == .white ? Text("白方后") : Text("黑方后")
        case .rook:   side == .white ? Text("白方车") : Text("黑方车")
        case .bishop: side == .white ? Text("白方象") : Text("黑方象")
        case .knight: side == .white ? Text("白方马") : Text("黑方马")
        case .pawn:   side == .white ? Text("白方兵") : Text("黑方兵")
        }
    }
}
