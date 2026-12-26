import FuzhouAccess
import FuzhouCore
import SwiftUI
import UIKit

struct FlowerHighlights {
    private var deadlines: [Tile.ID: ContinuousClock.Instant] = [:]

    var tiles: Set<Tile.ID> { Set(deadlines.keys) }
    var nextExpiry: ContinuousClock.Instant? { deadlines.values.min() }

    mutating func reveal(_ tiles: Set<Tile.ID>, at time: ContinuousClock.Instant) {
        expire(at: time)
        let expiry = time.advanced(by: .milliseconds(900))
        for tile in tiles { deadlines[tile] = expiry }
    }

    mutating func expire(at time: ContinuousClock.Instant) {
        deadlines = deadlines.filter { $0.value > time }
    }
}

// Size the board and rack in real layout points so drag locations, animation
// anchors and hit targets stay in the same coordinate space after resizing.
struct TableLayout {
    static let macWindow = CGSize(width: 1_920, height: 1_280)
    let width: CGFloat
    let height: CGFloat
    let overviewWidth: CGFloat
    let maximumCellWidth: CGFloat
    let bottomPadding: CGFloat
    var showsOverview: Bool { overviewWidth > 0 }
    var tableWidth: CGFloat { showsOverview ? width - overviewWidth - 12 : width }

    init(size: CGSize, onMac: Bool) {
        let landscape = size.width > size.height
        let overview = (landscape || onMac) && size.width >= 1_050
        let available = size.width - 2 * TeaTheme.tableGutter
        if onMac {
            width = min(available, Self.macWindow.width - 2 * TeaTheme.tableGutter)
            height = min(size.height - 8, Self.macWindow.height - 8, max(842, width * 1.1))
            overviewWidth = overview ? min(320, width * 0.21) : 0
            maximumCellWidth = min(88, max(56, height * 0.075))
            bottomPadding = 0
        } else {
            width = min(available, overview ? 1_280 : 940)
            height = min(size.height - 8, 842)
            overviewWidth = overview ? min(264, width * 0.21) : 0
            maximumCellWidth = 56
            bottomPadding = landscape ? 0 : min(96, size.height - height)
        }
    }
}

