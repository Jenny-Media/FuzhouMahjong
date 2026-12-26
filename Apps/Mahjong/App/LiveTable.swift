import FuzhouCore
import SwiftUI

struct OpponentRackCounts {
    let total: Int
    let landed: Int

    init(_ player: TableState.Player, at table: TableState, pendingDraw: Seat?, reduceMotion: Bool) {
        total = max(0, table.concealedCount(for: player))
        let collecting = !reduceMotion && table.step == .turn && pendingDraw == player.seat
            && table.current == player.seat && player.seat != table.viewer
        landed = collecting ? max(0, total - 1) : total
    }
}

struct FlowerStripLayout {
    let tiles: ArraySlice<Tile>
    let hiddenCount: Int
    let labelWidth: CGFloat
    let countWidth: CGFloat
    let tileWidth: CGFloat
    let spacing: CGFloat

    init(_ player: TableState.Player, highlighted: Set<Tile.ID>, width: CGFloat, height: CGFloat) {
        let flowers = player.exposedFlowers ?? []
        let faceWidth = height * TileFace.artworkAspectRatio
        labelWidth = min(13, width * 0.24)
        let overflowWidth = min(player.flowerCount < 10 ? 12 : 17, width * 0.34)
        let tileSpace = width - labelWidth
        let capacity = Int(tileSpace / (faceWidth + 1))
        let compactCapacity = Int(max(0, tileSpace - overflowWidth - 1) / (faceWidth + 1))
        // Newly revealed flowers are appended to the row. Keep the full reveal visible while it is highlighted.
        let revealed = flowers.reversed().prefix { highlighted.contains($0.id) }.count
        let visibleCount = player.flowerCount <= capacity ? capacity : max(1, compactCapacity, revealed)
        tiles = flowers.suffix(visibleCount)
        hiddenCount = max(0, player.flowerCount - tiles.count)
        countWidth = hiddenCount > 0 ? overflowWidth : 0
        let available = max(0, tileSpace - countWidth)
        let gaps = CGFloat(tiles.count + (hiddenCount > 0 ? 1 : 0))
        spacing = min(1, available / (2 * max(1, gaps)))
        tileWidth = min(faceWidth, (available - gaps * spacing) / CGFloat(max(1, tiles.count)))
    }
}

