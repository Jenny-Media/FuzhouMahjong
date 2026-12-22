import BoardKit
import SwiftUI
import XiangqiCore

/// Keep taps in canonical coordinates even when the player sits on the black side.
struct XiangqiSelection: Equatable {
    private(set) var origin: XiangqiPoint?

    mutating func cancel() {
        origin = nil
    }

    mutating func tap(_ point: XiangqiPoint, in game: XiangqiGame) -> XiangqiMove? {
        guard let turn = game.turn else { cancel(); return nil }
        if game.piece(at: point)?.side == turn {
            origin = origin == point ? nil : point
            return nil
        }
        guard let origin else { return nil }
        return drop(from: origin, to: point, in: game)
    }

    mutating func drop(from source: XiangqiPoint, to point: XiangqiPoint, in game: XiangqiGame) -> XiangqiMove? {
        cancel()
        let move = XiangqiMove(from: source, to: point)
        return game.legalMoves(from: source).contains(move) ? move : nil
    }
}

private extension XiangqiPoint {
    init(_ point: BoardPoint) { self.init(row: point.row, column: point.column) }
}

struct XiangqiBoard: View {
    let game: XiangqiGame
    let flipped: Bool
    let allowsInput: Bool
    @Binding var selection: XiangqiSelection
    var pendingMove: XiangqiMove? = nil
    let confirm: (XiangqiMove) -> Void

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
            let grid = BoardGrid(rows: 10, columns: 9, style: .intersections, size: proxy.size, flipped: flipped)
            let origin = drag.flatMap { drag -> XiangqiPoint? in
                let source = XiangqiPoint(drag.source)
                return game.piece(at: source)?.side == game.turn ? source : nil
            } ?? selection.origin
            let destinations = origin.map { Set(game.legalMoves(from: $0).map(\.to)) } ?? []
            let target = drag?.target.map { XiangqiPoint($0) } ?? pendingMove?.to
            let checkedSide = game.checkedSide
            let focus = drag == nil ? contact : drag?.target.map(grid.center)
            BoardWithLoupe(focus: focus, cell: CGSize(width: grid.step, height: grid.step),
                           valid: drag == nil || target == origin || target.map(destinations.contains) == true) { layer in
                ZStack {
                    XiangqiSurface(step: grid.step)
                        .frame(width: grid.frame.width, height: grid.frame.height)
                        .position(x: grid.frame.midX, y: grid.frame.midY)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    ForEach(0 ..< 90, id: \.self) { index in
                        let point = XiangqiPoint(row: index / 9, column: index % 9)
                        let piece = game.piece(at: point)
                        let cell = XiangqiCell(
                            piece: piece,
                            checked: piece?.kind == .general && piece?.side == checkedSide,
                            lastFrom: game.lastMove?.from == point,
                            lastTo: game.lastMove?.to == point,
                            selected: allowsInput && origin == point,
                            immobile: destinations.isEmpty,
                            legal: allowsInput && destinations.contains(point),
                            preview: allowsInput && target == point && destinations.contains(point)
                        )
                        intersection(point, cell: cell, grid: grid, layer: layer)
                    }
                    if drag == nil, let pendingMove, let piece = game.piece(at: pendingMove.from) {
                        XiangqiToken(piece: piece, diameter: grid.step)
                            .opacity(0.72)
                            .position(grid.center(BoardPoint(row: pendingMove.to.row, column: pendingMove.to.column)))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    if layer == .normal, let drag, let origin, let piece = game.piece(at: origin), target != nil {
                        XiangqiToken(piece: piece, diameter: grid.step)
                            .opacity(0.82)
                            .position(drag.liftedLocation(in: grid))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .onChange(of: proxy.size) {
                // Only the drag depends on screen coordinates. A queued
                // move still refers to the same squares after a resize.
                drag = nil
                if pendingMove == nil { selection.cancel() }
            }
        }
        .aspectRatio(9.6 / 10.6, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: game) { cancelInput() }
        .onChange(of: allowsInput) { cancelInput() }
        .onChange(of: flipped) { cancelInput() }
        .onChange(of: phase) { cancelInput() }
        .sensoryFeedback(.selection, trigger: selection) { _, new in new.origin != nil }
        .sensoryFeedback(.selection, trigger: drag?.source) { _, next in next != nil }
    }

    @ViewBuilder private func intersection(_ point: XiangqiPoint, cell: XiangqiCell, grid: BoardGrid, layer: BoardDrawingLayer) -> some View {
        let position = BoardPoint(row: point.row, column: point.column)
        let area = grid.hitTarget(position)
        let own = game.turn != nil && cell.piece?.side == game.turn
        let enabled = allowsInput && phase == .active && (cell.legal || own)
        let step = grid.step

        cell.artwork(step: step)
            .frame(width: step, height: step)
            .opacity(drag != nil && cell.selected || pendingMove?.from == point ? 0.45 : pendingMove?.to == point ? 0.24 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selection)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .position(grid.center(position))
        if layer != .lens {
            Button {
                guard enabled, drag == nil else { return }
                if let move = selection.tap(point, in: game) { confirm(move) }
            } label: {
                Color.clear.frame(width: area.width, height: area.height).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityIdentifier("xq-point-\(point.row)-\(point.column)")
            .accessibilityLabel(Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列"))
            .accessibilityValue(cell.value)
            .accessibilityHint(enabled ? cell.hint : Text(""))
            .accessibilityAddTraits(cell.selected || cell.preview ? .isSelected : [])
            .accessibilityHidden(cell.piece == nil && !cell.legal && !cell.lastFrom)
            .boardDragSource(position, grid: grid, enabled: enabled, drag: $drag) { target in
                guard allowsInput, phase == .active,
                      let source = own ? point : selection.origin,
                      let move = selection.drop(from: source, to: XiangqiPoint(target), in: game) else { return }
                confirm(move)
            }
            .boardContact(at: grid.center(position), enabled: enabled, contact: $contact)
            .position(x: area.midX, y: area.midY)
        }
    }
}

/// The drawing and VoiceOver descriptions derive from the same flags.
private struct XiangqiCell {
    let piece: XiangqiPiece?
    let checked: Bool
    let lastFrom: Bool
    let lastTo: Bool
    let selected: Bool
    let immobile: Bool
    let legal: Bool
    let preview: Bool

    var hint: Text {
        if selected { return Text("轻点两下取消选择") }
        if legal { return piece == nil ? Text("轻点两下走棋") : Text("轻点两下吃子") }
        return Text("轻点两下选择棋子")
    }

    var value: Text {
        var label = piece?.name ?? Text("空位")
        if lastFrom { label = Text("上一手起点") }
        if lastTo { label = Text("\(label)，最后一手") }
        if checked { label = Text("\(label)，被将军") }
        if selected && immobile { label = Text("\(label)，无合法走法") }
        if legal { label = piece == nil ? Text("\(label)，可走") : Text("\(label)，可吃") }
        if preview { label = Text("\(label)，已预选") }
        return label
    }

    func artwork(step: CGFloat) -> some View {
        let jade = Color(red: 0.01, green: 0.33, blue: 0.26)
        let indigo = Color(red: 0.15, green: 0.18, blue: 0.49)
        let warning = Color(red: 0.77, green: 0.11, blue: 0.04)
        return ZStack {
            if lastFrom {
                Circle().stroke(indigo, style: StrokeStyle(lineWidth: step * 0.055, dash: [step * 0.12, step * 0.08]))
                    .frame(width: step * 0.58, height: step * 0.58)
            }
            if let piece {
                XiangqiToken(piece: piece, diameter: step * 0.86)
            }
            if lastTo {
                Rectangle().fill(indigo)
                    .overlay { Rectangle().stroke(.white, lineWidth: step * 0.035) }
                    .frame(width: step * 0.18, height: step * 0.18)
                    .rotationEffect(.degrees(45))
                    .offset(x: step * 0.30, y: step * 0.30)
            }
            if selected || preview {
                Circle().strokeBorder(.white, lineWidth: step * 0.11)
                    .overlay { Circle().strokeBorder(jade, lineWidth: step * 0.073) }
            } else if legal {
                if piece == nil {
                    Circle().fill(jade)
                        .overlay { Circle().stroke(.white, lineWidth: step * 0.045) }
                        .frame(width: step * 0.31, height: step * 0.31)
                } else {
                    Image(systemName: "viewfinder").resizable().foregroundStyle(jade)
                }
            }
            if checked {
                badge("exclamationmark.circle.fill", color: warning, step: step)
                    .offset(x: step * 0.32, y: -step * 0.32)
            }
            if preview || (selected && immobile) {
                badge(preview ? "checkmark.circle.fill" : "xmark.circle.fill",
                      color: preview ? jade : warning, step: step)
                    .offset(x: -step * 0.32, y: -step * 0.32)
            }
        }
    }

    private func badge(_ symbol: String, color: Color, step: CGFloat) -> some View {
        Image(systemName: symbol).resizable()
            .symbolRenderingMode(.palette).foregroundStyle(.white, color)
            .frame(width: step * 0.35, height: step * 0.35)
            .background(.white, in: Circle().inset(by: -step * 0.03))
    }
}

private extension XiangqiPiece {
    var glyph: String {
        switch kind {
        case .general: side == .red ? "帥" : "將"
        case .advisor: side == .red ? "仕" : "士"
        case .elephant: side == .red ? "相" : "象"
        case .horse: side == .red ? "傌" : "馬"
        case .chariot: side == .red ? "俥" : "車"
        case .cannon: side == .red ? "炮" : "砲"
        case .soldier: side == .red ? "兵" : "卒"
        }
    }

    var name: Text {
        switch kind {
        case .general: side == .red ? Text("红帅") : Text("黑将")
        case .advisor: side == .red ? Text("红仕") : Text("黑士")
        case .elephant: side == .red ? Text("红相") : Text("黑象")
        case .horse: side == .red ? Text("红马") : Text("黑马")
        case .chariot: side == .red ? Text("红车") : Text("黑车")
        case .cannon: side == .red ? Text("红炮") : Text("黑炮")
        case .soldier: side == .red ? Text("红兵") : Text("黑卒")
        }
    }
}

private struct XiangqiToken: View {
    let piece: XiangqiPiece
    let diameter: CGFloat

    var body: some View {
        let red = piece.side == .red
        let ivory = Color(red: 1.0, green: 0.94, blue: 0.78)
        let ink = red ? Color(red: 0.68, green: 0.08, blue: 0.04) : ivory
        let colors: [Color] = red
            ? [.white, ivory, Color(red: 0.89, green: 0.72, blue: 0.47)]
            : [Color(white: 0.32), Color(white: 0.13), Color(white: 0.04)]
        Circle()
            .fill(RadialGradient(colors: colors, center: UnitPoint(x: 0.29, y: 0.22),
                                 startRadius: 0, endRadius: diameter * 0.82))
            .overlay { Circle().strokeBorder(.black.opacity(0.36), lineWidth: diameter * 0.025) }
            .overlay {
                Circle().inset(by: diameter * 0.075).stroke(ink.opacity(0.82), lineWidth: diameter * 0.032)
                Text(verbatim: piece.glyph)
                    .font(.system(size: diameter * 0.63, weight: .semibold, design: .serif))
                    .lineLimit(1).foregroundStyle(ink)
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.40), radius: diameter * 0.055,
                    x: diameter * 0.025, y: diameter * 0.075)
    }
}

/// The unoccupied board has half-turn symmetry. Only the pieces and input
/// targets rotate, keeping the river lettering upright from either seat.
private struct XiangqiSurface: View {
    let step: CGFloat

    var body: some View {
        let edge = RoundedRectangle(cornerRadius: step * 0.42, style: .continuous)
        let honey = Color(red: 0.97, green: 0.79, blue: 0.51)
        let oak = Color(red: 0.85, green: 0.60, blue: 0.33)
        edge.fill(LinearGradient(colors: [honey, honey, oak], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Canvas { context, size in
                    guard step > 0 else { return }
                    let ink = Color(red: 0.29, green: 0.16, blue: 0.065)
                    for i in 0 ..< 72 {
                        let y = size.height * (CGFloat(i) + 0.5) / 72
                        let bow = sin(CGFloat(i) * 0.28) * step * 0.45
                        var grain = Path()
                        grain.move(to: CGPoint(x: 0, y: y))
                        grain.addCurve(to: CGPoint(x: size.width, y: y + bow * 0.4),
                                       control1: CGPoint(x: size.width * 0.36, y: y - bow),
                                       control2: CGPoint(x: size.width * 0.65, y: y + bow))
                        let tint = i.isMultiple(of: 3) ? ink.opacity(0.06) : Color.white.opacity(0.11)
                        context.stroke(grain, with: .color(tint), lineWidth: step * 0.035)
                    }
                    for (offset, title) in [(-2, "楚  河"), (2, "漢  界")] {
                        let label = Text(verbatim: title)
                            .font(.system(size: step * 0.52, weight: .medium, design: .serif))
                            .foregroundStyle(ink.opacity(0.8))
                        let center = CGPoint(x: size.width / 2 + CGFloat(offset) * step, y: size.height / 2)
                        context.draw(label, at: center)
                    }
                    context.translateBy(x: size.width / 2 - step * 4, y: size.height / 2 - step * 4.5)
                    context.scaleBy(x: step, y: step)
                    context.stroke(lines, with: .color(ink.opacity(0.85)), lineWidth: 0.026)
                    let rim = CGRect(x: 0, y: 0, width: 8, height: 9)
                    context.stroke(Path(rim), with: .color(ink), lineWidth: 0.046)
                    context.stroke(Path(rim.insetBy(dx: -0.09, dy: -0.09)), with: .color(ink), lineWidth: 0.02)
                }
                .clipShape(edge)
            }
            .overlay {
                edge.strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .brown.opacity(0.64)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: step * 0.09)
            }
            .shadow(color: .brown.opacity(0.22), radius: step * 0.24, y: step * 0.12)
    }

    private var lines: Path {
        Path { path in
            func segment(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: endX, y: endY))
            }
            for row in 1 ... 8 {
                segment(0, CGFloat(row), 8, CGFloat(row))
            }
            for column in 1 ... 7 {
                segment(CGFloat(column), 0, CGFloat(column), 4)
                segment(CGFloat(column), 5, CGFloat(column), 9)
            }
            for y: CGFloat in [0, 7] {
                segment(3, y, 5, y + 2)
                segment(5, y, 3, y + 2)
            }
            for row in [2, 3, 6, 7] {
                let columns = row == 2 || row == 7 ? [1, 7] : [0, 2, 4, 6, 8]
                for column in columns {
                    for dx: CGFloat in [-1, 1] where (column > 0 || dx > 0) && (column < 8 || dx < 0) {
                        for dy: CGFloat in [-1, 1] {
                            let x = CGFloat(column) + dx * 0.07
                            let y = CGFloat(row) + dy * 0.07
                            segment(x, y + dy * 0.12, x, y)
                            path.addLine(to: CGPoint(x: x + dx * 0.12, y: y))
                        }
                    }
                }
            }
        }
    }
}

#Preview("中国象棋") {
    XiangqiBoard(game: XiangqiGame(), flipped: false, allowsInput: true, selection: .constant(.init())) { _ in }
        .padding()
}
