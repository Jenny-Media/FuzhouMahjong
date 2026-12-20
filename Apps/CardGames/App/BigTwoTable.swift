import BigTwoCore
import CardKit
import PlayTogetherUI
import SwiftUI

/// This surface never needs the deal, the host or another player's hand.
struct BigTwoTable: View {
    let view: BigTwoView
    let names: [String]
    let canPlay: Bool
    let pending: BigTwoMove?
    let play: (BigTwoMove) -> Void

    var body: some View {
        BigTwoSurface(view: view, names: names, canPlay: canPlay && pending == nil, pending: pending, play: play)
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
    let pending: BigTwoMove?
    let play: (BigTwoMove) -> Void
    @State private var order = CardHand<PlayingCard>()
    @State private var drag: BigTwoDrag?
    @State private var dropFrame = CGRect.zero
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
                // Clip each preview to its own pane. No part of a face can cross the hinge.
                ArrangementView {
                    pane { publicArea(width: $0) }
                        .overlay { dragPreview(faceDown: true).clipped() }
                } secondary: {
                    pane { personalArea(width: $0) }
                        .overlay { dragPreview().clipped() }
                }
                .arrangementViewStyle(.split)
            } else {
                layout(proxy.size)
            }
            #else
            layout(proxy.size)
            #endif
        }
        .onChange(of: canPlay) { drag = nil }
        .onChange(of: phase) { drag = nil }
        .onChange(of: view.hand, initial: true) { _, cards in
            drag = nil
            order.update(cards)
        }
        .onChange(of: view.moveCount) { old, new in
            drag = nil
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

    @ViewBuilder private func dragPreview(faceDown: Bool = false) -> some View {
        if let drag, phase == .active, canPlay, view.canAct {
            DraggedCards(drag: drag, faceDown: faceDown)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .privacySensitive()
        }
    }

    @ViewBuilder private func layout(_ size: CGSize) -> some View {
        if size.width >= 640 && size.width > size.height * 1.18 {
            HStack(spacing: 0) {
                pane { publicArea(width: $0) }
                pane { personalArea(width: $0) }
            }
            .overlay { dragPreview() }
        } else {
            pane { width in
                VStack(spacing: 12) {
                    publicArea(width: width)
                    personalArea(width: width)
                }
            }
            .overlay { dragPreview() }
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
        PublicTrick(view: view, names: names, width: width, drop: drop, dropFrame: $dropFrame)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bigtwo-table")
    }

    private var drop: DropStatus {
        guard canPlay && view.canAct && phase == .active else { return .inactive }
        guard let drag else { return .available }
        guard drag.legal(in: view, hand: hand, canPlay: canPlay) else { return .invalid }
        return dropFrame.contains(drag.location) ? .targeted : .available
    }

    @ViewBuilder private func personalArea(width: CGFloat) -> some View {
        if view.winner != nil || view.viewer == nil {
            BigTwoScores(view: view, names: names)
        } else if phase == .active {
            VStack(spacing: 6) {
                if let pending {
                    switch pending {
                    case .play(let cards):
                        if view.canPlay(cards) {
                            Text("即将出牌 \(cards.map(\.label).joined(separator: " "))")
                                .font(.headline.monospacedDigit())
                                .accessibilityIdentifier("bigtwo-pending")
                        }
                    case .pass:
                        if view.canPass { Text("即将过牌") }
                    }
                }
                BigTwoHand(view: view, width: width, canPlay: canPlay && view.canAct,
                           hand: Binding(get: { hand }, set: { order = $0 }),
                           passHint: $passHint, sounds: $sounds, drag: $drag, dropFrame: dropFrame, play: play)
            }
            .privacySensitive()
        } else {
            Image(systemName: "hand.raised.fill")
                .font(.largeTitle)
                .frame(maxWidth: .infinity, minHeight: 180)
                .accessibilityHidden(true)
        }
    }
}

private struct DraggedCards: View {
    let drag: BigTwoDrag
    let faceDown: Bool

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let width = min(60, bounds.width / (1 + 0.6 * CGFloat(drag.cards.count - 1)))
            HStack(spacing: -width * 0.4) {
                ForEach(drag.cards) { card in
                    Group {
                        if faceDown { CardBack(label: "") }
                        else { CardFace(card, label: "") }
                    }
                    .frame(width: width, height: width * 1.4)
                    .shadow(color: .black.opacity(0.32), radius: 5, y: 4)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .position(x: drag.location.x - bounds.minX, y: drag.location.y - bounds.minY - width * 0.7)
        }
    }
}

private enum DropStatus {
    case inactive, available, targeted, invalid

    var message: LocalizedStringKey {
        switch self {
        case .inactive, .available: "拖到这里出牌"
        case .targeted: "松开出牌"
        case .invalid: "不能这样出牌"
        }
    }

    var color: Color {
        switch self {
        case .inactive: .clear
        case .available: .tableGold
        case .targeted: Color(red: 0.62, green: 1, blue: 0.83)
        case .invalid: Color(red: 1, green: 0.76, blue: 0.68)
        }
    }
}

private struct PublicTrick: View {
    let view: BigTwoView
    let names: [String]
    let width: CGFloat
    let drop: DropStatus
    @Binding var dropFrame: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    private var seats: [Int] {
        let base = view.viewer ?? 0
        return [3, 2, 1].map { (base + $0) % 4 }
    }

    var body: some View {
        VStack(spacing: 10) {
            if textSize.isAccessibilitySize {
                ForEach(seats, id: \.self) { seat in player(seat) }
            } else {
                HStack(spacing: 6) {
                    ForEach(seats, id: \.self) { seat in player(seat) }
                }
            }
            dropZone
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .background {
            let rim = RoundedRectangle(cornerRadius: 26, style: .continuous)
            rim.fill(RadialGradient(colors: [Color(red: 0.04, green: 0.45, blue: 0.35),
                                              Color(red: 0.02, green: 0.22, blue: 0.19)],
                                    center: .center, startRadius: 0, endRadius: width * 0.65))
            rim.inset(by: 5).stroke(Color.tableGold.opacity(0.42), lineWidth: 0.8)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: view.moveCount)
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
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
            let cardWidth = min(76, max(22, (width - 64) / 5))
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
                .frame(minHeight: 32)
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
                Text("首手须包含方块 3").font(.subheadline.weight(.medium)).frame(minHeight: 32)
            }
            if view.winner == nil {
                HStack(spacing: 6) {
                    Image(systemName: drop == .invalid ? "exclamationmark.circle" :
                          drop == .targeted ? "checkmark.circle.fill" : "hand.draw")
                        .accessibilityHidden(true)
                    Text(drop.message).accessibilityIdentifier("bigtwo-drop-zone")
                }
                .font(.subheadline.bold())
                .foregroundStyle(drop.color)
                .accessibilityHidden(drop == .inactive)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18)
            shape.fill(drop.color.opacity(drop == .targeted ? 0.16 : 0.04))
            shape.strokeBorder(drop.color.opacity(drop == .available ? 0.65 : 1),
                               style: StrokeStyle(lineWidth: drop == .available ? 1.5 : 2.5,
                                                  dash: drop == .available ? [7, 5] : []))
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { dropFrame = $0 }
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
        return GameLanguage.text("玩家 \(seat + 1)")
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
