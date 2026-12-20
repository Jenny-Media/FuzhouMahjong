import BigTwoCore
import CardKit
import PlayTogetherUI
import SwiftUI

/// A local gesture, scoped to the same turn and selection it started with.
/// No drag item is exported to other apps or to other players.
struct BigTwoDrag: Equatable {
    let source: PlayingCard
    let cards: [PlayingCard]
    private let position: BigTwoView
    private let selection: [PlayingCard]
    var location: CGPoint

    init?(source: PlayingCard, hand: CardHand<PlayingCard>, view: BigTwoView, location: CGPoint) {
        guard view.canAct, hand.cards.contains(source), view.hand.contains(source) else { return nil }
        self.source = source
        position = view
        selection = hand.selected
        cards = hand.isSelected(source) ? hand.selected : [source]
        self.location = location
    }

    func legal(in view: BigTwoView, hand: CardHand<PlayingCard>, canPlay: Bool) -> Bool {
        canPlay && view == position && hand.selected == selection && view.canPlay(cards)
    }

    func drop(at point: CGPoint, target: CGRect, view: BigTwoView,
              hand: CardHand<PlayingCard>, canPlay: Bool) -> BigTwoMove? {
        guard target.contains(point), legal(in: view, hand: hand, canPlay: canPlay) else { return nil }
        return .play(cards)
    }
}

struct BigTwoHand: View {
    let view: BigTwoView
    let width: CGFloat
    let canPlay: Bool
    @Binding var hand: CardHand<PlayingCard>
    @Binding var passHint: Bool
    @Binding var sounds: Bool
    @Binding var drag: BigTwoDrag?
    let dropFrame: CGRect
    let play: (BigTwoMove) -> Void
    @GestureState private var dragging = false
    @State private var tracking = false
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
            .disabled(drag != nil)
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
            HStack(spacing: 5) {
                if legal {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityHidden(true)
                }
                if let message {
                    Text(message).accessibilityIdentifier("bigtwo-selection")
                } else if canPlay {
                    Text("轻点选牌，拖到牌桌或点“出牌”")
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(legal ? Color.primary : .secondary)
            .multilineTextAlignment(.center)
            .frame(minHeight: 24)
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
            .disabled(drag != nil)
        }
        .onChange(of: dragging) { if !dragging { cancelDrag() } }
        .onDisappear(perform: cancelDrag)
    }

    private func cancelDrag() {
        tracking = false
        drag = nil
    }

    private func cardButton(_ card: PlayingCard, width: CGFloat) -> some View {
        let active = hand.isSelected(card)
        return Button {
            guard drag == nil else { return }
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
        .opacity(drag?.cards.contains(card) == true ? 0.34 : 1)
        .highPriorityGesture(dragGesture(card), including: canPlay ? .all : .subviews)
        .accessibilityLabel(Text(verbatim: card.spoken))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("bigtwo-card-\(card.id)")
        .accessibilityAction(named: Text("向左移")) { move(card, by: -1) }
        .accessibilityAction(named: Text("向右移")) { move(card, by: 1) }
    }

    private func dragGesture(_ card: PlayingCard) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard canPlay else { return }
                // A pause or a turn change can invalidate the drag while the finger
                // remains down. Never start another play until the next gesture.
                if !tracking {
                    tracking = true
                    drag = BigTwoDrag(source: card, hand: hand, view: view, location: value.location)
                } else if drag?.source == card {
                    drag?.location = value.location
                }
            }
            .onEnded { value in
                guard let gesture = drag, gesture.source == card else { return }
                cancelDrag()
                guard let move = gesture.drop(at: value.location, target: dropFrame, view: view,
                                              hand: hand, canPlay: canPlay) else { return }
                submit(move)
            }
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
        case .diamonds: GameLanguage.text("方块")
        case .clubs: GameLanguage.text("梅花")
        case .hearts: GameLanguage.text("红桃")
        case .spades: GameLanguage.text("黑桃")
        }
        return "\(suitName) \(rank.label)"
    }
}
