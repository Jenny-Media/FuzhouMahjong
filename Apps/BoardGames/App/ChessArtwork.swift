import BoardKit
import ChessCore
import SwiftUI

struct ChessSurface: View {
    let grid: BoardGrid

    var body: some View {
        let step = grid.step
        let edge = RoundedRectangle(cornerRadius: step * 0.30, style: .continuous)
        Canvas { context, size in
            guard step > 0 else { return }
            let rim = step * 0.32
            let area = CGRect(origin: .zero, size: size)
            let play = area.insetBy(dx: rim, dy: rim)
            let walnut = [Color(red: 0.44, green: 0.26, blue: 0.15), Color(red: 0.25, green: 0.13, blue: 0.07)]
            let maple = Color(red: 0.97, green: 0.85, blue: 0.65)
            let oak = Color(red: 0.68, green: 0.43, blue: 0.26)
            context.fill(Path(area), with: .linearGradient(Gradient(colors: walnut),
                                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.fill(Path(play), with: .color(maple))
            for row in 0..<8 {
                for column in 0..<8 where !(row + column).isMultiple(of: 2) {
                    let tile = CGRect(x: rim + CGFloat(column) * step, y: rim + CGFloat(row) * step,
                                      width: step, height: step)
                    context.fill(Path(tile), with: .color(oak))
                }
            }
            for index in 0..<96 {
                let y = size.height * CGFloat(index) / 96
                let bow = sin(CGFloat(index) * 0.36) * step * 0.25
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addCurve(to: CGPoint(x: size.width, y: y + bow / 2),
                              control1: CGPoint(x: size.width * 0.30, y: y + bow),
                              control2: CGPoint(x: size.width * 0.64, y: y - bow))
                let tint = index.isMultiple(of: 3) ? Color.black.opacity(0.055) : .white.opacity(0.085)
                context.stroke(line, with: .color(tint), lineWidth: step * 0.024)
            }
            context.stroke(Path(play), with: .color(.black.opacity(0.4)), lineWidth: step * 0.035)
            let font = Font.system(size: step * 0.22, weight: .semibold, design: .rounded)
            for i in 0..<8 {
                let index = grid.flipped ? 7 - i : i
                let offset = rim + step * (CGFloat(i) + 0.5)
                let file = Text(verbatim: ChessPoint.files[index]).font(font).foregroundStyle(maple)
                let rank = Text(verbatim: String(8 - index)).font(font).foregroundStyle(maple)
                for margin in [rim / 2, size.width - rim / 2] {
                    context.draw(file, at: CGPoint(x: offset, y: margin))
                    context.draw(rank, at: CGPoint(x: margin, y: offset))
                }
            }
        }
        .frame(width: step * 8.64, height: step * 8.64)
        .clipShape(edge)
        .overlay { edge.strokeBorder(.white.opacity(0.15), lineWidth: step * 0.045) }
    }
}

/// Original profiles in a square 100-unit drawing space. The opposite rim
/// remains visible on either wood tone, including in increased contrast mode.
struct ChessToken: View {
    let piece: ChessPiece

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 100
            guard unit > 0 else { return }
            context.scaleBy(x: unit, y: unit)
            let white = piece.side == .white
            let dark = Color(red: 0.085, green: 0.065, blue: 0.06)
            let cream = Color(red: 1, green: 0.97, blue: 0.86)
            let colors = white
                ? [Color.white, cream, Color(red: 0.84, green: 0.70, blue: 0.50)]
                : [Color(white: 0.32), Color(white: 0.15), dark]
            let finish = GraphicsContext.Shading.linearGradient(Gradient(colors: colors),
                                                                startPoint: CGPoint(x: 24, y: 22),
                                                                endPoint: CGPoint(x: 69, y: 80))
            let profile = ChessProfile(kind: piece.kind)
            let edge = StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round)
            let detail = StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)
            if !white {
                context.stroke(profile.body, with: .color(cream.opacity(0.83)),
                               style: StrokeStyle(lineWidth: 7.5, lineJoin: .round))
            }
            context.fill(profile.body, with: finish)
            context.stroke(profile.body, with: .color(dark), style: edge)
            context.stroke(profile.carving, with: .color(white ? dark : cream), style: detail)
        }
        .shadow(color: .black.opacity(0.32), radius: 1.4, y: 1.5)
        .accessibilityHidden(true)
    }
}

