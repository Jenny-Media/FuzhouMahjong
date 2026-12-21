import GoCore
import BoardKit
import JunqiCore
import PlayTogetherUI
import SwiftUI

enum BoardWebsite: String, CaseIterable {
    case support, privacy

    func url(for language: GameLanguage) -> URL {
        let suffix: String = switch language {
        case .simplified: ""
        case .traditional: "zh-hant/"
        case .english: "en/"
        case .spanish: "es/"
        }
        return URL(string: "https://board.jenny.media/\(rawValue)/\(suffix)")!
    }
}

extension BoardTitle {
    var difficultyKey: String { rawValue + ".difficulty" }
}

struct DifficultyPicker: View {
    let title: BoardTitle
    @AppStorage private var difficulty: BoardDifficulty

    init(title: BoardTitle) {
        self.title = title
        _difficulty = AppStorage(wrappedValue: .medium, title.difficultyKey)
    }

    var body: some View {
        Picker("陪练难度", selection: $difficulty) {
            Text("入门").tag(BoardDifficulty.easy)
            Text("标准").tag(BoardDifficulty.medium)
            Text("进阶").tag(BoardDifficulty.hard)
        }
        .accessibilityIdentifier(title.rawValue + "-difficulty")
    }
}

struct BoardHome: View {
    @Binding var title: BoardTitle
    @Binding var players: Int
    @Binding var variant: JunqiVariant
    @Binding var goSize: GoSize
    @State private var showRules = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.locale) private var locale
    @AppStorage("board.sounds") private var sounds = true
    let savedSeats: Int?
    let purchase: () -> Void
    let select: (MatchMode) -> Void

    private var practiceHint: LocalizedStringKey {
        guard let savedSeats else { return "独自练习，随时开局" }
        if title == .star { return "继续上次的 \(savedSeats) 人棋局" }
        return "继续上次的棋局"
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 740 && !textSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                              : AnyLayout(VStackLayout(spacing: 20))
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Text("同桌棋院").font(.system(.title2, design: .serif, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        GameLanguageButton()
                        Button(action: purchase) {
                            Text("完整版").font(.subheadline.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.tint.opacity(0.1), in: Capsule())
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("board-access")
                    }
                    layout {
                        shelf
                        VStack(spacing: 14) {
                            gameOptions
                            actions
                            VStack(alignment: .leading, spacing: 6) {
                                Text("落子方式").font(.subheadline)
                                BoardMovePicker()
                            }
                            if title != .junqi {
                                BoardLoupeToggle().font(.subheadline).frame(minHeight: 44)
                            }
                            Toggle("落子音效", isOn: $sounds)
                                .font(.subheadline)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("board-sounds")
                            websiteLinks
                        }
                        .frame(maxWidth: wide ? 400 : .infinity)
                    }
                }
                .frame(maxWidth: wide ? 1040 : 530)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: wide ? proxy.size.height : nil)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.jade.opacity(0.035).ignoresSafeArea())
        .sheet(isPresented: $showRules) {
            NavigationStack {
                ScrollView {
                    Text(title == .gomoku ?
                         "黑棋先行，首手不限位置。横、竖或斜线连成五子或以上即胜，无禁手。棋盘下满仍未分胜负则和棋。再来一局时交换黑白。" : title.rules)
                        .lineSpacing(5).padding(22)
                }
                .navigationTitle(title.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("关闭") { showRules = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onOpenURL { _ in showRules = false }
    }

    private var websiteLinks: some View {
        let language = GameLanguage(rawValue: locale.identifier) ?? .current
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0))
                                                 : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            Link("帮助与支持", destination: BoardWebsite.support.url(for: language))
                .frame(minHeight: 44)
                .accessibilityIdentifier("board-support")
            Link("隐私政策", destination: BoardWebsite.privacy.url(for: language))
                .frame(minHeight: 44)
                .accessibilityIdentifier("board-privacy")
        }
        .font(.footnote)
    }

    private var shelf: some View {
        VStack(spacing: 12) {
            if textSize.isAccessibilitySize {
                ForEach(BoardTitle.allCases, id: \.self) { tile($0, height: 80) }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    tile(.gomoku, height: 80)
                    tile(.go, height: 80)
                    tile(.star, height: 80)
                }
                HStack(alignment: .top, spacing: 12) {
                    tile(.xiangqi, height: 80)
                    tile(.chess, height: 80)
                    tile(.junqi, height: 80)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("选择棋类")
    }

    private func tile(_ game: BoardTitle, height: CGFloat) -> some View {
        let selected = title == game
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Button { title = game } label: {
            VStack(spacing: 0) {
                BoardIllustration(game: game)
                    .frame(height: height)
                    .clipped()
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.title3)
                                .symbolRenderingMode(.palette).foregroundStyle(.white, Color.jade)
                                .background(.white, in: Circle()).padding(7)
                        }
                    }
                Text(game.name)
                    .font(.system(.subheadline, design: .serif, weight: .bold))
                    .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 37)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(shape)
            .overlay { if selected { shape.strokeBorder(.tint, lineWidth: 2.5) } }
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(game.name))
        .accessibilityIdentifier("choose-" + game.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var gameOptions: some View {
        VStack(spacing: 10) {
            HStack {
                Text(title.name).font(.system(.title2, design: .serif, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showRules = true } label: {
                    Label("玩法", systemImage: "book").font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("board-rules")
            }
            if title == .go {
                Picker("棋盘大小", selection: $goSize) {
                    ForEach(GoSize.allCases, id: \.self) { size in
                        Text(verbatim: size.label).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("go-size")
            }
            if title == .star { PlayerCountControl(players: $players) }
            if title == .junqi { JunqiChoice(variant: $variant) }
            DifficultyPicker(title: title).id(title).pickerStyle(.segmented)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button { select(.computer) } label: {
                HStack(spacing: 12) {
                    Image(systemName: savedSeats == nil ? "cpu" : "play.fill").font(.title2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(MatchMode.computer.label).font(.headline)
                        Text(practiceHint).font(.subheadline).opacity(0.88)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote.bold())
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(Color.jade, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mode-computer")
            let row = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
                                                  : AnyLayout(HStackLayout(spacing: 12))
            row {
                if title != .junqi || variant == .flip {
                    action(.local, icon: "person.2", id: "local")
                }
                action(.nearby, icon: "person.2.wave.2", id: "nearby")
            }
        }
    }

    private func action(_ mode: MatchMode, icon: String, id: String) -> some View {
        Button { select(mode) } label: {
            Label(mode.label, systemImage: icon).font(.headline)
                .foregroundStyle(.tint).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode-" + id)
    }
}

/// The shelf is purely decorative. Do not instantiate a second live game or its input targets.
private struct BoardIllustration: View {
    let game: BoardTitle
    private let ink = Color(red: 0.09, green: 0.14, blue: 0.18)
    private let ivory = Color(red: 1, green: 0.94, blue: 0.79)
    private let cinnabar = Color(red: 0.76, green: 0.19, blue: 0.1)

    var body: some View {
        Canvas { g, size in
            let h = size.height
            let mid = CGPoint(x: size.width / 2, y: h / 2)
            let unit = h / (game == .go ? 6.2 : 3.5)
            g.translateBy(x: mid.x, y: mid.y)
            g.rotate(by: .degrees(-11))
            let span = Int(ceil(size.width / unit)) + 2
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
                g.stroke(lines, with: .color(rail ? ivory.opacity(0.46) : ink.opacity(0.45)), lineWidth: rail ? 2 : 1)
                if rail {
                    g.stroke(lines, with: .color(ink.opacity(0.6)), style: StrokeStyle(lineWidth: 4, dash: [1, 5]))
                    for i in [-1, 1] {
                        let x = CGFloat(i) * unit * 0.85
                        let r = CGRect(x: x - 16, y: -23, width: 32, height: 46)
                        g.fill(Path(roundedRect: r.offsetBy(dx: 0, dy: 3), cornerRadius: 5), with: .color(ink))
                        g.fill(Path(roundedRect: r, cornerRadius: 5), with: .color(i == 1 ? cinnabar : ivory))
                        let flag = Image(systemName: i == 1 ? "flag.fill" : "star.fill")
                        g.draw(Text(flag).font(.system(size: 19)).foregroundColor(i == 1 ? ivory : ink), at: CGPoint(x: x, y: 0))
                    }
                } else if game == .go {
                    for (x, y) in [(-3, -1), (-2, -1), (-2, 0), (-1, 0), (0, 0),
                                   (0, -1), (1, -1), (1, -2), (2, -2), (3, -1)] {
                        piece(point(x, y), radius: unit * 0.48, color: ink)
                    }
                    for (x, y) in [(-3, 1), (-2, 1), (-1, 1), (-1, 2), (0, 1),
                                   (1, 1), (1, 0), (2, 0), (2, 1), (3, 0)] {
                        piece(point(x, y), radius: unit * 0.48, color: .white)
                    }
                    let ring = CGRect(origin: .zero, size: .zero).insetBy(dx: -unit * 0.23, dy: -unit * 0.23)
                    g.stroke(Path(ellipseIn: ring), with: .color(ivory), lineWidth: 1.3)
                } else if game == .gomoku {
                    for (x, y) in [(-2, -1), (-1, 0), (0, 1), (1, -1), (2, 0)] {
                        piece(point(x, y), radius: unit * 0.46, color: ink)
                    }
                    for (x, y) in [(-2, 0), (-1, 1), (0, 0), (1, 0), (1, 1)] {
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
                g.rotate(by: .degrees(11))
                g.draw(Text(verbatim: "♞").font(.system(size: h * 0.87)).foregroundColor(ivory), at: .zero)
            case .star:
                let colors: [Color] = [.yellow, .orange, .pink, .purple, .cyan, .mint]
                for i in colors.indices {
                    for row in 0...2 {
                        for col in 0...row {
                            piece(CGPoint(x: CGFloat(col - 1) * 8 + CGFloat(2 - row) * 4, y: -h * 0.415 + CGFloat(row) * 7),
                                  radius: 3.8, color: colors[i])
                        }
                    }
                    g.rotate(by: .degrees(60))
                }
                piece(.zero, radius: 5, color: ivory)
            }
        }
        .background(backdrop.gradient)
        .accessibilityHidden(true)
    }

    private var backdrop: Color {
        switch game {
        case .go: Color(red: 0.86, green: 0.57, blue: 0.30)
        case .gomoku: Color(red: 0.93, green: 0.71, blue: 0.41)
        case .xiangqi: Color(red: 0.83, green: 0.44, blue: 0.25)
        case .star: Color(red: 0.05, green: 0.36, blue: 0.47)
        case .chess: Color(red: 0.17, green: 0.21, blue: 0.35)
        case .junqi: Color(red: 0.2, green: 0.39, blue: 0.27)
        }
    }
}
