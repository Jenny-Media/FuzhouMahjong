import ChessCore
import SwiftUI

struct HomeBrand: View {
    var body: some View {
        Canvas { context, _ in
            var grid = Path()
            for i: CGFloat in [10, 20] {
                grid.move(to: CGPoint(x: i, y: 3))
                grid.addLine(to: CGPoint(x: i, y: 27))
                grid.move(to: CGPoint(x: 3, y: i))
                grid.addLine(to: CGPoint(x: 27, y: i))
            }
            context.stroke(grid, with: .color(.mint.opacity(0.7)), lineWidth: 0.8)
            let stone = CGRect(x: 4.7, y: 4.7, width: 10.6, height: 10.6)
            let dark = Path(ellipseIn: stone.offsetBy(dx: 10, dy: 10))
            let ivory = Color(red: 1, green: 0.95, blue: 0.84)
            context.fill(Path(ellipseIn: stone), with: .color(ivory))
            context.fill(dark, with: .color(Color(red: 0.08, green: 0.18, blue: 0.16)))
            context.stroke(dark, with: .color(ivory.opacity(0.85)), lineWidth: 1.1)
        }
        .frame(width: 30, height: 30)
        .background(Color.jade, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }
}

/// The shelf is purely decorative. Do not instantiate a second live game or its input targets.
struct BoardIllustration: View {
    let game: BoardTitle
    var hero = false
    private let ink = Color(red: 0.09, green: 0.14, blue: 0.18)
    private let ivory = Color(red: 1, green: 0.94, blue: 0.79)
    private let cinnabar = Color(red: 0.76, green: 0.19, blue: 0.1)

