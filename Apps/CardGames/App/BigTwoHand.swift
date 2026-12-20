import BigTwoCore
import CardKit
import SwiftUI

struct BigTwoHand: View {
    let view: BigTwoView
    let width: CGFloat
    let canPlay: Bool
    @Binding var hand: CardHand<PlayingCard>
    @Binding var passHint: Bool
    @Binding var sounds: Bool
    let play: (BigTwoMove) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    private var selected: [PlayingCard] { hand.selected }
    private var legal: Bool { canPlay && view.canPlay(selected) }
    private var columns: Int {
        let limit = max(1, min(13, Int((width + 4) / (textSize.isAccessibilitySize ? 76 : 48))))
        let count = max(1, hand.cards.count)
        let rows = (count + limit - 1) / limit
        return (count + rows - 1) / rows
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("你的手牌").font(.headline)
                    if let seat = view.viewer {
                        HStack(spacing: 8) {
                            Text("第 \(view.handNumber) 局")
                            Text("\(view.counts[seat]) 张")
                            Text("\(view.scores[seat]) 分")
                        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                sorting
                Button {
                    passHint = false
                    hand.clearSelection()
                } label: {
                    Label("清空选择", systemImage: "xmark.circle").labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(selected.isEmpty && !passHint)
                .accessibilityIdentifier("bigtwo-clear")
            }
            let gap: CGFloat = 4
            let cardWidth = max(1, min(76, (width - CGFloat(columns - 1) * gap) / CGFloat(columns)))
            VStack(spacing: 12) {
                ForEach(Array(stride(from: 0, to: hand.cards.count, by: columns)), id: \.self) { start in
                    HStack(spacing: gap) {
                        ForEach(hand.cards.dropFirst(start).prefix(columns)) { card in
                            cardButton(card, width: cardWidth)
                        }
                    }
                }
            }
            .padding(.top, 8)
            .environment(\.layoutDirection, .leftToRight)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hand)
            if let message {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(legal ? Color.primary : .secondary)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 24)
                    .accessibilityIdentifier("bigtwo-selection")
            } else {
                Color.clear.frame(height: 24).accessibilityHidden(true)
            }
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                                                     : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button(action: hint) {
                    Label("提示", systemImage: "lightbulb")
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .disabled(!canPlay)
                .accessibilityIdentifier("bigtwo-hint")
                Button {
                    guard canPlay, view.canPass else { return }
                    submit(.pass)
                } label: {
                    Text("不出").frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .disabled(!canPlay || !view.canPass)
                .accessibilityIdentifier("bigtwo-pass")
                Button {
                    guard legal else { return }
                    submit(.play(selected))
                } label: {
                    Text("出牌").bold().frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!legal)
                .accessibilityIdentifier("bigtwo-play")
            }
            .font(.body.weight(.medium))
        }
    }

    private func cardButton(_ card: PlayingCard, width: CGFloat) -> some View {
        let active = hand.isSelected(card)
        return Button {
            passHint = false
            hand.toggle(card)
        } label: {
            CardFace(card, label: card.spoken, selected: active)
                .frame(width: width, height: width * 1.4)
                .shadow(color: .black.opacity(active ? 0.20 : 0.11), radius: active ? 3 : 1.5, y: 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(y: active ? -7 : 0)
        .accessibilityLabel(Text(verbatim: card.spoken))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("bigtwo-card-\(card.id)")
        .accessibilityAction(named: Text("向左移")) { move(card, by: -1) }
        .accessibilityAction(named: Text("向右移")) { move(card, by: 1) }
    }

    private var sorting: some View {
        Menu {
            Button("按大小排序") { sort(bySuit: false) }
            Button("按花色排序") { sort(bySuit: true) }
            if selected.count == 1, let card = selected.first {
                Button("向左移", systemImage: "arrow.left") { move(card, by: -1) }
                    .disabled(hand.cards.first == card)
                Button("向右移", systemImage: "arrow.right") { move(card, by: 1) }
                    .disabled(hand.cards.last == card)
            }
            Divider()
            Toggle("出牌音效", isOn: $sounds)
        } label: {
            Label("理牌", systemImage: "arrow.up.arrow.down").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("bigtwo-sort")
    }

    private func move(_ card: PlayingCard, by offset: Int) {
        guard let index = hand.cards.firstIndex(of: card) else { return }
        hand.move(from: index, to: index + offset)
    }

    private func sort(bySuit: Bool) {
        let order = BigTwoRules.sorted(hand.cards)
        hand.sort { a, b in
            if bySuit && a.suit != b.suit { return a.suit.rawValue < b.suit.rawValue }
            return (order.firstIndex(of: a) ?? 0) < (order.firstIndex(of: b) ?? 0)
        }
    }

    private var message: LocalizedStringKey? {
        if passHint { return "没有更大的牌，可以不出" }
        if selected.isEmpty { return nil }
        if view.isOpening && view.canAct && !selected.contains(BigTwoRules.openingCard) {
            return "首手须包含方块 3"
        }
        guard let kind = BigTwoRules.kind(of: selected) else { return "请选择有效牌型" }
        if view.canAct && !view.canPlay(selected) { return "请出相同张数且更大的牌" }
        return kind.name
    }

    private func hint() {
        guard canPlay, let move = view.computerMove() else { return }
        var draft = hand
        draft.clearSelection()
        passHint = move == .pass
        if case .play(let cards) = move {
            for card in cards { draft.toggle(card) }
        }
        hand = draft
    }

    private func submit(_ move: BigTwoMove) {
        passHint = false
        hand.clearSelection()
        play(move)
    }
}

extension BigTwoKind {
    var name: LocalizedStringKey {
        switch self {
        case .single: "单张"
        case .pair: "对子"
        case .triple: "三张"
        case .straight: "顺子"
        case .flush: "同花"
        case .fullHouse: "葫芦"
        case .fourOfAKind: "四带一"
        case .straightFlush: "同花顺"
        }
    }
}

extension PlayingCard {
    var spoken: String {
        let suitName: String = switch suit {
        case .diamonds: String(localized: "方块")
        case .clubs: String(localized: "梅花")
        case .hearts: String(localized: "红桃")
        case .spades: String(localized: "黑桃")
        }
        return "\(suitName) \(rank.label)"
    }
}