struct MatchView<Session: MatchSession>: View {
    let session: Session
    let access: GameAccess
    var incomingRoomInvitationID: UUID? = nil
    @State private var purchaseReason: AccessReason?
    @State private var tablePurchaseReason: AccessReason?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.boardStyle) private var boardStyle
    @Environment(\.tileMaterial) private var tileMaterial
    @ScaledMetric(relativeTo: .caption2) private var drawCaptionHeight = 15.0
    @ScaledMetric(relativeTo: .subheadline) private var primaryControlWidth = 80.0
    @AppStorage("practice.haptics.enabled") private var hapticsEnabled = true
    @AppStorage("table.sound.enabled") private var soundEnabled = true
    @AppStorage("table.sound.nearbyOwnMovesOnly") private var nearbyOwnMovesOnly = true
    @State private var selectedID: Tile.ID?
    @State private var exchangeSelection: Set<Tile.ID> = []
    @State private var inspectedSeat: Seat?
    @State private var showsHistory = false
    @State private var showsSettings = false
    @State private var guideLesson: RuleLesson?
    @State private var showsScorecard = false
    @State private var emphasizedWinner: Seat?
    @State private var openingStage = OpeningDeal.Stage.shuffle(nil)
    @State private var openingAnimationRound: Int?
    @State private var openingSkipStarted: ContinuousClock.Instant?
    @State private var audio = TableAudio()
    @State private var touch = TableTouch()
    @State private var observedDiscard: TableDiscard?
    @State private var drawCue: DrawCue?
    @State private var drawFlight: DrawPickup.Flight?
    @State private var flowerHighlights = FlowerHighlights()
    @State private var pendingThrow: PendingThrow?
    @State private var discardFlight: DiscardFlight.Motion?
    @State private var offeredTileFrame: OfferedTileFrame?
    @State private var claimFlight: DiscardFlight.Motion?
    @State private var presentedClaimFlightID: UUID?
    @State private var arranging = false
    @State private var arrangementSelection: Tile.ID?
    @State private var rackFrame = CGRect.zero
    @State private var restrictedDiscard: RestrictedDiscard?
    @State private var meldPreview: MeldPreview?
    @AccessibilityFocusState(for: .voiceOver) private var previewFocus: PreviewFocus?
    @State private var pendingPreviewFocus: PreviewFocus?
    @State private var robGoldChoice: RobGoldChoice?

    private var opening: Int? { session.openingRound }
    private var active: Bool { scenePhase == .active && !session.paused }
    private var computerTurnReady: Bool { active && opening == nil && !showsSettings }
    private var playsHaptics: Bool {
        hapticsEnabled && active && !showsScorecard && !showsHistory && !showsSettings && guideLesson == nil
    }
    private var feedbackProfile: TableFeedbackProfile {
        TableFeedbackProfile(tile: tileMaterial.material, surface: boardStyle.surface)
    }
    private var dealStage: OpeningDeal.Stage? {
        guard let opening else { return nil }
        return openingAnimationRound == opening ? openingStage : .shuffle(nil)
    }
    private var showsGoldIndicator: Bool { dealStage?.showsGold ?? true }

    private var presentedTable: some View {
        Group {
            if let table = session.table {
                board(table).accessibilityHidden(showsScorecard)
            }
        }
        .teaBackdrop()
        .background {
            if #available(iOS 26.0, *) {
                TableEdgeBackSwipe()
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .navigationTitle(Text(verbatim: localizedString("牌桌")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { guideLesson = contextualLesson } label: {
                    Label("玩法", systemImage: "questionmark.circle").labelStyle(.iconOnly)
                }
                .accessibilityIdentifier("table-rules")
            }
            if opening == nil, session.table?.result == nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(arranging ? localizedString("完成") : localizedString("理牌"),
                           systemImage: arranging ? "checkmark" : "hand.draw") {
                        arranging.toggle()
                        arrangementSelection = nil
                        meldPreview = nil
                        robGoldChoice = nil
                    }
                    .disabled(session.table?.hand.isEmpty != false)
                    .accessibilityIdentifier("rack-arrange")
                    .accessibilityHint(arranging ? localizedString("结束理牌，回到对局")
                                       : localizedString("拖动手牌可以调整顺序"))
                }
            }
            if opening == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("出牌记录", systemImage: "square.grid.3x3") { showsHistory = true }
                        .accessibilityIdentifier("table-history")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("设置", systemImage: "gearshape") {
                    audio.stop()
                    showsSettings = true
                }
                .disabled(opening != nil)
                .accessibilityIdentifier("table-settings")
            }
        }
        .modifier(TableToolbarPlacement())
        .fullScreenCover(isPresented: $showsScorecard) { scorecard }
        .sheet(isPresented: $showsSettings) { SettingsView(access: access).mahjongPresentationLanguage() }
        .sheet(item: $tablePurchaseReason) { PurchaseSheet(reason: $0, access: access) }
        .sheet(isPresented: $showsHistory) {
            if let table = session.table { TableHistory(table: table, names: names) }
        }
        .sheet(item: $guideLesson) { lesson in
            NavigationStack {
                RuleGuide(startingAt: lesson, showsCloseButton: true,
                          ruleset: session.table?.ruleset ?? .legacy, houseRules: session.table?.houseRules,
                          resetsStreakOnPassingDraw: session.table?.resetsStreakOnPassingDraw == true,
                          australianUsedHands: session.table?.australianUsedHands)
            }
            .mahjongPresentationLanguage()
        }
        .alert(restrictedDiscard?.title ?? "",
               isPresented: Binding(get: { restrictedDiscard != nil }, set: { if !$0 { restrictedDiscard = nil } }),
               presenting: restrictedDiscard) { confirmation in
            Button("取消", role: .cancel) { restrictedDiscard = nil }
            Button(confirmation.action, role: .destructive) {
                if session.revision == confirmation.revision {
                    commit(.discard(confirmation.tile.id), throwFrom: confirmation.source)
                }
            }
            .accessibilityIdentifier(confirmation.effect == .tianjin ? "confirm-tianjin-wildcard-discard" : "confirm-gold-discard")
        } message: { confirmation in
            Text(confirmation.message)
        }
    }

    var body: some View {
        presentedTable
        .task(id: OpeningRun(round: opening, active: active && !showsScorecard, reduceMotion: reduceMotion)) {
            guard let opening, active, !showsScorecard else { return }
            await performOpening(opening)
        }
        .task(id: feedbackProfile) {
            if soundEnabled { audio.prepare(for: feedbackProfile) }
            if playsHaptics { touch.prepare(for: feedbackProfile) }
        }
        .task(id: TurnState(revision: session.revision, ready: computerTurnReady)) {
            guard !session.managesComputerTurns, computerTurnReady, session.computerHasMove else { return }
            let delay = switch (session.table?.step, reduceMotion) {
            // Leave room for a claim landing and the following draw animation.
            case (.turn, false): Int.random(in: 950...1050)
            case (.turn, true): Int.random(in: 430...600)
            default: Int.random(in: 220...360)
            }
            do { try await Task.sleep(for: .milliseconds(delay)) }
            catch { return }
            guard !Task.isCancelled, computerTurnReady else { return }
            await session.advanceComputer()
        }
        .task(id: drawCue?.id) {
            drawFlight = nil
            guard let drawCue else { return }
            await performDraw(drawCue)
        }
        .task(id: flowerHighlights.nextExpiry) { [expiry = flowerHighlights.nextExpiry] in
            guard let expiry else { return }
            let clock = ContinuousClock()
            do { try await clock.sleep(until: expiry) }
            catch { return }
            guard !Task.isCancelled else { return }
            flowerHighlights.expire(at: clock.now)
        }
        .task(id: emphasizedWinner) {
            guard emphasizedWinner != nil else { return }
            do { try await Task.sleep(for: .milliseconds(180)) }
            catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.32)) { emphasizedWinner = nil }
        }
        .task(id: pendingThrow) {
            guard let pendingThrow else { return }
            do { try await Task.sleep(for: .seconds(1.5)) }
            catch { return }
            if self.pendingThrow == pendingThrow { self.pendingThrow = nil }
        }
        .task(id: discardFlight) {
            guard let discardFlight else { return }
            do { try await Task.sleep(for: .seconds(0.7)) }
            catch { return }
            finishDiscardLanding(discardFlight)
        }
        .task(id: claimFlight) {
            guard let claimFlight else { return }
            do { try await Task.sleep(for: .seconds(0.7)) }
            catch { return }
            finishClaimLanding(claimFlight)
        }
        .onChange(of: session.table) { before, after in
            pendingPreviewFocus = nil
            if after?.step != .exchangeTiles || before?.roundNumber != after?.roundNumber
                || before?.viewer != after?.viewer || before?.goulashExchangePass != after?.goulashExchangePass
                || before?.americanCharlestonStage != after?.americanCharlestonStage {
                exchangeSelection.removeAll()
            }
            guard let before, let after else {
                meldPreview = nil
                return
            }
            if let meldPreview, before.roundNumber != after.roundNumber || before.step != after.step ||
                before.current != after.current || before.offeredTile != after.offeredTile ||
                !meldPreview.options.allSatisfy(after.moves.contains) {
                self.meldPreview = nil
            }
            if before.roundNumber != after.roundNumber || before.gold != after.gold || after.step != .opening ||
                before.robGoldDiscardIDs != after.robGoldDiscardIDs || !after.moves.contains(.win) {
                robGoldChoice = nil
            }
            readTableChange(from: before, to: after)
        }
        .onChange(of: soundEnabled) { _, enabled in
            if !enabled { audio.stop() }
        }
        .onChange(of: playsHaptics) { _, enabled in
            if enabled { touch.prepare(for: feedbackProfile) }
            else { touch.stop() }
        }
        .onChange(of: opening) { _, round in
            if round == nil {
                audio.stop(.shuffle)
                audio.stop(.deal)
                openingAnimationRound = nil
            }
        }
        .onChange(of: active) { _, nowActive in
            if !nowActive {
                audio.stop()
                drawCue = nil
                flowerHighlights = FlowerHighlights()
                restrictedDiscard = nil
                meldPreview = nil
                pendingPreviewFocus = nil
                robGoldChoice = nil
                resetDiscardMotion()
                if let opening { finishOpening(opening) }
            }
        }
        .onDisappear {
            pendingPreviewFocus = nil
            audio.stop()
            touch.stop()
            flowerHighlights = FlowerHighlights()
            resetDiscardMotion()
            if let opening { finishOpening(opening) }
        }
        .onChange(of: session.revision) { _, _ in
            restrictedDiscard = nil
            if let selectedID, let table = session.table,
               !table.moves.contains(.discard(selectedID)), !table.moves.contains(.replaceFlower(selectedID)) {
                self.selectedID = nil
            }
        }
        .onChange(of: incomingRoomInvitationID) { _, deliveryID in
            guard deliveryID != nil else { return }
            showsScorecard = false
            showsHistory = false
            showsSettings = false
            guideLesson = nil
            inspectedSeat = nil
            restrictedDiscard = nil
            purchaseReason = nil
            tablePurchaseReason = nil
        }
        .onChange(of: session.table?.roundNumber) { _, _ in
            closeHandReviewForNewHand()
            resetArrangement()
            emphasizedWinner = nil
        }
        .onChange(of: session.table?.result) { before, result in
            if result == nil { closeHandReviewForNewHand() }
            else {
                resetArrangement()
                if before == nil, UIAccessibility.isVoiceOverRunning, let table = session.table {
                    let message = [status(table), table.discardClaimFeedback?.message].compactMap { $0 }.joined(separator: "\n")
                    AccessibilityNotification.Announcement(message).post()
                }
            }
        }
        .onChange(of: session.table?.hand) { _, hand in
            guard let hand else { return }
            if session.rackOrder != nil {
                let order = orderedHand(hand).map(\.id)
                if order != session.rackOrder { session.rackOrder = order }
            }
            if let arrangementSelection, !hand.contains(where: { $0.id == arrangementSelection }) {
                self.arrangementSelection = nil
            }
        }
    }

    private var scorecard: some View {
        NavigationStack {
            Group {
                if let table = session.table, let result = table.result {
                    MatchResults(table: table, result: result, names: names,
                                 canAdvance: session.canAdvance, paused: session.paused,
                                 advanceTitle: advanceTitle,
                                 advanceDetail: session.players.isEmpty ? access.soloAllowanceText : nil,
                                 returnToTable: { showsScorecard = false }, next: nextHand,
                                 cutHongKongDrag: { send(.cutHongKongDrag(creditor: $0)) })
                }
            }
            .teaBackdrop()
            .navigationTitle("本局结算")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $purchaseReason) { PurchaseSheet(reason: $0, access: access) }
        }
    }

    private func closeHandReviewForNewHand() {
        guard showsScorecard || showsHistory else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showsScorecard = false
            showsHistory = false
        }
    }

    private var advanceTitle: String? {
        if session.players.isEmpty { return access.canBeginSoloHand ? nil : localizedString("解锁后继续单机") }
        return access.canHost ? nil : localizedString("解锁后继续开桌")
    }

    private func nextHand() {
        guard session.canAdvance, !session.paused, session.table?.result != nil else { return }
        access.refreshClock()
        let reason: AccessReason? = if session.players.isEmpty {
            access.canBeginSoloHand ? nil : .solo
        } else {
            access.authorizeHosting() ? nil : .hosting
        }
        if let reason {
            if showsScorecard { purchaseReason = reason }
            else { tablePurchaseReason = reason }
            return
        }
        selectedID = nil
        openingAnimationRound = nil
        session.nextHand()
    }

    private struct TurnState: Equatable { var revision: Int; var ready: Bool }
    private enum PreviewFocus: Hashable { case meldButton(MeldAction), robGoldButton, tile(Tile.ID), heading }
    private enum ActionPreview {
        case meld(MeldPreview)
        case robGold(RobGoldChoice, Tile)
    }
    private struct MeldPreview: Equatable {
        let options: [Move]
        let selected: Move?
        let origin: PreviewFocus

        var highlightedMoves: [Move] { selected.map { [$0] } ?? options }

        func selecting(_ move: Move?) -> Self {
            Self(options: options, selected: move, origin: origin)
        }
    }
    private enum RobGoldChoice: Equatable {
        case choosing, selected(Tile.ID)

        var tileID: Tile.ID? {
            if case .selected(let id) = self { id } else { nil }
        }
    }
    private struct OfferedTileFrame {
        let round: Int
        let tileID: Tile.ID
        let bounds: CGRect
    }
    private var contextualLesson: RuleLesson {
        guard let table = session.table else { return .turn }
        if table.step == .opening { return .gold }
        if table.result != nil || table.moves.contains(.win) { return .winning }
        if table.step == .claim || table.moves.contains(where: {
            if case .meld = $0 { true } else { false }
        }) { return .claims }
        if table.viewerMustSelfDraw { return .gold }
        if let id = activeTile(table),
           let tile = (table.hand + [table.drawn].compactMap { $0 }).first(where: { $0.id == id }),
           table.isGold(tile) { return .gold }
        return .turn
    }
    private struct OpeningRun: Equatable { var round: Int?; var active: Bool; var reduceMotion: Bool }
    private struct RestrictedDiscard {
        enum Effect: Equatable { case fuzhou(alreadyRestricted: Bool), tianjin }
        let tile: Tile
        let revision: Int
        let effect: Effect
        var source: CGRect?

        @MainActor var title: String {
            effect == .tianjin ? variantText("variant.tj.discardPrompt") : localizedString("打出金牌？")
        }

        @MainActor var action: String {
            effect == .tianjin ? variantText("variant.tj.discardAction") : localizedString("打出金牌")
        }

        @MainActor var message: String {
            switch effect {
            case .tianjin: variantText("variant.tj.discardWarning")
            case .fuzhou(true): localizedString("你这局已只能自摸。确定要打出\(tile.kind.spokenName)金牌吗？")
            case .fuzhou(false): localizedString("\(tile.kind.spokenName)是金牌。打出后，这局只能自摸。")
            }
        }
    }

    private struct PendingThrow: Equatable {
        let tileID: Tile.ID
        let source: CGRect
    }
    private enum TableHaptic {
        case selection, contact(TableImpact), gold, win
    }
    private struct DrawCue {
        let id = UUID()
        let seat: Seat
        let contactDelay: Duration
        let fromReserve: Bool
        let replacesFlowers: Bool
    }

    private func performOpening(_ round: Int) async {
        let dealsDealerTile = session.table?.lastDraw?.isOpeningDeal == true
        let rackSize = session.table?.ruleset.rackSize ?? FuzhouMatch.rackSize
        openingAnimationRound = round
        openingStage = .shuffle(reduceMotion ? nil : .now)
        do {
            if reduceMotion {
                playHaptic(.contact(.shuffle))
                play(.shuffle)
                try await Task.sleep(for: .milliseconds(650))
                openingStage = .settled
                play(.deal)
            } else {
                try await performShuffle(round)
                openingStage = .stacking(.now)
                try await Task.sleep(for: .seconds(OpeningDeal.stackingDuration))
                let start = Date.now
                openingStage = .deal(start)
                let clock = ContinuousClock()
                let dealStart = clock.now
                let seatCount = session.table?.seats.count ?? Seat.allCases.count
                let circuit = OpeningDeal.tileInterval * Double(seatCount)
                for pass in 0..<rackSize {
                    let arrival = OpeningDeal.flightDuration + Double(pass) * circuit
                    try await clock.sleep(until: dealStart.advanced(by: .seconds(arrival)))
                    play(.deal)
                }
                if dealsDealerTile {
                    try await clock.sleep(until: dealStart.advanced(by: .seconds(
                        OpeningDeal.dealerArrival(rackSize: rackSize, seatCount: seatCount))))
                    play(.deal)
                } else {
                    try await Task.sleep(for: .milliseconds(280))
                }
            }
            guard let table = session.table else { return }
            for stage in OpeningDeal.Stage.afterDeal(at: table) {
                guard !Task.isCancelled, active, opening == round else { return }
                openingStage = stage
                if case .revealGold = stage {
                    playHaptic(.gold)
                    try await Task.sleep(for: .milliseconds(500))
                } else {
                    try await Task.sleep(for: .milliseconds(350))
                }
            }
        } catch { return }
        guard !Task.isCancelled else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-manual-opening") { return }
        #endif
        finishOpening(round, animateDraw: !dealsDealerTile)
    }

    private func performShuffle(_ round: Int) async throws {
        let clock = ContinuousClock()
        let began = clock.now
        if playsHaptics { touch.prepare(for: feedbackProfile) }
        for (index, sweep) in ShuffleMotion.sweeps.enumerated() {
            try await clock.sleep(until: began.advanced(by: .seconds(sweep.time)))
            guard !Task.isCancelled, active, opening == round else { throw CancellationError() }
            let strongBeat = index.isMultiple(of: 2)
            playHaptic(.contact(strongBeat ? .shuffle : .sweep))
            if strongBeat { play(.shuffle) }
        }
        try await clock.sleep(until: began.advanced(by: .seconds(ShuffleMotion.duration)))
    }

    private func finishOpening(_ round: Int, animateDraw: Bool = false) {
        guard opening == round else { return }
        audio.stop(.shuffle)
        audio.stop(.deal)
        openingAnimationRound = nil
        session.finishOpening(round)
        if animateDraw, let table = session.table, table.step == .turn {
            drawCue = DrawCue(seat: table.current, contactDelay: .zero,
                              fromReserve: table.lastDraw?.fromReserve == true,
                              replacesFlowers: (table.lastDraw?.flowersReplaced ?? 0) > 0)
        }
    }

    private func performDraw(_ cue: DrawCue) async {
        var landed = false
        defer {
            if drawCue?.id == cue.id {
                drawFlight = nil
                drawCue = nil
                if landed, !Task.isCancelled { playDrawHaptic(for: cue) }
            }
        }
        do {
            if cue.contactDelay > .zero { try await Task.sleep(for: cue.contactDelay) }
            guard !Task.isCancelled, active, session.table?.current == cue.seat else { return }
            if reduceMotion {
                landed = true
                return
            }
            drawFlight = .init(fromReserve: cue.fromReserve || cue.replacesFlowers)
            try await Task.sleep(for: .seconds(DrawPickup.duration))
            landed = true
        } catch { return }
    }

    private func playDrawHaptic(for cue: DrawCue) {
        guard opening == nil, !arranging, let table = session.table, table.step == .turn,
              cue.seat == table.viewer, table.current == cue.seat, table.drawn != nil else { return }
        playHaptic(.contact(.draw))
    }

    private func readTableChange(from before: TableState, to after: TableState) {
        guard active, opening == nil, before.roundNumber == after.roundNumber else {
            observedDiscard = nil
            drawCue = nil
            flowerHighlights = FlowerHighlights()
            resetDiscardMotion()
            return
        }
        let pairs = zip(before.players, after.players)
        let discard = changedDiscard(from: before, to: after)
        if let discard {
            observedDiscard = discard
            if let pendingThrow, pendingThrow.tileID == discard.tile.id, discard.seat == after.viewer,
               after.result == nil, !reduceMotion {
                discardFlight = .init(tile: discard.tile, isGold: after.isGold(discard.tile),
                                      globalSource: pendingThrow.source, seat: discard.seat, impact: .discard)
            }
            pendingThrow = nil
        } else if let pendingThrow, !after.moves.contains(.discard(pendingThrow.tileID)) {
            self.pendingThrow = nil
        }
        let meldChange = after.meldChange(since: before)
        let contact = discard != nil || meldChange != nil
        var contactDelay: Duration = contact ? .milliseconds(168) : .zero
        var animatesMeld = false
        if before.step == .claim, let meldChange, let meld = meldChange.meld, let claimed = before.latestDiscard,
           meld.from == claimed.seat, meld.tiles.contains(claimed.tile),
           meld.kind == .chow || meld.kind == .pung || meld.kind == .openKong {
            if after.latestDiscard == nil, discard == nil { observedDiscard = claimed }
            if !reduceMotion, let frame = offeredTileFrame,
               frame.round == before.roundNumber, frame.tileID == claimed.id {
                if discardFlight?.tile.id == claimed.id { discardFlight = nil }
                claimFlight = .init(tile: claimed.tile, isGold: before.isGold(claimed.tile), globalSource: frame.bounds,
                                    seat: meldChange.seat, impact: TableImpact(meld: meld.kind))
                animatesMeld = true
                contactDelay = .seconds(DiscardFlight.duration)
            }
        }
        let replacedFlower = pairs.contains { $1.flowerCount > $0.flowerCount }
        if replacedFlower {
            let flowers = Set(pairs.flatMap { before, after in
                let added = max(0, after.flowerCount - before.flowerCount)
                return (after.exposedFlowers ?? []).suffix(added).map(\.id)
            })
            if !flowers.isEmpty { flowerHighlights.reveal(flowers, at: .now) }
        }
        let winner: Seat?
        if after.ruleset.isSichuan {
            let newWinners = after.players.filter { player in
                guard let prior = before.players.first(where: { $0.seat == player.seat }) else { return false }
                return (player.alreadyWon == true && prior.alreadyWon != true)
                    || (player.bloodFlowWinningTiles?.count ?? 0) > (prior.bloodFlowWinningTiles?.count ?? 0)
            }.map(\.seat)
            winner = newWinners.contains(after.viewer) ? after.viewer : newWinners.first
        } else {
            winner = before.result == nil ? after.result?.winner : nil
        }
        if let winner {
            if !reduceMotion { emphasizedWinner = winner }
            play(.win, by: winner)
            if winner == after.viewer { playHaptic(.win) }
        } else if let meldChange {
            if !animatesMeld {
                playContact(TableImpact(meld: meldChange.kind), seat: meldChange.seat)
            }
        } else if let discard, discardFlight?.tile.id != discard.tile.id {
            playContact(.discard, seat: discard.seat)
        }

        let legacyDraw = after.remaining < before.remaining || (after.drawn != nil && after.drawn != before.drawn) ||
            replacedFlower || meldChange.map { $0.kind != .chow && $0.kind != .pung } == true
        if after.step == .turn, let draw = after.lastDraw, draw != before.lastDraw {
            drawCue = DrawCue(seat: draw.seat, contactDelay: contactDelay, fromReserve: draw.fromReserve,
                              replacesFlowers: draw.flowersReplaced > 0)
        } else if after.step == .turn, after.lastDraw == nil, legacyDraw {
            drawCue = DrawCue(seat: after.current, contactDelay: contactDelay, fromReserve: meldChange != nil,
                              replacesFlowers: replacedFlower)
        } else if before.current != after.current || before.step != after.step || contact {
            drawCue = nil
        }
    }

    private func changedDiscard(from before: TableState, to after: TableState) -> TableDiscard? {
        if let discard = after.discardTimeline?.last, discard.id != before.discardTimeline?.last?.id {
            return discard
        }
        // Older hosts still publish the public discards by player.
        let changed = zip(before.players, after.players).first { $1.discards.count > $0.discards.count }?.1
        guard let changed, let tile = changed.discards.last else { return nil }
        return TableDiscard(seat: changed.seat, tile: tile)
    }

    private func play(_ cue: TableAudio.Cue, by seat: Seat? = nil) {
        guard active, soundEnabled, !showsSettings else { return }
        let isNearby = !session.players.isEmpty
        if isNearby, nearbyOwnMovesOnly {
            guard let seat, seat == session.table?.viewer else { return }
        }
        audio.play(cue, profile: feedbackProfile, volume: isNearby ? 0.64 : 0.85)
    }

    private func playContact(_ impact: TableImpact, seat: Seat) {
        if let sound = impact.sound { play(sound, by: seat) }
        if seat == session.table?.viewer { playHaptic(.contact(impact)) }
    }

    private func finishDiscardLanding(_ flight: DiscardFlight.Motion) {
        guard discardFlight == flight else { return }
        discardFlight = nil
        playContact(flight.impact, seat: flight.seat)
    }

    private func finishClaimLanding(_ flight: DiscardFlight.Motion) {
        guard claimFlight == flight else { return }
        claimFlight = nil
        playContact(flight.impact, seat: flight.seat)
    }

    private func playHaptic(_ cue: TableHaptic) {
        guard playsHaptics else { return }
        switch cue {
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .contact(let impact): touch.play(impact, profile: feedbackProfile)
        case .gold: UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .win: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private var names: [Seat: String] {
        session.table?.settledPlayerNames ?? Dictionary(uniqueKeysWithValues: session.players.map { ($0.seat, $0.name) })
    }

    private func board(_ table: TableState) -> some View {
        GeometryReader { geometry in
            let divisions = FoldRegions.divisions(in: geometry)
            Group {
                #if canImport(SwiftUI, _version: 8.0.85)
                if #available(iOS 27.1, *),
                   FoldRegions.hasInteriorDivision(in: geometry.size, divisions: divisions) {
                    ArrangementView {
                        VStack(spacing: 6) {
                            header(table)
                            tableSurface(table, drawsOnBoard: false, revealInHandPane: table.result?.winner == table.viewer,
                                         usesSeparateHandPane: true)
                        }
                        .padding(TeaTheme.tableGutter)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("table-region")
                    } secondary: {
                        foldedHandPane(table)
                    }
                    .arrangementViewStyle(.split)
                } else {
                    singlePaneBoard(table, size: geometry.size, divisions: divisions)
                }
                #else
                singlePaneBoard(table, size: geometry.size, divisions: divisions)
                #endif
            }
            .overlayPreferenceValue(TableAnchors.self) { anchors in
                if !reduceMotion, dealStage != nil || drawFlight != nil || discardFlight != nil || claimFlight != nil {
                    GeometryReader { overlay in
                        tableMotion(table, anchors: anchors.mapValues { overlay[$0] }, geometry: overlay)
                            .mask { motionArea(overlay.size, excluding: divisions) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlayPreferenceValue(TableAnchors.self) { anchors in
                if let opening, active, !showsScorecard, let felt = anchors[.felt] {
                    GeometryReader { overlay in
                        let target = overlay[felt]
                        let viewport = anchors[.seatScrollViewport].map { overlay[$0] }
                        let seats = Seat.allCases.compactMap { seat -> CGRect? in
                            guard let anchor = anchors[.seatCard(seat)] else { return nil }
                            let frame = overlay[anchor]
                            let visible = viewport.map { frame.intersection($0) } ?? frame
                            return visible.isEmpty ? nil : visible
                        }
                        let dock = anchors[.openingDrawDock].map { [overlay[$0]] } ?? []
                        let region = exposedFelt(in: target, excluding: seats + dock)
                        OpeningSkipTarget(region: region, started: $openingSkipStarted) {
                            guard active, self.opening == opening else { return }
                            playHaptic(.selection)
                            finishOpening(opening)
                        }
                        .frame(width: target.width, height: target.height)
                        .contentShape(region)
                        .accessibilityHidden(true)
                        .id(opening)
                        .position(x: target.midX, y: target.midY)
                        .onDisappear { openingSkipStarted = nil }
                    }
                }
            }
            .overlayPreferenceValue(RackDragPreview.Key.self) { drag in
                if active, let preview = drag.preview {
                    RackDragOverlay(preview: preview, rackFaces: drag.rackFaces,
                                    rackBounds: drag.rackBounds, divisions: divisions)
                        .mask { motionArea(geometry.size, excluding: divisions) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: geometry.size) { _, _ in
                if active {
                    if let discardFlight { finishDiscardLanding(discardFlight) }
                    if let claimFlight { finishClaimLanding(claimFlight) }
                }
                resetDiscardMotion()
                restrictedDiscard?.source = nil
            }
        }
    }

    @available(iOS 27.1, *)
    private func foldedHandPane(_ table: TableState) -> some View {
        let preview = actionPreview(in: table)
        let player = table.presentedPlayer(table.viewer, opening: dealStage)
        let north = table.exposedNorthTiles?[table.viewer] ?? []
        let showsExposedTiles = player.map { $0.meldCount > 0 || $0.flowerCount > 0 || !north.isEmpty } ?? false
        return GeometryReader { panel in
            let singleRow = panel.size.width >= 600
            let showsSeparateDraw = !singleRow && (preview == nil || table.drawn != nil)
            if let result = table.result, result.winner == table.viewer {
                WinningHandReveal(table: table, result: result, winner: table.viewer, name: localizedString("你"),
                                  width: panel.size.width)
                    .modifier(Felt(gameTable: true))
            } else {
                VStack(spacing: 6) {
                    Group {
                        if let preview {
                            actionPicker(preview, table: table, width: panel.size.width,
                                         preferRows: !singleRow && panel.size.height > 430)
                        } else if table.result == nil {
                            tableActions(table, showsResultActions: false, fitsHandPane: true)
                        }
                    }
                    .layoutPriority(-1)
                    if showsSeparateDraw || showsExposedTiles {
                        // The localized draw caption extends beyond the tile's width.
                        let stacksDraw = showsSeparateDraw && showsExposedTiles &&
                            (table.drawn != nil || typeSize.isAccessibilitySize)
                        let layout = stacksDraw
                            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
                            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 6))
                        layout {
                            if showsExposedTiles, let player {
                                FoldedPublicTiles(table: table, player: player, north: north,
                                                  highlightedFlowers: flowerHighlights.tiles,
                                                  width: max(0, panel.size.width - (showsSeparateDraw && !stacksDraw ? TeaTheme.hitTarget + 6 : 0)),
                                                  flyingClaim: presentedClaimFlightID == claimFlight?.id ? claimFlight?.tile.id : nil)
                                    .contentShape(Rectangle())
                                    .onTapGesture { inspectedSeat = table.viewer }
                                    .accessibilityAction(named: Text("查看这位玩家的亮牌")) { inspectedSeat = table.viewer }
                            } else {
                                Spacer(minLength: 0)
                            }
                            if showsSeparateDraw { drawSlot(table.drawn, table: table) }
                        }
                    }
                    rack(table, availableWidth: panel.size.width, landscape: singleRow)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityElement(children: .contain)
                // The accessibility container can reuse the rack's identity when it's the only published child.
                .accessibilityIdentifier("hand-region",
                                         isEnabled: preview != nil || showsExposedTiles ||
                                            (table.result == nil && showsLiveTableActions(table)) ||
                                            (showsSeparateDraw && table.drawn != nil))
            }
        }
        .padding(TeaTheme.tableGutter)
    }

    private func exposedFelt(in frame: CGRect, excluding controls: [CGRect]) -> Path {
        let bounds = CGRect(origin: .zero, size: frame.size).insetBy(dx: 1, dy: 1)
        let felt = RoundedRectangle(cornerRadius: TeaTheme.tableRailCorner, style: .circular).path(in: bounds)
        return controls.reduce(felt) { region, control in
            let localFrame = control.offsetBy(dx: -frame.minX, dy: -frame.minY)
            return region.subtracting(Path(localFrame))
        }
    }

    private func motionArea(_ size: CGSize, excluding divisions: [CGRect]) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: size))
            path.addRects(divisions)
        }
        .fill(style: FillStyle(eoFill: true))
    }

    private func tableMotion(_ table: TableState, anchors: [TableAnchors.Marker: CGRect],
                             geometry: GeometryProxy) -> some View {
        ZStack(alignment: .topLeading) {
            if let dealStage {
                OpeningDeal(table: table, stage: dealStage, anchors: anchors)
            } else if let drawFlight, let seat = drawCue?.seat,
                      let source = anchors[drawFlight.fromReserve ? .reserve : .wall],
                      let destination = anchors[seat == table.viewer ? .drawn : .player(seat)] {
                DrawPickup(flight: drawFlight, source: source, destination: destination, isLocal: seat == table.viewer)
            }
            if let discardFlight, let destination = anchors[.latestDiscard],
               (table.latestDiscard ?? observedDiscard)?.tile.id == discardFlight.tile.id {
                let origin = geometry.frame(in: .global).origin
                let source = discardFlight.globalSource.offsetBy(dx: -origin.x, dy: -origin.y)
                DiscardFlight(tile: discardFlight.tile, isGold: discardFlight.isGold, id: discardFlight.id,
                              source: DiscardFlight.inside(source, size: geometry.size),
                              destination: destination) {
                    finishDiscardLanding(discardFlight)
                }
            }
            if let claimFlight, let destination = anchors[.meldTile(claimFlight.tile.id)], !destination.isEmpty {
                let origin = geometry.frame(in: .global).origin
                let source = claimFlight.globalSource.offsetBy(dx: -origin.x, dy: -origin.y)
                DiscardFlight(tile: claimFlight.tile, isGold: claimFlight.isGold, id: claimFlight.id,
                              source: source, destination: destination) {
                    finishClaimLanding(claimFlight)
                }
                .onAppear { presentedClaimFlightID = claimFlight.id }
                .onDisappear {
                    if presentedClaimFlightID == claimFlight.id { presentedClaimFlightID = nil }
                }
                .id(claimFlight.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func singlePaneBoard(_ table: TableState, size: CGSize, divisions: [CGRect]) -> some View {
        if divisions.isEmpty {
            if UIDevice.current.userInterfaceIdiom == .pad, !typeSize.isAccessibilitySize,
               size.width >= 680, size.height >= 620 {
                tabletBoard(table, size: size)
            } else {
                flatBoard(table, size: size)
            }
        } else {
            let frame = FoldRegions.contentFrame(in: size, avoiding: divisions)
            flatBoard(table, size: frame.size)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    private func flatBoard(_ table: TableState, size: CGSize) -> some View {
        let landscape = size.width > size.height
        let isIPad = UIDevice.current.userInterfaceIdiom == .pad
        let rackWidth = max(0, size.width - 2 * TeaTheme.tableGutter)
        let singleRow = isIPad ? RackTile.singleRowFits(in: rackWidth) : landscape || size.width >= 600
        return VStack(spacing: 6) {
            header(table, showsResultActions: landscape)
            tableSurface(table, drawsOnBoard: !singleRow, showsResultActions: !landscape,
                         scrollsInShortWindows: isIPad && !singleRow)
            if table.result?.winner != table.viewer {
                rack(table, availableWidth: rackWidth, landscape: singleRow)
            }
        }
        .padding(.horizontal, TeaTheme.tableGutter)
        .padding(.vertical, 4)
    }

    private func tabletBoard(_ table: TableState, size: CGSize) -> some View {
        let landscape = size.width > size.height
        let layout = TableLayout(size: size, onMac: ProcessInfo.processInfo.isiOSAppOnMac)
        let singleRow = RackTile.singleRowFits(in: layout.tableWidth)
        let latest = table.latestDiscard ?? observedDiscard

        return VStack(spacing: 8) {
            header(table, showsResultActions: landscape, usesLargerText: true)
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 8) {
                    tableSurface(table, drawsOnBoard: !singleRow, showsResultActions: !landscape,
                                 tabletSeating: true, showsDiscardStrip: !layout.showsOverview)
                    if table.result?.winner != table.viewer {
                        rack(table, availableWidth: layout.tableWidth, landscape: singleRow, maximumCellWidth: layout.maximumCellWidth)
                    }
                }
                .frame(width: layout.tableWidth)
                if layout.showsOverview {
                    TableOverview(table: table, names: names, latest: latest, historyAvailable: opening == nil) {
                        showsHistory = true
                    }
                    .frame(width: layout.overviewWidth)
                }
            }
        }
        .frame(width: layout.width, height: layout.height)
        .padding(.bottom, layout.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tableSurface(_ table: TableState, drawsOnBoard: Bool, showsResultActions: Bool = true,
                              revealInHandPane: Bool = false, tabletSeating: Bool = false,
                              showsDiscardStrip: Bool = true, scrollsInShortWindows: Bool = false,
                              usesSeparateHandPane: Bool = false) -> some View {
        let preview = actionPreview(in: table)
        let showsLiveControls = !usesSeparateHandPane && preview == nil
        let felt = GeometryReader { surface in
            LiveTable(table: table, names: names, latest: table.latestDiscard ?? observedDiscard,
                      opening: dealStage, drawingFromReserve: drawFlight?.fromReserve, pendingDraw: drawCue?.seat,
                      highlightedFlowers: flowerHighlights.tiles, emphasizedWinner: emphasizedWinner,
                      paused: session.paused, size: surface.size, showsDrawDock: drawsOnBoard,
                      showsInlineResultActions: showsResultActions, revealInHandPane: revealInHandPane,
                      tabletSeating: tabletSeating, showsDiscardStrip: showsDiscardStrip,
                      scrollsInShortWindows: scrollsInShortWindows, reservesActionSpace: showsLiveControls,
                      showsOwnPublicTiles: !usesSeparateHandPane || table.result?.winner == table.viewer,
                      flyingDiscard: reduceMotion ? nil : discardFlight?.tile.id,
                      flyingClaim: !reduceMotion && presentedClaimFlightID == claimFlight?.id ? claimFlight?.tile.id : nil,
                      inspectedSeat: $inspectedSeat, onOfferedTileFrame: rememberOfferedTileFrame,
                      onClaimAnimationUnavailable: { offeredTileFrame = nil }) {
                if showsLiveControls || table.result != nil {
                    tableActions(table, showsResultActions: showsResultActions)
                }
            } drawDock: {
                drawSlot(table.drawn, table: table)
            }
        }
        return GeometryReader { space in
            if let preview, !usesSeparateHandPane {
                let beside = space.size.width > 540 && space.size.height < 300
                let width = beside ? min(380, space.size.width * 0.46) : space.size.width
                let spacing: CGFloat = 6
                let layout = beside ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
                // Leave room for the seat cards and the offered tile on short portrait tables.
                let minimumFeltHeight = min(244, space.size.height * 0.7)
                let pickerHeight = max(0, min(space.size.height * 0.56, space.size.height - minimumFeltHeight - spacing))
                layout {
                    felt
                    actionPicker(preview, table: table, width: width, preferRows: false,
                                 maximumHeight: beside ? space.size.height : pickerHeight)
                        .frame(width: width)
                        .layoutPriority(1)
                }
            } else {
                felt
            }
        }
    }

    private func rememberOfferedTileFrame(_ id: Tile.ID, bounds: CGRect) {
        guard !reduceMotion, !bounds.isEmpty, let table = session.table,
              table.step == .claim, table.offeredTile?.id == id else { return }
        offeredTileFrame = OfferedTileFrame(round: table.roundNumber, tileID: id, bounds: bounds)
    }

    private func showsLiveTableActions(_ table: TableState) -> Bool {
        opening == nil && scenePhase == .active &&
            (arranging || (!session.paused && session.moveStatus == nil && !table.moves.isEmpty))
    }

    @ViewBuilder
    private func turnControls(_ table: TableState) -> some View {
        if arranging { arrangementControls }
        else { actions(table) }
    }

    @ViewBuilder
    private func tableActions(_ table: TableState, showsResultActions: Bool, fitsHandPane: Bool = false) -> some View {
        if let result = table.result {
            if showsResultActions { resultActions(table, result: result, fillsWidth: true) }
        } else if showsLiveTableActions(table) {
            let responding = !arranging && (table.step == .claim || table.step == .opening || table.step == .exchangeTiles)
            Group {
                if fitsHandPane {
                    ViewThatFits(in: .horizontal) {
                        turnControls(table).fixedSize(horizontal: true, vertical: false)
                        ScrollView(.horizontal) {
                            turnControls(table).fixedSize(horizontal: true, vertical: false)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    turnControls(table)
                }
            }
            .padding(4)
            .teaPanel(corner: 14, emphasized: responding)
            .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("table-actions")
            .frame(maxWidth: .infinity, alignment: responding ? .center : .trailing)
            .padding(.top, 4)
        }
    }

    private func resultActions(_ table: TableState, result: RoundResult, fillsWidth: Bool) -> some View {
        let delta = result.delta(for: table.viewer)
        let score = delta > 0 ? "+\(delta.formatted(.number.locale(GameLanguagePreference.shared.locale)))" : delta.formatted(.number.locale(GameLanguagePreference.shared.locale))
        return HStack(spacing: 6) {
            Text("本局 \(score)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(delta > 0 ? TeaTheme.gain : delta < 0 ? TeaTheme.loss : TeaTheme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel("本局积分变化 \(score)")
                .accessibilityIdentifier("table-score-delta")
            if fillsWidth { Spacer(minLength: 0) }
            Button { showsScorecard = true } label: { tableControlLabel(localizedString("查看结算"), primary: true) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("view-scorecard")
            if session.canAdvance {
                Button(action: nextHand) {
                    let nextLabel = table.matchFinished ? localizedString("新开一场") : localizedString("下一局")
                    tableControlLabel(advanceTitle ?? nextLabel,
                                      prominent: active, primary: true)
                }
                .buttonStyle(.plain)
                .disabled(!active)
                .accessibilityIdentifier("table-next-hand")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, fillsWidth ? 4 : 0)
        .teaPanel(corner: 14)
        .padding(.top, fillsWidth ? 4 : 0)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func header(_ table: TableState, showsResultActions: Bool = false,
                        usesLargerText: Bool = false) -> some View {
        let resultFeedback = table.result == nil ? nil : table.discardClaimFeedback?.message
        let showsStatus = table.result == nil || resultFeedback != nil
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("\(table.localizedHandTitle) · 连庄 \(table.continuation)")
                        .foregroundStyle(TeaTheme.ink)
                    Text("余 \(table.remaining) 张")
                        .accessibilityLabel("牌山剩余 \(table.remaining) 张")
                }.lineLimit(1)
                .font((usesLargerText ? Font.subheadline : .caption).monospacedDigit())
                .minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Text(resultFeedback ?? status(table))
                        .foregroundStyle(!session.paused && (!table.moves.isEmpty || session.moveStatus != nil || table.discardClaimFeedback != nil) ? TeaTheme.brass : TeaTheme.ink)
                        .layoutPriority(table.result == nil && table.viewerMustSelfDraw ? 0 : 1)
                        .accessibilityIdentifier("table-status")
                        .opacity(showsStatus ? 1 : 0)
                        .accessibilityHidden(!showsStatus)
                    if table.viewerMustSelfDraw {
                        Text("本局只能自摸").foregroundStyle(TeaTheme.loss).layoutPriority(1)
                            .opacity(table.result == nil ? 1 : 0)
                            .accessibilityHidden(table.result != nil)
                    }
                }.lineLimit(2)
                .font((usesLargerText ? Font.headline : .caption).weight(.semibold))
                .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            if let opening {
                Button { finishOpening(opening) } label: {
                    tableControlLabel(localizedString("跳过动画"), primary: true, holdStarted: openingSkipStarted)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("skip-opening")
            }
            if let missing = table.players.first(where: { $0.seat == table.viewer })?.missingSuit {
                Label(variantText("variant.sc.missing.\(missing.rawValue)"), systemImage: "circle.slash")
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("missing-suit-status")
            }
            if table.ruleset == .australianWA, table.result == nil {
                Text(variantText(table.roundNumber <= 16 ? "variant.wa.half" : "variant.wa.limit"))
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("australian-current-sheet")
            }
            if let stage = table.players.first(where: { $0.seat == table.viewer })?.xiamenYoujin {
                Label(variantText("variant.xm.youjin.\(stage)"), systemImage: "sparkle")
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("xiamen-youjin-status")
            }
            if table.players.first(where: { $0.seat == table.viewer })?.declaredReady == true {
                let prefix = table.ruleset.readyDeclarationPrefix
                Label(variantText("\(prefix).readyStatus"),
                      systemImage: table.ruleset == .australianWA || table.ruleset == .britishClassical ? "fish.fill" : "checkmark.circle")
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("taiwan-ready-status")
            }
            if let luckyTile = table.luckyTile, table.result == nil {
                HStack(spacing: 4) {
                    TileFace(kind: luckyTile).frame(width: 17, height: 23)
                        .accessibilityLabel(luckyTile.spokenName)
                    Text(variantText("variant.hb.luckyTile"))
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(TeaTheme.brass)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("harbin-lucky-tile")
            }
            if let indicators = table.riichiDoraIndicators, !indicators.isEmpty, table.result == nil {
                VStack(alignment: .trailing, spacing: 2) {
                    Label(variantText("variant.riichi.doraIndicator"), systemImage: "sparkle")
                    HStack(spacing: 2) {
                        ForEach(indicators) { tile in
                            TileFace(kind: tile.kind, isRedFive: table.isRedFive(tile))
                                .frame(width: 17, height: 23)
                                .accessibilityLabel(table.discardDescription(tile))
                        }
                    }
                    if let pot = table.riichiDepositPoints, pot > 0 {
                        Text("\(variantText("variant.riichi.deposit")) \(pot.formatted(.number.locale(GameLanguagePreference.shared.locale)))")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(TeaTheme.brass)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("riichi-dora-indicators")
            }
            if let wildcards = table.wildcardKinds, !wildcards.isEmpty, table.result == nil {
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 4) {
                        ForEach(wildcards, id: \.self) { kind in
                            TileFace(kind: kind).frame(width: 17, height: 23)
                                .accessibilityLabel(kind.spokenName)
                        }
                        Text(wildcardTitle(table))
                    }
                    if let lower = table.nanchangLowerJing {
                        HStack(spacing: 4) {
                            ForEach(lower, id: \.self) { kind in
                                TileFace(kind: kind).frame(width: 17, height: 23)
                                    .accessibilityLabel(kind.spokenName)
                            }
                            Text(variantText("variant.nc.lower"))
                        }
                    }
                    if let partners = table.ningboBaoPartners {
                        let winds = partners.map { table.wind(for: $0).localizedWindName }
                            .formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
                        Text("\(variantText("variant.nb.bao")) · \(winds)")
                    }
                    if let floats = table.whiteDragonFloatCount {
                        Text("\(variantText("pattern.hangzhouFloat")) ×\(1 << floats)")
                    }
                    if let face = table.xiamenWhiteFace {
                        HStack(spacing: 2) {
                            TileFace(kind: TileKind(.dragon, 3), representedFace: face)
                                .frame(width: 15, height: 21)
                            Text(variantText("variant.xm.whiteMirror"))
                        }
                        .accessibilityIdentifier("xiamen-white-mirror")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(TeaTheme.brass)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("regional-wildcard-indicator")
            }
            if showsGoldIndicator, let gold = table.gold {
                Button { guideLesson = .gold } label: { goldIndicator(gold.kind) }
                    .buttonStyle(.plain)
                    .opacity(gold.id == table.result?.winningTile?.id ? 0 : 1)
                    .allowsHitTesting(gold.id != table.result?.winningTile?.id)
                    .accessibilityHidden(gold.id == table.result?.winningTile?.id)
                    .accessibilityHint("查看金牌玩法")
                    .accessibilityIdentifier("gold-rules")
            }
            if showsResultActions, let result = table.result {
                resultActions(table, result: result, fillsWidth: false)
            }
        }
        .frame(minHeight: TeaTheme.hitTarget)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(TeaTheme.muted)
    }

    private func goldIndicator(_ kind: TileKind) -> some View {
        let name = kind.suit.isBonus ? localizedString("花牌、季节牌") : kind.spokenName
        return HStack(spacing: 5) {
            TileFace(kind: kind, gold: true).frame(width: 23, height: 30).accessibilityHidden(true)
            Text(kind.suit == .dragon && kind.rank == 3 ? localizedString("白板 · 金牌") : localizedString("金牌"))
                .font(.caption.weight(.semibold)).foregroundStyle(TeaTheme.brass)
        }
        .padding(.horizontal, 7)
        .frame(minHeight: TeaTheme.hitTarget)
        .teaPanel(corner: 11, emphasized: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本局金牌，\(name)")
        .accessibilityIdentifier("gold-indicator")
    }

    private func activeTile(_ table: TableState) -> Tile.ID? {
        let ids = table.moves.compactMap {
            switch $0 { case .discard(let id), .replaceFlower(let id), .declareReady(let id): id; default: nil }
        }
        if let selectedID, ids.contains(selectedID) { return selectedID }
        if let drawn = table.drawn, ids.contains(drawn.id) { return drawn.id }
        return ids.first
    }

    private func wildcardName(for tile: Tile, at table: TableState) -> String? {
        guard table.wildcardKinds?.contains(tile.kind) == true else { return nil }
        return wildcardTitle(table)
    }

    private func wildcardTitle(_ table: TableState) -> String {
        switch table.ruleset {
        case .hangzhou: variantText("variant.hz.wildcard")
        case .tianjin: variantText("variant.tj.wildcard")
        case .malaysianKL: variantText("variant.kl.fei")
        case .xiamen: variantText("variant.xm.gold")
        case .nanchang: variantText("variant.nc.upper")
        case .wuhan: variantText("variant.wh.laizi")
        case .ningbo: variantText("variant.nb.caishen")
        case .britishClassical: variantText("variant.gb.wild")
        default: variantText("variant.wildcard")
        }
    }

    private func rack(_ table: TableState, availableWidth: CGFloat, landscape: Bool,
                      maximumCellWidth: CGFloat = RackTile.standardRackCellWidth) -> some View {
        let tiles = orderedHand(table.hand)
        let rackSize = table.ruleset.rackSize
        let count = landscape ? rackSize : (rackSize + 1) / 2
        let slotCount = landscape ? count + 1 : count
        let rim = RackTile.rackSidePadding
        let cellWidth = min(maximumCellWidth, max(0, availableWidth - rim * 2) / CGFloat(slotCount))
        let cellHeight = max(TeaTheme.hitTarget, RackTile.faceSize(for: cellWidth).height)
        let rackMelds = availableRackMelds(table)
        let rackHeight = landscape ? cellHeight : cellHeight * 2 + 4
        let columns = Array(repeating: GridItem(.fixed(cellWidth), spacing: 0), count: count)
        return HStack(alignment: .bottom, spacing: 0) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: dealStage?.isDealing != true)) { time in
                let landed = dealStage?.landed(for: table.viewer, at: time.date, table: table) ?? tiles.count
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                        Group {
                            if arranging {
                                RackTile(tile: tile, isGold: showsGoldIndicator && table.isGold(tile),
                                         isSelected: tile.id == arrangementSelection,
                                         wildcardName: wildcardName(for: tile, at: table),
                                         representedFace: table.xiamenFace(for: tile),
                                         isRedFive: table.isRedFive(tile),
                                         canSelect: true, canDiscard: false, rackCellWidth: cellWidth, select: {
                                    selectForArrangement(tile.id, at: index)
                                }, discard: {}, reposition: { point in
                                    finishReorder(tile.id, at: point, columns: count, tileCount: tiles.count)
                                }, moveEarlier: index > 0 ? { moveInHand(tile.id, to: index - 1) } : nil,
                                         moveLater: index + 1 < tiles.count ? { moveInHand(tile.id, to: index + 1) } : nil)
                            } else {
                                let edge = RackTile.DiscardSwipe.rackEdge(at: index, tileCount: tiles.count,
                                                                        columns: count, slotCount: slotCount)
                                tileButton(tile, table: table, rackCellWidth: cellWidth,
                                           rackEdge: edge, rackMelds: rackMelds)
                            }
                        }
                        .opacity(index < landed ? 1 : 0)
                        .anchorPreference(key: TableAnchors.self, value: .bounds) { [.rack(index): $0] }
                    }
                }
            }
            .frame(width: cellWidth * CGFloat(count), height: rackHeight, alignment: .top)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { rackFrame = $0 }
            .accessibilityHidden(opening != nil)

            if landscape {
                drawSlot(table.drawn, table: table, rackCellWidth: cellWidth)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, rim)
        .padding(.vertical, 5)
        .background(boardStyle.tray, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(boardStyle.trayEdge.opacity(0.65))
                .allowsHitTesting(false)
        }
        .transformAnchorPreference(key: RackDragPreview.Key.self, value: .bounds) { $0.rackBounds = $1 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("手牌")
        .accessibilityIdentifier("table-rack")
    }

    private func drawSlot(_ tile: Tile?, table: TableState, rackCellWidth: CGFloat? = nil) -> some View {
        let cellWidth = rackCellWidth ?? TeaTheme.hitTarget
        let cellHeight = max(TeaTheme.hitTarget, RackTile.faceSize(for: rackCellWidth).height)
        return TimelineView(.animation(minimumInterval: 1 / 30, paused: dealStage?.isDealing != true)) { time in
            let dealerTileLanded = table.lastDraw?.isOpeningDeal == true && dealStage?.dealerTileLanded(
                at: time.date, rackSize: table.ruleset.rackSize, seatCount: table.seats.count) == true
            let visible = tile != nil && (opening == nil || dealerTileLanded) && !localDrawInFlight(table)
            drawnTileDock(tile, table: table, rackCellWidth: rackCellWidth, cellWidth: cellWidth, cellHeight: cellHeight,
                          visible: visible)
        }
    }

    private func drawnTileDock(_ tile: Tile?, table: TableState, rackCellWidth: CGFloat?, cellWidth: CGFloat,
                               cellHeight: CGFloat, visible: Bool) -> some View {
        let expandsCaption = typeSize.isAccessibilitySize && rackCellWidth == nil && opening == nil && table.result == nil
        return VStack(alignment: .trailing, spacing: 2) {
            // Reserve a full caption in the accessibility action row. In a single-row rack
            // the label can extend inward above the neighboring tiles without moving them.
            Text("刚摸到")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 3)
                .fixedSize()
                .hidden()
                .frame(width: expandsCaption ? nil : cellWidth, height: drawCaptionHeight, alignment: .trailing)
                .overlay(alignment: .trailing) {
                    Text(drawLabel(table))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(boardStyle.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 3)
                        .background(boardStyle.seatSurface, in: RoundedRectangle(cornerRadius: 3))
                }
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Group {
                if let tile {
                    tileButton(tile, table: table, rackCellWidth: rackCellWidth, rackEdge: .trailing, isDrawn: true,
                               rackMelds: availableRackMelds(table))
                } else {
                    Color.clear.accessibilityHidden(true)
                }
            }
            .frame(width: cellWidth, height: cellHeight)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(!visible)
            .anchorPreference(key: TableAnchors.self, value: .bounds) { [.drawn: $0] }
        }
        .frame(minWidth: cellWidth, alignment: .trailing)
        .transformAnchorPreference(key: TableAnchors.self, value: .bounds) {
            if opening != nil, visible { $0[.openingDrawDock] = $1 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawn-tile-dock")
    }

    private func drawLabel(_ table: TableState) -> String {
        table.lastDraw?.isOpeningDeal == true ? localizedString("坎门") : localizedString("刚摸到")
    }

    private var arrangementControls: some View {
        Button {
            session.rackOrder = nil
            arrangementSelection = nil
        } label: {
            tableControlLabel(localizedString("自动排序"))
        }
        .buttonStyle(.plain)
        .disabled(session.rackOrder == nil)
        .opacity(session.rackOrder == nil ? 0.5 : 1)
        .accessibilityIdentifier("rack-autosort")
    }

    private func resetArrangement() {
        arranging = false
        arrangementSelection = nil
    }

    private func orderedHand(_ hand: [Tile]) -> [Tile] {
        guard let order = session.rackOrder else { return hand }
        var remaining = Dictionary(uniqueKeysWithValues: hand.map { ($0.id, $0) })
        return order.compactMap { remaining.removeValue(forKey: $0) } + hand.filter { remaining[$0.id] != nil }
    }

    private func selectForArrangement(_ id: Tile.ID, at index: Int) {
        if let arrangementSelection, arrangementSelection != id {
            moveInHand(arrangementSelection, to: index)
        } else {
            arrangementSelection = arrangementSelection == nil ? id : nil
        }
    }

    private func finishReorder(_ id: Tile.ID, at point: CGPoint, columns: Int, tileCount: Int) {
        guard rackFrame.contains(point), tileCount > 0 else { return }
        let rows = FuzhouMatch.rackSize / columns
        let column = Int((point.x - rackFrame.minX) / rackFrame.width * CGFloat(columns))
        let row = Int((point.y - rackFrame.minY) / rackFrame.height * CGFloat(rows))
        moveInHand(id, to: min(tileCount - 1, row * columns + column))
    }

    private func moveInHand(_ id: Tile.ID, to destination: Int) {
        guard arranging, let table = session.table else { return }
        var ids = orderedHand(table.hand).map(\.id)
        guard let source = ids.firstIndex(of: id), ids.indices.contains(destination) else {
            arrangementSelection = nil
            return
        }
        if source != destination {
            ids.remove(at: source)
            ids.insert(id, at: destination)
            session.rackOrder = ids
            playHaptic(.selection)
        }
        arrangementSelection = nil
    }

    private func availableRackMelds(_ table: TableState) -> [Move] {
        guard active, !arranging, opening == nil, session.moveStatus == nil,
              pendingThrow == nil, !localDrawInFlight(table) else { return [] }
        if let meldPreview {
            return meldPreview.highlightedMoves.filter(table.moves.contains)
        }
        // On your own turn, the rack stays in discard mode until you open a meld preview.
        return table.step == .claim || table.step == .kongReveal ? table.moves.filter { $0.meld != nil } : []
    }

    private func tileButton(_ tile: Tile, table: TableState, rackCellWidth: CGFloat? = nil,
                            rackEdge: HorizontalEdge? = nil, isDrawn: Bool = false, rackMelds: [Move]) -> some View {
        let playable = active && !arranging && opening == nil && session.moveStatus == nil && !localDrawInFlight(table)
        let options = meldOptions(for: tile, among: rackMelds, table: table)
        let canSwap = playable && robGoldChoice != nil && table.step == .opening && table.canSubmit(.discard(tile.id))
        let previewsMeld = !options.isEmpty && meldPreview?.selected != nil
        let canPlayOrdinaryTile = playable && !previewsOwnTurnMeld(table)
        let exchanging = table.step == .exchangeTiles
        let toggledExchange = exchangeSelection.symmetricDifference([tile.id])
        let canSelectExchange = exchanging && playable && (exchangeSelection.contains(tile.id) || table.moves.contains {
            guard case .exchangeTiles(let ids) = $0 else { return false }
            return toggledExchange.isSubset(of: ids)
        })
        let canDiscard = canPlayOrdinaryTile && !canSwap && options.isEmpty && table.moves.contains(.discard(tile.id))
        let canSelect = canSelectExchange || canSwap || !options.isEmpty || canDiscard
            || (canPlayOrdinaryTile && (table.moves.contains(.replaceFlower(tile.id))
                || table.moves.contains(.declareReady(tile.id))))
        let swipeReady: (() -> Void)? = playsHaptics && (canDiscard || options.count == 1)
            ? { playHaptic(.selection) } : nil
        let meldAction: (label: String, preview: [RackDragPreview.Face]?, perform: () -> Void)? = if options.isEmpty {
            nil
        } else {
            (options.count == 1 ? title(options[0], table: table) : localizedString("选择牌组"),
             RackDragPreview.meldFaces(for: options, table: table, showsGold: showsGoldIndicator, grabbed: tile), {
                handleRackMelds(options, for: tile.id, from: table, commitWhenUnique: true)
            })
        }
        let selected = if exchanging {
            exchangeSelection.contains(tile.id)
        } else if canSwap {
            robGoldChoice?.tileID == tile.id
        } else if meldPreview?.selected != nil {
            previewsMeld
        } else {
            playable && tile.id == activeTile(table)
        }
        let button = RackTile(tile: tile, isGold: showsGoldIndicator && table.isGold(tile), isSelected: selected,
                              wildcardName: wildcardName(for: tile, at: table),
                              representedFace: table.xiamenFace(for: tile),
                              isRedFive: table.isRedFive(tile),
                              isDrawn: isDrawn, drawLabel: drawLabel(table),
                              canSelect: canSelect, canDiscard: canDiscard, rackCellWidth: rackCellWidth, rackEdge: rackEdge, select: {
            if canSelectExchange {
                exchangeSelection = toggledExchange
                playHaptic(.selection)
                return
            }
            if canSwap {
                guard robGoldChoice?.tileID != tile.id, session.table?.canSubmit(.discard(tile.id)) == true else { return }
                robGoldChoice = .selected(tile.id)
                playHaptic(.selection)
                return
            }
            if !options.isEmpty {
                handleRackMelds(options, for: tile.id, from: table, commitWhenUnique: false)
                return
            }
            meldPreview = nil
            guard selectedID != tile.id else { return }
            if reduceMotion { selectedID = tile.id }
            else { withAnimation(.easeOut(duration: 0.15)) { selectedID = tile.id } }
            playHaptic(.selection)
        }, discard: {
            send(.discard(tile.id))
        }, throwDiscard: { origin, released in
            send(.discard(tile.id), throwFrom: discardRestriction(tile, at: table) == nil ? released : origin)
        }, meldAction: meldAction, isRobGoldCandidate: canSwap, swipeReady: swipeReady)
        return previewFocusTarget(.tile(tile.id), on: button)
    }

    private func meldOptions(for tile: Tile, among moves: [Move], table: TableState) -> [Move] {
        guard !moves.isEmpty else { return [] }
        guard table.step == .claim, meldPreview?.selected == nil else {
            return moves.filter { $0.meld?.ids.contains(tile.id) == true }
        }
        // Copies with the same face and red-five status are interchangeable before selection.
        let red = table.isRedFive(tile)
        let matching = Set(table.hand.filter { $0.kind == tile.kind && table.isRedFive($0) == red }.map(\.id))
            .union([tile.id])
        return moves.filter { $0.meld?.ids.contains(where: matching.contains) == true }
    }

    private func handleRackMelds(_ options: [Move], for tileID: Tile.ID, from source: TableState,
                                 commitWhenUnique: Bool) {
        guard active, !arranging, opening == nil, session.moveStatus == nil, pendingThrow == nil, let table = session.table,
              !localDrawInFlight(table), table.roundNumber == source.roundNumber, table.step == source.step,
              table.current == source.current, table.offeredTile == source.offeredTile,
              options.allSatisfy(table.moves.contains) else { return }
        let only = options.count == 1 ? options.first : nil
        if let only, commitWhenUnique {
            send(only)
        } else if only == nil || meldPreview?.selected != only {
            if let meldPreview, options.allSatisfy(meldPreview.options.contains) {
                showMeldPreview(meldPreview.selecting(only))
            } else {
                showMeldPreview(MeldPreview(options: options, selected: only, origin: .tile(tileID)))
            }
        }
    }

    private func showMeldPreview(_ preview: MeldPreview) {
        guard meldPreview != preview else { return }
        pendingPreviewFocus = nil
        meldPreview = preview
        playHaptic(.selection)
    }

    private func actionPreview(in table: TableState) -> ActionPreview? {
        guard active, !arranging, opening == nil, session.moveStatus == nil,
              pendingThrow == nil, !localDrawInFlight(table) else { return nil }
        if let robGoldChoice, let gold = table.gold, table.step == .opening, table.moves.contains(.win) {
            return .robGold(robGoldChoice, gold)
        }
        if let meldPreview, meldPreview.options.allSatisfy(table.moves.contains) {
            return .meld(meldPreview)
        }
        return nil
    }

    private func actions(_ table: TableState) -> some View {
        actionsForPhase(of: table)
            .disabled(!active || session.moveStatus != nil || pendingThrow != nil || localDrawInFlight(table))
    }

    private func actionsForPhase(of table: TableState) -> AnyView {
        switch table.step {
        case .exchangeTiles where table.americanCharlestonStage == 4:
            AnyView(americanCharlestonVote(table))
        case .exchangeTiles:
            AnyView(exchangeActions(table))
        case .chooseMissingSuit:
            AnyView(missingSuitActions(table))
        case .openingBonuses where table.ruleset == .hongKongModern16:
            AnyView(hongKongOpeningTingActions(table))
        case .openingBonuses:
            AnyView(changshaOpeningActions(table))
        case .openingFlowerWin where table.ruleset == .hongKongModern16:
            AnyView(hongKongFlowerActions(table))
        case .kongReveal:
            AnyView(changshaKongRevealActions(table))
        case .drawTenpai:
            AnyView(riichiDrawActions(table))
        default:
            AnyView(availableActions(table))
        }
    }

    private func riichiDrawActions(_ table: TableState) -> some View {
        HStack(spacing: 4) {
            if table.moves.contains(.revealTenpai) {
                Button { send(.revealTenpai) } label: {
                    tableControlLabel(variantText("variant.riichi.revealTenpai"), prominent: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("riichi-reveal-tenpai")
            }
            if table.moves.contains(.pass) {
                moveButton(.pass, label: variantText("variant.riichi.hideTenpai"))
            }
        }
    }

    private func hongKongOpeningTingActions(_ table: TableState) -> some View {
        HStack(spacing: 4) {
            if table.moves.contains(.revealOpeningBonuses) {
                Button { send(.revealOpeningBonuses) } label: {
                    tableControlLabel(variantText("variant.hk16.heavenlyTing"), prominent: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("hong-kong-modern-heavenly-ting")
                moveButton(.pass, label: localizedString("过"))
            }
        }
    }

    private func hongKongFlowerActions(_ table: TableState) -> some View {
        HStack(spacing: 6) {
            if let flower = table.hongKongFlowerOffer {
                TileFace(kind: flower.kind)
                    .frame(width: 27, height: 37)
                    .accessibilityLabel(flower.kind.spokenName)
            }
            if table.moves.contains(.win) {
                moveButton(.win, label: title(.win, table: table))
                moveButton(.pass, label: variantText("variant.hk16.collectFlower"))
            }
        }
    }

    private func changshaOpeningActions(_ table: TableState) -> some View {
        VStack(spacing: 4) {
            if let bonuses = table.openingBonuses {
                Text(bonuses.map { variantText("pattern.\($0.rawValue)") }
                    .formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale)))
                    .font(.caption.weight(.semibold))
                HStack(spacing: 4) {
                    Button { send(.revealOpeningBonuses) } label: {
                        tableControlLabel(variantText("variant.cs.claimOpening"), prominent: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("changsha-claim-opening")
                    moveButton(.pass, label: localizedString("过"))
                }
            }
        }
    }

    private func changshaKongRevealActions(_ table: TableState) -> some View {
        VStack(spacing: 4) {
            changshaKongRevealTiles(table)
            if table.moves.contains(.pass) {
                let melds = table.moves.filter { $0.meld != nil }
                HStack(spacing: 4) {
                    meldControl(melds, action: .pung, table: table)
                    meldControl(melds, action: .kong, table: table)
                    meldControl(melds, action: .chow, table: table)
                    moveButton(.pass, label: localizedString("过"))
                }
            }
        }
    }

    private func changshaKongRevealTiles(_ table: TableState) -> some View {
        HStack(spacing: 6) {
            ForEach(table.kongRevealTiles ?? []) { tile in
                let move = Move.claimKongReveal(tile.id, .win)
                if table.moves.contains(move) {
                    Button { send(move) } label: {
                        HStack(spacing: 4) {
                            TileFace(kind: tile.kind).frame(width: 25, height: 35)
                            Text(localizedString("胡")).font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 6)
                        .frame(minHeight: TeaTheme.hitTarget)
                        .teaPanel(corner: 8, emphasized: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title(move, table: table))
                    .accessibilityIdentifier("changsha-win-reveal-\(tile.id)")
                } else {
                    TileFace(kind: tile.kind).frame(width: 25, height: 35)
                        .accessibilityLabel(tile.kind.spokenName)
                }
            }
        }
        .accessibilityIdentifier("changsha-kong-reveal")
    }

    private func exchangeActions(_ table: TableState) -> some View {
        let move = Move.exchangeTiles(exchangeSelection.sorted())
        let ready = table.canSubmit(move)
        let isGoulash = table.goulashExchangePass != nil
        let declare = exchangeSelection.count == 1 ? exchangeSelection.first.map(Move.declareReady) : nil
        let fishing = table.moves.contains(.pass) ? .pass : declare.flatMap { table.moves.contains($0) ? $0 : nil }
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if table.moves.contains(.win), isGoulash || table.americanCharlestonStage != nil {
                moveButton(.win, label: title(.win, table: table))
            }
            Text("\(exchangeSelection.count)/3")
                .monospacedDigit()
                .accessibilityIdentifier("exchange-selection-count")
            Button { send(move) } label: {
                let key = table.americanCharlestonStage == nil ? "variant.flow.exchange" : "variant.american.passTiles"
                tableControlLabel(variantText(key), prominent: ready, primary: true)
            }
            .buttonStyle(.plain)
            .disabled(!ready)
            .accessibilityIdentifier("confirm-tile-exchange")
            if let fishing, isGoulash {
                Button { send(fishing) } label: {
                    tableControlLabel(variantText("variant.gb.standPat"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goulash-stand-pat")
            }
        }
    }

    private func americanCharlestonVote(_ table: TableState) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            if table.moves.contains(.win) {
                moveButton(.win, label: title(.win, table: table))
            }
            if table.moves.contains(.americanContinueCharleston) {
                Button { send(.americanContinueCharleston) } label: {
                    tableControlLabel(variantText("variant.american.secondPass"), prominent: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("american-second-charleston")
                moveButton(.pass, label: variantText("variant.american.stop"))
            }
        }
    }

    private func missingSuitActions(_ table: TableState) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            ForEach(table.moves, id: \.self) { move in
                if case .chooseMissingSuit(let suit) = move {
                    Button { send(move) } label: {
                        tableControlLabel(variantText("suit.\(suit.rawValue)"), prominent: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("choose-missing-suit-\(suit.rawValue)")
                }
            }
        }
        .disabled(session.paused)
    }

    private func availableActions(_ table: TableState) -> some View {
        let selected = previewsOwnTurnMeld(table) ? nil : activeTile(table)
        let replacesFlower = selected.map { table.moves.contains(.replaceFlower($0)) } ?? false
        let canWin = table.moves.contains(.win)
        let canPass = table.moves.contains(.pass)
        let melds = table.moves.filter { $0.meld != nil }

        return HStack(spacing: 4) {
            if canWin {
                if table.robGoldDiscardIDs != nil {
                    let button = Button {
                        guard robGoldChoice == nil else { return }
                        robGoldChoice = .choosing
                        playHaptic(.selection)
                    } label: {
                        tableControlLabel(localizedString(.init("table.action.robGold", defaultValue: "抢金")),
                                          prominent: !session.paused, winning: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("选择一张手牌换成金牌")
                    .accessibilityIdentifier("declare-win")
                    previewFocusTarget(.robGoldButton, on: button)
                } else {
                    moveButton(.win, label: title(.win, table: table))
                }
            }
            if table.ruleset == .americanNMJL && table.step == .turn {
                if !melds.isEmpty {
                    Menu {
                        ForEach(melds, id: \.self) { move in
                            Button { send(move) } label: { Text(title(move, table: table)) }
                        }
                    } label: {
                        tableControlLabel(variantText("variant.american.changeSet"))
                    }
                    .disabled(session.paused)
                    .accessibilityIdentifier("american-change-set")
                }
            } else {
                meldControl(melds, action: .pung, table: table)
                meldControl(melds, action: .kong, table: table)
                meldControl(melds, action: .chow, table: table)
            }
            sanmaActions(table, selected: selected)
            malaysianActions(table, selected: selected)
            redeemActions(table)
            xiamenActions(table, selected: selected)
            if table.moves.contains(where: { if case .declareReady = $0 { true } else { false } }) {
                let ready = selected.map(Move.declareReady).flatMap { table.moves.contains($0) ? $0 : nil }
                let prefix = table.ruleset.readyDeclarationPrefix
                Button {
                    if let ready { send(ready) }
                } label: {
                    tableControlLabel(variantText("\(prefix).declareReady"), prominent: ready != nil && !session.paused)
                }
                .buttonStyle(.plain)
                .disabled(ready == nil || session.paused)
                .opacity(ready == nil || session.paused ? 0.5 : 1)
                .accessibilityHint(variantText("\(prefix).readyHint"))
                .accessibilityIdentifier(readyActionID(table.ruleset))
            }
            if table.ruleset == .vietnameseClassical, replacesFlower, let selected, table.moves.contains(.discard(selected)) {
                Button { send(.discard(selected)) } label: {
                    tableControlLabel(localizedString("出牌"))
                }
                .buttonStyle(.plain)
                .disabled(session.paused)
                .accessibilityIdentifier("vietnamese-discard-bonus")
            }
            if canPass {
                moveButton(.pass, label: title(.pass, table: table))
            } else {
                Button {
                    if let selected { send(replacesFlower ? .replaceFlower(selected) : .discard(selected)) }
                } label: {
                    let label = if !replacesFlower {
                        localizedString("出牌")
                    } else if table.ruleset == .wuhan {
                        variantText("variant.wh.bonusKong")
                    } else if table.ruleset == .vietnameseClassical,
                              (table.hand + [table.drawn].compactMap { $0 }).first(where: { $0.id == selected })?.kind.suit == .khung {
                        variantText("variant.vn.bankJoker")
                    } else {
                        localizedString("补花")
                    }
                    tableControlLabel(label,
                                      prominent: selected != nil && !canWin && !session.paused, primary: true)
                }
                .buttonStyle(.plain)
                .disabled(selected == nil || session.paused)
                .opacity(selected == nil || session.paused ? 0.5 : 1)
                .accessibilityIdentifier("discard-action")
            }
        }
    }

    @ViewBuilder
    private func sanmaActions(_ table: TableState, selected: Tile.ID?) -> some View {
        if table.ruleset == .sanma {
            let candidates = table.moves.filter { if case .extractNorth = $0 { true } else { false } }
            let selectedNorth = selected.map(Move.extractNorth).flatMap { candidates.contains($0) ? $0 : nil }
            if let north = selectedNorth ?? candidates.first {
                Button { send(north) } label: {
                    tableControlLabel(variantText("variant.sanma.extractNorth"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sanma-extract-north")
            }
            if table.moves.contains(.abortNineTerminals) {
                Button { send(.abortNineTerminals) } label: {
                    tableControlLabel(variantText("variant.sanma.abortNineTerminals"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sanma-abort-nine-terminals")
            }
        }
    }

    @ViewBuilder
    private func redeemActions(_ table: TableState) -> some View {
        if table.ruleset == .vietnameseClassical || table.ruleset == .americanNMJL {
            let american = table.ruleset == .americanNMJL
            let label = variantText(american ? "variant.american.redeem" : "variant.vn.redeem")
            let identifier = american ? "american-redeem-joker" : "vietnamese-redeem-joker"
            let choices = table.moves.filter { if case .redeemJoker = $0 { true } else { false } }
            if choices.count == 1, let choice = choices.first {
                Button { send(choice) } label: { tableControlLabel(label) }
                    .buttonStyle(.plain)
                    .disabled(session.paused)
                    .accessibilityIdentifier(identifier)
            } else if !choices.isEmpty {
                Menu {
                    ForEach(choices, id: \.self) { move in
                        if case .redeemJoker(let jokerID, let naturalID) = move,
                           let owner = table.players.first(where: { player in
                               player.melds.contains { $0.tiles.contains { $0.id == jokerID } }
                           }),
                           let joker = owner.melds.lazy.flatMap(\.tiles).first(where: { $0.id == jokerID }),
                           let natural = (table.hand + [table.drawn].compactMap { $0 }).first(where: { $0.id == naturalID }) {
                            let recipient = displayName(owner.seat, viewer: table.viewer, names: names)
                            Button { send(move) } label: {
                                if american { Text("\(recipient) · \(natural.kind.spokenName)") }
                                else { Text("\(joker.kind.spokenName) → \(natural.kind.spokenName)") }
                            }
                        }
                    }
                } label: {
                    tableControlLabel(label)
                }
                .disabled(session.paused)
                .accessibilityIdentifier(identifier)
            }
        }
    }

    @ViewBuilder
    private func malaysianActions(_ table: TableState, selected: Tile.ID?) -> some View {
        if table.ruleset == .malaysianKL {
            let offers = table.moves.filter { if case .offerFei = $0 { true } else { false } }
            if !offers.isEmpty {
                let chosen = selected.map(Move.offerFei).flatMap { offers.contains($0) ? $0 : nil }
                    ?? (offers.count == 1 ? offers.first : nil)
                Button { if let chosen { send(chosen) } } label: {
                    tableControlLabel(variantText("variant.kl.offerFei"))
                }
                .buttonStyle(.plain)
                .disabled(chosen == nil || session.paused)
                .accessibilityHint(variantText("variant.kl.offerHint"))
                .accessibilityIdentifier("malaysian-offer-fei")
            }
            let raises = table.moves.filter { if case .raiseFei = $0 { true } else { false } }
            if raises.count == 1, let move = raises.first {
                Button { send(move) } label: { tableControlLabel(variantText("variant.kl.raiseFei")) }
                    .buttonStyle(.plain)
                    .disabled(session.paused)
                    .accessibilityHint(variantText("variant.kl.raiseHint"))
                    .accessibilityIdentifier("malaysian-raise-fei")
            } else if !raises.isEmpty {
                Menu {
                    ForEach(raises, id: \.self) { move in
                        if case .raiseFei(let id) = move,
                           let meld = table.players.first(where: { $0.seat == table.viewer })?.melds
                            .first(where: { $0.wildcardRepresentations?[id] != nil }) {
                            Button { send(move) } label: {
                                MeldTiles(meld: meld, width: 21, redFiveIDs: Set(meld.tiles.filter(table.isRedFive).map(\.id)))
                            }
                        }
                    }
                } label: {
                    tableControlLabel(variantText("variant.kl.raiseFei"))
                }
                .disabled(session.paused)
                .accessibilityIdentifier("malaysian-raise-fei")
            }
        }
    }

    @ViewBuilder
    private func xiamenActions(_ table: TableState, selected: Tile.ID?) -> some View {
        if table.moves.contains(where: { if case .declareYoujin = $0 { true } else { false } }) {
            let move = selected.map(Move.declareYoujin).flatMap { table.moves.contains($0) ? $0 : nil }
            let next = (table.players.first(where: { $0.seat == table.viewer })?.xiamenYoujin ?? 0) + 1
            Button { if let move { send(move) } } label: {
                tableControlLabel(variantText("variant.xm.declare.\(next)"))
            }
            .buttonStyle(.plain)
            .disabled(move == nil || session.paused)
            .accessibilityHint(variantText("variant.xm.declareHint"))
            .accessibilityIdentifier("xiamen-declare-youjin")
        }
    }

    private func readyActionID(_ ruleset: FuzhouRuleset) -> String {
        switch ruleset {
        case .shanghaiKnocking: "shanghai-knock"
        case .harbin: "harbin-declare-ready"
        case .riichi, .sanma: "riichi-declare-ready"
        case .australianWA: "australian-declare-fishing"
        case .britishClassical: "british-declare-fishing"
        case .hongKongModern16: "hong-kong-modern-declare-ting"
        default: "taiwan-declare-ready"
        }
    }

    private func robGoldPicker(_ choice: RobGoldChoice, gold: Tile, table: TableState,
                               maximumHeight: CGFloat) -> some View {
        let outgoing = choice.tileID.flatMap { id in
            table.drawn?.id == id ? table.drawn : table.hand.first { $0.id == id }
        }
        return ActionPreviewPanel(maximumHeight: maximumHeight, identifier: "rob-gold-picker") {
            previewHeading(localizedString(.init("table.action.robGold", defaultValue: "抢金")),
                           identifier: "rob-gold-picker-heading", table: table, showsWin: false,
                           closeTitle: localizedString("取消换牌"), closeID: "cancel-rob-gold") {
                if UIAccessibility.isVoiceOverRunning { pendingPreviewFocus = .robGoldButton }
                robGoldChoice = nil
            }
            HStack(spacing: 12) {
                if let outgoing {
                    swapTile(localizedString("打出"), tile: outgoing, gold: table.isGold(outgoing), id: "rob-gold-outgoing")
                } else {
                    Text("选一张手牌")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                }
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                swapTile(localizedString("换入"), tile: gold, gold: true, id: "rob-gold-incoming")
            }
            .frame(maxWidth: .infinity)
            previewConfirm(localizedString("确认抢金"), available: outgoing != nil, identifier: "confirm-rob-gold") {
                if let outgoing { send(.discard(outgoing.id)) }
            }
        }
        .onAppear { if UIAccessibility.isVoiceOverRunning { previewFocus = .heading } }
    }

    private func swapTile(_ label: String, tile: Tile, gold: Bool, id: String) -> some View {
        VStack(spacing: 3) {
            TileFace(kind: tile.kind, gold: gold)
                .frame(width: 36, height: 36 / TileFace.artworkAspectRatio)
            Text(label).font(.subheadline).multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)，\(tile.kind.accessibilityName(isGold: gold))")
        .accessibilityIdentifier(id)
    }

    private func status(_ table: TableState) -> String {
        if let dealStage { return dealStage.title }
        if let result = table.result {
            return result.winner.map { localizedString("\(displayName($0, viewer: table.viewer, names: names)) · \(result.winTitle)") }
                ?? localizedString("流局")
        }
        if session.paused { return localizedString("等待牌友重新连接") }
        if table.step == .openingBonuses {
            if table.ruleset == .hongKongModern16 {
                return variantText(table.moves.isEmpty ? "variant.hk16.waitOpening" : "variant.hk16.opening")
            }
            return variantText(table.openingBonuses == nil ? "variant.cs.openingWait" : "variant.cs.opening")
        }
        if table.step == .kongReveal { return variantText("variant.cs.kongReveal") }
        if table.step == .drawTenpai {
            return variantText(table.current == table.viewer ? "variant.riichi.tenpaiPrompt" : "variant.riichi.tenpaiWaiting")
        }
        if let feedback = table.discardClaimFeedback { return feedback.message }
        if let moveStatus = session.moveStatus {
            switch moveStatus {
            case .sending: return localizedString("正在提交…")
            case .waitingForResolution: return localizedString("已提交，等待结算")
            }
        }
        if arranging {
            return arrangementSelection == nil ? localizedString("拖动手牌调整顺序")
                : localizedString("点一下要移到的位置")
        }
        if let robGoldChoice {
            return robGoldChoice.tileID == nil ? localizedString("轻点要换出的牌")
                : localizedString("确认换入金牌，或改选手牌")
        }
        if table.moves.contains(.win), table.step == .opening { return localizedString("可以抢金，也可以过") }
        if table.step == .opening { return localizedString("等待牌友决定是否抢金") }
        if table.step == .exchangeTiles {
            if let stage = table.americanCharlestonStage {
                return variantText(table.moves.isEmpty ? "variant.american.wait" : "variant.american.stage.\(stage)")
            }
            if let pass = table.goulashExchangePass {
                return variantText(table.moves.isEmpty ? "variant.gb.waitExchange" : "variant.gb.exchange.\(pass)")
            }
            return variantText(table.moves.isEmpty ? "variant.flow.waitExchange" : "variant.flow.chooseExchange")
        }
        if table.step == .chooseMissingSuit {
            return variantText(table.moves.isEmpty ? "variant.sc.waitChoose" : "variant.sc.choose")
        }
        if table.step == .openingFlowerWin {
            if table.ruleset == .hongKongModern16 {
                return variantText(table.moves.isEmpty ? "variant.hk16.waitFlower" : "variant.hk16.flowerDecision")
            }
            return variantText(table.moves.contains(.win) ? "variant.tw.openingFlowers.claim" : "variant.tw.openingFlowers.wait")
        }
        if table.players.first(where: { $0.seat == table.viewer })?.alreadyWon == true {
            return variantText("variant.sc.afterWin")
        }
        if let meldPreview {
            return meldPreview.selected == nil ? localizedString("轻点一个牌组")
                : localizedString("点确认，或上滑标记的手牌")
        }
        if table.step == .claim {
            if table.kongOfferTile != nil {
                return variantText(table.moves.contains(.win) ? "variant.kong.canRob" : "variant.kong.wait")
            }
            if table.moves.contains(where: { $0.meld != nil }) { return localizedString("轻点或上滑高亮牌") }
            return table.moves.isEmpty ? localizedString("等待牌友要牌或过牌")
                : localizedString("可以要这张牌，也可以过")
        }
        let name = displayName(table.current, viewer: table.viewer, names: names)
        if let drawFlight, let drawCue, drawCue.seat == table.current {
            if table.current == table.viewer {
                if drawCue.replacesFlowers { return localizedString("你正在补花") }
                return drawFlight.fromReserve ? localizedString("你正在补牌") : localizedString("你正在摸牌")
            }
            if drawCue.replacesFlowers { return localizedString("\(name)正在补花") }
            return drawFlight.fromReserve ? localizedString("\(name)正在补牌") : localizedString("\(name)正在摸牌")
        }
        if table.current == table.viewer {
            if table.viewerIsFuriten == true { return variantText("variant.riichi.furiten") }
            if table.ruleset == .harbin, !table.moves.isEmpty,
               table.moves.allSatisfy({ if case .declareReady = $0 { true } else { false } }) {
                return variantText("variant.hb.readyRequired")
            }
            if table.players.first(where: { $0.seat == table.viewer })?.winBlocked == true {
                let key = switch table.ruleset {
                case .tianjin: "variant.tj.winBlocked"
                case .hongKongModern16: "variant.hk16.skippedWin"
                default: "variant.sh.missedWin"
                }
                return variantText(key)
            }
            if table.players.first(where: { $0.seat == table.viewer })?.bloodFlowWinningTiles?.isEmpty == false {
                return variantText("variant.flow.locked")
            }
            return localizedString("轮到你了")
        }
        return localizedString("轮到\(name)了")
    }

    @ViewBuilder
    private func meldControl(_ moves: [Move], action: MeldAction, table: TableState) -> some View {
        let options = moves.filter { $0.meld?.kind.action == action }
        if let first = options.first {
            let hasChowChoices = action == .chow && options.count > 1
            let label = hasChowChoices
                ? localizedString(.init("table.chow.choices", defaultValue: "吃 · \(options.count) 种吃法"))
                : first.meld?.kind == .readyChow ? variantText("variant.hb.readyChow")
                : options.allSatisfy(\.sealsKong) ? variantText("variant.cs.readyKong")
                : table.ruleset == .americanNMJL ? variantText("variant.american.claimSet") : action.label
            let button = Button {
                if moves.count == 1 { send(first) }
                else {
                    // Let players compare Pung and Kong when both use the same discard.
                    let choices = table.step == .claim && action != .chow && table.offeredTile != nil
                        ? moves.filter { $0.meld?.kind.action != .chow } : options
                    showMeldPreview(MeldPreview(options: choices, selected: options.count == 1 ? first : nil,
                                                origin: .meldButton(action)))
                }
            } label: {
                tableControlLabel(label, prominent: hasChowChoices && !table.moves.contains(.win))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(moves.count == 1 ? title(first, table: table) : label)
            .accessibilityIdentifier("table-move-\(action.rawValue)")
            previewFocusTarget(.meldButton(action), on: button)
        }
    }

    private func previewFocusTarget(_ target: PreviewFocus, on button: some View) -> some View {
        button
            .accessibilityFocused($previewFocus, equals: target)
            .onChange(of: pendingPreviewFocus == target, initial: true) {
                guard pendingPreviewFocus == target else { return }
                pendingPreviewFocus = nil
                if UIAccessibility.isVoiceOverRunning { previewFocus = target }
            }
    }

    @ViewBuilder
    private func actionPicker(_ preview: ActionPreview, table: TableState, width: CGFloat, preferRows: Bool,
                              maximumHeight: CGFloat = .infinity) -> some View {
        Group {
            switch preview {
            case .meld(let meld):
                meldPicker(meld, table: table, width: width, preferRows: preferRows, maximumHeight: maximumHeight)
            case .robGold(let choice, let gold):
                robGoldPicker(choice, gold: gold, table: table, maximumHeight: maximumHeight)
            }
        }
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
    }

    private func meldPicker(_ preview: MeldPreview, table: TableState, width: CGFloat, preferRows: Bool,
                            maximumHeight: CGFloat) -> some View {
        let multiple = preview.options.count > 1
        let chow = multiple && preview.options.allSatisfy { $0.meld?.kind.isChow == true }
        let showsSealingChoice = preview.options.contains(where: \.sealsKong)
        let count = CGFloat(preview.options.count)
        let cardWidth = (min(width, 540) - 20 - 6 * (count - 1)) / count
        let tileCount = preview.options.map { table.tiles(inMeld: $0).count }.max() ?? 4
        let usesRows = typeSize.isAccessibilitySize || (chow && preferRows)
            || cardWidth < (chow ? 86 : CGFloat(tileCount) * 36 + 18)
            || preview.options.contains { $0.meld?.kind == .readyChow }
        let faceWidth: CGFloat = if chow {
            usesRows ? 34 : min(40, max(24, (cardWidth - 14) / 3))
        } else {
            min(36, max(24, (min(width, 540) - 40) / CGFloat(max(1, tileCount))))
        }
        let layout = usesRows ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        let heading = if chow {
            localizedString(.init("table.chow.choose", defaultValue: "选择吃法"))
        } else if !multiple, let only = preview.options.first {
            meldChoiceTitle(only, table: table, showsSealingChoice: showsSealingChoice)
        } else {
            localizedString("选择牌组")
        }

        return ActionPreviewPanel(maximumHeight: maximumHeight,
                                  identifier: chow ? "chow-picker-scroll" : "meld-picker-scroll") {
            previewHeading(heading, identifier: chow ? "chow-picker-heading" : "meld-picker-heading",
                           table: table, showsWin: true,
                           closeTitle: localizedString("关闭牌组选择"), closeID: "cancel-meld-preview") {
                if UIAccessibility.isVoiceOverRunning { pendingPreviewFocus = preview.origin }
                meldPreview = nil
            }
            if table.step == .kongReveal { changshaKongRevealTiles(table) }
            alternatePreviewControls(preview, table: table)
            layout {
                ForEach(Array(preview.options.enumerated()), id: \.element) { index, option in
                    let selected = preview.selected == option
                    let choose = { showMeldPreview(preview.selecting(option)) }
                    Group {
                        if chow {
                            chowChoice(option, selected: selected, table: table, faceWidth: faceWidth,
                                       usesRows: usesRows, action: choose)
                        } else {
                            meldChoice(option, selected: selected, table: table, faceWidth: faceWidth,
                                       showsTitle: multiple, showsSealingChoice: showsSealingChoice, action: choose)
                        }
                    }
                    .accessibilityIdentifier("meld-option-\(index)")
                }
            }
            let confirm = preview.selected.map { meldConfirmTitle($0, showsSealingChoice: showsSealingChoice) }
            previewConfirm(confirm ?? (chow ? localizedString("确认吃牌") : localizedString("确认牌组")),
                           available: preview.selected != nil, identifier: "confirm-meld") {
                if let selected = preview.selected { send(selected) }
            }
        }
        .onAppear { if UIAccessibility.isVoiceOverRunning { previewFocus = .heading } }
    }

    @ViewBuilder
    private func alternatePreviewControls(_ preview: MeldPreview, table: TableState) -> some View {
        let melds = table.moves.filter { $0.meld != nil }
        let alternatives = [MeldAction.pung, .kong, .chow].filter { action in
            melds.contains { $0.meld?.kind.action == action && !preview.options.contains($0) }
        }
        let hasSideAction = table.moves.contains {
            switch $0 {
            case .extractNorth, .abortNineTerminals, .offerFei, .raiseFei, .redeemJoker: true
            default: false
            }
        }
        if !alternatives.isEmpty || hasSideAction {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                ForEach(alternatives, id: \.self) { action in
                    meldControl(melds, action: action, table: table)
                }
                if hasSideAction {
                    sanmaActions(table, selected: nil)
                    malaysianActions(table, selected: nil)
                    redeemActions(table)
                }
            }
        }
    }

    private func previewHeading(_ title: String, identifier: String, table: TableState,
                                showsWin: Bool, closeTitle: String, closeID: String,
                                onClose: @escaping () -> Void) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Text(verbatim: title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier)
                .accessibilityFocused($previewFocus, equals: .heading)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if showsWin, table.moves.contains(.win) { moveButton(.win, label: self.title(.win, table: table)) }
                if table.moves.contains(.pass) { moveButton(.pass, label: self.title(.pass, table: table)) }
                closePreview(closeTitle, id: closeID, action: onClose)
            }
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .trailing)
        }
    }

    private func previewConfirm(_ title: String, available: Bool, identifier: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).frame(maxWidth: .infinity)
        }
        .buttonStyle(TeaButtonStyle())
        .disabled(!available)
        .accessibilityIdentifier(identifier)
    }

    private func supplementTitle(_ move: Move, showsSealingChoice: Bool) -> String? {
        guard showsSealingChoice, !move.sealsKong, move.meld?.kind.action == .kong else { return nil }
        return variantText("variant.cs.supplement")
    }

    private func meldChoiceTitle(_ move: Move, table: TableState, showsSealingChoice: Bool) -> String {
        if let label = supplementTitle(move, showsSealingChoice: showsSealingChoice),
           let tile = table.tiles(inMeld: move).first {
            let face = (table.meldFace(for: tile, move: move) ?? tile.kind).spokenName
            return localizedString("\(label) · \(face)")
        }
        return title(move, table: table)
    }

    private func meldConfirmTitle(_ move: Move, showsSealingChoice: Bool) -> String {
        if move.sealsKong { return localizedString("确认\(variantText("variant.cs.readyKong"))") }
        if let supplement = supplementTitle(move, showsSealingChoice: showsSealingChoice) {
            return localizedString("确认\(supplement)")
        }
        guard let kind = move.meld?.kind else { return localizedString("确认牌组") }
        switch kind {
        case .pung: return localizedString("确认碰牌")
        case .chow: return localizedString("确认吃牌")
        case .readyChow, .americanQuint, .americanSextet: return localizedString("确认\(kind.label)")
        case .openKong: return localizedString("确认明杠")
        case .concealedKong: return localizedString("确认暗杠")
        case .addedKong: return localizedString("确认加杠")
        }
    }

    private func meldChoice(_ move: Move, selected: Bool, table: TableState, faceWidth: CGFloat,
                            showsTitle: Bool, showsSealingChoice: Bool, action: @escaping () -> Void) -> some View {
        let title = meldChoiceTitle(move, table: table, showsSealingChoice: showsSealingChoice)
        return Button(action: action) {
            VStack(spacing: 3) {
                if showsTitle {
                    Text(verbatim: title).font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                }
                meldFaces(table.tiles(inMeld: move), move: move, table: table, faceWidth: faceWidth)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget)
            .teaPanel(corner: 10, emphasized: selected)
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(TeaTheme.brass, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(meldPreviewDescription(for: move, table: table))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func meldPreviewDescription(for move: Move, table: TableState) -> String {
        guard let offered = meldOfferedTile(move, table: table) else { return "" }
        let hand = table.tiles(inMeld: move).filter { $0.id != offered.id }
            .map { meldTileName($0, move: move, table: table) }
            .formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
        return localizedString(.init("practice.chow.preview",
                                     defaultValue: "牌友打出的牌是\(offered.kind.spokenName)。手牌是\(hand)。"))
    }

    private func meldOfferedTile(_ move: Move, table: TableState) -> Tile? {
        if case .claimKongReveal(let id, _) = move {
            return table.kongRevealTiles?.first { $0.id == id }
        }
        return table.step == .claim ? table.offeredTile : nil
    }

    private func meldFaces(_ tiles: [Tile], move: Move, table: TableState, faceWidth: CGFloat) -> some View {
        let offered = meldOfferedTile(move, table: table)
        return HStack(spacing: 2) {
            ForEach(tiles) { tile in
                VStack(spacing: 1) {
                    if let offered {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(TeaTheme.brass)
                            .opacity(tile.id == offered.id ? 1 : 0)
                    }
                    TileFace(kind: tile.kind, gold: table.isGold(tile), isRedFive: table.isRedFive(tile),
                             representedFace: table.meldFace(for: tile, move: move))
                        .frame(width: faceWidth, height: faceWidth / TileFace.artworkAspectRatio)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func chowChoice(_ option: Move, selected: Bool, table: TableState, faceWidth: CGFloat,
                            usesRows: Bool, action: @escaping () -> Void) -> some View {
        let tiles = table.tiles(inMeld: option)
        let ranks = tiles.map { String((table.meldFace(for: $0, move: option) ?? $0.kind).rank) }.joined(separator: "–")
        let checkmark = Image(systemName: "checkmark.circle.fill")
            .font(.body.weight(.bold)).foregroundStyle(TeaTheme.brass)
            .accessibilityHidden(true)
        return Button(action: action) {
            HStack(spacing: 6) {
                if usesRows {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: ranks).font(.headline.monospacedDigit())
                        if option.meld?.kind == .readyChow {
                            Text(variantText("variant.hb.readyChow")).font(.caption)
                        }
                    }
                    Spacer(minLength: 0)
                }
                meldFaces(tiles, move: option, table: table, faceWidth: faceWidth)
                if usesRows {
                    Spacer(minLength: 0)
                    checkmark.opacity(selected ? 1 : 0)
                }
            }
            .padding(.horizontal, usesRows ? 12 : 4)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget)
            .teaPanel(corner: 10, emphasized: selected)
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(TeaTheme.brass, lineWidth: 2) }
            }
            .overlay(alignment: .topTrailing) {
                if selected && !usesRows {
                    checkmark.background(TeaTheme.surface, in: Circle()).offset(x: 2, y: -4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(option, table: table))
        .accessibilityValue(meldPreviewDescription(for: option, table: table))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func closePreview(_ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .frame(width: TeaTheme.hitTarget, height: TeaTheme.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func moveButton(_ move: Move, label: String) -> some View {
        Button { send(move) } label: {
            tableControlLabel(label, prominent: move == .win && !session.paused, winning: move == .win)
        }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityIdentifier(move == .win ? "declare-win" : "table-move-pass")
    }

    private func tableControlLabel(_ title: String, prominent: Bool = false, primary: Bool = false,
                                   winning: Bool = false, holdStarted: ContinuousClock.Instant? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return Text(title)
            .font(winning ? .title3.weight(.bold) : .subheadline.weight(.semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .foregroundStyle(prominent ? TeaTheme.brassInk : TeaTheme.ink)
            .padding(.horizontal, 5)
            .frame(minWidth: winning ? 64 : primary ? min(112, primaryControlWidth) : TeaTheme.hitTarget,
                   minHeight: winning ? 48 : TeaTheme.hitTarget)
            .background {
                ZStack {
                    shape.fill(prominent ? TeaTheme.brassFinish : TeaTheme.panelFinish)
                    if let holdStarted {
                        TimelineView(.animation) { _ in
                            let elapsed = ContinuousClock.now - holdStarted
                            let progress = min(1, max(0, elapsed / OpeningSkipTarget.duration))
                            Rectangle().fill(TeaTheme.brass.opacity(0.24))
                                .scaleEffect(x: progress, y: 1, anchor: .leading)
                                .environment(\.layoutDirection, .leftToRight)
                        }
                        .clipShape(shape)
                    }
                }
            }
            .overlay { shape.strokeBorder(prominent ? TeaTheme.brass : TeaTheme.line).allowsHitTesting(false) }
    }

    private func meldTileName(_ tile: Tile, move: Move, table: TableState) -> String {
        let name = tile.kind.accessibilityName(isGold: false, isRedFive: table.isRedFive(tile))
        guard let replacement = table.meldFace(for: tile, move: move) else { return name }
        return localizedString("\(name)，当作\(replacement.spokenName)")
    }

    private func title(_ move: Move, table: TableState) -> String {
        switch move {
        case .win:
            return switch table.step {
            case .opening: localizedString(.init("table.action.robGold", defaultValue: "抢金"))
            case .openingFlowerWin: variantText("pattern.\((table.hongKongFlowerPattern ?? .eightFlowers).rawValue)")
            case .claim: localizedString("胡")
            default: table.canDeclareThreeGold ? WinPattern.threeGold.localizedTitle
                : localizedString(.init("table.action.selfDraw", defaultValue: "自摸"))
            }
        case .pass:
            if table.step == .turn, table.ruleset == .singapore { return variantText("variant.sg.finish") }
            if table.step == .turn, table.wuhanSeaDraw == true { return variantText("variant.wh.passSeaDraw") }
            return localizedString("过")
        case .claimKongReveal(let id, .win):
            let face = table.kongRevealTiles?.first { $0.id == id }?.kind.spokenName ?? ""
            return "\(localizedString("胡")) · \(face)"
        default:
            guard let kind = move.meld?.kind else { return "" }
            let tiles = table.tiles(inMeld: move)
            let faces = tiles.map { meldTileName($0, move: move, table: table) }.formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
            if move.sealsKong { return "\(variantText("variant.cs.readyKong")) · \(faces)" }
            if kind == .readyChow { return "\(variantText("variant.hb.readyChow")) · \(faces)" }
            if kind.isChow { return localizedString("吃 \(faces)") }
            if move.substitutesTiles || tiles.contains(where: table.isRedFive) {
                return localizedString("\(kind.label) \(faces)")
            }
            let face = tiles.first.map { (table.meldFace(for: $0, move: move) ?? $0.kind).spokenName } ?? ""
            return localizedString("\(kind.label) \(face)")
        }
    }

    private func send(_ move: Move, throwFrom source: CGRect? = nil) {
        guard let table = session.table, pendingThrow == nil, !localDrawInFlight(table), canSubmit(move, on: table) else { return }
        if table.step != .opening, case .discard(let id) = move,
           let tile = table.drawn?.id == id ? table.drawn : table.hand.first(where: { $0.id == id }),
           let effect = discardRestriction(tile, at: table) {
            restrictedDiscard = RestrictedDiscard(tile: tile, revision: session.revision, effect: effect, source: source)
            return
        }
        commit(move, throwFrom: source)
    }

    private func discardRestriction(_ tile: Tile, at table: TableState) -> RestrictedDiscard.Effect? {
        if table.isGold(tile) { return .fuzhou(alreadyRestricted: table.viewerMustSelfDraw) }
        if table.ruleset == .tianjin, table.wildcardKinds?.contains(tile.kind) == true,
           table.players.first(where: { $0.seat == table.viewer })?.winBlocked != true {
            return .tianjin
        }
        return nil
    }

    private func localDrawInFlight(_ table: TableState) -> Bool {
        !reduceMotion && table.drawn != nil && drawCue?.seat == table.viewer
    }

    private func previewsOwnTurnMeld(_ table: TableState) -> Bool {
        table.step == .turn && meldPreview != nil
    }

    private func canSubmit(_ move: Move, on table: TableState) -> Bool {
        guard active, !arranging, opening == nil, session.moveStatus == nil, table.canSubmit(move) else { return false }
        if previewsOwnTurnMeld(table) {
            switch move {
            case .discard, .replaceFlower: return false
            default: break
            }
        }
        return true
    }

    private func commit(_ move: Move, throwFrom source: CGRect? = nil) {
        guard let table = session.table, canSubmit(move, on: table) else { return }
        if let source, !reduceMotion, case .discard(let id) = move {
            pendingThrow = PendingThrow(tileID: id, source: source)
        }
        guard session.submit(move) else {
            pendingThrow = nil
            return
        }
        meldPreview = nil
        robGoldChoice = nil
        selectedID = nil
    }

    private func resetDiscardMotion() {
        pendingThrow = nil
        discardFlight = nil
        claimFlight = nil
        presentedClaimFlightID = nil
    }
}

private struct ActionPreviewPanel<Content: View>: View {
    let maximumHeight: CGFloat
    let identifier: String
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat?

    var body: some View {
        let height = min(contentHeight ?? .infinity, maximumHeight)
        ScrollView {
            VStack(spacing: 6, content: content)
                .foregroundStyle(TeaTheme.ink)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self, of: { ceil($0.size.height) }) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier(identifier)
        .frame(idealHeight: height.isFinite ? height : nil, maxHeight: height)
        .teaPanel(corner: 14)
    }
}

private struct TableToolbarPlacement: ViewModifier {
    func body(content: Content) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            // The Duo's floating side bar can intercept taps on the felt after rotating mid-hand.
            content.toolbarVerticalBehavior(.disabled)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

@available(iOS 26.0, *)
private struct TableEdgeBackSwipe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreContentSwipe()
    }

    final class Controller: UIViewController {
        private weak var contentSwipe: UIGestureRecognizer?
        private let edgeOnly = EdgeOnlyDelegate()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let swipe = navigationController?.interactiveContentPopGestureRecognizer,
                  swipe.delegate !== edgeOnly else { return }
            restoreContentSwipe()
            contentSwipe = swipe
            edgeOnly.original = swipe.delegate
            // UIKit can also use the content recognizer for a swipe from the edge.
            swipe.delegate = edgeOnly
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restoreContentSwipe()
        }

        func restoreContentSwipe() {
            if let contentSwipe, contentSwipe.delegate === edgeOnly {
                contentSwipe.delegate = edgeOnly.original
            }
            contentSwipe = nil
            edgeOnly.original = nil
        }
    }

    final class EdgeOnlyDelegate: NSObject, UIGestureRecognizerDelegate {
        nonisolated(unsafe) weak var original: (any UIGestureRecognizerDelegate)?

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gesture.view else { return false }
            let x = touch.location(in: view).x
            let distance = view.effectiveUserInterfaceLayoutDirection == .leftToRight
                ? x - view.bounds.minX : view.bounds.maxX - x
            guard (0...20).contains(distance) else { return false }
            return original?.gestureRecognizer?(gesture, shouldReceive: touch) ?? true
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            if let original, original.responds(to: selector) { return original }
            return super.forwardingTarget(for: selector)
        }
    }
}

private struct OpeningSkipTarget: UIViewRepresentable {
    static let duration = Duration.milliseconds(500)

    let region: Path
    @Binding var started: ContinuousClock.Instant?
    let skip: () -> Void

    func makeUIView(context: Context) -> HoldControl {
        let control = HoldControl()
        control.isOpaque = false
        return control
    }

    func updateUIView(_ control: HoldControl, context: Context) {
        control.region = region
        control.onPressChanged = { started = $0 }
        control.onSkip = skip
    }

    static func dismantleUIView(_ control: HoldControl, coordinator: ()) {
        control.onPressChanged = nil
        control.onSkip = nil
        control.cancelHold()
    }

    final class HoldControl: UIControl {
        var region = Path()
        var onPressChanged: ((ContinuousClock.Instant?) -> Void)?
        var onSkip: (() -> Void)?
        private var holdTask: Task<Void, Never>?

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            super.point(inside: point, with: event) && region.contains(point)
        }

        override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            guard region.contains(touch.location(in: self)) else { return false }
            holdTask?.cancel()
            let clock = ContinuousClock()
            let started = clock.now
            holdTask = Task { [weak self] in
                do { try await clock.sleep(until: started + OpeningSkipTarget.duration) }
                catch { return }
                guard let self, !Task.isCancelled, isTracking else { return }
                onSkip?()
            }
            onPressChanged?(started)
            return true
        }

        override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
            guard !region.contains(touch.location(in: self)) else { return true }
            cancelHold()
            return false
        }

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            super.endTracking(touch, with: event)
            cancelHold()
        }

        override func cancelTracking(with event: UIEvent?) {
            super.cancelTracking(with: event)
            cancelHold()
        }

        func cancelHold() {
            holdTask?.cancel()
            holdTask = nil
            onPressChanged?(nil)
        }
    }
}

private struct TableOverview: View {
    let table: TableState
    let names: [Seat: String]
    let latest: TableDiscard?
    let historyAvailable: Bool
    let showHistory: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("积分").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(table.players) { player in
                    HStack(spacing: 8) {
                        SeatBadge(seat: table.wind(for: player.seat))
                        Text(name(player.seat)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(player.score)").monospacedDigit().fontWeight(.semibold).layoutPriority(1)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(table.wind(for: player.seat).localizedWindName)风，\(name(player.seat))，\(player.score)分")
                    .accessibilityIdentifier("overview-score-\(player.seat.id)")
                }
            }
            .padding(14)
            .teaPanel()

            let recent = table.recentDiscards(excluding: table.result == nil ? latest : nil)
            VStack(alignment: .leading, spacing: 10) {
                Button(action: showHistory) {
                    HStack {
                        Text(recent.isEmpty ? localizedString("出牌与亮牌记录") : localizedString("最近出牌"))
                            .font(.headline)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .frame(minHeight: TeaTheme.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!historyAvailable)
                .accessibilityHint("打开完整的出牌与亮牌记录")
                .accessibilityIdentifier("overview-open-history")

                if !recent.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 3), spacing: 8) {
                        ForEach(recent.reversed()) { discard in recentTile(discard) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .teaPanel()
        }
        .foregroundStyle(TeaTheme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-overview")
    }

    private func recentTile(_ discard: TableDiscard) -> some View {
        let claim = table.claim(of: discard)
        return VStack(spacing: 3) {
            TileFace(kind: discard.tile.kind, gold: table.isGold(discard.tile), isRedFive: table.isRedFive(discard.tile))
                .frame(width: 31, height: 42)
                .opacity(claim == nil ? 1 : 0.65)
            VStack(spacing: 2) {
                HStack(spacing: 3) {
                    Text(table.wind(for: discard.seat).localizedWindAbbreviation)
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(name(discard.seat)).truncationMode(.middle)
                }
                if let claim {
                    Text("被\(claim.compactAction)")
                        .fontWeight(.semibold)
                        .foregroundStyle(TeaTheme.brass)
                }
            }
            .font(.caption2)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([table.discardSummary(discard, playerName: name(discard.seat)),
                             claim.map { discardClaimSummary(playerName: claimNames($0.seats, name: name), action: $0.action) }]
            .compactMap { $0 }.joined(separator: "\n"))
        .accessibilityIdentifier("overview-discard-\(discard.id)")
    }

    private func name(_ seat: Seat) -> String { displayName(seat, viewer: table.viewer, names: names) }
}

private struct TableHistory: View {
    var table: TableState
    var names: [Seat: String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let timeline = table.discardTimeline ?? []
        let recorded = table.recordedDiscardIDs
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if !timeline.isEmpty {
                        Text("按出牌顺序").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(timeline) { discard in
                            discardRow(discard)
                            Divider()
                        }
                    } else if !table.hasKnownDiscard {
                        Text("本局还没有出牌").foregroundStyle(TeaTheme.muted)
                    }
                    Text("各家牌组").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(table.players) { player in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(table.wind(for: player.seat).localizedWindName) · \(name(player.seat))")
                                .font(.headline)
                                .foregroundStyle(TeaTheme.brass)
                            Text("花牌 \(player.flowerCount) · 积分 \(player.score)")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(TeaTheme.muted)
                            ForEach(Array(table.displayedMelds(for: player).enumerated()), id: \.offset) { index, meld in
                                MeldTiles(meld: meld, width: 23,
                                          concealedKongBacks: table.step == .finished ? [] : table.ruleset.concealedKongBacks ?? [],
                                          redFiveIDs: Set(meld?.tiles.filter(table.isRedFive).map(\.id) ?? []))
                                    .accessibilityIdentifier("history-meld-\(player.seat.id)-\(index)")
                                if let source = meld?.from {
                                    Text("来自\(name(source))的出牌").font(.caption).foregroundStyle(TeaTheme.muted)
                                }
                            }
                            let earlier = player.discards.filter { !recorded.contains($0.id) }
                            if !earlier.isEmpty {
                                Text("早前打出的牌（按座位）").font(.subheadline)
                                ForEach(earlier) { tile in
                                    discardRow(TableDiscard(seat: player.seat, tile: tile))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .teaPanel()
                    }
                }
                .padding(TeaTheme.gutter)
                .frame(maxWidth: TeaTheme.contentWidth)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("table-history-scroll")
            .modifier(HingeSafeContent())
            .teaBackdrop()
            .navigationTitle("出牌与亮牌记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
    private func discardRow(_ discard: TableDiscard) -> some View {
        HStack(spacing: 10) {
            TileFace(kind: discard.tile.kind, gold: table.isGold(discard.tile), isRedFive: table.isRedFive(discard.tile))
                .frame(width: 28, height: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(table.discardSummary(discard, playerName: name(discard.seat)))
                if let claim = table.claim(of: discard) {
                    Text(discardClaimSummary(playerName: claimNames(claim.seats, name: name), action: claim.action))
                        .font(.subheadline).foregroundStyle(TeaTheme.brass)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history-discard-\(discard.id)")
    }

    private func name(_ seat: Seat) -> String { displayName(seat, viewer: table.viewer, names: names) }
}

@MainActor
func displayName(_ seat: Seat, viewer: Seat, names: [Seat: String]) -> String {
    if seat == viewer { return localizedString("你") }
    if let name = names[seat] { return name }
    switch seat {
    case .east: return localizedString("电脑甲")
    case .south: return localizedString("电脑乙")
    case .west: return localizedString("电脑丙")
    case .north: return localizedString("电脑丁")
    }
}

@MainActor
private enum MeldAction: String {
    case chow, pung, kong

    var label: String {
        switch self {
        case .chow: MeldKind.chow.label
        case .pung: MeldKind.pung.label
        case .kong: localizedString("杠")
        }
    }
}

@MainActor
extension MeldKind {
    fileprivate var action: MeldAction {
        switch self {
        case .chow, .readyChow: .chow
        case .pung, .americanQuint, .americanSextet: .pung
        case .openKong, .concealedKong, .addedKong: .kong
        }
    }

    var actionLabel: String {
        switch self {
        case .americanQuint, .americanSextet: label
        default: action.label
        }
    }

    var label: String {
        switch self {
        case .chow: localizedString("吃")
        case .readyChow: variantText("variant.hb.readyChow")
        case .pung: localizedString("碰")
        case .americanQuint: variantText("variant.american.quint")
        case .americanSextet: variantText("variant.american.sextet")
        case .openKong: localizedString("明杠")
        case .concealedKong: localizedString("暗杠")
        case .addedKong: localizedString("加杠")
        }
    }
}

private extension Move {
    var meld: (kind: MeldKind, ids: [Tile.ID])? {
        switch self {
        case .meld(let kind, let ids), .sealKong(let kind, let ids), .feiMeld(let kind, let ids, _),
             .substitutedMeld(let kind, let ids, _):
            return (kind, ids)
        case .claimKongReveal(_, .meld(let kind, let ids)), .claimKongReveal(_, .sealKong(let kind, let ids)):
            return (kind, ids)
        default:
            return nil
        }
    }

    var substitutesTiles: Bool {
        switch self {
        case .feiMeld, .substitutedMeld: true
        default: false
        }
    }

    func representedFace(for tile: Tile) -> TileKind? {
        if case .substitutedMeld(_, _, let substitutions) = self {
            return substitutions.first { $0.id == tile.id }?.face
        }
        guard tile.kind.suit == .fei, case .feiMeld(_, let ids, let face) = self, ids.contains(tile.id) else { return nil }
        return face
    }

    var sealsKong: Bool {
        switch self {
        case .sealKong, .claimKongReveal(_, .sealKong): true
        default: false
        }
    }

    @MainActor var discardClaimLabel: String { meld?.kind.actionLabel ?? localizedString("胡") }
}

extension TableState {
    func xiamenFace(for tile: Tile) -> TileKind? {
        tile.kind == TileKind(.dragon, 3) ? xiamenWhiteFace : nil
    }

    fileprivate func meldFace(for tile: Tile, move: Move) -> TileKind? {
        if let face = move.representedFace(for: tile) ?? xiamenFace(for: tile) { return face }
        guard move.meld?.kind == .addedKong else { return nil }
        return players.first(where: { $0.seat == viewer })?.melds.lazy.compactMap {
            $0.wildcardRepresentations?[tile.id]
        }.first
    }

    func tiles(inMeld move: Move) -> [Tile] {
        guard let meld = move.meld else { return [] }
        let revised = ruleset == .americanNMJL && step == .turn
            ? players.first(where: { $0.seat == viewer })?.melds.last : nil
        let rack = hand + [drawn].compactMap { $0 } + (revised?.tiles ?? [])
        let used = rack.filter { meld.ids.contains($0.id) }
        if meld.kind == .addedKong, let tile = used.first {
            let face = meldFace(for: tile, move: move) ?? tile.kind
            if let pung = players.first(where: { $0.seat == viewer })?.melds.first(where: {
                $0.kind == .pung && $0.representedFirstFace == face
            }) {
                return pung.tiles + used
            }
        }
        let offered: [Tile] = if case .claimKongReveal(let id, _) = move {
            (kongRevealTiles ?? []).filter { $0.id == id }
        } else if step == .claim {
            [offeredTile].compactMap { $0 }
        } else if let revised, let called = discardTimeline?.last?.tile, revised.tiles.contains(called) {
            [called]
        } else {
            []
        }
        return (used + offered).sorted {
            (meldFace(for: $0, move: move) ?? $0.kind) < (meldFace(for: $1, move: move) ?? $1.kind)
        }
    }
}

@MainActor
private extension DiscardClaimFeedback {
    var message: String {
        switch self {
        case .pending(let move):
            localizedString("已选\(move.discardClaimLabel)，等其他玩家回应")
        case .overridden(.win, _):
            localizedString("其他玩家优先胡牌")
        case .overridden(let move, let winner):
            localizedString("有人\(winner == .win ? localizedString("胡牌") : winner.discardClaimLabel)，这次没\(move.discardClaimLabel)成")
        }
    }
}
