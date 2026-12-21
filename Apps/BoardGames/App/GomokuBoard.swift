import BoardKit
import GomokuCore
import SwiftUI

struct GomokuBoard: View {
    let game: GomokuGame
    let enabled: Bool
    var flipped: Bool = false
    var pendingPoint: GomokuPoint? = nil
    let place: (GomokuPoint) -> Void

    @GestureState private var contact: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var drag: BoardDrag?

    private var preview: GomokuPoint? {
        guard let drag else { return pendingPoint }
        guard let target = drag.target else { return nil }
        let point = GomokuPoint(row: target.row, column: target.column)
        return game.canPlace(at: point) ? point : nil
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let grid = BoardGrid(rows: GomokuGame.size, columns: GomokuGame.size,
                                 style: .intersections, size: CGSize(width: side, height: side),
                                 flipped: flipped)
            let focus = drag == nil ? contact : drag?.target.map(grid.center)
            BoardWithLoupe(focus: focus, cell: CGSize(width: grid.step, height: grid.step),
                           valid: drag == nil || preview != nil) { layer in
                ZStack {
                    artwork(grid, layer: layer)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    if layer != .lens {
                        ForEach(0 ..< GomokuGame.size, id: \.self) { row in
                            ForEach(0 ..< GomokuGame.size, id: \.self) { column in
                                intersection(GomokuPoint(row: row, column: column), grid: grid)
                            }
                        }
                    }
                }
                .frame(width: side, height: side)
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .onChange(of: proxy.size) { drag = nil }
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: game) { drag = nil }
        .onChange(of: enabled) { drag = nil }
        .onChange(of: flipped) { drag = nil }
        .onChange(of: phase) { drag = nil }
        .sensoryFeedback(.selection, trigger: preview) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: game.moves.count) { old, new in new > old }
    }

    private func intersection(_ point: GomokuPoint, grid: BoardGrid) -> some View {
        let target = grid.hitTarget(point.boardPoint)
        let canPlace = enabled && phase == .active && game.canPlace(at: point)
        let selected = point == preview
        return Button {
            if canPlace && drag == nil { place(point) }
        } label: {
            Color.clear
                .frame(width: target.width, height: target.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canPlace)
        .accessibilityIdentifier("point-\(point.row)-\(point.column)")
        .accessibilityLabel(Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列"))
        .accessibilityValue(value(at: point))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(canPlace ? Text("轻点两下落子") : Text(""))
        .boardDragSource(point.boardPoint, grid: grid, enabled: canPlace, drag: $drag) { target in
            let drop = GomokuPoint(row: target.row, column: target.column)
            guard enabled, phase == .active, game.canPlace(at: drop) else { return }
            place(drop)
        }
        .boardContact(at: grid.center(point.boardPoint), enabled: canPlace, contact: $contact)
        .position(x: target.midX, y: target.midY)
    }

    private func value(at point: GomokuPoint) -> Text {
        guard let stone = game.stone(at: point) else {
            if point == preview {
                return game.turn == .black ? Text("准备落黑子") : Text("准备落白子")
            }
            return Text("空位")
        }
        let color = stone == .black ? Text("黑子") : Text("白子")
        if game.winningLine.contains(point) {
            return point == game.lastMove ? Text("\(color)，最后一手，获胜连线") : Text("\(color)，获胜连线")
        }
        return point == game.lastMove ? Text("\(color)，最后一手") : color
    }

    private func artwork(_ grid: BoardGrid, layer: BoardDrawingLayer) -> some View {
        let lacquer = Color(red: 0.81, green: 0.19, blue: 0.10)
        let step = grid.step
        return ZStack {
            WoodSurface(grid: grid)
            ForEach(game.moves, id: \.self) { point in
                if let stone = game.stone(at: point) {
                    Stone(stone: stone, diameter: step * 0.90)
                        .position(grid.center(point.boardPoint))
                        .transition(.opacity)
                }
            }
            if let start = game.winningLine.first, let end = game.winningLine.last {
                let line = Path { path in
                    path.move(to: grid.center(start.boardPoint))
                    path.addLine(to: grid.center(end.boardPoint))
                }
                line.stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: step * 0.20, lineCap: .round))
                line.stroke(lacquer, style: StrokeStyle(lineWidth: step * 0.12, lineCap: .round))
            }
            if let last = game.lastMove {
                Circle()
                    .fill(lacquer)
                    .overlay { Circle().stroke(.white, lineWidth: step * 0.045) }
                    .frame(width: step * 0.28, height: step * 0.28)
                    .position(grid.center(last.boardPoint))
                    .id(last)
            }
            if enabled, drag == nil, let contact, let turn = game.turn {
                Stone(stone: turn, diameter: step).opacity(0.6).position(contact)
            } else if enabled, drag == nil, let pendingPoint, let turn = game.turn {
                Stone(stone: turn, diameter: step).opacity(0.62)
                    .position(grid.center(pendingPoint.boardPoint))
            }
            if enabled, let drag, let preview, let turn = game.turn {
                if layer == .normal {
                    Stone(stone: turn, diameter: step)
                        .opacity(0.9)
                        .position(drag.liftedLocation(in: grid))
                }
                Stone(stone: turn, diameter: step * 0.80)
                    .opacity(0.58)
                    .overlay {
                        if layer != .lens {
                            Image(systemName: "viewfinder")
                                .resizable()
                                .foregroundStyle(lacquer)
                                .frame(width: step * 1.10, height: step * 1.10)
                        }
                    }
                    .position(grid.center(preview.boardPoint))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: game.moves.count)
    }
}

