import FuzhouCore
import SwiftUI
import UIKit

enum TileMaterialStyle: String, CaseIterable {
    case automatic, classic, porcelain, ivoryRedwood, redwood, paleJade, creamBakelite
    case frostedGlass, bambooPorcelain, blackLacquer

    init(storedValue: String) {
        // The old Modern option bundled different markings with a cool porcelain face.
        self = storedValue == "modern" ? .porcelain : Self(rawValue: storedValue) ?? .automatic
    }

    var title: LocalizedStringKey {
        switch self {
        case .automatic: "自动"
        case .classic: "暖白"
        case .porcelain: "白釉瓷"
        case .ivoryRedwood: "牙白 · 紫檀拼"
        case .redwood: "紫檀"
        case .paleJade: "青白玉"
        case .creamBakelite: "奶油电木"
        case .frostedGlass: "冰蓝琉璃"
        case .bambooPorcelain: "竹背瓷面"
        case .blackLacquer: "缎面黑漆"
        }
    }

    func resolved(for scheme: ColorScheme) -> Self {
        self == .automatic ? (scheme == .dark ? .classic : .porcelain) : self
    }

    var material: TableTileMaterial {
        switch self {
        case .automatic, .classic: .classic
        case .porcelain, .frostedGlass: .porcelain
        case .ivoryRedwood, .redwood, .bambooPorcelain: .ivoryRedwood
        case .paleJade: .paleJade
        case .creamBakelite, .blackLacquer: .creamBakelite
        }
    }

    var frontArtwork: String {
        switch self {
        case .ivoryRedwood: "IvoryRedwoodFront"
        case .redwood: "RedwoodTileFront"
        case .paleJade: "PaleJadeFront"
        case .creamBakelite: "CreamBakeliteFront"
        case .frostedGlass: "FrostedGlassFront"
        case .blackLacquer: "BlackLacquerFront"
        case .automatic, .classic, .porcelain, .bambooPorcelain: "PorcelainTile"
        }
    }

    var backArtwork: String {
        switch self {
        case .automatic, .classic: "JadeTileBack"
        case .porcelain: "PorcelainTileBack"
        case .ivoryRedwood, .redwood: "IvoryRedwoodBack"
        case .paleJade: "PaleJadeBack"
        case .creamBakelite: "CreamBakeliteBack"
        case .frostedGlass: "FrostedGlassBack"
        case .bambooPorcelain: "BambooPorcelainBack"
        case .blackLacquer: "BlackLacquerBack"
        }
    }

    fileprivate var usesLightInk: Bool { self == .redwood || self == .blackLacquer }
}

enum TileFaceStyle: String, CaseIterable {
    case photoMatched, minimal, traditional, numbersAndSymbols

    static let storageKey = "table.tileFaceStyle"

    var title: LocalizedStringKey {
        switch self {
        case .photoMatched: "实物经典"
        case .minimal: "极简"
        case .traditional: "传统雕花"
        case .numbersAndSymbols: "数字与图案"
        }
    }

    fileprivate func markingsArtwork(lightInk: Bool) -> String {
        switch self {
        case .photoMatched: "PhotoMatchedMarkings"
        case .minimal: "MinimalMarkings"
        case .traditional: "TraditionalMarkings"
        case .numbersAndSymbols: lightInk ? "NumbersSymbolsLightInkMarkings" : "NumbersSymbolsMarkings"
        }
    }
}

enum TileLabels: String, CaseIterable {
    case automatic, on, off

    static let storageKey = "table.tileLabels"

    var title: LocalizedStringKey {
        switch self {
        case .automatic: "自动"
        case .on: "显示标注"
        case .off: "隐藏标注"
        }
    }

    func isVisible(for language: GameLanguage) -> Bool {
        switch self {
        case .automatic: language == .english || language == .spanish
        case .on: true
        case .off: false
        }
    }
}

extension EnvironmentValues {
    @Entry var tileMaterial: TileMaterialStyle = .classic
    @Entry var tileFaceStyle: TileFaceStyle = .photoMatched
    @Entry var showsTileLabels = false
}

struct TileFace: View {
    nonisolated static let artworkAspectRatio: CGFloat = 192.0 / 268.0
    nonisolated static let minimumLabelWidth: CGFloat = 12