private struct ChessProfile {
    var body = Path()
    var carving = Path()

    init(kind: ChessKind) {
        var silhouette = Path()
        var lines = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func line(_ x: CGFloat, _ y: CGFloat) { silhouette.addLine(to: p(x, y)) }
        func curve(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
            silhouette.addCurve(to: p(x, y), control1: p(a, b), control2: p(c, d))
        }
        func seam(_ x: CGFloat, _ y: CGFloat, _ end: CGFloat) {
            lines.move(to: p(x, y))
            lines.addLine(to: p(end, y))
        }

        // From left shoulder to right shoulder, with a shared turned base.
        silhouette.move(to: p(26, 75))
        switch kind {
        case .pawn:
            curve(41, 49, 36, 70, 40, 60)
            curve(50, 20, 27, 39, 35, 20)
            curve(59, 49, 65, 20, 73, 39)
            curve(74, 75, 60, 60, 64, 70)
            seam(42, 52, 58)
        case .rook:
            line(34, 64); line(34, 46); line(23, 37)
            line(23, 16); line(35, 16); line(35, 26)
            line(44, 26); line(44, 16); line(56, 16); line(56, 26)
            line(65, 26); line(65, 16); line(77, 16); line(77, 37)
            line(66, 46); line(66, 64); line(74, 75)
            seam(26, 37, 74); seam(36, 46, 64); seam(36, 64, 64)
        case .knight:
            curve(49, 42, 25, 60, 47, 56)
            line(36, 47); line(25, 58); line(15, 50); line(27, 31)
            line(34, 24); line(33, 10); line(46, 18)
            curve(78, 66, 72, 19, 80, 43)
            line(74, 75)
            seam(35, 33, 39)
            lines.move(to: p(51, 27))
            lines.addCurve(to: p(68, 65), control1: p(66, 33), control2: p(69, 48))
            seam(23, 50, 25)
        case .bishop:
            curve(37, 56, 37, 71, 38, 62)
            curve(47, 20, 18, 45, 40, 28)
            curve(53, 20, 36, 7, 64, 7)
            curve(63, 56, 60, 28, 82, 45)
            curve(74, 75, 62, 62, 63, 71)
            lines.move(to: p(48, 44)); lines.addLine(to: p(60, 29))
            seam(39, 56, 61); seam(39, 63, 61)
        case .queen:
            line(33, 57); line(14, 24); line(36, 42)
            line(31, 18); line(45, 37); line(50, 11); line(55, 37)
            line(69, 18); line(64, 42); line(86, 24); line(67, 57); line(74, 75)
            seam(35, 57, 65); seam(34, 65, 66)
        case .king:
            line(32, 57)
            curve(46, 35, 6, 29, 31, 21)
            line(46, 24); line(38, 24); line(38, 15)
            line(46, 15); line(46, 8); line(54, 8); line(54, 15)
            line(62, 15); line(62, 24); line(54, 24); line(54, 35)
            curve(68, 57, 69, 21, 94, 29)
            line(74, 75)
            lines.move(to: p(50, 40)); lines.addLine(to: p(50, 55))
            seam(34, 57, 66); seam(33, 65, 67)
        }
        line(81, 83); line(81, 89); line(19, 89); line(19, 83)
        silhouette.closeSubpath()
        seam(28, 75, 72)
        if kind == .queen {
            for tip in [p(14, 24), p(31, 18), p(50, 11), p(69, 18), p(86, 24)] {
                silhouette.addEllipse(in: CGRect(x: tip.x - 4, y: tip.y - 4, width: 8, height: 8))
            }
        }
        body = silhouette
        carving = lines
    }
}