    var body: some View {
        Canvas { g, size in
            guard size.width > 0, size.height > 0 else { return }
            let h = min(size.height, size.width * 0.79)
            let mid = CGPoint(x: size.width / 2, y: h / 2)
            let scale = h / 84
            let unit = scale * (game == .go ? (hero ? 20 : 14) : (game == .xiangqi ? 27 : 23))
            g.translateBy(x: mid.x, y: mid.y)
            g.rotate(by: .degrees(-11))
            let span = Int(ceil(max(size.width, size.height) / unit)) + 2
            func point(_ x: Int, _ y: Int) -> CGPoint {
                CGPoint(x: CGFloat(x) * unit, y: CGFloat(y) * unit)
            }
            func piece(_ p: CGPoint, radius: CGFloat, color: Color, symbol: String? = nil, print: Color = .black) {
                let box = CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)
                g.fill(Path(ellipseIn: box.offsetBy(dx: 0, dy: 2)), with: .color(.black.opacity(0.32)))
                let disc = Path(ellipseIn: box)
                g.fill(disc, with: .color(color))
                g.fill(disc, with: .radialGradient(Gradient(colors: [.white.opacity(0.44), .clear, .black.opacity(0.19)]),
                       center: CGPoint(x: p.x - radius * 0.35, y: p.y - radius * 0.38), startRadius: 0, endRadius: radius * 1.48))
                if let symbol {
                    g.stroke(Path(ellipseIn: box.insetBy(dx: 3, dy: 3)), with: .color(print), lineWidth: 1.1)
                    g.draw(Text(verbatim: symbol).font(.system(size: radius * 1.15, design: .serif).bold())
                        .foregroundColor(print), at: p)
                }
            }
            switch game {
            case .gomoku, .go, .xiangqi, .junqi:
                let rail = game == .junqi
                var lines = Path()
                for index in -span...span {
                    lines.move(to: point(index, -span))
                    lines.addLine(to: point(index, span))
                    lines.move(to: point(-span, index))
                    lines.addLine(to: point(span, index))
                }
                let lattice = rail || (hero && game == .go) ? ivory.opacity(0.47) : ink.opacity(0.45)
                g.stroke(lines, with: .color(lattice), lineWidth: rail ? 2 : 1)
                if rail {
                    g.stroke(lines, with: .color(ink.opacity(0.6)), style: StrokeStyle(lineWidth: 4, dash: [1, 5]))
                    g.scaleBy(x: scale, y: scale)
                    for i in [-1, 1] {
                        let x = CGFloat(i) * 22
                        let r = CGRect(x: x - 16, y: -23, width: 32, height: 46)
                        g.fill(Path(roundedRect: r.offsetBy(dx: 0, dy: 3), cornerRadius: 5), with: .color(ink))
                        g.fill(Path(roundedRect: r, cornerRadius: 5), with: .color(i == 1 ? cinnabar : ivory))
                        let flag = Image(systemName: i == 1 ? "flag.fill" : "star.fill")
                        g.draw(Text(flag).font(.system(size: 19)).foregroundColor(i == 1 ? ivory : ink), at: CGPoint(x: x, y: 0))
                    }
                } else if game == .go {
                    for (x, y) in [(-4, -1), (-3, -1), (-2, -1), (-2, 0), (-1, 0), (0, 0),
                                   (0, -1), (1, -1), (1, -2), (2, -2), (3, -1), (3, 0), (4, 1)] {
                        piece(point(x, y), radius: unit * 0.48, color: ink)
                    }
                    for (x, y) in [(-4, 1), (-3, 1), (-2, 1), (-1, 1), (-1, 2), (0, 1),
                                   (1, 1), (1, 0), (2, 0), (2, 1), (2, 2), (3, 1), (4, 0)] {
                        piece(point(x, y), radius: unit * 0.48, color: .white)
                    }
                    let ring = CGRect(origin: .zero, size: .zero).insetBy(dx: -unit * 0.23, dy: -unit * 0.23)
                    g.stroke(Path(ellipseIn: ring), with: .color(ivory), lineWidth: 1.3)
                } else if game == .gomoku {
                    for (x, y) in [(-3, -1), (-2, -1), (-1, 0), (0, 1), (1, 2), (1, -1), (2, 0)] {
                        piece(point(x, y), radius: unit * 0.46, color: ink)
                    }
                    for (x, y) in [(-2, 0), (-1, 1), (0, 0), (1, 0), (1, 1), (2, -1), (3, -1)] {
                        piece(point(x, y), radius: unit * 0.46, color: .white)
                    }
                } else {
                    piece(point(-1, 0), radius: unit * 0.94, color: ivory, symbol: "帥", print: cinnabar)
                    piece(point(1, 0), radius: unit * 0.94, color: ivory, symbol: "馬", print: ink)
                }
            case .chess:
                for y in -span...span {
                    for x in -span...span where (x + y).isMultiple(of: 2) {
                        g.fill(Path(CGRect(origin: point(x, y), size: CGSize(width: unit, height: unit))),
                               with: .color(ivory.opacity(0.32)))
                    }
                }

            case .star:
                g.rotate(by: .degrees(41))
                var lattice = Path()
                for index in -span...span {
                    lattice.move(to: point(index, -span))
                    lattice.addLine(to: point(index, span))
                    lattice.move(to: point(-span, index))
                    lattice.addLine(to: point(span, index))
                }
                g.stroke(lattice, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
                g.rotate(by: .degrees(-30))
                g.scaleBy(x: scale, y: scale)
                let colors: [Color] = [.yellow, .orange, .pink, .purple, .cyan, .mint]
                for i in colors.indices {
                    for row in 0...2 {
                        for col in 0...row {
                            piece(CGPoint(x: (CGFloat(col) - CGFloat(row) / 2) * 9.5, y: -35 + CGFloat(row) * 8.1),
                                  radius: 4.6, color: colors[i])
                        }
                    }
                    g.rotate(by: .degrees(60))
                }
                piece(.zero, radius: 6, color: ivory)
            }
        }
        .background(LinearGradient(colors: [backdrop, backdrop.opacity(0.68)], startPoint: .topLeading,
                                   endPoint: .bottomTrailing).background(Color.black))
        .overlay {
            if game == .chess {
                ChessToken(piece: ChessPiece(side: .white, kind: .knight))
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private var backdrop: Color {
        if hero && game == .go { return Color.jade }
        return switch game {
        case .go: Color(red: 0.97, green: 0.79, blue: 0.55)
        case .gomoku: Color(red: 0.98, green: 0.85, blue: 0.62)
        case .xiangqi: Color(red: 0.95, green: 0.58, blue: 0.42)
        case .star: Color(red: 0.15, green: 0.47, blue: 0.58)
        case .chess: Color(red: 0.32, green: 0.38, blue: 0.51)
        case .junqi: Color(red: 0.4, green: 0.63, blue: 0.52)
        }
    }
}