private extension GomokuPoint {
    var boardPoint: BoardPoint {
        BoardPoint(row: row, column: column)
    }
}

struct WoodSurface: View {
    let grid: BoardGrid

    var body: some View {
        let edge = RoundedRectangle(cornerRadius: grid.step * 0.65, style: .continuous)
        edge.fill(LinearGradient(colors: [
            Color(red: 0.99, green: 0.85, blue: 0.60),
            Color(red: 0.94, green: 0.74, blue: 0.46),
            Color(red: 0.88, green: 0.64, blue: 0.34)
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay {
            Canvas { context, size in
                let side = size.width
                let step = grid.step
                let ink = Color(red: 0.28, green: 0.15, blue: 0.06)
                // Fixed curves keep the grain in place as the board redraws.
                for i in 0 ..< 90 {
                    let n = CGFloat(i)
                    let y = side * (n + 0.5) / 90 + sin(n * 2.6) * step * 0.06
                    let bend = step * sin(n * 0.24) * 0.45
                    var grain = Path()
                    grain.move(to: CGPoint(x: 0, y: y))
                    grain.addCurve(
                        to: CGPoint(x: side, y: y + bend * 0.4),
                        control1: CGPoint(x: side * 0.36, y: y - bend),
                        control2: CGPoint(x: side * 0.65, y: y + bend)
                    )
                    let tint = i.isMultiple(of: 3) ? ink.opacity(0.055) : Color.white.opacity(0.10)
                    context.stroke(grain, with: .color(tint), lineWidth: step * 0.046)
                }

                let low = grid.inset
                let high = side - low
                var lines = Path()
                for index in 1 ..< grid.rows - 1 {
                    let p = low + CGFloat(index) * step
                    lines.move(to: CGPoint(x: low, y: p))
                    lines.addLine(to: CGPoint(x: high, y: p))
                    lines.move(to: CGPoint(x: p, y: low))
                    lines.addLine(to: CGPoint(x: p, y: high))
                }
                context.stroke(lines, with: .color(ink.opacity(0.82)), lineWidth: max(0.65, step * 0.029))
                let border = CGRect(origin: .zero, size: size).insetBy(dx: low, dy: low)
                context.stroke(Path(border), with: .color(ink), lineWidth: max(1, step * 0.046))

                let edge = grid.rows == 9 ? 2 : 3
                let far = grid.rows - 1 - edge
                let middle = grid.rows / 2
                var stars = [(edge, edge), (edge, far), (middle, middle), (far, edge), (far, far)]
                if grid.rows == 19 {
                    stars += [(edge, middle), (middle, edge), (middle, far), (far, middle)]
                }
                for (row, column) in stars {
                    let center = grid.center(BoardPoint(row: row, column: column))
                    let dot = CGRect(origin: center, size: .zero).insetBy(dx: -step * 0.11, dy: -step * 0.11)
                    context.fill(Path(ellipseIn: dot), with: .color(ink))
                }
            }
            .clipShape(edge)
        }
        .overlay {
            edge.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.58), .brown.opacity(0.5)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: grid.step * 0.11
            )
        }
        .shadow(color: .brown.opacity(0.22), radius: grid.step * 0.32, y: grid.step * 0.16)
    }
}

struct Stone: View {
    let stone: GomokuStone
    let diameter: CGFloat

    var body: some View {
        let black = stone == .black
        let colors: [Color] = black
            ? [Color(white: 0.42), Color(white: 0.17), Color(white: 0.06), .black]
            : [.white, Color(red: 1, green: 0.99, blue: 0.95),
               Color(red: 0.94, green: 0.91, blue: 0.85), Color(red: 0.72, green: 0.66, blue: 0.58)]
        Circle()
            .fill(RadialGradient(colors: colors, center: UnitPoint(x: 0.32, y: 0.24),
                                 startRadius: 0, endRadius: diameter * 0.76))
            .overlay {
                Circle().strokeBorder(.black.opacity(black ? 0.48 : 0.17), lineWidth: diameter * 0.026)
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.36), radius: diameter * 0.055,
                    x: diameter * 0.025, y: diameter * 0.075)
    }
}

#Preview("五子连珠") {
    let game: GomokuGame = {
        var game = GomokuGame()
        for (row, column) in [(7, 7), (6, 7), (8, 8), (8, 7), (6, 6), (7, 6), (5, 5), (9, 7), (9, 9)] {
            if let turn = game.turn {
                game.place(GomokuPoint(row: row, column: column), by: turn)
            }
        }
        return game
    }()
    GomokuBoard(game: game, enabled: false) { _ in }.padding()
}
