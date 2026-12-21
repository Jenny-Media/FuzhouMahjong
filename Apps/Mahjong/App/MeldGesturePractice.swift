import FuzhouCore
import SwiftUI
import UIKit

struct MeldGesturePractice: View {
    let lesson: GestureLesson

    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Choice: Identifiable {
        enum ID: String {
            case lowChow, highChow, pung, kong
        }

        let id: ID
        let titleResource: LocalizedStringResource
        let used: [Tile]

        @MainActor var title: String { localizedString(titleResource) }

        func tiles(with offered: Tile) -> [Tile] {
            (used + [offered]).sorted { $0.kind < $1.kind }
        }
    }

    private struct Sample {
        let offered: Tile
        let hand: [Tile]
        let starters: [Tile]
        let choices: [Choice]
        var replacement: Tile?
    }

    private enum Step: Equatable {
        case ready, choosing(Choice.ID?), pungClaimed, replacementDrawn, complete(Choice.ID)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.boardStyle) private var boardStyle
    @AppStorage("practice.haptics.enabled") private var hapticsEnabled = true
    @State private var step = Step.ready
    @State private var rackReset = 0

    private static let fives = Tile.fullSet.filter { $0.kind == TileKind(.circles, 5) }
    private static let filler = [tile(.characters, 8), tile(.bamboo, 9)]
    private static let chowSample: Sample = {
        let three = tile(.circles, 3)
        let four = tile(.circles, 4)
        let six = tile(.circles, 6)
        return Sample(offered: fives[0], hand: [three, four, six] + filler, starters: [four], choices: [
            Choice(id: .lowChow, titleResource: "三四五", used: [three, four]),
            Choice(id: .highChow, titleResource: "四五六", used: [four, six]),
        ])
    }()
    private static let kongSample: Sample = {
        let matches = Array(fives.dropFirst())
        return Sample(offered: fives[0], hand: matches + filler, starters: matches, choices: [
            Choice(id: .pung, titleResource: "碰", used: Array(matches.prefix(2))),
            Choice(id: .kong, titleResource: "明杠", used: matches),
        ], replacement: tile(.bamboo, 7))
    }()

    private var sample: Sample { lesson == .kong ? Self.kongSample : Self.chowSample }

