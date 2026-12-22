import JunqiCore
import SwiftUI

extension JunqiBoard {
    func displayRotation(viewer: Int?, flipped: Bool) -> Int {
        ((viewer.map { rotation(for: $0) } ?? 0) + (flipped ? 2 : 0)) % 4
    }

    func coordinate(at point: Int, rotation: Int) -> BoardCoordinate {
        var row = point / columns, col = point % columns
        if columns == 5 {
            if rotation == 2 { row = rows - row - 1; col = columns - col - 1 }
        } else {
            for _ in 0..<(rotation % 4) { (row, col) = (col, rows - row - 1) }
        }
        return BoardCoordinate(row: row + 1, column: col + 1)
    }
}

/// Rotate the point mapping, leaving the text on each piece upright.
struct JunqiGrid {
    let board: JunqiBoard
    let rotation: Int
    let width, height: CGFloat

    init(board: JunqiBoard, size: CGSize, rotation: Int) {
        self.board = board
        self.rotation = rotation % 4
        width = size.width / (CGFloat(board.columns) + 0.36)
        height = size.height / (CGFloat(board.rows) + (board.columns == 5 ? 0.94 : 0.36))
    }

    /// Use the same rectangles as the tap targets. The gap between armies
    /// and the missing squares in the team board are not destinations.
    func hitTest(_ location: CGPoint) -> Int? {
        guard width > 0, height > 0 else { return nil }
        return board.points.first { point in
            let p = center(point)
            return abs(location.x - p.x) < width / 2 && abs(location.y - p.y) < height / 2
        }
    }

    func center(_ point: Int) -> CGPoint {
        let position = board.coordinate(at: point, rotation: rotation)
        let row = position.row - 1, col = position.column - 1
        let pass: CGFloat = board.columns == 5 && row >= 6 ? 0.58 : 0
        return CGPoint(x: width * (CGFloat(col) + 0.68), y: height * (CGFloat(row) + 0.68 + pass))
    }
}

struct JunqiSurface: View {
    let grid: JunqiGrid

    var body: some View {
        let unit = grid.height
        let border = RoundedRectangle(cornerRadius: unit * 0.42, style: .continuous)
        let honey = Color(red: 1, green: 0.87, blue: 0.64)
        let oak = Color(red: 0.85, green: 0.62, blue: 0.35)
        let ink = Color(red: 0.28, green: 0.16, blue: 0.06)
        border.fill(LinearGradient(colors: [honey, oak], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Canvas { context, size in
                    guard unit > 0 else { return }
                    for i in 0..<90 {
                        let y = size.height * (CGFloat(i) + 0.5) / 90
                        let rise = sin(CGFloat(i) * 0.32) * unit * 0.37
                        var grain = Path()
                        grain.move(to: CGPoint(x: 0, y: y))
                        grain.addCurve(to: CGPoint(x: size.width, y: y + rise * 0.35),
                                       control1: CGPoint(x: size.width * 0.32, y: y + rise),
                                       control2: CGPoint(x: size.width * 0.66, y: y - rise))
                        let tint = i.isMultiple(of: 3) ? ink.opacity(0.06) : Color.white.opacity(0.13)
                        context.stroke(grain, with: .color(tint), lineWidth: unit * 0.042)
                    }
                    var roads = Path(), tracks = Path()
                    for link in grid.board.links {
                        if link.rail {
                            tracks.move(to: grid.center(link.from))
                            tracks.addLine(to: grid.center(link.to))
                        } else {
                            roads.move(to: grid.center(link.from))
                            roads.addLine(to: grid.center(link.to))
                        }
                    }
                    context.stroke(roads, with: .color(ink.opacity(0.64)), lineWidth: unit * 0.036)
                    context.stroke(tracks, with: .color(ink), lineWidth: unit * 0.14)
                    context.stroke(tracks, with: .color(honey),
                                   style: StrokeStyle(lineWidth: unit * 0.08, dash: [unit * 0.11, unit * 0.055]))
                    for point in grid.board.points {
                        let center = grid.center(point)
                        let camp = grid.board.camps.contains(point)
                        let hq = grid.board.headquarters.contains(point)
                        let w = camp ? unit * 0.34 : grid.width * 0.30
                        let h = unit * (camp ? 0.34 : 0.23)
                        let rect = CGRect(origin: center, size: .zero).insetBy(dx: -w, dy: -h)
                        let pad = camp ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: unit * 0.07)
                        context.fill(pad, with: .color(hq ? oak : honey))
                        context.stroke(pad, with: .color(ink.opacity(0.80)), lineWidth: unit * 0.04)
                        if camp {
                            let inner = Path(ellipseIn: rect.insetBy(dx: unit * 0.075, dy: unit * 0.075))
                            context.stroke(inner, with: .color(ink.opacity(0.66)), lineWidth: unit * 0.03)
                        } else if hq {
                            let flag = Text(verbatim: "★").font(.system(size: unit * 0.34)).foregroundStyle(ink)
                            context.draw(flag, at: center)
                        }
                    }
                }
                .clipShape(border)
            }
            .overlay {
                border.strokeBorder(LinearGradient(colors: [.white.opacity(0.77), .brown.opacity(0.72)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: unit * 0.08)
            }
            .shadow(color: .brown.opacity(0.22), radius: unit * 0.22, y: unit * 0.14)
    }
}
