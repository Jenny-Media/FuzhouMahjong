import GomokuCore
import SwiftUI

struct GomokuBoard: View {
    let game: GomokuGame
    let enabled: Bool
    let place: (GomokuPoint) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: GomokuPoint?

    var body: some View {
        GeometryReader { proxy in
            let grid = BoardGrid(side: min(proxy.size.width, proxy.size.height))
            ZStack {
                artwork(grid)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                VStack(spacing: 0) {
                    ForEach(0 ..< GomokuGame.size, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0 ..< GomokuGame.size, id: \.self) { column in
                                intersection(GomokuPoint(row: row, column: column), grid: grid)
                            }
                        }
                    }
                }
            }
            .frame(width: grid.side, height: grid.side)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: game) { selection = nil }
        .onChange(of: enabled) { selection = nil }
        .sensoryFeedback(.selection, trigger: selection) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: game.moves.count) { old, new in new > old }
    }

    private func intersection(_ point: GomokuPoint, grid: BoardGrid) -> some View {
        let canPlace = enabled && game.canPlace(at: point)
        let selected = point == selection
        return Button {
            guard canPlace else { return }
            if selection == point {
                selection = nil
                place(point)
            } else {
                selection = point
            }
        } label: {
            Color.clear
                .frame(width: grid.hitSpan(point.column), height: grid.hitSpan(point.row))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canPlace)
        .accessibilityIdentifier("point-\(point.row)-\(point.column)")
        .accessibilityLabel(Text("第 \(point.row + 1) 行，第 \(point.column + 1) 列"))
        .accessibilityValue(value(at: point))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(canPlace ? (selected ? Text("轻点两下确认落子") : Text("轻点两下选择位置")) : Text(""))
    }

    private func value(at point: GomokuPoint) -> Text {
        guard let stone = game.stone(at: point) else {
            if point == selection {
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

    private func artwork(_ grid: BoardGrid) -> some View {
        let lacquer = Color(red: 0.81, green: 0.19, blue: 0.10)
        let step = grid.step
        return ZStack {
            WoodSurface(grid: grid)
            ForEach(game.moves, id: \.self) { point in
                if let stone = game.stone(at: point) {
                    Stone(stone: stone, diameter: step * 0.90)
                        .position(grid.center(point))
                        .transition(.opacity)
                }
            }
            if let start = game.winningLine.first, let end = game.winningLine.last {
                let line = Path { path in
                    path.move(to: grid.center(start))
                    path.addLine(to: grid.center(end))
                }
                line.stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: step * 0.20, lineCap: .round))
                line.stroke(lacquer, style: StrokeStyle(lineWidth: step * 0.12, lineCap: .round))
            }
            if let last = game.lastMove {
                Circle()
                    .fill(lacquer)
                    .overlay { Circle().stroke(.white, lineWidth: step * 0.045) }
                    .frame(width: step * 0.28, height: step * 0.28)
                    .position(grid.center(last))
                    .id(last)
            }
            if enabled, let selection, let turn = game.turn, game.canPlace(at: selection) {
                Stone(stone: turn, diameter: step * 0.80)
                    .opacity(0.58)
                    .overlay {
                        Image(systemName: "viewfinder")
                            .resizable()
                            .foregroundStyle(lacquer)
                            .frame(width: step * 1.10, height: step * 1.10)
                    }
                    .position(grid.center(selection))
                    .id(selection)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: game.moves.count)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: selection)
    }
}

/// Use the same inset and pitch for the ink, the pieces and the hit targets.
private struct BoardGrid {
    let side: CGFloat
    var step: CGFloat { side / (CGFloat(GomokuGame.size - 1) + 1.6) }
    var inset: CGFloat { step * 0.8 }

    func center(_ point: GomokuPoint) -> CGPoint {
        CGPoint(x: inset + CGFloat(point.column) * step, y: inset + CGFloat(point.row) * step)
    }

    // Corner and edge targets extend to the rim, leaving no dead strip.
    func hitSpan(_ index: Int) -> CGFloat {
        index == 0 || index == GomokuGame.size - 1 ? inset + step / 2 : step
    }
}

private struct WoodSurface: View {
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
                for index in 1 ..< GomokuGame.size - 1 {
                    let p = low + CGFloat(index) * step
                    lines.move(to: CGPoint(x: low, y: p))
                    lines.addLine(to: CGPoint(x: high, y: p))
                    lines.move(to: CGPoint(x: p, y: low))
                    lines.addLine(to: CGPoint(x: p, y: high))
                }
                context.stroke(lines, with: .color(ink.opacity(0.82)), lineWidth: max(0.65, step * 0.029))
                let border = CGRect(origin: .zero, size: size).insetBy(dx: low, dy: low)
                context.stroke(Path(border), with: .color(ink), lineWidth: max(1, step * 0.046))

                for (row, column) in [(3, 3), (3, 11), (7, 7), (11, 3), (11, 11)] {
                    let center = grid.center(GomokuPoint(row: row, column: column))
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

private struct Stone: View {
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