    var body: some View {
        GesturePracticeLayout {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("gesture-practice-step")
                Text(instruction)
                    .font(.body)
                    .foregroundStyle(TeaTheme.muted)
                    .accessibilityIdentifier("gesture-practice-instruction")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } board: {
            GesturePracticeBoard(slotCount: sample.hand.count) {
                tableTiles
            } rack: { cellWidth in
                rack(cellWidth: cellWidth)
            }
            .id(rackReset)
        } actions: {
            actions
        }
        .navigationTitle(lesson.title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("退出") { dismiss() }
                    .accessibilityIdentifier("gesture-practice-close")
            }
            if step != .ready {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("重来", action: restart)
                        .accessibilityIdentifier("gesture-practice-restart")
                }
            }
        }
        .onChange(of: step) {
            if UIAccessibility.isVoiceOverRunning {
                announcePracticeStep(title: title, instruction: instruction)
            }
        }
    }

    private var title: String {
        switch step {
        case .ready: lesson == .kong ? localizedString("同一张牌可以碰，也可以杠") : localizedString("同一张牌有两种吃法")
        case .choosing: localizedString("选择一个牌组")
        case .pungClaimed: localizedString("碰牌成功")
        case .replacementDrawn: localizedString("明杠后补摸")
        case .complete(.kong): localizedString("补摸后出牌成功")
        case .complete: localizedString("吃牌成功")
        }
    }

    private var instruction: String {
        switch step {
        case .ready:
            lesson == .kong
                ? localizedString("牌友打出五筒。向上滑一张高亮的五筒，或点「选择牌组」。")
                : localizedString("上家打出五筒。向上滑高亮的四筒，或点「选择牌组」。")
        case .choosing(nil):
            lesson == .kong ? localizedString("点「碰」或「明杠」，看看各要用几张手牌。") : localizedString("点「三四五」或「四五六」，选出你想吃的顺子。")
        case .choosing(.some):
            localizedString("点「\(confirmationTitle)」，也可以上滑一张高亮的手牌。")
        case .pungClaimed:
            localizedString("碰用两张手牌，接着直接出牌。点「试试明杠」，看看杠后有什么变化。")
        case .replacementDrawn:
            localizedString("明杠用三张手牌，杠后会自动从牌尾补摸一张。向上滑刚摸到的七条，或点「出牌」。")
        case .complete(.kong):
            localizedString("你组成了四张五筒的明杠，补摸七条后打了出去。")
        case .complete:
            localizedString("你用两张手牌和上家打出的五筒组成了顺子。")
        }
    }

    @ViewBuilder
    private var tableTiles: some View {
        switch step {
        case .ready:
            GesturePracticeTileGroup(tiles: [sample.offered], label: localizedString("牌友打出的牌"))
        case .choosing(let selected):
            let choices = ForEach(sample.choices) { choice in
                choiceButton(choice, selected: choice.id == selected)
            }
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 8) { choices }.fixedSize(horizontal: true, vertical: false)
                }
                ScrollView {
                    VStack(spacing: 6) { choices }
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        case .pungClaimed:
            claimedTiles(.pung, label: localizedString("碰到的牌"))
        case .replacementDrawn:
            claimedTiles(.kong, label: localizedString("杠到的牌"))
        case .complete(.kong):
            HStack(spacing: 12) {
                claimedTiles(.kong, label: localizedString("杠到的牌"))
                if let replacement = sample.replacement {
                    GesturePracticeTileGroup(tiles: [replacement], label: localizedString("你打出的牌"),
                                             identifier: "gesture-practice-replacement-discard")
                }
            }
        case .complete(let choice):
            claimedTiles(choice, label: localizedString("吃到的牌"))
        }
    }

    private func claimedTiles(_ choice: Choice.ID, label: String) -> some View {
        let tiles = sample.choices.first { $0.id == choice }?.tiles(with: sample.offered) ?? []
        return GesturePracticeTileGroup(tiles: tiles, label: label)
    }

    private func choiceButton(_ choice: Choice, selected: Bool) -> some View {
        let tiles = choice.tiles(with: sample.offered)
        let hand = choice.used.map(\.kind.spokenName).formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
        return Button {
            step = .choosing(choice.id)
        } label: {
            VStack(spacing: 4) {
                GesturePracticeTiles(tiles: tiles, width: 32, offeredTile: sample.offered)
                Text(typeSize.isAccessibilitySize && choice.id == .kong ? MeldKind.openKong.actionLabel : choice.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? TeaTheme.brass : TeaTheme.ink)
            }
            .padding(8)
            .frame(minWidth: TeaTheme.hitTarget, minHeight: TeaTheme.hitTarget)
            .teaPanel(corner: 10, emphasized: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityValue(localizedString(.init("practice.chow.preview",
                                   defaultValue: "牌友打出的牌是\(sample.offered.kind.spokenName)。手牌是\(hand)。")))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("gesture-practice-choice-\(choice.id.rawValue)")
    }

    private var selectedChoice: Choice? {
        guard case .choosing(let id?) = step else { return nil }
        return sample.choices.first { $0.id == id }
    }

    private var confirmationTitle: String {
        switch selectedChoice?.id {
        case .pung: localizedString("确认碰牌")
        case .kong: localizedString("确认明杠")
        case .lowChow, .highChow: localizedString("确认吃牌")
        case nil: localizedString("确认")
        }
    }

    private var visibleHand: [Tile] {
        let claimed: Choice.ID
        switch step {
        case .ready, .choosing: return sample.hand
        case .pungClaimed: claimed = .pung
        case .replacementDrawn: claimed = .kong
        case .complete(let id): claimed = id
        }
        let used = sample.choices.first { $0.id == claimed }?.used ?? []
        return sample.hand.filter { !used.contains($0) }
    }

    private func rack(cellWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(visibleHand) { tile in
                handTile(tile, cellWidth: cellWidth)
            }
            if step == .replacementDrawn, let replacement = sample.replacement {
                Spacer(minLength: 6)
                RackTile(tile: replacement, isGold: false, isSelected: true, isDrawn: true, drawLabel: localizedString("杠后补摸"),
                         canSelect: true, canDiscard: true, rackCellWidth: cellWidth, rackEdge: .trailing,
                         select: {}, discard: discardReplacement, throwDiscard: { _, _ in discardReplacement() })
            }
        }
        .frame(width: cellWidth * CGFloat(sample.hand.count), alignment: .leading)
        .padding(6)
        .background { RoundedRectangle(cornerRadius: 12).fill(boardStyle.tray) }
        .transformAnchorPreference(key: RackDragPreview.Key.self, value: .bounds) { $0.rackBounds = $1 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("练习手牌")
        .accessibilityIdentifier("gesture-practice-rack")
    }

    private func handTile(_ tile: Tile, cellWidth: CGFloat) -> RackTile {
        let choice = selectedChoice
        let showsChooser = step == .ready && sample.starters.contains(tile)
        let canCommit = choice?.used.contains(tile) == true
        let meldAction: (label: String, preview: [RackDragPreview.Face]?, perform: () -> Void)?
        if showsChooser {
            meldAction = (localizedString("选择牌组"), nil, openChooser)
        } else if canCommit, let choice {
            let faces = choice.tiles(with: sample.offered).map {
                RackDragPreview.Face(tile: $0, isGold: false, fromRack: $0 != sample.offered)
            }
            meldAction = (confirmationTitle, faces, confirm)
        } else {
            meldAction = nil
        }
        let swipeReady: (() -> Void)? = hapticsEnabled && canCommit ? { UISelectionFeedbackGenerator().selectionChanged() } : nil
        return RackTile(tile: tile, isGold: false, isSelected: canCommit,
                        canSelect: showsChooser || canCommit, canDiscard: false, rackCellWidth: cellWidth,
                        select: { if showsChooser { openChooser() } }, discard: {},
                        meldAction: meldAction,
                        meldAccessibilityHint: canCommit ? localizedString("在可用操作中选择「\(confirmationTitle)」。") : nil,
                        swipeReady: swipeReady)
    }

    @ViewBuilder
    private var actions: some View {
        switch step {
        case .ready:
            actionButton(localizedString("选择牌组"), action: openChooser)
        case .choosing:
            HStack(spacing: 8) {
                Button { step = .ready } label: {
                    if typeSize.isAccessibilitySize {
                        Image(systemName: "xmark")
                    } else {
                        Text("取消")
                    }
                }
                .buttonStyle(TeaButtonStyle(prominent: false))
                .accessibilityLabel("取消")
                .accessibilityIdentifier("gesture-practice-cancel-choice")
                actionButton(confirmationTitle,
                             visibleTitle: typeSize.isAccessibilitySize ? localizedString("确认") : nil,
                             action: confirm)
                .disabled(selectedChoice == nil)
            }
        case .pungClaimed:
            actionButton(localizedString("试试明杠"), action: restart)
        case .replacementDrawn:
            actionButton(localizedString("出牌"), action: discardReplacement)
        case .complete:
            actionButton(localizedString("完成")) { dismiss() }
        }
    }

    private func actionButton(_ title: String, visibleTitle: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(visibleTitle ?? title).frame(maxWidth: .infinity)
        }
        .buttonStyle(TeaButtonStyle())
        .accessibilityLabel(title)
        .accessibilityIdentifier("gesture-practice-action")
    }

    private func openChooser() {
        guard step == .ready else { return }
        step = .choosing(nil)
    }

    private func confirm() {
        guard let choice = selectedChoice else { return }
        switch choice.id {
        case .pung: step = .pungClaimed
        case .kong: step = .replacementDrawn
        case .lowChow, .highChow: step = .complete(choice.id)
        }
    }

    private func discardReplacement() {
        guard step == .replacementDrawn else { return }
        step = .complete(.kong)
    }

    private func restart() {
        rackReset += 1
        step = .ready
    }

    private static func tile(_ suit: Suit, _ rank: Int) -> Tile {
        let kind = TileKind(suit, rank)
        return Tile.fullSet.first { $0.kind == kind }!
    }
}
