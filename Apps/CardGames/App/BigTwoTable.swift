import BigTwoCore
import CardKit
import PlayTogetherUI
import SwiftUI

/// This surface never needs the deal, the host or another player's hand.
struct BigTwoTable: View {
    let view: BigTwoView
    let names: [String]
    let canPlay: Bool
    let play: (BigTwoMove) -> Void

    var body: some View {
        BigTwoSurface(view: view, names: names, canPlay: canPlay, play: play)
            .id(DealIdentity(number: view.handNumber, viewer: view.viewer))
    }

    private struct DealIdentity: Hashable {
        let number: Int
        let viewer: Int?
    }
}

private struct BigTwoSurface: View {
    let view: BigTwoView
    let names: [String]
    let canPlay: Bool
    let play: (BigTwoMove) -> Void
    @State private var order = CardHand<PlayingCard>()
    @State private var passHint = false
    @State private var cue = TableCue(.card)
    @Environment(\.scenePhase) private var phase
    @AppStorage("bigTwo.sounds") private var sounds = true

    /// Filter immediately, including the first render of an arriving snapshot.
    private var hand: CardHand<PlayingCard> {
        var copy = order
        copy.update(view.hand)
        return copy
    }

    var body: some View {
        GeometryReader { proxy in
            #if canImport(SwiftUI, _version: 8.0.85)
            if #available(iOS 27.1, *),
               proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed).contains(where: { region in
                   let bounds = CGRect(origin: .zero, size: proxy.size)
                   let split = region.frame.intersection(bounds)
                   guard region.isActive, !split.isEmpty else { return false }
                   return split.width > split.height
                       ? min(split.minY, bounds.maxY - split.maxY) >= 44
                       : min(split.minX, bounds.maxX - split.maxX) >= 44
               }) {
                ArrangementView {
                    pane { publicArea(width: $0) }
                } secondary: {
                    pane { personalArea(width: $0) }
                }
                .arrangementViewStyle(.split)
            } else {
                layout(proxy.size)
            }
            #else
            layout(proxy.size)
            #endif
        }
        .onChange(of: view.hand, initial: true) { _, cards in order.update(cards) }
        .onChange(of: view.moveCount) { old, new in
            passHint = false
            if new < old { order = CardHand(view.hand) }
            if new == old + 1, sounds, phase == .active { cue.tap() }
        }
        .sensoryFeedback(.selection, trigger: order.selected) { _, next in !next.isEmpty }
        .sensoryFeedback(.success, trigger: view.winner) { _, winner in
            guard let winner else { return false }
            return winner == view.viewer && phase == .active
        }
        .sensoryFeedback(.impact(weight: .light), trigger: view.canAct) { _, active in active && phase == .active }
    }

    @ViewBuilder private func layout(_ size: CGSize) -> some View {
        if size.width >= 640 && size.width > size.height * 1.18 {
            HStack(spacing: 0) {
                pane { publicArea(width: $0) }
                pane { personalArea(width: $0) }
            }
        } else {
            pane { width in
                VStack(spacing: 12) {
                    publicArea(width: width)
                    personalArea(width: width)
                }
            }
        }
    }

    private func pane<Content: View>(@ViewBuilder content: @escaping (CGFloat) -> Content) -> some View {
        GeometryReader { geometry in
            let width = max(1, min(800, geometry.size.width - 24))
            ScrollView {
                content(width)
                    .frame(width: width)
                    .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 12))
                    .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func publicArea(width: CGFloat) -> some View {
        PublicTrick(view: view, names: names, width: width)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bigtwo-table")
    }

    @ViewBuilder private func personalArea(width: CGFloat) -> some View {
        if view.winner != nil || view.viewer == nil {
            BigTwoScores(view: view, names: names)
        } else if phase == .active {
            BigTwoHand(view: view, width: width, canPlay: canPlay && view.canAct,
                       hand: Binding(get: { hand }, set: { order = $0 }),
                       passHint: $passHint, sounds: $sounds, play: play)
                .privacySensitive()
        } else {
            Image(systemName: "hand.raised.fill")
                .font(.largeTitle)
                .frame(maxWidth: .infinity, minHeight: 180)
                .accessibilityHidden(true)
        }
    }
}

private struct PublicTrick: View {
    let view: BigTwoView
    let names: [String]
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    private var seats: [Int] {
        let base = view.viewer ?? 0
        return [3, 2, 1].map { (base + $0) % 4 }
    }

