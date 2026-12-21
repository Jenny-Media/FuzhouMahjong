import FuzhouCore
import SwiftUI

struct MatchResults: View {
    var table: TableState
    var result: RoundResult
    var names: [Seat: String]
    var canAdvance: Bool
    var paused: Bool
    var advanceTitle: String? = nil
    var advanceDetail: String? = nil
    var returnToTable: () -> Void
    var next: () -> Void
    var cutHongKongDrag: (Seat) -> Void = { _ in }
    @Environment(\.dynamicTypeSize) private var typeSize

    private var waitMessage: String {
        if paused {
            return canAdvance ? localizedString("等待牌友重新连接，可返回牌桌查看座位。")
                : localizedString("牌桌已暂停，等待恢复连接。")
        }
        return table.matchFinished ? localizedString("等待房主开新一场") : localizedString("等待房主开下一局")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let regional = result.regional {
                    let winners = regional.wins.map(\.winner).reduce(into: [Seat]()) { list, seat in
                        if !list.contains(seat) { list.append(seat) }
                    }
                    let label = regional.wins.isEmpty ? localizedString("流局")
                        : winners.map { displayName($0, viewer: table.viewer, names: names) }
                            .formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
                    banner(label, value: localizedString("\(signed(result.delta(for: table.viewer))) 分"),
                           valueLabel: "你的积分变化", detail: table.ruleset.title)
                } else if let winner = result.winner {
                    let name = displayName(winner, viewer: table.viewer, names: names)
                    let payment = result.source.map { payer in
                        if payer == table.viewer { return localizedString("你付 \(result.points) 分") }
                        return localizedString("\(displayName(payer, viewer: table.viewer, names: names))付 \(result.points) 分")
                    } ?? localizedString("其余三家各付 \(result.points) 分")
                    banner(localizedString("\(name) · \(result.winTitle)"),
                           value: localizedString("\(signed(result.delta(for: table.viewer))) 分"),
                           valueLabel: "你的积分变化", detail: payment)
                } else {
                    banner(localizedString("本局无人胡牌"), value: localizedString("流局"),
                           detail: localizedString("四家积分不变"))
                }

                if let hands = table.settledHands {
                    NavigationLink {
                        SettledHandsReview(table: table, result: result, names: names, hands: hands)
                    } label: {
                        Label("查看手牌", systemImage: "rectangle.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TeaButtonStyle(prominent: false))
                    .accessibilityIdentifier("review-settled-hands")
                }

                if let regional = result.regional {
                    ForEach(Array(regional.wins.enumerated()), id: \.offset) { _, win in
                        let hand = result.displaying(win)
                        winningTiles(for: win.winner, result: hand)
                        scoreGroup(LocalizedStringKey(variantText("variant.form"))) {
                            if regional.wins.count > 1 {
                                Text(displayName(win.winner, viewer: table.viewer, names: names))
                                    .font(.subheadline.weight(.semibold))
                            }
                            if let id = win.importedHandID {
                                Text(id).font(.subheadline.weight(.semibold))
                            }
                            if let number = win.australianHandNumber {
                                Text(australianHandLabel(number)).font(.subheadline.weight(.semibold))
                            }
                            ForEach(Array(win.lines.enumerated()), id: \.offset) { index, line in
                                let value = line.value.formatted(.number.locale(GameLanguagePreference.shared.locale))
                                let multiplier = line.pattern == .wuhanHardWin || table.ruleset == .nanchang
                                    || (table.ruleset == .xiamen && index == win.lines.count - 1)
                                let amount = line.pattern == .britishDoubles || line.pattern == .wrightDoubles ? "×\(1 << line.value)"
                                    : multiplier ? "×\(value)" : value
                                scoreRow(variantText("pattern.\(line.pattern.rawValue)"), amount: amount)
                            }
                            if table.ruleset == .zungJung {
                                let adjustment = win.total - win.lines.reduce(0) { $0 + $1.value }
                                if adjustment < 0 {
                                    scoreRow(variantText("variant.zj.compoundLimit"),
                                             amount: adjustment.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                                        .accessibilityIdentifier("zung-jung-compound-limit")
                                }
                            }
                            scoreRow(variantText(regionalScoreUnit),
                                     amount: win.total.formatted(.number.locale(GameLanguagePreference.shared.locale)),
                                     emphasized: true)
                                .accessibilityIdentifier("regional-score-total")
                        }
                    }
                    if let handValues = regional.handValues {
                        let title = table.ruleset == .australianWA ? "variant.wa.awards" : "variant.nts.handValues"
                        scoreGroup(LocalizedStringKey(variantText(title))) {
                            ForEach(table.seats) { seat in
                                if let value = handValues[seat] {
                                    scoreRow(displayName(seat, viewer: table.viewer, names: names),
                                             amount: value.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                                }
                            }
                        }
                    }
                    if let birds = regional.changshaBirds {
                        scoreGroup(LocalizedStringKey(variantText("variant.cs.birds"))) {
                            ForEach(birds) { bird in
                                let seat = ChangshaScoring.birdSeat(bird.kind, dealer: table.dealer)
                                HStack {
                                    TileFace(kind: bird.kind).frame(width: 24, height: 34)
                                        .accessibilityLabel(bird.kind.spokenName)
                                    Text(displayName(seat, viewer: table.viewer, names: names))
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    if let ura = regional.riichiUraIndicators {
                        scoreGroup(LocalizedStringKey(variantText("variant.riichi.uraIndicator"))) {
                            HStack(spacing: 4) {
                                ForEach(ura) { tile in
                                    TileFace(kind: tile.kind, isRedFive: table.isRedFive(tile))
                                        .frame(width: 24, height: 34)
                                        .accessibilityLabel(table.discardDescription(tile))
                                }
                            }
                        }
                    }
                    if let tenpai = regional.riichiTenpai {
                        scoreGroup(LocalizedStringKey(variantText("variant.riichi.tenpaiResults"))) {
                            ForEach(table.seats) { seat in
                                scoreRow(displayName(seat, viewer: table.viewer, names: names),
                                         amount: variantText(tenpai.contains(seat) ? "variant.riichi.tenpai" : "variant.riichi.noten"))
                                if let tiles = table.revealedTenpaiHands?[seat] {
                                    RevealedTenpaiTiles(tiles: tiles, table: table)
                                }
                            }
                        }
                    }
                    if let uma = regional.riichiUma {
                        scoreGroup(LocalizedStringKey(variantText("variant.riichi.placement"))) {
                            let placedPlayers = table.players.sorted { first, second in
                                (first.score, uma[first.seat, default: 0]) >
                                    (second.score, uma[second.seat, default: 0])
                            }
                            ForEach(placedPlayers) { player in
                                let starting = table.ruleset == .sanma ? 40_000 : 30_000
                                let points = player.score - starting + (uma[player.seat] ?? 0)
                                scoreRow(displayName(player.seat, viewer: table.viewer, names: names), amount: signed(points))
                            }
                            if let deposits = table.riichiDepositPoints, deposits > 0 {
                                scoreRow(variantText("variant.riichi.deposit"), amount: signed(deposits))
                            }
                        }
                    }
                    if let abort = regional.sanmaAbortReason {
                        Text(variantText("pattern.\(abort.rawValue)"))
                            .font(.subheadline.weight(.semibold))
                    }
                    if let points = regional.mcrTablePoints {
                        scoreGroup(LocalizedStringKey(variantText("variant.mcr.tablePoints"))) {
                            ForEach(table.seats) { seat in
                                if let value = points[seat] {
                                    scoreRow(displayName(seat, viewer: table.viewer, names: names),
                                        amount: value.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                                }
                            }
                        }
                    }
                    if let nagashi = regional.sanmaNagashi {
                        scoreGroup(LocalizedStringKey(variantText("variant.sanma.nagashi"))) {
                            ForEach(nagashi) { seat in
                                Text(displayName(seat, viewer: table.viewer, names: names))
                            }
                        }
                    }
                    if let horse = regional.guangdongHorse, let seat = regional.guangdongHorseSeat {
                        scoreGroup(LocalizedStringKey(variantText("variant.gd.horse"))) {
                            HStack(spacing: 10) {
                                TileFace(kind: horse.kind).frame(width: 25, height: 35)
                                scoreRow(variantText("variant.gd.horseSeat"),
                                         amount: displayName(seat, viewer: table.viewer, names: names))
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("guangdong-horse-result")
                        }
                    }
                    if let balances = table.hongKongModernBalances, !balances.isEmpty {
                        scoreGroup(LocalizedStringKey(variantText("variant.hk16.balances"))) {
                            ForEach(balances) { balance in
                                let from = displayName(balance.debtor, viewer: table.viewer, names: names)
                                let to = displayName(balance.creditor, viewer: table.viewer, names: names)
                                scoreRow("\(from) → \(to)",
                                         amount: balance.amount.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                                if table.moves.contains(.cutHongKongDrag(creditor: balance.creditor)),
                                   balance.debtor == table.viewer {
                                    Button { cutHongKongDrag(balance.creditor) } label: {
                                        Text(variantText("variant.hk16.cutDrag")).frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(TeaButtonStyle(prominent: false))
                                    .disabled(paused)
                                    .accessibilityHint(to)
                                    .accessibilityIdentifier("hong-kong-cut-drag-\(balance.creditor.id)")
                                }
                            }
                        }
                        .accessibilityIdentifier("hong-kong-drag-balances")
                    }
                    if let adjustments = regional.adjustments {
                        scoreGroup("本局积分变化") {
                            ForEach(Array(adjustments.enumerated()), id: \.offset) { _, payment in
                                let from = displayName(payment.payer, viewer: table.viewer, names: names)
                                let to = displayName(payment.receiver, viewer: table.viewer, names: names)
                                scoreRow("\(variantText("transfer.\(payment.reason.rawValue)")) · \(from) → \(to)",
                                         amount: payment.amount.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                            }
                        }
                    }
                } else if let winner = result.winner {
                    winningTiles(for: winner)
                    scoreGroup("每份得分") {
                        ForEach(result.lines) { line in
                            scoreRow(line.localizedTitle, amount: line.points.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                        }
                        scoreRow(localizedString("每份合计"), amount: result.points.formatted(.number.locale(GameLanguagePreference.shared.locale)), emphasized: true)
                            .accessibilityIdentifier("score-total")
                    }
                }

                scoreGroup("本局积分变化") {
                    ForEach(table.seats) { seat in
                        let delta = result.delta(for: seat)
                        scoreRow(localizedString("\(table.wind(for: seat).localizedWindName) · \(displayName(seat, viewer: table.viewer, names: names))"),
                                 amount: signed(delta), color: delta == 0 ? TeaTheme.muted : delta > 0 ? TeaTheme.gain : TeaTheme.loss)
                    }
                }
                scoreGroup(table.matchFinished ? "全场结算" : "当前积分") {
                    ForEach(table.players.sorted { ($0.score, -$0.seat.id) > ($1.score, -$1.seat.id) }) { player in
                        scoreRow(displayName(player.seat, viewer: table.viewer, names: names),
                                 amount: signed(player.score))
                    }
                }
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: TeaTheme.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                if let advanceDetail { Text(advanceDetail).font(.caption).foregroundStyle(TeaTheme.muted) }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button("返回牌桌", action: returnToTable)
                        .buttonStyle(TeaButtonStyle(prominent: false))
                        .accessibilityIdentifier("return-to-table")
                    if canAdvance && !paused {
                        Button(action: next) {
                            let nextLabel = table.matchFinished ? localizedString("新开一场") : localizedString("下一局")
                            Text(advanceTitle ?? nextLabel).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TeaButtonStyle())
                        .accessibilityIdentifier("next-hand")
                    } else {
                        Text(waitMessage)
                            .font(.footnote).foregroundStyle(TeaTheme.muted)
                            .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget)
                    }
                }
            }
            .padding(.horizontal, TeaTheme.gutter)
            .padding(.vertical, 8)
            .frame(maxWidth: TeaTheme.contentWidth)
            .frame(maxWidth: .infinity)
            .teaFooter()
        }
        .modifier(HingeSafeContent())
    }

    private var regionalScoreUnit: String {
        switch table.ruleset {
        case .sichuanBloodBattle: "variant.baseValue"
        case .sichuanBloodFlow: "variant.flow.perPayer"
        case .taiwanese16: "variant.tai"
        case .zungJung: "variant.zj.handValue"
        case .shanghaiKnocking: "variant.flow.perPayer"
        case .dutchNTS: "variant.nts.handValue"
        case .hangzhou: "variant.hz.multiplier"
        case .tianjin: "variant.flow.perPayer"
        case .harbin: "variant.hz.multiplier"
        case .changsha: "variant.baseValue"
        case .riichi, .sanma: "variant.riichi.baseValue"
        case .filipinoManila: "variant.flow.perPayer"
        case .australianWA: "variant.wa.awards"
        case .xiamen, .guangdongPushDown: "variant.flow.perPayer"
        case .nanchang: "variant.nc.received"
        case .wuhan: "variant.baseValue"
        case .mcr: "variant.mcr.fan"
        case .ningbo: "variant.tai"
        case .vietnameseClassical: "variant.vn.phan"
        case .britishClassical, .americanNMJL, .wrightPatterson: "variant.gb.handValue"
        default: "variant.faan"
        }
    }

    private func winningTiles(for winner: Seat, result hand: RoundResult? = nil) -> some View {
        let shownResult = hand ?? result
        return scoreGroup(shownResult.isEightFlowersOnly ? LocalizedStringKey(shownResult.winTitle) : "胡牌的牌组") {
            WinningGroups(table: table, result: shownResult, winner: winner, boardSize: nil)
        }
    }

    private func banner(_ title: String, value: String, valueLabel: LocalizedStringKey? = nil, detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if let valueLabel { Text(valueLabel).font(.caption).foregroundStyle(TeaTheme.feltInk) }
            Text(value)
                .font(TeaTheme.display.monospacedDigit())
                .foregroundStyle(TeaTheme.brass)
            Text(detail).font(.footnote)
        }
        .foregroundStyle(TeaTheme.feltInk)
        .frame(maxWidth: .infinity)
        .padding(20)
        .modifier(Felt(inlaid: true))
        .accessibilityElement(children: .combine)
    }

    private func scoreGroup<Rows: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
                .foregroundStyle(TeaTheme.brass)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
        .padding(12)
        .teaPanel()
    }

    private func scoreRow(_ label: String, amount: String, color: Color = TeaTheme.ink,
                          emphasized: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Text(amount)
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(color)
        }
        .font(.subheadline.weight(emphasized ? .semibold : .regular))
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private extension RoundResult.Line {
    var localizedTitle: String {
        switch kind {
        case .base:
            localizedString(.init("score.base", defaultValue: "基础分", table: "Score"))
        case .flowers(let count):
            localizedString(.init("score.flowers", defaultValue: "花牌（\(count) 张）", table: "Score"))
        case .openKong:
            localizedString(.init("score.openKong", defaultValue: "明杠", table: "Score"))
        case .concealedKong:
            localizedString(.init("score.concealedKong", defaultValue: "暗杠", table: "Score"))
        case .dealerStreak:
            localizedString(.init("score.dealerStreak", defaultValue: "连庄", table: "Score"))
        case .fullBloom(let count):
            localizedString(.init("score.fullBloom", defaultValue: "满花（\(count) 组）", table: "Score"))
        case .goldTiles(let count):
            localizedString(.init("score.goldTiles", defaultValue: "金牌（\(count) 张）", table: "Score"))
        case .robGold: WinPattern.robGold.localizedTitle
        case .threeGold: WinPattern.threeGold.localizedTitle
        case .goldenPair: WinPattern.goldenPair.localizedTitle
        case .pureSuit: WinPattern.pureSuit.localizedTitle
        case .singleFlower:
            localizedString(.init("score.singleFlower", defaultValue: "独花", table: "Score"))
        case .legacyGoldenPair:
            localizedString(.init("score.legacyGoldenPair", defaultValue: "金对", table: "Score"))
        case .goldenDragon:
            localizedString(.init("score.goldenDragon", defaultValue: "金龙", table: "Score"))
        case .allSequences:
            localizedString(.init("score.allSequences", defaultValue: "平胡", table: "Score"))
        case .heavenlyWin:
            localizedString(.init("score.heavenlyWin", defaultValue: "天胡", table: "Score"))
        case .earthlyWin:
            localizedString(.init("score.earthlyWin", defaultValue: "地胡", table: "Score"))
        case nil:
            name
        }
    }
}

@MainActor
extension WinPattern {
    var localizedTitle: String {
        switch self {
        case .robGold: localizedString(.init("score.robGold", defaultValue: "抢金", table: "Score"))
        case .threeGold: localizedString(.init("score.threeGold", defaultValue: "三金倒", table: "Score"))
        case .goldenPair: localizedString(.init("score.goldenPair", defaultValue: "金雀（金对）", table: "Score"))
        case .pureSuit: localizedString(.init("score.pureSuit", defaultValue: "清一色", table: "Score"))
        }
    }
}

private struct SettledHandsReview: View {
    let table: TableState
    let result: RoundResult
    let names: [Seat: String]
    let hands: [Seat: [Tile]]
    @State private var seat: Seat

    init(table: TableState, result: RoundResult, names: [Seat: String], hands: [Seat: [Tile]]) {
        self.table = table
        self.result = result
        self.names = names
        self.hands = hands
        _seat = State(initialValue: result.winner ?? table.viewer)
    }

    private var selectedWin: RoundResult? {
        guard table.ruleset != .sichuanBloodFlow else { return nil }
        if let win = result.regional?.wins.first(where: { $0.winner == seat }) { return result.displaying(win) }
        return result.winner == seat ? result : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("座位", selection: $seat) {
                    ForEach(table.seats) { seat in
                        Text(table.wind(for: seat).localizedWindAbbreviation)
                            .accessibilityLabel("\(table.wind(for: seat).localizedWindName)风，\(displayName(seat, viewer: table.viewer, names: names))")
                            .tag(seat)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settled-seat-picker")

                VStack(alignment: .leading, spacing: 12) {
                    Text("\(table.wind(for: seat).localizedWindName)风 · \(displayName(seat, viewer: table.viewer, names: names))")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("settled-seat-name")
                    if let selectedWin {
                        Text("\(selectedWin.winTitle) · \(signed(result.delta(for: seat))) 分")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TeaTheme.brass)
                    }
                    Text("手牌").font(.subheadline.weight(.semibold))
                    tileGrid(hands[seat] ?? [])
                        .accessibilityIdentifier("settled-hand-\(seat.id)")

                    if let player = table.players.first(where: { $0.seat == seat }) {
                        if !player.melds.isEmpty {
                            Text("牌组").font(.subheadline.weight(.semibold))
                            ForEach(player.melds) { meld in
                                MeldTiles(meld: meld, width: 36, redFiveIDs: Set(meld.tiles.filter(table.isRedFive).map(\.id)))
                            }
                        }
                        if let flowers = player.exposedFlowers, !flowers.isEmpty {
                            Text("花牌").font(.subheadline.weight(.semibold))
                            tileGrid(flowers)
                        }
                    }
                }
                .padding(12)
                .teaPanel()
            }
            .padding(TeaTheme.gutter)
            .frame(maxWidth: TeaTheme.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .modifier(HingeSafeContent())
        .teaBackdrop()
        .navigationTitle("手牌回顾")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tileGrid(_ tiles: [Tile]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
            ForEach(tiles) { tile in
                let winning = tile.id == selectedWin?.winningTile?.id
                let gold = table.isGold(tile)
                let spoken = table.discardDescription(tile)
                TileFace(kind: tile.kind, gold: gold, selected: winning, isRedFive: table.isRedFive(tile))
                    .frame(width: 36, height: 36 / TileFace.artworkAspectRatio)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(winning ? localizedString("\(spoken)，胡牌") : spoken)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

@MainActor
private func signed(_ delta: Int) -> String {
    if delta > 0 { return "+\(delta.formatted(.number.locale(GameLanguagePreference.shared.locale)))" }
    if delta < 0 { return "−\(delta.magnitude.formatted(.number.locale(GameLanguagePreference.shared.locale)))" }
    return delta.formatted(.number.locale(GameLanguagePreference.shared.locale))
}

struct WinningHandReveal<SeatDetails: View>: View {
    @Environment(\.boardStyle) private var board
    let table: TableState
    let result: RoundResult
    let winner: Seat
    let name: String
    let width: CGFloat
    let seatDetails: () -> SeatDetails

    init(table: TableState, result: RoundResult, winner: Seat, name: String, width: CGFloat,
         @ViewBuilder seatDetails: @escaping () -> SeatDetails = { EmptyView() }) {
        self.table = table
        self.result = result
        self.winner = winner
        self.name = name
        self.width = width
        self.seatDetails = seatDetails
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            winnerTitle
                            winnerGain
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        VStack(spacing: 3) {
                            winnerTitle
                            winnerGain
                        }
                    }
                    WinningGroups(table: table, result: result, winner: winner,
                                  boardSize: CGSize(width: width, height: geometry.size.height))
                    seatDetails()
                }
                .padding(.vertical, 3)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("winning-hand-scroll")
        }
        .frame(width: width)
    }

    private var winnerTitle: some View {
        Text("\(name) · \(result.winTitle)")
            .font(width >= 300 ? .headline : .caption.weight(.bold))
            .foregroundStyle(board.accent)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("winning-hand-reveal")
    }

    private var winnerGain: some View {
        Text("\(signed(result.delta(for: winner))) 分")
            .font(.caption.monospacedDigit().weight(.semibold))
            .foregroundStyle(board.accent)
            .accessibilityIdentifier("winning-gain")
    }
}

private struct WinningGroups: View {
    let table: TableState
    let result: RoundResult
    let winner: Seat
    let boardSize: CGSize?

    @Environment(\.boardStyle) private var board
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var captionHeight: CGFloat = 13

    private var accent: Color { boardSize == nil ? TeaTheme.brass : board.accent }
    private var accentInk: Color { boardSize == nil ? TeaTheme.brassInk : board.accentInk }
    private var ink: Color { boardSize == nil ? TeaTheme.feltInk : board.ink }
    private var muted: Color { boardSize == nil ? TeaTheme.muted : board.muted }
    private var surface: Color { boardSize == nil ? TeaTheme.feltDark : board.seatSurface }

    var body: some View {
        let labels = result.patterns.filter { $0 != .robGold && $0 != .threeGold }
        VStack(alignment: boardSize == nil ? .leading : .center, spacing: 5) {
            if !labels.isEmpty {
                Text(labels.map(\.localizedTitle).joined(separator: " · "))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("winning-patterns")
            }
            revealedGroups
        }
    }

    @ViewBuilder private var revealedGroups: some View {
        let melds = table.players.first { $0.seat == winner }?.melds ?? []
        if result.patterns == [.threeGold] {
            VStack(alignment: boardSize == nil ? .leading : .center, spacing: 6) {
                Text("自摸时集齐三张金，直接胡牌")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("three-gold-explanation")
                HStack(spacing: 4) {
                    ForEach(result.winningHand.filter(table.isGold)) { tile in
                        revealedTile(tile, represents: nil, width: 28, compact: boardSize != nil)
                    }
                }
            }
        } else if let groups = WinningHand.groups(for: result, melds: melds, gold: table.gold?.kind) {
            let gap: CGFloat = 4
            let compact = boardSize != nil
            let wideReveal = (boardSize?.width ?? 0) >= 300
            let labelWidth: CGFloat = typeSize.isAccessibilitySize && wideReveal ? 56 : 25
            let longest = CGFloat(groups.map { $0.members.count }.max() ?? 4)
            let minimum: CGFloat = max(wideReveal ? (typeSize.isAccessibilitySize ? 230 : 150) : 90,
                                       longest > 4 ? 14 * longest + 41 : 0)
            let columns = boardSize.map { max(1, Int(($0.width + gap) / (minimum + gap))) } ?? 1
            let cardWidth = boardSize.map { ($0.width + gap) / CGFloat(columns) - gap } ?? 152
            let largest = longest
            let roomForTiles = cardWidth - (compact ? labelWidth : 0) - 11 - 2 * (largest - 1)
            let heightLimit = boardSize.map { boardTileWidth(height: $0.height, groups: groups, columns: columns, gap: gap) }
            let maximumTileWidth: CGFloat = wideReveal ? 44 : compact ? 26 : 29
            let heightBasedWidth = typeSize.isAccessibilitySize && wideReveal ? maximumTileWidth : heightLimit ?? 29
            let tileWidth = max(12, min(heightBasedWidth, maximumTileWidth, roomForTiles / largest))
            let grid = [GridItem(.adaptive(minimum: compact ? minimum : typeSize.isAccessibilitySize ? 230 : 152),
                                 spacing: gap, alignment: .topLeading)]

            VStack(alignment: compact ? .center : .leading, spacing: 5) {
                if let caption = groupCaption(groups) {
                    Text(caption).font(compact ? .caption2 : .footnote).foregroundStyle(muted)
                }
                LazyVGrid(columns: grid, alignment: .leading, spacing: gap) {
                    ForEach(groups) { group in
                        groupCard(group, tileWidth: tileWidth, labelWidth: labelWidth, compact: compact)
                    }
                }
            }
        } else {
            // Some older snapshots only have the recorded tiles.
            let tiles = result.winningHand.filter { $0.id != result.winningTile?.id } +
                [result.winningTile].compactMap { $0 }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 21), spacing: 2)], spacing: 2) {
                ForEach(tiles) { tile in
                    revealedTile(tile, represents: nil, width: 21, compact: boardSize != nil)
                }
            }
            ForEach(melds) { meld in
                MeldTiles(meld: meld, width: 21, redFiveIDs: Set(meld.tiles.filter(table.isRedFive).map(\.id)))
                    .accessibilityIdentifier("revealed-meld-\(meld.id)")
            }
        }
    }

    private func groupCaption(_ groups: [WinningHand.Group]) -> String? {
        if let win = result.regional?.wins.first(where: { $0.winner == winner }),
           let number = win.australianHandNumber { return australianHandLabel(number) }
        if groups.count == 7, groups.allSatisfy({ $0.kind == .pair }) {
            return variantText("variant.groups.sevenPairs")
        }
        guard !groups.contains(where: { $0.kind == .special }), groups.count(where: { $0.kind == .pair }) == 1 else {
            return nil
        }
        switch groups.count {
        case 5: return variantText("variant.groups.four")
        case 6: return localizedString("五组牌和一对将牌")
        default: return nil
        }
    }

    private func boardTileWidth(height: CGFloat, groups: [WinningHand.Group], columns: Int, gap: CGFloat) -> CGFloat {
        let rows = CGFloat((groups.count + columns - 1) / columns)
        let rowsWithSubstitutions = stride(from: 0, to: groups.count, by: columns).filter { start in
            groups[start..<min(start + columns, groups.count)].contains { group in
                group.members.contains { $0.represents != nil }
            }
        }.count
        let labels = captionHeight * 2 + 15 + CGFloat(rowsWithSubstitutions) * (captionHeight + 2)
        let padding = rows * 6 + (rows - 1) * gap
        return max(15, (height - labels - padding) / rows * TileFace.artworkAspectRatio)
    }

    private func groupCard(_ group: WinningHand.Group, tileWidth: CGFloat, labelWidth: CGFloat, compact: Bool) -> some View {
        let completesHand = group.members.contains { $0.id == result.winningTile?.id }
        let replacements = group.members.compactMap { member in
            member.represents.map { localizedString("\(member.tile.kind.spokenName)当\($0.spokenName)") }
        }
        let shape = RoundedRectangle(cornerRadius: 5)
        let layout = compact ? AnyLayout(HStackLayout(spacing: 3)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
        return VStack(alignment: .leading, spacing: 2) {
            layout {
                Text(compact ? group.kind.compactLabel : group.kind.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(completesHand ? accent : ink)
                    .lineLimit(compact ? 1 : nil)
                    .minimumScaleFactor(0.7)
                    .frame(width: compact ? labelWidth : nil, alignment: .leading)
                    .accessibilityHidden(true)
                HStack(spacing: 2) {
                    ForEach(group.members) { member in
                        revealedTile(member.tile, represents: member.represents, width: tileWidth, compact: compact)
                    }
                }
            }
            if !replacements.isEmpty {
                Text(replacements.joined(separator: " · "))
                    .font(compact ? .caption2 : .caption)
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface, in: shape)
        .overlay { if completesHand { shape.strokeBorder(accent.opacity(0.7)) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.kind.label)
        .accessibilityIdentifier(group.accessibilityID)
    }

    private func revealedTile(_ tile: Tile, represents: TileKind?, width: CGFloat, compact: Bool) -> some View {
        let winning = tile.id == result.winningTile?.id
        let gold = table.isGold(tile)
        let tileName = table.discardDescription(tile)
        let role = winning ? localizedString("用这张牌胡牌，\(tileName)") : tileName
        let spokenLabel = represents.map { localizedString("\(role)，当作\($0.spokenName)") } ?? role
        return TileFace(kind: tile.kind, gold: gold, selected: winning, isRedFive: table.isRedFive(tile),
                        representedFace: table.ruleset.isFuzhou ? nil : represents)
            .frame(width: width, height: width / TileFace.artworkAspectRatio)
            .overlay(alignment: .bottomTrailing) {
                if winning {
                    Text(localizedString(.init("winningTile.badge", defaultValue: "胡")))
                        .font(.system(size: compact ? 8 : 9, weight: .bold))
                        .foregroundStyle(accentInk)
                        .padding(.horizontal, 2)
                        .background(accent, in: RoundedRectangle(cornerRadius: 2))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
            .accessibilityIdentifier(winning ? "revealed-winning-tile" : "revealed-tile-\(tile.id)")
    }
}

private extension WinningHand.Group {
    var accessibilityID: String {
        switch kind {
        case .meld: "revealed-meld-\(id)"
        case .pair: "winning-pair"
        case .sequence, .triplet, .special: "winning-set-\(id)"
        }
    }
}

@MainActor
private extension WinningHand.Group.Kind {
    var label: String {
        switch self {
        case .pair: localizedString("将牌")
        case .sequence: localizedString("顺子")
        case .triplet: localizedString("刻子")
        case .special: variantText("variant.wa.specialSet")
        case .meld(let kind): kind.label
        }
    }

    var compactLabel: String {
        switch self {
        case .pair, .special: label
        case .sequence: localizedString(.init("winningGroup.sequence.short", defaultValue: "顺子"))
        case .triplet: localizedString(.init("winningGroup.triplet.short", defaultValue: "刻子"))
        case .meld(let kind): kind.actionLabel
        }
    }
}

@MainActor
extension RoundResult {
    var winTitle: String {
        let lines = regional?.wins.first(where: { $0.winner == winner })?.lines ?? []
        if let immediate = lines.first(where: {
            $0.pattern == .manilaPopEye || $0.pattern == .malaysianOpeningFei || $0.pattern == .malaysianSevenRobs
                || $0.pattern == .xiamenThreeGold || $0.pattern == .hkRobbingAFlower
        }) {
            return variantText("pattern.\(immediate.pattern.rawValue)")
        }
        if isEightFlowersOnly {
            let seven = regional?.wins.first { $0.winner == winner }?.lines.contains { $0.pattern == .sevenFlowers } == true
            return variantText(seven ? "pattern.sevenFlowers" : "pattern.eightFlowers")
        }
        return patterns.contains(.threeGold) ? WinPattern.threeGold.localizedTitle : kind?.label ?? localizedString("胡")
    }
}

@MainActor
extension WinKind {
    var label: String {
        switch self {
        case .selfDraw: localizedString("自摸")
        case .discard: localizedString("接炮胡")
        case .robGold: WinPattern.robGold.localizedTitle
        }
    }
}
