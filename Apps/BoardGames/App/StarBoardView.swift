import BoardKit
import StarCore
import SwiftUI

/// The route stays in unrotated board coordinates on this device. Only the
/// confirmation control sends a move to the table.
struct StarBoardView: View {
    let game: StarGame
    let orientation: Int
    let allowsInput: Bool
    @Binding var selection: StarSelection
    var showsCampNumbers = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var preview: [StarPoint] { allowsInput ? selection.path : [] }
    private var last: [StarPoint] { preview.isEmpty ? game.lastMove?.path ?? [] : [] }

    var body: some View {
        GeometryReader { geometry in
            let grid = StarBoard(size: geometry.size, clockwiseSteps: orientation)
            let choices = Set(preview.isEmpty ? [] : game.legalDestinations(after: preview))
            ZStack {
                StarSurface(grid: grid, orientation: orientation, game: game, showsCampNumbers: showsCampNumbers)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                trace(grid)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                ForEach(StarPoint.all, id: \.self) { point in
                    let cell = StarCell(point: point, owner: game.piece(at: point),
                                        active: allowsInput ? game.turn : nil,
                                        choice: choices.contains(point), path: preview, last: last)
                    cell.artwork(step: grid.step)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: preview)
                        .position(grid.center(point))
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    if cell.visible {
                        Button {
                            guard allowsInput, cell.enabled else { return }
                            selection.tap(point, in: game)
                        } label: {
                            Color.clear.frame(width: grid.step, height: grid.step).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!cell.enabled)
                        .accessibilityIdentifier("star-point-\(point.q)-\(point.r)")
                        .accessibilityLabel(cell.label(orientation: orientation))
                        .accessibilityValue(cell.value)
                        .accessibilityHint(cell.hint)
                        .accessibilityAddTraits(cell.selected ? .isSelected : [])
                        .position(grid.center(point))
                    }
                }
            }
            .onChange(of: geometry.size) { selection.cancel() }
        }
        .aspectRatio(13 / (8 * CGFloat(3).squareRoot() + 1), contentMode: .fit)
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: game) { selection.cancel() }
        .onChange(of: allowsInput) { selection.cancel() }
        .onChange(of: orientation) { selection.cancel() }
        .sensoryFeedback(.selection, trigger: preview) { _, new in !new.isEmpty }
    }

    /// The path is drawn under occupied holes so pieces jumped over remain legible.
    @ViewBuilder private func trace(_ grid: StarBoard) -> some View {
        let points = preview.isEmpty ? last : preview
        if let start = points.first, points.count > 1 {
            let route = Path { path in
                path.move(to: grid.center(start))
                for point in points.dropFirst() { path.addLine(to: grid.center(point)) }
            }
            let step = grid.step
            if preview.isEmpty {
                route.stroke(StarInk.previous, style: StrokeStyle(lineWidth: step * 0.07, lineCap: .round,
                                                                 dash: [step * 0.10, step * 0.12]))
            } else {
                route.stroke(.white, style: StrokeStyle(lineWidth: step * 0.22, lineCap: .round, lineJoin: .round))
                route.stroke(StarInk.focus, style: StrokeStyle(lineWidth: step * 0.13, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct StarRouteControls: View {
    let game: StarGame
    let allowsInput: Bool
    @Binding var selection: StarSelection
    let confirm: (StarMove) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var instruction: Text {
        guard !selection.path.isEmpty else { return Text("选择自己的棋子，再轻点落点。") }
        let canContinue = !game.legalDestinations(after: selection.path).isEmpty
        if selection.path.count == 1 {
            return canContinue ? Text("轻点标记的落点。") : Text("这枚棋子暂时不能移动。")
        }
        let count = selection.path.count - 1
        return canContinue ? Text("已选 \(count) 步，可继续连跳或确认。") : Text("已选 \(count) 步，请确认走棋。")
    }

    var body: some View {
        if let seat = game.turn, allowsInput {
            VStack(spacing: 10) {
                HStack(spacing: 7) {
                    StarSeatBadge(seat: seat)
                    Text("目标为 \(game.targetCamp(for: seat) + 1) 号营地")
                        .font(.subheadline.bold())
                }
                .accessibilityElement(children: .combine)
                instruction.font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .accessibilityIdentifier("star-instruction")
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    HStack(spacing: 8) {
                        Button { selection.cancel() } label: {
                            Label("取消路线", systemImage: "xmark").labelStyle(.iconOnly)
                                .frame(minWidth: 24, minHeight: 30)
                        }
                        .disabled(selection.path.isEmpty)
                        .accessibilityIdentifier("star-clear")
                        Button { selection.stepBack() } label: {
                            Label("退回一步", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                                .frame(minWidth: 24, minHeight: 30)
                        }
                        .disabled(selection.path.count < 2)
                        .accessibilityIdentifier("star-step-back")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        guard allowsInput, let move = selection.move, game.isLegal(move) else { return }
                        selection.cancel()
                        confirm(move)
                    } label: {
                        Label("确认走棋", systemImage: "checkmark").frame(minHeight: 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selection.move.map { game.isLegal($0) } != true)
                    .accessibilityIdentifier("star-confirm")
                }
            }
        }
    }
}

private enum StarInk {
    static let focus = Color(red: 0.02, green: 0.32, blue: 0.26)
    static let previous = Color(red: 0.18, green: 0.15, blue: 0.43)
}

private struct StarMark {
    let color: Color
    let icon: String
    let label: LocalizedStringKey

    static func forSeat(_ seat: Int) -> Self {
        switch seat {
        case 0: .init(color: Color(red: 0.73, green: 0.08, blue: 0.15), icon: "diamond.fill", label: "红色菱形")
        case 1: .init(color: Color(red: 0.04, green: 0.30, blue: 0.76), icon: "star.fill", label: "蓝色星形")
        case 2: .init(color: Color(red: 0.02, green: 0.43, blue: 0.26), icon: "triangle.fill", label: "绿色三角形")
        case 3: .init(color: Color(red: 0.68, green: 0.29, blue: 0.02), icon: "heart.fill", label: "橙色心形")
        case 4: .init(color: Color(red: 0.50, green: 0.18, blue: 0.70), icon: "moon.fill", label: "紫色月牙")
        default: .init(color: Color(red: 0.00, green: 0.39, blue: 0.50), icon: "square.fill", label: "青色方形")
        }
    }

    func marble(_ diameter: CGFloat) -> some View {
        let surface = RadialGradient(colors: [.white.opacity(0.66), .clear, .black.opacity(0.36)],
                                     center: UnitPoint(x: 0.30, y: 0.19),
                                     startRadius: 0, endRadius: diameter * 0.84)
        return Circle().fill(color)
            .overlay { Circle().fill(surface) }
            .overlay { Circle().strokeBorder(.black.opacity(0.24), lineWidth: diameter * 0.03) }
            .overlay {
                Image(systemName: icon).resizable().scaledToFit()
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.28), radius: 1)
                    .frame(width: diameter * 0.53, height: diameter * 0.53)
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.36), radius: diameter * 0.07, x: diameter * 0.02, y: diameter * 0.08)
    }
}

struct StarSeatBadge: View {
    let seat: Int
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 22

    var body: some View {
        let mark = StarMark.forSeat(seat)
        mark.marble(size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(mark.label))
    }
}

private struct StarCell {
    let point: StarPoint
    let owner: Int?
    let active: Int?
    let choice: Bool
    let path: [StarPoint]
    let last: [StarPoint]

    private var first: Bool { path.first == point }
    private var landing: Int? { path.firstIndex(of: point) }
    private var preview: Bool { path.count > 1 && path.last == point }
    var selected: Bool { first || preview }
    var visible: Bool { owner != nil || choice || landing != nil || last.first == point }
    var enabled: Bool {
        active != nil && (owner == active || choice || (landing != nil && !preview))
    }

    private static let leftEdge = Dictionary(grouping: StarPoint.all, by: \.r).mapValues { $0[0].q }

    func label(orientation: Int) -> Text {
        let local = point.rotated(by: orientation)
        let column = local.q - (Self.leftEdge[local.r] ?? 0) + 1
        let position = Text("第 \(local.r + 9) 行，第 \(column) 列")
        if let camp = StarGame.camp(at: point) { return Text("\(position)，\(camp + 1) 号营地") }
        return position
    }

    var hint: Text {
        guard enabled else { return Text(verbatim: "") }
        if first { return Text("轻点两下取消选择") }
        if landing != nil { return Text("轻点两下退回此处") }
        return choice ? Text("轻点两下添加落点") : Text("轻点两下选择棋子")
    }

    var value: Text {
        if choice { return Text("可选落点") }
        if last.first == point { return Text("上一手起点") }
        if let landing, landing > 0 { return Text("路线第 \(landing) 步") }
        guard let owner else { return Text("空位") }
        let name = Text(StarMark.forSeat(owner).label)
        return point == last.last ? Text("\(name)，最后一手") : name
    }

    func artwork(step: CGFloat) -> some View {
        ZStack {
            if choice {
                Circle().fill(StarInk.focus)
                    .overlay { Circle().stroke(.white, lineWidth: step * 0.07) }
                    .frame(width: step * 0.46, height: step * 0.46)
            } else if let seat = preview ? active : owner {
                StarMark.forSeat(seat).marble(step * 0.77)
                    .opacity(first && path.count > 1 ? 0.45 : 1)
            } else if let landing {
                Circle().fill(StarInk.focus)
                    .overlay {
                        Text(verbatim: String(landing)).font(.system(size: step * 0.37, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: step * 0.60, height: step * 0.60)
            }
            if selected {
                Circle().strokeBorder(.white, lineWidth: step * 0.10)
                Circle().strokeBorder(StarInk.focus, lineWidth: step * 0.065)
            }
            if last.first == point || last.last == point {
                Circle().strokeBorder(StarInk.previous, lineWidth: step * 0.063)
            }
        }
        .frame(width: step, height: step)
    }
}

/// The six numbered camps stay fixed to the board. Their markers and piece
/// symbols stay upright. A tinted camp carries the color of its incoming marbles.
private struct StarSurface: View {
    let grid: StarBoard
    let orientation: Int
    let game: StarGame
    let showsCampNumbers: Bool

    var body: some View {
        let step = grid.step
        let edge = RoundedRectangle(cornerRadius: step * 0.61, style: .continuous)
        let honey = Color(red: 1, green: 0.88, blue: 0.67)
        let birch = Color(red: 0.90, green: 0.69, blue: 0.43)
        let ink = Color(red: 0.31, green: 0.18, blue: 0.08)
        let goals = (0 ..< 6).map { camp in
            (0 ..< game.seatCount).first { game.targetCamp(for: $0) == camp }
        }
        return edge.fill(LinearGradient(colors: [honey, birch], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Canvas { context, size in
                    guard step > 0 else { return }
                    for i in 0 ..< 80 {
                        let y = size.height * (CGFloat(i) + 0.5) / 80
                        let bow = cos(CGFloat(i) * 0.32) * step * 0.32
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addCurve(to: CGPoint(x: size.width, y: y + bow * 0.3),
                                      control1: CGPoint(x: size.width * 0.40, y: y + bow),
                                      control2: CGPoint(x: size.width * 0.68, y: y - bow))
                        let tint = i.isMultiple(of: 3) ? ink.opacity(0.055) : .white.opacity(0.13)
                        context.stroke(line, with: .color(tint), lineWidth: step * 0.044)
                    }

                    for camp in 0 ..< 6 {
                        let color = goals[camp].map { StarMark.forSeat($0).color } ?? ink
                        let triangle = campOutline(camp)
                        let wash = color.opacity(goals[camp] == nil ? 0.08 : 0.23)
                        context.stroke(triangle, with: .color(wash),
                                       style: StrokeStyle(lineWidth: step * 0.91, lineJoin: .round))
                        context.fill(triangle, with: .color(wash))
                        guard showsCampNumbers else { continue }
                        let center = marker(camp, size: size)
                        let radius = step * 0.47
                        let seal = Path(ellipseIn: CGRect(origin: center, size: .zero)
                            .insetBy(dx: -radius, dy: -radius))
                        context.fill(seal, with: .color(color.opacity(goals[camp] == nil ? 0.64 : 1)))
                        context.stroke(seal, with: .color(honey), lineWidth: step * 0.042)
                        let label = Text(verbatim: String(camp + 1))
                            .font(.system(size: step * 0.57, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        context.draw(label, at: center)
                    }

                    context.stroke(connections, with: .color(ink.opacity(0.43)), lineWidth: step * 0.037)
                    for point in StarPoint.all {
                        let center = grid.center(point)
                        let rect = CGRect(origin: center, size: .zero).insetBy(dx: -step * 0.24, dy: -step * 0.24)
                        let socket = Path(ellipseIn: rect)
                        context.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: step * 0.054)),
                                     with: .color(.white.opacity(0.68)))
                        let shadow = Gradient(colors: [ink.opacity(0.86), ink.opacity(0.38)])
                        context.fill(socket, with: .linearGradient(shadow,
                            startPoint: CGPoint(x: rect.midX, y: rect.minY),
                            endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
                    }
                }
                .clipShape(edge)
            }
            .overlay {
                edge.strokeBorder(LinearGradient(colors: [.white.opacity(0.74), .brown.opacity(0.56)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: step * 0.10)
            }
            .shadow(color: .brown.opacity(0.20), radius: step * 0.26, y: step * 0.16)
    }

    private var connections: Path {
        Path { path in
            for point in StarPoint.all {
                for (dq, dr) in [(1, 0), (0, 1), (-1, 1)] {
                    if let end = StarPoint(q: point.q + dq, r: point.r + dr) {
                        path.move(to: grid.center(point))
                        path.addLine(to: grid.center(end))
                    }
                }
            }
        }
    }

    private func campOutline(_ camp: Int) -> Path {
        Path { path in
            for (q, r) in [(-4, 8), (-4, 5), (-1, 5)] {
                guard let corner = StarPoint(q: q, r: r) else { continue }
                let point = grid.center(corner.rotated(by: camp))
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }

    /// Place each seal in the open wood just beside its camp's second row.
    private func marker(_ camp: Int, size: CGSize) -> CGPoint {
        let angle = CGFloat(camp + orientation % 6) * .pi / 3
        let x = 2.2 * cos(angle) - 5.35 * sin(angle)
        let y = 2.2 * sin(angle) + 5.35 * cos(angle)
        return CGPoint(x: size.width / 2 + x * grid.step, y: size.height / 2 + y * grid.step)
    }
}