    var body: some View {
        VStack(spacing: 13) {
            if textSize.isAccessibilitySize {
                ForEach(seats, id: \.self) { seat in player(seat) }
            } else {
                HStack(spacing: 6) {
                    ForEach(seats, id: \.self) { seat in player(seat) }
                }
            }
            if let winner = view.winner {
                HStack {
                    Image(systemName: "trophy.fill").accessibilityHidden(true)
                    Text("\(names.display(winner)) 获胜")
                }
                .font(.title2.bold()).foregroundStyle(Color.tableGold)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bigtwo-winner")
            } else if let turn = view.turn {
                Group {
                    if view.canAct { Text("轮到你出牌") }
                    else { Text("轮到\(names.display(turn))出牌") }
                }
                .font(.title3.bold())
                .foregroundStyle(view.canAct ? Color.tableGold : .white)
                .accessibilityIdentifier("bigtwo-turn")
            }
            let cardWidth = min(74, max(22, (width - 56) / 5))
            if let last = view.lastPlay {
                HStack(spacing: 5) {
                    ForEach(last.cards) { card in
                        CardFace(card, label: card.spoken)
                            .frame(width: cardWidth, height: cardWidth * 1.4)
                            .shadow(color: .black.opacity(0.28), radius: 2, y: 2)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .opacity(view.lead == nil ? 0.6 : 1)
                .id(view.moveCount - view.passes)
                .transition(reduceMotion ? .identity : .opacity)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bigtwo-pile")
                VStack(spacing: 4) {
                    HStack(spacing: 5) {
                        Text(verbatim: names.display(last.seat)).lineLimit(1)
                        Text("·")
                        Text(last.kind.name)
                    }.accessibilityElement(children: .combine)
                    if let seat = view.lastPassedSeat {
                        if view.lead == nil { Text("三家都过，新一轮可自由出牌") }
                        else { Text("\(names.display(seat)) 不出，已过 \(view.passes) 家") }
                    }
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 42)
            } else {
                ZStack {
                    ForEach([-1, 1], id: \.self) { side in
                        CardBack(label: "").rotationEffect(.degrees(Double(side * 13)))
                            .offset(x: CGFloat(side) * cardWidth * 0.64, y: 4)
                            .accessibilityHidden(true)
                    }
                    let card = BigTwoRules.openingCard
                    CardFace(card, label: card.spoken).shadow(color: .black.opacity(0.32), radius: 4, y: 2)
                }
                .frame(width: cardWidth, height: cardWidth * 1.4)
                Text("首手须包含方块 3").font(.subheadline.weight(.medium)).frame(minHeight: 42)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .background {
            let rim = RoundedRectangle(cornerRadius: 24, style: .continuous)
            rim.fill(RadialGradient(colors: [Color(red: 0.06, green: 0.40, blue: 0.31),
                                              Color(red: 0.02, green: 0.22, blue: 0.19)],
                                    center: .center, startRadius: 0, endRadius: width * 0.58))
            rim.inset(by: 5).stroke(Color.tableGold.opacity(0.42), lineWidth: 0.8)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: view.moveCount)
    }

    private func player(_ seat: Int) -> some View {
        let active = view.turn == seat
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                if active { Image(systemName: "play.fill").font(.caption2).accessibilityHidden(true) }
                Text(verbatim: names.display(seat)).font(.subheadline.bold())
                    .lineLimit(textSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.78)
            }
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 3))
                                                    : AnyLayout(HStackLayout(spacing: 5))
            layout {
                HStack(spacing: 3) {
                    Image(systemName: "rectangle.portrait.on.rectangle.portrait.fill").accessibilityHidden(true)
                    Text("\(view.counts[seat]) 张")
                }
                Text("\(view.scores[seat]) 分")
            }
            .font(.caption.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.68)
        }
        .foregroundStyle(active ? Color(red: 0.08, green: 0.19, blue: 0.15) : .white)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(active ? Color.tableGold : .black.opacity(0.19), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bigtwo-seat-\(seat)")
    }
}

private extension Color {
    static let tableGold = Color(red: 1, green: 0.87, blue: 0.56)
}

private extension Array where Element == String {
    func display(_ seat: Int) -> String {
        if indices.contains(seat), !self[seat].isEmpty { return self[seat] }
        return String(localized: "玩家 \(seat + 1)")
    }
}

private struct BigTwoScores: View {
    let view: BigTwoView
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("第 \(view.handNumber) 局").font(.headline)
            ForEach(view.counts.indices, id: \.self) { seat in
                HStack {
                    Text(verbatim: names.display(seat)).lineLimit(2).fontWeight(.medium)
                    if seat == view.winner { Image(systemName: "crown.fill").foregroundStyle(.orange) }
                    Spacer()
                    Text("\(view.counts[seat]) 张").foregroundStyle(.secondary)
                    if view.winner != nil {
                        Text(verbatim: view.scoreChanges[seat].formatted(.number.sign(strategy: .always())))
                            .fontWeight(.semibold)
                    }
                    Text("\(view.scores[seat]) 分").bold()
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bigtwo-score-\(seat)")
                if seat < view.counts.count - 1 { Divider() }
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}
