import FuzhouCore
import SwiftUI

struct TableAnchors: PreferenceKey {
    enum Marker: Hashable {
        case center, felt, seatScrollViewport, wall, reserve, wallStack(Int)
        case player(Seat), seatCard(Seat), rack(Int), drawn, openingDrawDock, latestDiscard, meldTile(Tile.ID)
    }

    static let defaultValue: [Marker: Anchor<CGRect>] = [:]

    static func reduce(value: inout [Marker: Anchor<CGRect>], nextValue: () -> [Marker: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct OpeningDeal: View {
    nonisolated static let tileInterval = 0.040
    nonisolated static let flightDuration = 0.26
    static let stackingDuration = 0.46
    nonisolated static func dealerArrival(rackSize: Int, seatCount: Int = 4) -> TimeInterval {
        Double(rackSize * seatCount) * tileInterval + flightDuration
    }

    enum Stage: Equatable {
        case shuffle(Date?)
        case stacking(Date)
        case deal(Date)
        case settled
        case flowers(goldRevealed: Bool)
        case revealGold(flowersShown: Bool)

        @MainActor var title: String {
            switch self {
            case .shuffle: localizedString("正在洗牌")
            case .stacking: localizedString("正在摆牌")
            case .deal, .settled: localizedString("正在发牌")
            case .flowers: localizedString("正在补花")
            case .revealGold: localizedString("开金")
            }
        }

        var isDealing: Bool {
            if case .deal = self { return true }
            return false
        }

        var showsWall: Bool {
            switch self {
            case .deal, .settled, .flowers, .revealGold: true
            default: false
            }
        }

        var showsFlowers: Bool {
            switch self {
            case .flowers: true
            case .revealGold(let flowersShown): flowersShown
            default: false
            }
        }

        var showsGold: Bool {
            switch self {
            case .revealGold: true
            case .flowers(let goldRevealed): goldRevealed
            default: false
            }
        }

        static func afterDeal(at table: TableState) -> [Self] {
            let hasFlowers = table.players.contains { player in
                if !table.ruleset.isFuzhou { return player.flowerCount > 0 }
                if let credits = table.openingIndicatorCredits(for: player.seat) {
                    return player.flowerCount > credits.count
                }
                // An eligible indicator would have stopped the flip. If that kind
                // is exposed as a flower, it must have come from the dealer's rack.
                let indicators = table.houseRules?.goldIndicators ?? .suitedOnly
                if player.exposedFlowers?.contains(where: { indicators.allows($0.kind) }) == true { return true }
                return table.lastDraw?.isOpeningDeal == true && (table.lastDraw?.flowersReplaced ?? 0) > 0
            }
            let hasGold = table.gold != nil
            let goldFirst = table.houseRules?.goldIndicators.revealsBeforeFlowers == true
            let flowers: Self? = hasFlowers ? .flowers(goldRevealed: hasGold && goldFirst) : nil
            let gold: Self? = hasGold ? .revealGold(flowersShown: hasFlowers && !goldFirst) : nil
            return (goldFirst ? [gold, flowers] : [flowers, gold]).compactMap { $0 }
        }

        func presenting(_ player: TableState.Player, indicatorFlowers: [Tile.ID]?) -> TableState.Player {
            guard !showsFlowers || !showsGold else { return player }
            var visible = player
            if let indicatorFlowers, let flowers = player.exposedFlowers {
                let shown = flowers.filter { indicatorFlowers.contains($0.id) ? showsGold : showsFlowers }
                visible.exposedFlowers = shown
                visible.flowerCount = shown.count
            } else if let indicatorFlowers {
                let credits = min(indicatorFlowers.count, player.flowerCount)
                visible.flowerCount = (showsGold ? credits : 0) + (showsFlowers ? player.flowerCount - credits : 0)
            } else {
                // Old hosts do not identify which dealer flowers came from the flip.
                visible.exposedFlowers = player.exposedFlowers.map { _ in [] }
                visible.flowerCount = 0
            }
            return visible
        }

        func landed(for seat: Seat, at time: Date, table: TableState) -> Int {
            let rackSize = table.ruleset.rackSize
            switch self {
            case .settled, .flowers, .revealGold: return rackSize
            case .deal(let start):
                let position = table.wind(for: seat).id
                let age = time.timeIntervalSince(start) - OpeningDeal.flightDuration - Double(position) * OpeningDeal.tileInterval
                guard age >= 0 else { return 0 }
                let circuit = OpeningDeal.tileInterval * Double(table.seats.count)
                return min(rackSize, Int(age / circuit) + 1)
            default: return 0
            }
        }

        func dealerTileLanded(at time: Date, rackSize: Int, seatCount: Int = 4) -> Bool {
            if case .deal(let start) = self {
                return time.timeIntervalSince(start) >= OpeningDeal.dealerArrival(rackSize: rackSize, seatCount: seatCount)
            }
            return showsWall
        }

    }

    let table: TableState

    private var viewer: Seat { table.viewer }
    private var dealer: Seat { table.dealer }
    private var dealsDealerTile: Bool { table.lastDraw?.isOpeningDeal == true }
    private var rackSize: Int { table.ruleset.rackSize }
    let stage: Stage
    let anchors: [TableAnchors.Marker: CGRect]
    @Environment(\.tileMaterial) private var tileMaterial

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30,
                                paused: stage == .shuffle(nil) || (stage.showsWall && !stage.isDealing))) { time in
            Canvas { context, _ in
                let back = context.resolve(Image(decorative: tileMaterial.backArtwork))
                switch stage {
                case .shuffle(let start):
                    drawPile(in: context, back: back,
                             elapsed: start.map { max(0, time.date.timeIntervalSince($0)) } ?? 0)
                case .stacking(let start):
                    drawPile(in: context, back: back, elapsed: ShuffleMotion.duration,
                             stacking: progress(time.date.timeIntervalSince(start) / Self.stackingDuration))
                case .deal(let start):
                    drawFlights(in: context, back: back, elapsed: time.date.timeIntervalSince(start))
                case .settled, .flowers, .revealGold: break
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawPile(in context: GraphicsContext, back: GraphicsContext.ResolvedImage,
                          elapsed: TimeInterval, stacking: Double = 0) {
        guard let center = anchors[.center] else { return }
        // Leave room for the rotated tile backs and their depth inside the shuffle area.
        let spread = min(center.width * 0.95, center.height * 1.28, 300)
        let width = max(0, spread * 0.077)
        let wall = (0..<7).compactMap { anchors[.wallStack($0)] }
        for (index, pose) in ShuffleMotion.poses(at: elapsed).enumerated() {
            let from = CGPoint(x: center.midX + (pose.center.x - 0.5) * spread,
                               y: center.midY + (pose.center.y - 0.39) * spread)
            if stacking > 0, !wall.isEmpty {
                let stack = wall[index % wall.count]
                let to = CGPoint(x: stack.midX, y: stack.midY + Double(index / wall.count % 2) * 2)
                Self.drawBack(back, in: context, at: interpolate(from, to, stacking),
                              width: width + (stack.width - width) * stacking,
                              angle: pose.angle * (1 - stacking), depth: width * 0.15 * (1 - stacking))
            } else {
                Self.drawBack(back, in: context, at: from, width: width,
                              angle: pose.angle, depth: width * 0.15)
            }
        }
    }

    private func drawFlights(in context: GraphicsContext, back: GraphicsContext.ResolvedImage,
                             elapsed: TimeInterval) {
        guard let source = anchors[.wall] else { return }
        let count = table.seats.count
        let tileCount = rackSize * count
        for index in 0..<(tileCount + (dealsDealerTile ? 1 : 0)) {
            let age = elapsed - Double(index) * Self.tileInterval
            if age < 0 { break }
            guard age < Self.flightDuration else { continue }
            let seat = table.advanced(from: dealer, by: index % count)
            let slot = index / count
            let destination: CGRect
            if index == tileCount {
                guard let target = anchors[dealer == viewer ? .drawn : .player(dealer)] else { continue }
                if dealer == viewer {
                    destination = target
                } else {
                    destination = Self.opponentDealerSlot(in: target, rackSize: rackSize)
                }
            } else if seat == viewer {
                guard let cell = anchors[.rack(slot)] else { continue }
                destination = cell
            } else {
                guard let rack = anchors[.player(seat)] else { continue }
                destination = Self.opponentSlot(slot, in: rack, rackSize: rackSize)
            }
            let fraction = progress(age / Self.flightDuration)
            let lift = sin(fraction * .pi)
            var point = interpolate(source.center, destination.center, fraction)
            point.y -= lift * 13
            let width = source.width + (max(0, destination.width - 1) - source.width) * fraction + lift * 7
            Self.drawBack(back, in: context, at: point, width: width, angle: lift * 0.16)
        }
    }

    static func opponentSlot(_ index: Int, in rack: CGRect, rackSize: Int) -> CGRect {
        let columns = (rackSize + 1) / 2
        let width = max(0, min(9, (rack.width - 3) / CGFloat(columns), (rack.height - 2) / 2.8))
        let height = width * 1.4
        let column = index % columns
        let row = index / columns
        return CGRect(x: rack.midX + (CGFloat(column) - CGFloat(columns) / 2) * (width + 0.35),
                      y: rack.midY + (CGFloat(row) - 1) * (height + 0.6),
                      width: width, height: height)
    }

    static func opponentDealerSlot(in rack: CGRect, rackSize: Int) -> CGRect {
        let last = opponentSlot(rackSize - 1, in: rack, rackSize: rackSize)
        return last.offsetBy(dx: last.width * 0.65, dy: -last.height * 0.60)
    }

    static func drawBack(_ back: GraphicsContext.ResolvedImage, in context: GraphicsContext,
                         at point: CGPoint, width: CGFloat, angle: Double = 0, depth: CGFloat = 0) {
        var tile = context
        tile.translateBy(x: point.x, y: point.y)
        tile.rotate(by: .radians(angle))
        let height = width * 1.4
        let face = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        if depth > 0 {
            var base = tile
            base.addFilter(.shadow(color: .black.opacity(0.48), radius: depth, y: depth))
            base.fill(Path(roundedRect: face.offsetBy(dx: 0, dy: depth), cornerRadius: width * 0.13),
                      with: .color(TeaTheme.porcelain.opacity(0.8)))
        }
        tile.draw(back, in: face)
    }

    private func progress(_ time: Double) -> Double {
        let t = min(1, max(0, time))
        return t * t * (3 - 2 * t)
    }

    private func interpolate(_ start: CGPoint, _ end: CGPoint, _ fraction: Double) -> CGPoint {
        CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
    }
}

extension TableState {
    func presentedPlayer(_ seat: Seat, opening: OpeningDeal.Stage?) -> Player? {
        guard let player = players.first(where: { $0.seat == seat }) else { return nil }
        guard let opening else { return player }
        let indicatorFlowers = ruleset.isFuzhou ? openingIndicatorCredits(for: seat) : []
        return opening.presenting(player, indicatorFlowers: indicatorFlowers)
    }

    func openingIndicatorCredits(for seat: Seat) -> [Tile.ID]? {
        // Legacy rules turn over a single tile. Only modern rules can credit skipped flips.
        seat == dealer && ruleset != .legacy ? openingIndicatorFlowerIDs : []
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