    @Environment(\.tileMaterial) private var tileMaterial
    @Environment(\.tileFaceStyle) private var faceStyle
    @Environment(\.showsTileLabels) private var showsTileLabels
    @Environment(\.locale) private var locale
    var kind: TileKind
    var gold = false
    var selected = false
    var showsGoldBadge = true
    var isRedFive = false
    var representedFace: TileKind? = nil

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height * Self.artworkAspectRatio)
            let height = width / Self.artworkAspectRatio
            Group {
                if faceStyle == .numbersAndSymbols {
                    numbersAndSymbolsFace(width: width, height: height)
                } else {
                    classicFace(width: width, height: height)
                }
            }
            .overlay(alignment: .trailing) {
                if isRedFive {
                    Capsule()
                        .fill(TeaTheme.loss)
                        .frame(width: max(2, width * 0.10), height: max(7, height * 0.39))
                        .padding(.trailing, width * 0.08)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let face = representedFace {
                    let label = face.faceLabel(in: locale) ?? variantText("tile.representedDragon.\(face.rank)")
                    Text(verbatim: label)
                        .font(.system(size: max(6, width * 0.25), weight: .bold, design: .rounded))
                        .foregroundStyle(TeaTheme.color(0x143D4E))
                        .padding(.horizontal, 2)
                        .background(TeaTheme.porcelain, in: RoundedRectangle(cornerRadius: 2))
                        .padding(width * 0.06)
                        .accessibilityHidden(true)
                }
            }
            .shadow(color: .black.opacity(0.24), radius: selected ? 3 : 1, y: selected ? 3 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel(spokenLabel)
    }

    private var spokenLabel: String {
        let name = kind.accessibilityName(isGold: gold, isRedFive: isRedFive)
        if let face = representedFace { return localizedString("\(name)，当作\(face.spokenName)") }
        return name
    }

    private func numbersAndSymbolsFace(width: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.13)
        let lightInk = tileMaterial.usesLightInk
        let selectionWidth = min(2.5, max(1, width * 0.038))
        return artwork(width: width)
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay {
                if gold {
                    Image(decorative: lightInk ? "NumbersSymbolsLightInkGold" : "NumbersSymbolsGold")
                        .resizable()
                        .allowsHitTesting(false)
                }
            }
            .background {
                if selected {
                    // Put selection outside the face so the gold rim remains visible.
                    shape.inset(by: -selectionWidth / 2)
                        .stroke(TeaTheme.color(lightInk ? 0x85E4DE : 0x086266), lineWidth: selectionWidth)
                }
            }
    }

    private func classicFace(width: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.13)
        let label = showsTileLabels && width >= Self.minimumLabelWidth ? kind.faceLabel(in: locale) : nil
        let showsDiamond = showsTileLabels && gold && showsGoldBadge && width >= 20
        let labelSize = min(12, max(7, width * 0.29))
        let labelHeight = width < 20 ? 7 : ceil(labelSize * 1.12)
        let labelMargin = min(3, max(0.75, width * 0.055))
        // Keep the nested gold and selection outlines within the unprinted margin.
        let selectionWidth = min(tileMaterial == .classic ? 2 : 2.5, width * (gold ? 0.045 : 0.075))
        let goldWidth = min(2, width * (selected ? 0.03 : 0.06))
        let goldEdge = tileMaterial.usesLightInk ? TeaTheme.modernTileGoldBadge : TeaTheme.modernTileGoldEdge
        let selectionEdge = switch tileMaterial {
        case .classic: TeaTheme.color(0xF0D29A)
        case .redwood: TeaTheme.color(0x94D5F2)
        case .blackLacquer: TeaTheme.color(0x86CCD1)
        default: TeaTheme.modernTileSelection
        }
        return ZStack {
            artwork(width: width)
            if gold && tileMaterial == .classic {
                shape.fill(TeaTheme.goldShade.opacity(0.46)).blendMode(.multiply)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay {
            if gold {
                let inset = selected ? selectionWidth : 0
                let goldShape = shape.inset(by: inset)
                let cornerSize = min(8, width * 0.19)
                goldShape.strokeBorder(goldEdge, lineWidth: goldWidth)
                    .overlay(alignment: .topTrailing) {
                        GoldTileCorner()
                            .fill(goldEdge)
                            .frame(width: cornerSize, height: cornerSize)
                            .padding(inset)
                            .flipsForRightToLeftLayoutDirection(true)
                    }
                    .clipShape(goldShape)
            }
            if selected {
                shape.strokeBorder(selectionEdge, lineWidth: selectionWidth)
            }
        }
        .overlay(alignment: .topLeading) {
            if label != nil || showsDiamond {
                labelRow(label, showsDiamond: showsDiamond, width: width, fontSize: labelSize,
                         height: labelHeight)
                    .padding(labelMargin)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !showsTileLabels && gold && showsGoldBadge && width >= 26 {
                goldBadge(width: width)
            }
        }
    }

    private func labelRow(_ label: String?, showsDiamond: Bool, width: CGFloat, fontSize: CGFloat,
                          height: CGFloat) -> some View {
        let lightInk = tileMaterial.usesLightInk
        let badgePadding: CGFloat = width < 36 ? 1 : 2
        return HStack(spacing: 0) {
            if let label {
                Text(verbatim: label)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded).monospacedDigit())
                    .fixedSize()
                    .foregroundStyle(lightInk ? TeaTheme.porcelain : TeaTheme.color(0x25323C))
                    .padding(.horizontal, badgePadding)
                    .frame(height: height)
                    .background(lightInk ? TeaTheme.color(0x242B29) : TeaTheme.porcelain,
                                in: RoundedRectangle(cornerRadius: 2))
            }
            if showsDiamond {
                Spacer(minLength: 1)
                Image(systemName: "diamond.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(10, width * 0.24), height: height)
                    .foregroundStyle(TeaTheme.color(0x292115))
                    .padding(.horizontal, badgePadding)
                    .background(TeaTheme.modernTileGoldBadge, in: RoundedRectangle(cornerRadius: 2))
            }
        }
    }

    private func goldBadge(width: CGFloat) -> some View {
        let classic = tileMaterial == .classic
        return Text(verbatim: "金")
            .font(.system(size: min(11, width * 0.27), weight: .bold))
            .foregroundStyle(classic ? TeaTheme.porcelain : TeaTheme.color(0x292115))
            .padding(.horizontal, classic ? 2 : 3)
            .padding(.vertical, classic ? 2 : 1)
            .background(classic ? TeaTheme.wood : TeaTheme.modernTileGoldBadge,
                        in: RoundedRectangle(cornerRadius: 3))
            .offset(x: classic ? 1 : 0, y: classic ? -2 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func artwork(width: CGFloat) -> some View {
        let compact = width <= (faceStyle == .numbersAndSymbols ? 30 : 18)
        let lightInk = tileMaterial.usesLightInk
        return Image(decorative: tileMaterial.frontArtwork)
            .resizable()
            .saturation(tileMaterial == .porcelain ? 0.28 : 1)
            .brightness(tileMaterial == .porcelain ? 0.05 : 0)
            .overlay {
                if kind.suit == .animal {
                    animalMarking(width: width, lightInk: lightInk)
                        .accessibilityHidden(true)
                } else if kind.suit == .fei {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: width * 0.55, weight: .semibold))
                        .foregroundStyle(TeaTheme.color(lightInk ? 0xB7E2F4 : 0x175670))
                        .accessibilityHidden(true)
                } else if kind.suit == .face {
                    VStack(spacing: width * 0.04) {
                        Image(systemName: "face.smiling")
                            .font(.system(size: width * 0.50, weight: .semibold))
                        Text(verbatim: String(kind.rank))
                            .font(.system(size: width * 0.20, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(TeaTheme.color(lightInk ? 0xF3C69D : 0x893B24))
                    .accessibilityHidden(true)
                } else if kind.suit == .americanJoker {
                    VStack(spacing: width * 0.02) {
                        Image(systemName: "sparkles")
                            .font(.system(size: width * 0.48, weight: .semibold))
                        if faceStyle != .numbersAndSymbols {
                            Text("JOKER").font(.system(size: width * 0.19, weight: .heavy, design: .serif))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(TeaTheme.color(lightInk ? 0xDCC9FF : 0x4B327C))
                    .accessibilityHidden(true)
                } else if kind.isVietnameseMarking {
                    vietnameseMarking(width: width, lightInk: lightInk)
                        .accessibilityHidden(true)
                } else if let markings = TileMarkings.image(for: kind, style: faceStyle, compact: compact, lightInk: lightInk) {
                    Image(uiImage: markings)
                        .resizable()
                        .aspectRatio(Self.artworkAspectRatio, contentMode: .fit)
                        .brightness(lightInk && faceStyle != .numbersAndSymbols ? 0.52 : 0)
                        .accessibilityHidden(true)
                }
            }
    }

    private func vietnameseMarking(width: CGFloat, lightInk: Bool) -> some View {
        let khung = kind.suit == .khung
        let blue = khung && kind.rank <= 4
        let ink = TeaTheme.color(blue ? (lightInk ? 0xA7E2FF : 0x135B86) : (lightInk ? 0xFFB7AB : 0x92392E))
        let glyph = khung ? ["總", "筒", "索", "萬", "花", "喜", "元", "合"][kind.rank - 1]
            : kind.suit == .emperorFlower ? "皇" : "后"
        let symbol = khung ? ["sparkles", "circle.grid.2x2.fill", "leaf.fill", "character", "flower",
                              "wind", "flame.fill", "number"][kind.rank - 1]
            : kind.suit == .emperorFlower ? "crown.fill" : "crown"
        return VStack(spacing: width * 0.035) {
            if faceStyle == .numbersAndSymbols {
                Image(systemName: symbol)
                    .font(.system(size: width * (khung ? 0.57 : 0.42), weight: .semibold))
            } else {
                Text(verbatim: glyph)
                    .font(.system(size: width * (khung ? 0.59 : 0.45), weight: .bold, design: .serif))
            }
            if !khung {
                Text(verbatim: String(kind.rank))
                    .font(.system(size: width * 0.25, weight: .bold, design: .rounded))
            }
        }
        .foregroundStyle(ink)
        .frame(width: width * 0.79, height: width * 1.03)
        .overlay {
            if khung {
                RoundedRectangle(cornerRadius: width * 0.08)
                    .strokeBorder(ink.opacity(0.6), lineWidth: max(0.55, width * 0.033))
            }
        }
    }

    @ViewBuilder
    private func animalMarking(width: CGFloat, lightInk: Bool) -> some View {
        if kind.rank == 4 {
            Canvas { context, size in
                let ink = lightInk ? Color.orange : Color(red: 0.58, green: 0.20, blue: 0.12)
                let step = size.height / 8
                let center = size.width / 2
                var legs = Path()
                for row in 1...6 {
                    let y = CGFloat(row) * step
                    legs.move(to: CGPoint(x: size.width * 0.08, y: y + step * 0.6))
                    legs.addLine(to: CGPoint(x: center, y: y))
                    legs.addLine(to: CGPoint(x: size.width * 0.92, y: y + step * 0.6))
                }
                context.stroke(legs, with: .color(ink), style: .init(lineWidth: max(0.5, width * 0.032), lineCap: .round))
                let body = CGRect(x: center - step / 2, y: step / 3, width: step, height: 7 * step)
                context.fill(Path(roundedRect: body, cornerRadius: step / 2), with: .color(ink))
            }
            .frame(width: width * 0.51, height: width * 0.67)
        } else {
            let mark = switch kind.rank {
            case 1: "🐈"
            case 2: "🐁"
            default: "🐓"
            }
            Text(verbatim: mark).font(.system(size: width * 0.58))
        }
    }
}

private struct GoldTileCorner: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

@MainActor
enum TileMarkings {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for kind: TileKind, style: TileFaceStyle, compact: Bool = false,
                      lightInk: Bool = false) -> UIImage? {
        guard kind.suit != .animal, kind.suit != .face, kind.suit != .fei, kind.suit != .americanJoker, !kind.isVietnameseMarking else { return nil }
        let atlas: (artwork: String, index: Int, columns: Int, rows: Int)
        if style == .numbersAndSymbols && compact && kind.suit == .wind {
            let name = lightInk ? "NumbersSymbolsLightInkCompactWinds" : "NumbersSymbolsCompactWinds"
            atlas = (name, kind.rank - 1, 4, 1)
        } else if style == .traditional && compact && (kind.suit == .circles || (kind.suit == .dragon && kind.rank == 3)) {
            atlas = ("TraditionalCompactMarkings", kind.suit == .circles ? kind.rank - 1 : 9, 5, 2)
        } else {
            atlas = (style.markingsArtwork(lightInk: lightInk), kind.markingsIndex, 7, 6)
        }
        let key = "\(atlas.artwork)-\(atlas.index)" as NSString
        if let markings = cache.object(forKey: key) { return markings }
        guard let source = UIImage(named: atlas.artwork)?.cgImage else { return nil }
        let width = source.width / atlas.columns
        let height = source.height / atlas.rows
        guard let output = source.cropping(to: CGRect(x: atlas.index % atlas.columns * width,
                                                      y: atlas.index / atlas.columns * height,
                                                      width: width, height: height)) else { return nil }
        let markings = UIImage(cgImage: output)
        cache.setObject(markings, forKey: key)
        return markings
    }
}

struct TileBack: View {
    @Environment(\.tileMaterial) private var tileMaterial

    var body: some View {
        Image(decorative: tileMaterial.backArtwork)
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
            .accessibilityHidden(true)
    }
}

extension TileKind {
    var isVietnameseMarking: Bool { suit == .emperorFlower || suit == .empressFlower || suit == .khung }

    @MainActor func faceLabel(in locale: Locale) -> String? {
        switch suit {
        case .characters, .circles, .bamboo: String(rank)
        case .wind: Seat(rawValue: rank - 1).map { localizedString($0.windAbbreviationResource, locale: locale) }
        case .dragon, .flower, .season, .animal, .face, .fei, .emperorFlower, .empressFlower, .khung, .americanJoker: nil
        }
    }

    fileprivate var markingsIndex: Int {
        let first = switch suit {
        case .characters: 0
        case .circles: 9
        case .bamboo: 18
        case .wind: 27
        case .dragon: 31
        case .flower: 34
        case .season: 38
        case .animal, .face, .fei, .emperorFlower, .empressFlower, .khung, .americanJoker: 42
        }
        return first + rank - 1
    }

    @MainActor private var spokenRank: String {
        switch rank {
        case 1: localizedString("一")
        case 2: localizedString("二")
        case 3: localizedString("三")
        case 4: localizedString("四")
        case 5: localizedString("五")
        case 6: localizedString("六")
        case 7: localizedString("七")
        case 8: localizedString("八")
        default: localizedString("九")
        }
    }

    @MainActor var spokenName: String {
        switch (suit, rank) {
        case (.characters, _): localizedString("\(spokenRank)万")
        case (.circles, _): localizedString("\(spokenRank)筒")
        case (.bamboo, _): localizedString("\(spokenRank)条")
        case (.wind, 1): localizedString(.init("tile.east", defaultValue: "東"))
        case (.wind, 2): localizedString(.init("tile.south", defaultValue: "南"))
        case (.wind, 3): localizedString(.init("tile.west", defaultValue: "西"))
        case (.wind, _): localizedString(.init("tile.north", defaultValue: "北"))
        case (.dragon, 1): localizedString("中")
        case (.dragon, 2): localizedString("發")
        case (.dragon, _): localizedString("白板")
        case (.flower, 1): localizedString("梅")
        case (.flower, 2): localizedString("蘭")
        case (.flower, 3): localizedString("菊")
        case (.flower, _): localizedString("竹")
        case (.season, 1): localizedString("春")
        case (.season, 2): localizedString("夏")
        case (.season, 3): localizedString("秋")
        case (.season, _): localizedString("冬")
        case (.animal, _): variantText("tile.animal.\(rank)")
        case (.face, _): variantText("tile.kl.face.\(rank)")
        case (.fei, _): variantText("variant.kl.fei")
        case (.khung, _): variantText("tile.vn.khung.\(rank)")
        case (.americanJoker, _): variantText("tile.american.joker")
        case (.emperorFlower, _): "\(variantText("tile.vn.emperor")) \(rank)"
        case (.empressFlower, _): "\(variantText("tile.vn.empress")) \(rank)"
        }
    }

    @MainActor func accessibilityName(isGold: Bool, isRedFive: Bool = false) -> String {
        let name = isGold ? localizedString("\(spokenName)，金牌") : spokenName
        return isRedFive ? "\(name), \(variantText("variant.sanma.redFive"))" : name
    }
}