struct LiveTable<Controls: View, DrawDock: View>: View {
    let table: TableState
    let names: [Seat: String]
    let latest: TableDiscard?
    let opening: OpeningDeal.Stage?
    let drawingFromReserve: Bool?
    var pendingDraw: Seat? = nil
    var highlightedFlowers: Set<Tile.ID> = []
    var emphasizedWinner: Seat? = nil
    let paused: Bool
    let size: CGSize
    let showsDrawDock: Bool
    var showsInlineResultActions = true
    var revealInHandPane = false
    var tabletSeating = false
    var showsDiscardStrip = true
    var scrollsInShortWindows = false
    var reservesActionSpace = true
    var showsOwnPublicTiles = true
    let flyingDiscard: Tile.ID?
    let flyingClaim: Tile.ID?
    @Binding var inspectedSeat: Seat?
    let onOfferedTileFrame: (Tile.ID, CGRect) -> Void
    var onClaimAnimationUnavailable: () -> Void = {}
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let drawDock: () -> DrawDock

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.boardStyle) private var board
    @Environment(\.tileMaterial) private var tileMaterial
    @ScaledMetric(relativeTo: .caption) private var minimumVerticalSeatHeader: CGFloat = 32

    private let inset: CGFloat = 10
    private let gap: CGFloat = 6
    private let stripHeight: CGFloat = 24
    private var liveControlsHeight: CGFloat { reservesActionSpace ? TeaTheme.hitTarget + 48 + 4 + 12 : 0 }
    private var usesCompactLayout: Bool { scrollsInShortWindows && size.height - 2 * inset < 365 }
    private var tableEvent: TableDiscard? {
        table.kongOfferTile.map { TableDiscard(seat: table.current, tile: $0) } ?? latest
    }

    private func winnerBorderWidth(for seat: Seat) -> CGFloat {
        !reduceMotion && emphasizedWinner == seat ? 5 : 2.5
    }

    private func inspectedHandCount(for player: TableState.Player) -> Int? {
        guard opening == nil, player.seat != table.viewer else { return nil }
        if let result = table.result, result.winner == player.seat, !result.isEightFlowersOnly {
            return result.winningHand.isEmpty ? nil : result.winningHand.count
        }
        return table.concealedCount(for: player)
    }

    var body: some View {
        let width = max(0, size.width - inset * 2)
        let height = max(0, size.height - inset * 2)
        Group {
            if usesCompactLayout {
                compactTable(width: width)
                    .onAppear(perform: onClaimAnimationUnavailable)
            } else if opening == nil, table.result == nil, typeSize.isAccessibilitySize {
                scrollingLiveTable(width: width)
                    .onAppear(perform: onClaimAnimationUnavailable)
            } else if let result = table.result, let winner = result.winner, !revealInHandPane,
                      winner == table.viewer || typeSize.isAccessibilitySize {
                VStack(spacing: gap) {
                    if !typeSize.isAccessibilitySize {
                        if width < 450 {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: gap) {
                                ForEach(table.seats) { seat in seatSummary(seat) }
                            }
                        } else {
                            seatSummaries
                        }
                    }
                    WinningHandReveal(table: table, result: result, winner: winner,
                                      name: name(of: winner), width: width) {
                        if typeSize.isAccessibilitySize {
                            ForEach(table.seats) { seat in seatSummary(seat) }
                        }
                    }
                    if showsInlineResultActions { controls() }
                }
            } else if !tabletSeating, !showsDrawDock, width >= 455, width > height {
                wideTable(width: width, height: height)
            } else {
                seatedTable(width: width, height: height)
            }
        }
        .frame(width: width, height: height)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(board.ink)
        .transformAnchorPreference(key: TableAnchors.self, value: .bounds) {
            if opening != nil { $0[.felt] = $1 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-surface")
        .modifier(Felt(gameTable: true))
        .onChange(of: table.roundNumber) { inspectedSeat = nil }
        .sheet(item: $inspectedSeat) { seat in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let player = table.presentedPlayer(seat, opening: opening) {
                            let melds = table.displayedMelds(for: player)
                            Text("\(table.wind(for: seat).localizedWindName)风 · \(player.score)分")
                                .font(.subheadline).foregroundStyle(TeaTheme.muted)
                            if let declaration = publicDeclaration(for: player) {
                                Label(declaration.spoken, systemImage: declaration.icon)
                                    .font(.subheadline.weight(.semibold))
                            }
                            if let count = inspectedHandCount(for: player) {
                                Text("手牌 \(count) 张").font(.subheadline)
                                    .accessibilityIdentifier("inspected-rack-count")
                            }
                            if player.flowerCount > 0 {
                                Text(table.bonusCountLabel(for: player)).font(.headline)
                                if let flowers = player.exposedFlowers, !flowers.isEmpty {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                                        ForEach(flowers) { tile in
                                            TileFace(kind: tile.kind).frame(width: 36, height: 50)
                                                .accessibilityElement(children: .ignore)
                                                .accessibilityLabel(tile.kind.spokenName)
                                        }
                                    }
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("inspected-flowers-\(seat.id)")
                                }
                            }
                            if let tiles = player.bloodFlowWinningTiles, !tiles.isEmpty {
                                Text(variantText("variant.flow.winningTiles")).font(.headline)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                                    ForEach(tiles) { tile in
                                        TileFace(kind: tile.kind).frame(width: 36, height: 50)
                                            .accessibilityElement(children: .ignore)
                                            .accessibilityLabel(tile.kind.spokenName)
                                    }
                                }
                                .accessibilityIdentifier("blood-flow-winning-tiles-\(seat.id)")
                            }
                            if let revealed = table.revealedOpeningTiles?[seat], !revealed.isEmpty {
                                Text(variantText("variant.cs.revealedOpening")).font(.headline)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                                    ForEach(revealed) { tile in
                                        TileFace(kind: tile.kind).frame(width: 36, height: 50)
                                            .accessibilityLabel(tile.kind.spokenName)
                                    }
                                }
                            }
                            if let revealed = table.revealedTenpaiHands?[seat] {
                                Text(variantText("variant.riichi.tenpai")).font(.headline)
                                RevealedTenpaiTiles(tiles: revealed, table: table)
                            }
                            if let north = table.exposedNorthTiles?[seat], !north.isEmpty {
                                Text(variantText("variant.sanma.northTiles")).font(.headline)
                                HStack(spacing: 4) {
                                    ForEach(north) { tile in
                                        TileFace(kind: tile.kind).frame(width: 36, height: 50)
                                            .accessibilityLabel(tile.kind.spokenName)
                                    }
                                }
                                .accessibilityIdentifier("exposed-north-\(seat.id)")
                            }
                            if melds.isEmpty, player.flowerCount == 0, player.bloodFlowWinningTiles?.isEmpty != false,
                               table.revealedOpeningTiles?[seat]?.isEmpty != false, table.exposedNorthTiles?[seat]?.isEmpty != false,
                               table.revealedTenpaiHands?[seat] == nil {
                                Text("还没有亮出的牌")
                            }
                            ForEach(Array(melds.enumerated()), id: \.offset) { index, meld in
                                MeldTiles(meld: meld, width: 40, concealedKongBacks: concealedKongBacks,
                                          redFiveIDs: Set(meld?.tiles.filter(table.isRedFive).map(\.id) ?? []))
                                    .accessibilityIdentifier("inspected-meld-\(meld.map { String($0.id) } ?? "concealed-\(index)")")
                            }
                        }
                    }
                    .padding(TeaTheme.gutter)
                    .frame(maxWidth: TeaTheme.contentWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .modifier(HingeSafeContent())
                .teaBackdrop()
                .navigationTitle("\(name(of: seat))的亮牌")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { inspectedSeat = nil } } }
            }
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var seatSummaries: some View {
        HStack(spacing: gap) {
            ForEach(table.seats) { seat in seatSummary(seat) }
        }
    }

    private func compactTable(width: CGFloat) -> some View {
        let scrollsDiscard = opening == nil && typeSize.isAccessibilitySize
        let showsSettledDraw = showsDrawDock && table.drawn != nil
        let reservesDrawDock = showsDrawDock && (!scrollsDiscard || table.drawn != nil)
        return VStack(spacing: gap) {
            if let result = table.result {
                if let winner = result.winner {
                    WinningHandReveal(table: table, result: result, winner: winner,
                                      name: name(of: winner), width: width) {
                        compactSeats
                    }
                } else {
                    ScrollView {
                        VStack(spacing: gap) {
                            Text("流局")
                                .font(.headline)
                                .foregroundStyle(board.accent)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("drawn-hand")
                            compactSeats
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if showsInlineResultActions || showsSettledDraw {
                    HStack(alignment: .bottom, spacing: gap) {
                        if showsInlineResultActions { controls().fixedSize(horizontal: false, vertical: true) }
                        if showsSettledDraw {
                            drawDock().dynamicTypeSize(...DynamicTypeSize.xxxLarge).layoutPriority(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: 8) {
                    if opening == nil, let latest = tableEvent {
                        if scrollsDiscard {
                            pinnedDiscard(latest)
                        } else {
                            discardSummary(latest)
                                .lineLimit(2)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    Spacer(minLength: 0)
                    compactWall
                }
                .frame(height: 52)
                .anchorPreference(key: TableAnchors.self, value: .bounds) { [.center: $0] }
                ScrollView {
                    VStack(alignment: .leading, spacing: gap) {
                        if scrollsDiscard, let latest = tableEvent {
                            discardDetails(latest)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                        }
                        compactSeats
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .transformAnchorPreference(key: TableAnchors.self, value: .bounds) {
                    if opening != nil { $0[.seatScrollViewport] = $1 }
                }
                scrollingControls(wide: false, width: width, reservesDrawDock: reservesDrawDock)
            }
        }
    }

    private var compactSeats: some View {
        ForEach(table.seats.indices, id: \.self) { offset in
            seatSummary(table.advanced(from: table.viewer, by: offset))
        }
    }

    private func discardSummary(_ discard: TableDiscard) -> some View {
        HStack(spacing: 8) {
            discardFace(discard).accessibilityHidden(true)
            discardDetails(discard)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(table.kongOfferTile == nil ? "latest-discard" : "kong-offer")
    }

    private func pinnedDiscard(_ discard: TableDiscard) -> some View {
        HStack(spacing: 8) {
            discardFace(discard)
            Text(table.discardDescription(discard.tile))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([discardOwner(discard), discardClaim(discard)].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityIdentifier(table.kongOfferTile == nil ? "latest-discard" : "kong-offer")
    }

    private func discardFace(_ discard: TableDiscard) -> some View {
        TileFace(kind: discard.tile.kind, gold: table.isGold(discard.tile), isRedFive: table.isRedFive(discard.tile),
                 representedFace: table.xiamenFace(for: discard.tile))
            .frame(width: 38, height: 52)
            .rotationEffect(.degrees(table.riichiDeclarationDiscards?[discard.seat] == discard.id ? 90 : 0))
            .anchorPreference(key: TableAnchors.self, value: .bounds) { [.latestDiscard: $0] }
            .opacity(flyingDiscard == discard.id ? 0 : 1)
    }

    private func discardDetails(_ discard: TableDiscard) -> some View {
        VStack(alignment: .leading) {
            Text(discardOwner(discard)).font(.headline)
            if let claim = discardClaim(discard) { Text(claim).font(.subheadline) }
        }
    }

    private func discardOwner(_ discard: TableDiscard) -> String {
        if table.kongOfferTile == discard.tile {
            let owner = kongOwner(discard.seat)
            let tile = table.discardDescription(discard.tile)
            return localizedString("\(owner) · \(tile)")
        }
        return table.discardSummary(discard, playerName: name(of: discard.seat))
    }

    private func kongOwner(_ seat: Seat) -> String {
        let player = name(of: seat)
        let action = variantText("variant.kong.offer")
        return localizedString("\(player) · \(action)")
    }

    private func discardClaim(_ discard: TableDiscard) -> String? {
        table.claim(of: discard).map { discardClaimSummary(playerName: claimNames($0.seats, name: name(of:)), action: $0.action) }
    }

    private var compactWall: some View {
        VStack(alignment: .trailing, spacing: 4) {
            wallSources
            TimelineView(.animation(minimumInterval: 1 / 30, paused: opening?.isDealing != true)) { time in
                HStack(spacing: 4) {
                    ForEach(Array(table.seats.indices.dropFirst().reversed()), id: \.self) { offset in
                        let seat = table.advanced(from: table.viewer, by: offset)
                        let dealt = opening?.landed(for: seat, at: time.date, table: table) ?? 0
                        SeatBadge(seat: table.wind(for: seat), highlighted: pendingDraw == seat, board: board)
                            .dynamicTypeSize(...DynamicTypeSize.large)
                            .overlay(alignment: .bottom) {
                                if opening?.isDealing == true, dealt > 0 {
                                    Capsule().fill(board.accent)
                                        .frame(width: 16 * CGFloat(dealt) / CGFloat(table.ruleset.rackSize), height: 2)
                                }
                            }
                            .anchorPreference(key: TableAnchors.self, value: .bounds) { [.player(seat): $0] }
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    private func scrollingLiveTable(width: CGFloat) -> some View {
        let wide = width >= 520 && width > size.height
        let layout = wide ? AnyLayout(HStackLayout(spacing: gap)) : AnyLayout(VStackLayout(spacing: gap))
        return layout {
            ScrollView {
                VStack(alignment: .leading, spacing: gap) {
                    if let latest = tableEvent { discardSummary(latest) }
                    ForEach(table.seats.indices, id: \.self) { offset in
                        seatSummary(table.advanced(from: table.current, by: offset))
                    }
                    wallSources
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            scrollingControls(wide: wide, width: width, reservesDrawDock: showsDrawDock)
        }
    }

    private func scrollingControls(wide: Bool, width: CGFloat, reservesDrawDock: Bool) -> some View {
        HStack(alignment: .bottom, spacing: gap) {
            ViewThatFits(in: .horizontal) {
                controls().fixedSize()
                ScrollView(.horizontal) { controls().fixedSize() }
                    .fixedSize(horizontal: false, vertical: true)
            }
            if reservesDrawDock { drawDock().layoutPriority(1) }
        }
        .frame(maxWidth: wide ? width * 0.46 : .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private func seatSummary(_ seat: Seat) -> some View {
        if let player = table.presentedPlayer(seat, opening: opening) {
            let won = table.result?.winner == seat || player.alreadyWon == true
            let acting = opening == nil && !paused && table.step == .turn && table.current == seat
            let role = won ? localizedString("本局赢家") : acting ? localizedString("当前回合") : nil
            let shape = RoundedRectangle(cornerRadius: 8)
            let showsPublicTiles = seat != table.viewer || showsOwnPublicTiles
            let melds = showsPublicTiles ? table.displayedMelds(for: player) : []
            let hiddenKongs = melds.indices.filter { melds[$0] == nil }
            Button { inspectedSeat = seat } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(table.wind(for: seat).localizedWindName) · \(name(of: seat))").font(.subheadline.weight(.semibold))
                    Text([role, bloodFlowWins(for: player), showsPublicTiles ? table.northCount(for: seat) : nil,
                          table.dealer == seat ? localizedString("庄家") : nil,
                          localizedString("\(player.score)分")].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption.monospacedDigit()).foregroundStyle(board.ink)
                    if let declaration = publicDeclaration(for: player) {
                        Label(declaration.spoken, systemImage: declaration.icon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(board.ink)
                    }
                    if seat != table.viewer, let readyTiles = table.revealedTenpaiHands?[seat] {
                        RevealedTenpaiTiles(tiles: readyTiles, table: table)
                    } else if table.result == nil, seat != table.viewer {
                        Text(opening?.title ?? localizedString("手牌 \(table.concealedCount(for: player)) 张")).font(.caption)
                    }
                    if showsPublicTiles, table.result == nil, player.flowerCount > 0 || player.meldCount > 0 {
                        Text(table.publicTileCountSummary(for: player)).font(.caption)
                    }
                    ForEach(hiddenKongs, id: \.self) { _ in
                        MeldTiles(meld: nil, width: 15)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: TeaTheme.hitTarget, alignment: .leading)
                .padding(.horizontal, 6)
                .background(board.seatSurface, in: shape)
                .overlay {
                    if won {
                        shape.strokeBorder(board.accent, lineWidth: winnerBorderWidth(for: seat))
                            .allowsHitTesting(false)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("seat-score-\(seat.id)")
            .accessibilityHint("查看这位玩家的亮牌")
            .transformAnchorPreference(key: TableAnchors.self, value: .bounds) { anchors, bounds in
                // Compact opponent flights use the fixed badges beside the wall.
                if !usesCompactLayout { anchors[.player(seat)] = bounds }
                if opening != nil { anchors[.seatCard(seat)] = bounds }
            }
        }
    }

    private var seatScale: CGFloat {
        guard tabletSeating, ProcessInfo.processInfo.isiOSAppOnMac else { return 1 }
        return min(1.4, max(1, min(size.width / 1_000, size.height / 620)))
    }

    private func seatedTable(width: CGFloat, height: CGFloat) -> some View {
        let endWidth = min(tabletSeating ? 360 * seatScale : 280, width * 0.77)
        let endHeight = min(tabletSeating ? 76 * seatScale : 54, max(38, height * 0.16))
        let playerEndHeight = showsDrawDock ? max(72, endHeight) : endHeight
        let sideWidth = min(tabletSeating ? 144 * seatScale : 108, width * 0.25)
        let middleWidth = max(0, width - 2 * (sideWidth + gap))
        let middleHeight = max(0, height - endHeight - playerEndHeight - stripHeight - gap * 3)
        let liveFocusHeight = max(0, middleHeight - liveControlsHeight)
        let sideHeight = min(liveFocusHeight, tabletSeating ? 142 * seatScale : 118)

        return VStack(spacing: gap) {
            boardSeat(at: 2, width: endWidth, height: endHeight)
            playingArea(width: width, height: middleHeight) { focusHeight in
                HStack(alignment: .top, spacing: gap) {
                    // Keep the seats centered in the live area when the winning hand gains space.
                    boardSeat(at: 3, width: sideWidth, height: sideHeight, vertical: true)
                        .frame(height: liveFocusHeight)
                    discardFocus(width: middleWidth, height: focusHeight,
                                 stacked: !tabletSeating || focusHeight >= 150)
                    boardSeat(at: 1, width: sideWidth, height: sideHeight, vertical: true)
                        .frame(height: liveFocusHeight)
                }
            }
            tableStrip(width: width)
            if showsDrawDock {
                let dockWidth = TeaTheme.hitTarget
                let seatWidth = max(0, min(endWidth, width - 2 * (dockWidth + gap)))
                HStack(spacing: gap) {
                    Color.clear.frame(width: dockWidth, height: 1).accessibilityHidden(true)
                    seatCard(table.viewer, width: seatWidth, height: endHeight)
                    drawDock().frame(width: dockWidth, height: playerEndHeight)
                }
                .frame(height: playerEndHeight)
            } else {
                seatCard(table.viewer, width: endWidth, height: endHeight)
            }
        }
    }

    private func wideTable(width: CGFloat, height: CGFloat) -> some View {
        let playersWidth = min(width * 0.56, width - gap - 272)
        let seatWidth = (playersWidth - gap) / 2
        let seatHeight = max(0, (height - stripHeight - gap * 2) / 2)
        let centerWidth = max(0, width - playersWidth - gap)

        return HStack(spacing: gap) {
            VStack(spacing: gap) {
                Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                    GridRow {
                        boardSeat(at: 3, width: seatWidth, height: seatHeight)
                        boardSeat(at: 2, width: seatWidth, height: seatHeight)
                    }
                    GridRow {
                        seatCard(table.viewer, width: seatWidth, height: seatHeight)
                        boardSeat(at: 1, width: seatWidth, height: seatHeight)
                    }
                }
                tableStrip(width: playersWidth)
            }
            playingArea(width: centerWidth, height: height) { focusHeight in
                discardFocus(width: centerWidth, height: focusHeight, stacked: false)
            }
        }
    }

    @ViewBuilder
    private func boardSeat(at offset: Int, width: CGFloat, height: CGFloat, vertical: Bool = false) -> some View {
        if table.seats.count == 3, offset == 2 {
            Color.clear.frame(width: width, height: height).accessibilityHidden(true)
        } else {
            let position = table.seats.count == 3 && offset == 3 ? 2 : offset
            seatCard(table.advanced(from: table.viewer, by: position), width: width, height: height, vertical: vertical)
        }
    }

    private func playingArea<Focus: View>(width: CGFloat, height: CGFloat,
                                          @ViewBuilder focus: @escaping (CGFloat) -> Focus) -> some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                focus(geometry.size.height)
            }
            if table.result == nil {
                // Reserve room for a confirmation row and the action buttons on every live turn.
                ZStack(alignment: .bottom) {
                    Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                    controls()
                }
                .frame(height: min(height, liveControlsHeight))
            } else if showsInlineResultActions {
                controls().fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func seatCard(_ seat: Seat, width: CGFloat, height: CGFloat, vertical: Bool = false) -> some View {
        if let player = table.presentedPlayer(seat, opening: opening) {
            let acting = opening == nil && !paused && table.step == .turn && table.current == seat
            let won = table.result?.winner == seat || player.alreadyWon == true
            let highlighted = acting || won
            let dealer = table.dealer == seat
            let wind = table.wind(for: seat)
            let name = name(of: seat)
            let roles = [dealer ? localizedString("庄家") : nil,
                         won ? localizedString("本局赢家") : acting ? localizedString("当前回合") : nil]
                .compactMap { $0 }
            let spokenSeat = localizedString("\(wind.localizedWindName)风，\(name)，\(player.score)分")
            let declaration = publicDeclaration(for: player)
            let showsPublicTiles = seat != table.viewer || showsOwnPublicTiles
            let cardWidth = showsPublicTiles ? width : min(width, 112)
            let cardHeight = showsPublicTiles ? height : min(height, TeaTheme.hitTarget)
            let identityWidth = vertical || !showsPublicTiles ? cardWidth - 8 : min(tabletSeating ? 128 : 100, width * 0.49)
            let meldWidth = showsPublicTiles ? max(0, vertical ? width - 8 : width - identityWidth - 12) : 0
            let layout = vertical
                ? AnyLayout(VStackLayout(spacing: 4))
                : AnyLayout(HStackLayout(spacing: 4))
            let shape = RoundedRectangle(cornerRadius: 10)

            layout {
                HStack(spacing: 4) {
                    SeatBadge(seat: wind, highlighted: highlighted, board: board)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font((tabletSeating ? Font.subheadline : .caption).weight(.semibold))
                        HStack(spacing: 2) {
                            Text(dealer ? localizedString("庄 · \(player.score)") : player.score.formatted(.number.locale(GameLanguagePreference.shared.locale)))
                            if player.meldCount > 0 || player.flowerCount > 0 || player.bloodFlowWinningTiles?.isEmpty == false {
                                Image(systemName: "magnifyingglass")
                            }
                            if let count = player.bloodFlowWinningTiles?.count, count > 0 {
                                Label(count.formatted(.number.locale(GameLanguagePreference.shared.locale)), systemImage: "checkmark.seal")
                                    .labelStyle(.titleAndIcon)
                            }
                        }
                        .font((tabletSeating ? Font.caption : .caption2).monospacedDigit())
                        .foregroundStyle(highlighted ? board.accent : board.muted)
                        if let declaration {
                            Label(declaration.short, systemImage: declaration.icon)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(board.ink)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .frame(width: max(0, identityWidth), alignment: vertical ? .center : .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(([spokenSeat] + roles + [declaration?.spoken, bloodFlowWins(for: player)].compactMap { $0 }).joined(separator: "\n"))
                .accessibilityIdentifier("seat-score-\(seat.id)")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("查看这位玩家的亮牌")
                .accessibilityAction { inspectedSeat = seat }

                let counts = OpponentRackCounts(player, at: table, pendingDraw: pendingDraw, reduceMotion: reduceMotion)
                let melds = showsPublicTiles ? table.displayedMelds(for: player) : []
                let declarationHeight: CGFloat = declaration == nil ? 0 : 14
                let rackHeight = max(1, vertical ? height - (tabletSeating ? 46 : 40) - declarationHeight : height - 6)
                let hasFlowers = showsPublicTiles && player.flowerCount > 0
                let flowerHeight = hasFlowers ? min(tabletSeating ? 23 : 19, rackHeight * 0.44) : 0
                let groupHeight = max(0, rackHeight - (hasFlowers ? flowerHeight + 2 : 0))
                let readyTiles = seat == table.viewer ? nil : table.revealedTenpaiHands?[seat]
                let readyTileWidth = readyTiles.map { tiles in
                    min(18, meldWidth / CGFloat(max(1, tiles.count)),
                        groupHeight * (melds.isEmpty ? 1 : 0.35) * TileFace.artworkAspectRatio)
                } ?? 0
                let showsReadyTileFaces = readyTileWidth >= TileFace.minimumLabelWidth
                // Use spare header space for wind initials in short side cards and keep the rack size steady.
                let windTileHeight = ceil(TileFace.minimumLabelWidth / TileFace.artworkAspectRatio)
                let headerHeight = minimumVerticalSeatHeader + (tabletSeating ? 6 : 0) + declarationHeight
                let extraFlowerHeight: CGFloat = if vertical, hasFlowers,
                   player.exposedFlowers?.contains(where: { $0.kind.suit == .wind }) == true {
                    max(0, min(windTileHeight - flowerHeight, height - rackHeight - headerHeight))
                } else {
                    0
                }
                VStack(alignment: .leading, spacing: 2) {
                    VStack(alignment: .leading, spacing: 2) {
                        // Narrow cards keep the Ready badge and open the full rack in the seat inspector.
                        if showsReadyTileFaces, let readyTiles {
                            RevealedTenpaiTiles(tiles: readyTiles, table: table, compactTileWidth: readyTileWidth)
                        }
                        if melds.isEmpty {
                            if readyTiles == nil, seat != table.viewer, !won {
                                opponentRack(player, counts: counts)
                            }
                        } else {
                            let showsBacks = readyTiles == nil && seat != table.viewer && !won && counts.total > 0
                            let backsHeight = min(8, groupHeight * 0.35)
                            if showsBacks {
                                smallRack(count: counts.landed, width: meldWidth)
                                    .frame(height: backsHeight)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("手牌 \(counts.total) 张")
                                    .accessibilityIdentifier("concealed-rack-\(seat.id)")
                            }
                            let rackSpace = showsBacks ? backsHeight + 2
                                : showsReadyTileFaces ? readyTileWidth / TileFace.artworkAspectRatio + 2 : 0
                            meldSummary(melds, seat: seat, width: meldWidth, height: max(0, groupHeight - rackSpace))
                                .accessibilityElement(children: .contain)
                                .accessibilityLabel("\(name)的牌组")
                                .accessibilityIdentifier("seat-melds-\(seat.id)")
                        }
                    }
                    .frame(width: meldWidth, height: groupHeight)
                    .transformAnchorPreference(key: TableAnchors.self, value: .bounds) { $0[.player(seat)] = $1 }
                    if hasFlowers {
                        BoardFlowerStrip(table: table, player: player, owner: name, highlightedFlowers: highlightedFlowers,
                                         width: meldWidth, height: flowerHeight + extraFlowerHeight)
                    }
                }
                .frame(width: meldWidth, height: rackHeight + extraFlowerHeight)
            }
            .frame(width: cardWidth, height: cardHeight)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .background(board.seatSurface.opacity(highlighted ? 0.94 : 0.72), in: shape)
            .overlay {
                shape.strokeBorder(board.accent.opacity(highlighted ? 1 : 0.34),
                                   lineWidth: won ? winnerBorderWidth(for: seat) : acting ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { inspectedSeat = seat }
            .transformAnchorPreference(key: TableAnchors.self, value: .bounds) {
                if opening != nil { $0[.seatCard(seat)] = $1 }
            }
            .accessibilityElement(children: .contain)
            .frame(width: width, height: height)
        }
    }

    private func smallRack(count: Int, width: CGFloat) -> some View {
        Canvas { context, size in
            let back = context.resolve(Image(decorative: tileMaterial.backArtwork))
            let tileWidth = min(size.height / 1.4, width / CGFloat(max(count, 1)))
            for index in 0..<count {
                OpeningDeal.drawBack(back, in: context,
                                     at: CGPoint(x: (CGFloat(index) + 0.5) * tileWidth, y: size.height / 2),
                                     width: tileWidth)
            }
        }
    }

    private func opponentRack(_ player: TableState.Player, counts: OpponentRackCounts) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: opening?.isDealing != true)) { time in
            let landed = opening?.landed(for: player.seat, at: time.date, table: table) ?? counts.landed
            Canvas { context, size in
                let back = context.resolve(Image(decorative: tileMaterial.backArtwork))
                for index in 0..<min(table.ruleset.rackSize, landed) {
                    let slot = OpeningDeal.opponentSlot(index, in: CGRect(origin: .zero, size: size), rackSize: table.ruleset.rackSize)
                    OpeningDeal.drawBack(back, in: context, at: slot.center, width: slot.width)
                }
                let extraLanded = opening.map {
                    player.seat == table.dealer && table.lastDraw?.isOpeningDeal == true
                        && $0.dealerTileLanded(at: time.date, rackSize: table.ruleset.rackSize, seatCount: table.seats.count)
                } ?? (counts.landed > table.ruleset.rackSize)
                if extraLanded {
                    let extra = OpeningDeal.opponentDealerSlot(in: CGRect(origin: .zero, size: size), rackSize: table.ruleset.rackSize)
                    OpeningDeal.drawBack(back, in: context, at: extra.center, width: extra.width)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(opening?.title ?? localizedString("手牌 \(counts.total) 张"))
        .accessibilityIdentifier("concealed-rack-\(player.seat.id)")
    }

    private func meldSummary(_ melds: [Meld?], seat: Seat, width: CGFloat, height: CGFloat) -> some View {
        let largestSet = melds.map { $0?.tiles.count ?? 4 }.max() ?? 4
        func faceWidth(columns: Int) -> CGFloat {
            let rows = (melds.count + columns - 1) / columns
            let cell = (width - CGFloat(columns - 1) * 3) / CGFloat(columns)
            let rowHeight = (height - CGFloat(rows - 1) * 2) / CGFloat(rows)
            return max(0, min(tabletSeating ? 27 : 22, (cell - CGFloat(largestSet - 1)) / CGFloat(largestSet),
                              rowHeight * TileFace.artworkAspectRatio))
        }
        let columns = (1...melds.count).max { faceWidth(columns: $0) < faceWidth(columns: $1) } ?? 1
        let groupWidth = max(0, (width - CGFloat(columns - 1) * 3) / CGFloat(columns))
        let tileWidth = faceWidth(columns: columns)
        let grid = Array(repeating: GridItem(.fixed(groupWidth), spacing: 3, alignment: .leading), count: columns)

        return ZStack(alignment: .leading) {
            Color.clear.accessibilityHidden(true)
            LazyVGrid(columns: grid, alignment: .leading, spacing: 2) {
                ForEach(Array(melds.enumerated()), id: \.offset) { index, meld in
                    if let meld {
                        HStack(spacing: 1) {
                            ForEach(Array(meld.tiles.enumerated()), id: \.element.id) { offset, tile in
                                Group {
                                    if meld.kind == .concealedKong, concealedKongBacks.contains(offset) {
                                        TileBack()
                                    } else {
                                        TileFace(kind: tile.kind, isRedFive: table.isRedFive(tile))
                                    }
                                }
                                .frame(width: tileWidth, height: tileWidth / TileFace.artworkAspectRatio)
                                .opacity(tile.id == flyingClaim ? 0 : 1)
                                .anchorPreference(key: TableAnchors.self, value: .bounds) { [.meldTile(tile.id): $0] }
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(meld.spokenName(redFiveIDs: Set(meld.tiles.filter(table.isRedFive).map(\.id))))
                        .accessibilityIdentifier("table-meld-\(meld.id)")
                    } else {
                        MeldTiles(meld: nil, width: tileWidth, showsLabel: false, spacing: 1)
                            .accessibilityIdentifier("table-meld-concealed-\(seat.id)-\(index)")
                    }
                }
            }
        }
        .frame(width: width, height: max(0, height))
    }

    private func tableStrip(width: CGFloat) -> some View {
        let tileWidth = min(17, max(0, (width - 118) / 6 - 3))
        return HStack(spacing: 8) {
            wallSources
            Spacer(minLength: 0)
            if showsDiscardStrip {
                let previous = table.recentDiscards(excluding: latest)
                HStack(spacing: 3) {
                    ForEach(0..<6) { index in
                        Group {
                            if index < previous.count {
                                let discard = previous[index]
                                let claimed = table.claim(of: discard) != nil
                                let label = discardOwner(discard)
                                TileFace(kind: discard.tile.kind, gold: table.isGold(discard.tile), isRedFive: table.isRedFive(discard.tile),
                 representedFace: table.xiamenFace(for: discard.tile))
                                    .opacity(claimed ? 0.55 : 1)
                                    .accessibilityLabel(claimed ? localizedString("\(label)，已被别人拿走") : label)
                            } else {
                                Color.clear.accessibilityHidden(true)
                            }
                        }
                        .frame(width: tileWidth, height: min(stripHeight, tileWidth / TileFace.artworkAspectRatio))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("按顺序排列的出牌记录")
            }
        }
        .frame(width: width, height: stripHeight)
    }

    private var wallSources: some View {
        let stacks = min(7, max(0, (table.remaining + 8) / 9))
        let pickup = max(0, stacks - 1)
        return HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(0..<7) { index in
                    ZStack {
                        if index < stacks, opening?.showsWall != false { stack }
                        if index == pickup, drawingFromReserve == false { pickupOutline }
                    }
                    .frame(width: 9, height: 13)
                    .anchorPreference(key: TableAnchors.self, value: .bounds) { anchor in
                        index == pickup ? [.wall: anchor, .wallStack(index): anchor] : [.wallStack(index): anchor]
                    }
                }
            }
            ZStack {
                if opening?.showsWall != false { stack }
                if drawingFromReserve == true { pickupOutline }
            }
            .frame(width: 9, height: 13)
            .anchorPreference(key: TableAnchors.self, value: .bounds) { [.reserve: $0] }
        }
        .accessibilityHidden(true)
    }

    private var stack: some View {
        ZStack {
            TileBack().offset(y: 2)
            TileBack()
        }
    }

    private var pickupOutline: some View {
        RoundedRectangle(cornerRadius: 2).strokeBorder(board.accent, lineWidth: 1.5)
    }

    private func discardFocus(width: CGFloat, height: CGFloat, stacked: Bool) -> some View {
        let nearRack = tabletSeating && opening == nil && table.result == nil
        let rackSpacing: CGFloat = nearRack && height >= 112 ? 8 : 0
        let tileWidth = min(tabletSeating ? 70 * seatScale : 53, width * 0.35, height * (stacked ? 0.34 : 0.64))
        let labelWidth = stacked ? width - 8 : width * 0.55
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return ZStack {
            if revealInHandPane, let result = table.result {
                Text("\(name(of: table.viewer)) · \(result.winTitle)")
                    .font(.headline).foregroundStyle(board.accent)
            } else if let result = table.result, let winner = result.winner {
                WinningHandReveal(table: table, result: result, winner: winner, name: name(of: winner),
                                  width: max(0, width - 8))
            } else if table.result != nil {
                Text("流局").font(.headline).foregroundStyle(board.accent)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("drawn-hand")
            } else if let latest = tableEvent {
                let kongOffer = table.kongOfferTile != nil
                let claim = kongOffer ? nil : table.claim(of: latest)
                let isGold = table.isGold(latest.tile)
                let owner = kongOffer ? kongOwner(latest.seat)
                    : latest.seat == table.viewer ? localizedString("你打出") : localizedString("\(name(of: latest.seat))打出")
                let tileName = latest.tile.kind.spokenName
                let claimDetail = claim.map { localizedString("\(claimNames($0.seats, name: name(of:))) · \($0.action)") }
                let detail = claimDetail ?? (isGold ? localizedString("金牌") : nil)
                let compact = !stacked && height < 54
                let singleLine = !stacked && height < 38
                let visibleTitle = if compact, let detail { localizedString("\(tileName) · \(detail)") } else { tileName }
                layout {
                    TileFace(kind: latest.tile.kind, gold: isGold, showsGoldBadge: false, isRedFive: table.isRedFive(latest.tile))
                        .frame(width: tileWidth, height: tileWidth / TileFace.artworkAspectRatio)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                            if table.step == .claim, table.offeredTile?.id == latest.id {
                                onOfferedTileFrame(latest.id, frame)
                            }
                        }
                        .anchorPreference(key: TableAnchors.self, value: .bounds) { [.latestDiscard: $0] }
                        .shadow(color: .black.opacity(0.42), radius: 4, y: 3)
                        .opacity(latest.id == flyingDiscard || latest.id == flyingClaim ? 0 : claim == nil ? 1 : 0.55)
                        .accessibilityHidden(true)
                    VStack(alignment: stacked ? .center : .leading, spacing: compact ? 1 : 2) {
                        if !singleLine {
                            Text(owner).font(.caption2.weight(.semibold)).foregroundStyle(board.accent)
                        }
                        HStack(spacing: 4) {
                            Text(singleLine ? localizedString("\(owner) · \(visibleTitle)") : visibleTitle)
                                .font(.system(compact ? .caption : .subheadline, design: .serif, weight: .bold))
                            if isGold && !compact {
                                Text("金牌")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(TeaTheme.color(0x292115))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(TeaTheme.modernTileGoldBadge, in: RoundedRectangle(cornerRadius: 3))
                                    .fixedSize()
                            }
                        }
                        if !compact, let claimDetail { Text(claimDetail).font(.caption2).foregroundStyle(board.muted) }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: max(0, labelWidth), alignment: stacked ? .center : .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([discardOwner(latest), claimDetail].compactMap { $0 }.joined(separator: "\n"))
                .accessibilityIdentifier(kongOffer ? "kong-offer" : "latest-discard")
                .id(latest.id)
                .transition(.opacity)
            } else if opening == nil && table.step != .exchangeTiles {
                Text("等待第一张出牌").font(.caption).foregroundStyle(board.muted)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, rackSpacing)
        .frame(width: width, height: height, alignment: nearRack ? .bottom : .center)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .transformAnchorPreference(key: TableAnchors.self, value: .bounds) { $0[.center] = $1 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: tableEvent?.id)
    }

    private func publicDeclaration(for player: TableState.Player) -> (short: String, spoken: String, icon: String)? {
        guard player.seat != table.viewer else { return nil }
        if let suit = player.missingSuit {
            return (variantText("suit.\(suit.rawValue)"), variantText("variant.sc.missing.\(suit.rawValue)"), "circle.slash")
        }
        if let stage = player.xiamenYoujin {
            let label = variantText("variant.xm.youjin.\(stage)")
            return (label, label, "sparkle")
        }
        if table.revealedTenpaiHands?[player.seat] != nil {
            let label = variantText("variant.riichi.tenpai")
            return (label, label, "eye")
        }
        if player.declaredReady == true {
            let prefix = table.ruleset.readyDeclarationPrefix
            let spoken = variantText("\(prefix).readyStatus")
            switch table.ruleset {
            case .britishClassical: return (spoken, spoken, "fish.fill")
            case .hongKongModern16, .harbin: return (spoken, spoken, "checkmark.circle")
            case .australianWA: return (variantText("\(prefix).readyBadge"), spoken, "fish.fill")
            default: return (variantText("\(prefix).readyBadge"), spoken, "checkmark.circle")
            }
        }
        return nil
    }

    private var concealedKongBacks: Set<Int> { table.ruleset.concealedKongBacks ?? [] }

    private func bloodFlowWins(for player: TableState.Player) -> String? {
        guard let count = player.bloodFlowWinningTiles?.count, count > 0 else { return nil }
        return "\(variantText("variant.flow.wins")) \(count.formatted(.number.locale(GameLanguagePreference.shared.locale)))"
    }

    private func name(of seat: Seat) -> String {
        displayName(seat, viewer: table.viewer, names: names)
    }

}

private struct BoardFlowerStrip: View {
    let table: TableState
    let player: TableState.Player
    let owner: String
    let highlightedFlowers: Set<Tile.ID>
    let width: CGFloat
    let height: CGFloat
    var fillsWidth = true

    @Environment(\.boardStyle) private var board

    var body: some View {
        let layout = FlowerStripLayout(player, highlighted: highlightedFlowers, width: width, height: height)
        let flowerCount = table.bonusCountLabel(for: player)
        let shown = layout.tiles.map(\.kind.spokenName).formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
        HStack(spacing: layout.spacing) {
            Text(table.ruleset == .wuhan ? variantText("variant.wh.kongBadge") : localizedString("花"))
                .frame(width: layout.labelWidth)
            ForEach(layout.tiles) { flower in
                TileFace(kind: flower.kind)
                    .frame(width: layout.tileWidth, height: layout.tileWidth / TileFace.artworkAspectRatio)
                    .overlay {
                        if highlightedFlowers.contains(flower.id) {
                            RoundedRectangle(cornerRadius: 2).strokeBorder(board.accent, lineWidth: 1.5)
                        }
                    }
            }
            if layout.hiddenCount > 0 {
                Text(layout.tiles.isEmpty ? "\(layout.hiddenCount)" : "+\(layout.hiddenCount)")
                    .frame(width: layout.countWidth)
            }
        }
        .font(.system(size: 9, weight: .semibold, design: .monospaced))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(board.ink)
        .frame(width: fillsWidth ? width : nil, height: height, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([owner, flowerCount, shown].filter { !$0.isEmpty }.joined(separator: "\n"))
        .accessibilityIdentifier("seat-flowers-\(player.seat.id)")
    }
}

struct FoldedPublicTiles: View {
    let table: TableState
    let player: TableState.Player
    let north: [Tile]
    let highlightedFlowers: Set<Tile.ID>
    let width: CGFloat
    let flyingClaim: Tile.ID?

    @Environment(\.boardStyle) private var board
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let melds = table.displayedMelds(for: player)
        let tileCount = melds.reduce(0) { $0 + ($1?.tiles.count ?? 4) }
        let contentWidth = max(0, width - 16)
        let meldGaps = CGFloat(max(0, melds.count - 1)) * 6 + CGFloat(max(0, tileCount - melds.count))
        let faceWidth = max(0, min(24, (contentWidth - meldGaps) / CGFloat(max(1, tileCount))))
        let bonusHeight: CGFloat = 24
        let bonusTileWidth = bonusHeight * TileFace.artworkAspectRatio
        let northWidth = CGFloat(north.count) * (bonusTileWidth + 1)
        let hasFlowers = player.flowerCount > 0
        let hasFlowerOrMeldCount = hasFlowers || player.meldCount > 0
        let northCount = table.northCount(for: player.seat)
        let bonusGap: CGFloat = hasFlowers && !north.isEmpty ? 6 : 0
        let idealFlowerWidth = hasFlowers ? 14 + CGFloat(player.flowerCount) * (bonusTileWidth + 1) : 0
        let idealMeldWidth = CGFloat(tileCount) * 24 + meldGaps
        let fitsOneRow = idealMeldWidth + 10 + idealFlowerWidth + bonusGap + northWidth <= contentWidth
        let bonusWidth = max(0, contentWidth - (fitsOneRow ? idealMeldWidth + 10 : 0))
        let flowersWidth = min(idealFlowerWidth, max(0, bonusWidth - northWidth - bonusGap))
        let owner = localizedString("你")
        let layout = fitsOneRow
            ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))

        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize && (hasFlowerOrMeldCount || northCount != nil) {
                let counts = [hasFlowerOrMeldCount ? table.publicTileCountSummary(for: player) : nil, northCount]
                    .compactMap { $0 }
                Text(counts.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(board.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: contentWidth, alignment: .leading)
                    .accessibilityIdentifier("folded-public-tile-counts")
            }
            layout {
                if !melds.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(melds.enumerated()), id: \.offset) { index, meld in
                            MeldTiles(meld: meld, width: faceWidth, showsLabel: false, spacing: 1,
                                      concealedKongBacks: table.ruleset.concealedKongBacks ?? [],
                                      redFiveIDs: Set(meld?.tiles.filter(table.isRedFive).map(\.id) ?? []),
                                      tracksClaimLanding: true, flyingClaim: flyingClaim)
                                .accessibilityIdentifier(meld.map { "table-meld-\($0.id)" }
                                                         ?? "table-meld-concealed-\(player.seat.id)-\(index)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("\(owner)的牌组")
                    .accessibilityIdentifier("seat-melds-\(player.seat.id)")
                }
                if hasFlowers || !north.isEmpty {
                    HStack(spacing: 6) {
                        if hasFlowers {
                            BoardFlowerStrip(table: table, player: player, owner: owner, highlightedFlowers: highlightedFlowers,
                                             width: flowersWidth, height: bonusHeight, fillsWidth: false)
                        }
                        if let northCount {
                            HStack(spacing: 1) {
                                ForEach(north) { tile in
                                    TileFace(kind: tile.kind).frame(width: bonusTileWidth, height: bonusHeight)
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(northCount)
                            .accessibilityHidden(typeSize.isAccessibilitySize)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(board.seatSurface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folded-public-tiles")
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension TableState {
    @MainActor
    fileprivate func northCount(for seat: Seat) -> String? {
        guard let north = exposedNorthTiles?[seat], !north.isEmpty else { return nil }
        return "\(variantText("variant.sanma.northTiles")) ×\(north.count)"
    }

    @MainActor
    fileprivate func publicTileCountSummary(for player: Player) -> String {
        if ruleset == .wuhan {
            let melds = player.meldCount.formatted(.number.locale(GameLanguagePreference.shared.locale))
            return "\(bonusCountLabel(for: player)) · \(variantText("variant.wh.melds")) \(melds)"
        }
        return localizedString("花牌 \(player.flowerCount) 张 · 牌组 \(player.meldCount) 组")
    }

    @MainActor
    fileprivate func bonusCountLabel(for player: Player) -> String {
        let key = switch ruleset {
        case .singapore: "variant.sg.bonusTiles"
        case .wuhan: "variant.wh.bonusKongs"
        default: nil as String?
        }
        guard let key else { return localizedString("花牌 \(player.flowerCount) 张") }
        let count = player.flowerCount.formatted(.number.locale(GameLanguagePreference.shared.locale))
        return "\(variantText(key)) · \(count)"
    }

    var recordedDiscardIDs: Set<Tile.ID> {
        Set((discardTimeline ?? []).map(\.id))
    }

    func recentDiscards(excluding latest: TableDiscard?) -> [TableDiscard] {
        let winningTile = result?.winningTile?.id
        return Array((discardTimeline ?? []).filter { $0.id != latest?.id && $0.id != winningTile }.suffix(6))
    }

    var hasKnownDiscard: Bool {
        discardTimeline?.isEmpty == false || players.contains { player in
            !player.discards.isEmpty || player.melds.contains { $0.kind != .concealedKong }
        }
    }

    @MainActor func discardDescription(_ tile: Tile) -> String {
        tile.kind.accessibilityName(isGold: isGold(tile), isRedFive: isRedFive(tile))
    }

    @MainActor func discardSummary(_ discard: TableDiscard, playerName: String) -> String {
        let tile = discardDescription(discard.tile)
        return discard.seat == viewer ? localizedString("你打出\(tile)")
            : localizedString("\(playerName)打出\(tile)")
    }

    @MainActor func claim(of discard: TableDiscard) -> (seats: [Seat], action: String, compactAction: String)? {
        if let winners = regionalDiscardWinners?[discard.id], !winners.isEmpty {
            let win = localizedString("胡")
            return (winners, win, win)
        }
        if let result, result.kind == .discard, result.winningTile?.id == discard.id, let winner = result.winner {
            let win = localizedString("胡")
            return ([winner], win, win)
        }
        for player in players {
            if let meld = player.melds.first(where: { $0.from == discard.seat && $0.tiles.contains(discard.tile) }) {
                if meld.kind == .addedKong {
                    return ([player.seat], localizedString("碰（后加杠）"), MeldKind.pung.label)
                }
                return ([player.seat], meld.kind.label, meld.kind.actionLabel)
            }
        }
        return nil
    }
}

@MainActor
func claimNames(_ seats: [Seat], name: (Seat) -> String) -> String {
    seats.map(name).formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
}

@MainActor
func discardClaimSummary(playerName: String, action: String) -> String {
    localizedString(.init("discard.claim.summary", defaultValue: "\(playerName)\(action)"))
}

struct RevealedTenpaiTiles: View {
    let tiles: [Tile]
    let table: TableState
    var compactTileWidth: CGFloat? = nil

    var body: some View {
        if let compactTileWidth {
            HStack(spacing: 0) { faces(width: compactTileWidth) }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 28), spacing: 3)], spacing: 3) {
                faces(width: 28)
            }
        }
    }

    private func faces(width: CGFloat) -> some View {
        ForEach(tiles) { tile in
            TileFace(kind: tile.kind, isRedFive: table.isRedFive(tile))
                .frame(width: width, height: width / TileFace.artworkAspectRatio)
                .accessibilityLabel(tile.kind.spokenName)
        }
    }
}

struct MeldTiles: View {
    let meld: Meld?
    let width: CGFloat
    var showsLabel = true
    var spacing: CGFloat = 2
    var concealedKongBacks: Set<Int> = []
    var redFiveIDs: Set<Tile.ID> = []
    var tracksClaimLanding = false
    var flyingClaim: Tile.ID? = nil

    var body: some View {
        HStack(spacing: spacing) {
            if showsLabel { Text(meld?.kind.label ?? MeldKind.concealedKong.label).font(.caption2).padding(.trailing, 1) }
            if let meld {
                ForEach(Array(meld.tiles.enumerated()), id: \.element.id) { index, tile in
                    Group {
                        if meld.kind == .concealedKong, concealedKongBacks.contains(index) {
                            TileBack()
                        } else {
                            TileFace(kind: tile.kind, isRedFive: redFiveIDs.contains(tile.id),
                                     representedFace: meld.wildcardRepresentations?[tile.id])
                        }
                    }
                    .frame(width: width, height: width * 1.34)
                    .opacity(tile.id == flyingClaim ? 0 : 1)
                    .anchorPreference(key: TableAnchors.self, value: .bounds) {
                        tracksClaimLanding ? [.meldTile(tile.id): $0] : [:]
                    }
                }
            } else {
                ForEach(0..<4) { _ in
                    TileBack().frame(width: width, height: width / TileFace.artworkAspectRatio)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meld?.spokenName(redFiveIDs: redFiveIDs) ?? MeldKind.concealedKong.label)
    }
}

@MainActor
private extension Meld {
    func spokenName(redFiveIDs: Set<Tile.ID>) -> String {
        let names = tiles.map { tile in
            let name = tile.kind.accessibilityName(isGold: false, isRedFive: redFiveIDs.contains(tile.id))
            if let face = wildcardRepresentations?[tile.id] {
                return localizedString("\(name)，当作\(face.spokenName)")
            }
            return name
        }.formatted(.list(type: .and).locale(GameLanguagePreference.shared.locale))
        return localizedString("\(kind.label)，\(names)")
    }
}
