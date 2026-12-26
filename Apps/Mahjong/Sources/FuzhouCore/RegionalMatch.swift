/// Natural-tile Mahjong table. Fuzhou's gold opening and legacy save rules stay in FuzhouMatch.
struct RegionalMatch: Codable, Equatable, Sendable {
    private struct Claim: Codable, Equatable, Sendable {
        let seat: Seat
        let moves: [Move]
        var choice: Move?
    }

    private struct Offer: Codable, Equatable, Sendable {
        let tile: Tile
        let kong: Move?
        var claims: [Claim]
    }

    private struct ScoredHand {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let total: Int
        let context: RegionalWinContext
        var winningGroup: Int? = nil
        var discardWinPriority: Int? = nil
        var riichiYakuman: [RegionalPattern]? = nil
        var australianHandNumber: Int? = nil
        var malaysianBomb = false
        var nanchangTransfers: [Int]? = nil
        var wuhanScore: WuhanScoring.Score? = nil
        var importedHandID: String? = nil
    }

    private struct Knocking: Codable, Equatable, Sendable {
        var ready: Set<Seat> = []
        var missedWin: Set<Seat> = []
        var drawStreak = 0
        var openingDouble = false
    }

    private struct TianjinHand: Codable, Equatable, Sendable {
        let indicator: Tile
        var blockedWinners: Set<Seat> = []
    }

    private struct HarbinHand: Codable, Equatable, Sendable {
        var luckyTile: Tile?
        var readyDiscards: [Seat: Tile.ID] = [:]
        var mustDeclareReady: Seat?
    }

    private enum SanmaReplacement { case openQuad, closedQuad, north }

    private let ruleset: FuzhouRuleset
    private var wall: [Tile] = []
    private var hands = Array(repeating: [Tile](), count: 4)
    private var melds = Array(repeating: [Meld](), count: 4)
    private var flowers = Array(repeating: [Tile](), count: 4)
    private var draws = Array(repeating: 0, count: 4)
    private var readyDeclarations: [Seat: TaiwaneseScoring.Ready] = [:]
    private var passedOpeningFlowers: Bool? = nil
    private var discards = Array(repeating: [Tile](), count: 4)
    private var timeline: [TableDiscard] = []
    private var declinedWins = Array(repeating: [TileKind: Int](), count: 4)
    private var declinedPungs = Array(repeating: Set<TileKind>(), count: 4)
    private var hongKongPassedCalls: [Seat: Set<TileKind>]? = nil
    private var missingSuits: [Seat: Suit] = [:]
    private var exchangeSelections: [Seat: [Tile.ID]]?
    private var singaporePayAll: [Seat: Seat]?
    private var knocking: Knocking?
    private var deadWallTilesRemaining: Int?
    private var hangzhouFloats: [Seat: HangzhouScoring.Float]?
    private var tianjin: TianjinHand?
    private var harbin: HarbinHand?
    private var changsha: ChangshaRound?
    private var riichi: RiichiRound?
    private var sanma: SanmaRound?
    private var manilaIndicator: Tile?
    private var australian: AustralianWARound?
    private var malaysian: MalaysianKLRound?
    private var xiamen: XiamenRound?
    private var guangdongHorse: Tile?
    private var nanchang: NanchangRound?
    private var wuhan: WuhanRound?
    private var mcrFirstDealer: Seat?
    private var ningbo: NingboRound?
    private var vietnamese: VietnameseRound?
    private var british: BritishRound?
    private var hongKongModern: HongKongModernRound?
    private var hongKongBalances: [HongKongModernBalance]?
    private var hongKongDealerCarry: Int?
    private let handList: ListedMahjongHandList?
    private var americanCharleston: AmericanCharleston?
    private var wrightPrevailingWind: Seat?
    private var wins: [RegionalWin] = []
    private var changes = Array(repeating: 0, count: 4)
    private var adjustments: [RegionalScoreTransfer] = []
    private var replacementKongSource: Seat?
    private var blockedDiscards: Set<TileKind> = []
    private var kongChain = 0
    private var kongAdjustmentStart: Int? = nil
    private var offer: Offer?
    private var feedback: [Seat: DiscardClaimFeedback] = [:]
    private var lastDraw: TableDraw?
    private var lastDrawWasKongReplacement: Bool? = nil
    private var lastWallDiscard: Tile.ID? = nil

    private(set) var dealer = Seat.east
    private(set) var current = Seat.east
    private(set) var drawn: Tile?
    private(set) var score = Array(repeating: 0, count: 4)
    private(set) var handNumber = 1
    private(set) var dealerTurns = 0
    private(set) var continuation = 0
    private(set) var result: RoundResult?

    func validHostedState(for selection: FuzhouRuleset) -> Bool {
        guard isRiichi == (riichi != nil), isSanma == (sanma != nil),
              riichi?.validHostedState(sanma: sanma) != false else { return false }
        return ruleset == selection && !ruleset.isFuzhou && handNumber > 0 && dealerTurns >= 0 &&
            [score.count, hands.count, melds.count, flowers.count, draws.count, discards.count,
             declinedWins.count, declinedPungs.count, changes.count].allSatisfy { $0 == Seat.allCases.count } &&
            (result?.regional.map { $0.transfers.count == Seat.allCases.count } ?? true) &&
            Tile.haveUniqueRackIDs(hands, drawn: drawn) &&
            melds.allSatisfy { $0.allSatisfy(\.hasValidTileCount) }
    }

    var matchFinished: Bool {
        guard result != nil else { return false }
        if isTaiwanese && score.contains(where: { $0 < 0 }) { return true }
        if isAmerican { return dealerTurns == 3 }
        if isShanghai { return handNumber == 4 }
        if isHangzhou || isChangsha || isManila || isXiamen { return handNumber == 16 }
        if isAustralian { return handNumber == 32 }
        if isMalaysian { return dealerTurns == 8 && !dealerRepeats }
        if let sanma {
            return SanmaScoring.finished(scores: score, handIndex: dealerTurns, dealer: dealer,
                                         startingDealer: sanma.startingDealer, repeats: dealerRepeats)
        }
        if isRiichi { return dealerTurns == 7 && !dealerRepeats }
        return dealerTurns == 15 && !dealerRepeats
    }
    private var dealerRepeats: Bool {
        guard let result else { return false }
        if isShanghai || isNanchang { return result.winner == nil }
        if isHongKongModern { return wins.isEmpty || wins.contains { $0.winner == dealer } }
        if let points = handList?.wrightPattersonPoints {
            return result.winner == nil ? points.keepsDealerOnDraw : result.winner == dealer && points.keepsDealerOnWin
        }
        if isWuhan || isNingbo || isVietnamese || isBritish { return result.winner == nil || result.winner == dealer }
        if isHangzhou || isMalaysian || isXiamen { return result.winner == nil || result.winner == dealer }
        if isChangsha {
            return result.winner == nil || (wins.count > 1 ? wins.first?.source : result.winner) == dealer
        }
        if isRiichi {
            return wins.contains(where: { $0.winner == dealer }) || (result.winner == nil
                && (riichi?.tenpaiDecisions?[dealer] == true || sanma?.abortiveDraw != nil))
        }
        if isTianjin {
            return result.winner == dealer || (result.winner == nil
                && (melds[dealer.id].contains { $0.kind.isKong }
                    || !melds.contains { $0.contains { $0.kind.isKong } }))
        }
        if isSingapore {
            return result.winner == nil && !melds.contains { $0.contains { $0.kind.isKong } }
        }
        return (isTaiwanese && result.winner == dealer) || ((isTaiwanese || isBloodFlow) && result.winner == nil)
    }
    private var prevailingWind: Seat {
        wrightPrevailingWind ?? Seat.allCases[(dealerTurns / ruleset.seats.count) % Seat.allCases.count]
    }
    private var isSichuan: Bool { ruleset.isSichuan }
    private var isBloodFlow: Bool { ruleset == .sichuanBloodFlow }
    private var isTaiwanese: Bool { ruleset == .taiwanese16 }
    private var isZungJung: Bool { ruleset == .zungJung }
    private var isSingapore: Bool { ruleset == .singapore }
    private var isShanghai: Bool { ruleset == .shanghaiKnocking }
    private var isDutchNTS: Bool { ruleset == .dutchNTS }
    private var isHangzhou: Bool { ruleset == .hangzhou }
    private var isTianjin: Bool { ruleset == .tianjin }
    private var isHarbin: Bool { ruleset == .harbin }
    private var isChangsha: Bool { ruleset == .changsha }
    private var isRiichi: Bool { ruleset.usesRiichiRules }
    private var isSanma: Bool { ruleset == .sanma }
    private var isManila: Bool { ruleset == .filipinoManila }
    private var isAustralian: Bool { ruleset == .australianWA }
    private var isMalaysian: Bool { ruleset == .malaysianKL }
    private var isXiamen: Bool { ruleset == .xiamen }
    private var isGuangdong: Bool { ruleset == .guangdongPushDown }
    private var isNanchang: Bool { ruleset == .nanchang }
    private var isWuhan: Bool { ruleset == .wuhan }
    private var isMCR: Bool { ruleset == .mcr }
    private var isNingbo: Bool { ruleset == .ningbo }
    private var isVietnamese: Bool { ruleset == .vietnameseClassical }
    private var isBritish: Bool { ruleset == .britishClassical }
    private var isHongKongModern: Bool { ruleset == .hongKongModern16 }
    private var isAmerican: Bool { ruleset == .americanNMJL }
    private var isWrightPatterson: Bool { ruleset == .wrightPatterson }
    private var usesDepletingFlowerReserve: Bool { isBritish || isWrightPatterson }
    private var choosesHongKongTing: Bool { hongKongModern?.openingResponses != nil && result == nil }
    private var mcrSeating: [Seat]? {
        mcrFirstDealer.map { MCRScoring.seating(round: dealerTurns / 4, firstDealer: $0) }
    }

    private func advanced(from seat: Seat, by offset: Int) -> Seat {
        guard let mcrSeating, let index = mcrSeating.firstIndex(of: seat) else {
            return ruleset.advanced(from: seat, by: offset)
        }
        return mcrSeating[(index + offset) % mcrSeating.count]
    }
    private var australianLimits: Bool { handNumber > 16 }
    private var hasRiichiInterruption: Bool { !melds.allSatisfy(\.isEmpty) || sanma?.wasInterrupted == true }
    private var dealsFourKongDraw: Bool {
        isSanma && riichi?.completedQuads == 4
            && melds.count(where: { $0.contains { $0.kind.isKong } }) > 1
    }
    private var riichiTenpaiSeat: Seat? {
        guard result == nil, let decisions = riichi?.tenpaiDecisions else { return nil }
        return ruleset.seats.indices.map { ruleset.advanced(from: dealer, by: $0) }.first { decisions[$0] == nil }
    }
    private var choosingOpeningBonuses: Bool { changsha.map { $0.openingResponses.count < Seat.allCases.count } == true }
    private var usesSeparateDeadWall: Bool { isDutchNTS || isTianjin || isVietnamese || usesDepletingFlowerReserve }
    private var wildcardKinds: [TileKind]? {
        if isHangzhou { return [HangzhouScoring.wildcard] }
        if let manilaIndicator { return [manilaIndicator.kind] }
        if isMalaysian { return [MalaysianKLScoring.fei] }
        if let xiamen { return [xiamen.indicator.kind] }
        if let nanchang { return nanchang.upperKinds }
        if let wuhan { return [wuhan.laizi] }
        if let ningbo { return ningbo.wildcards.sorted() }
        if british?.goulash == true { return [BritishScoring.wild] }
        return tianjin.map { TianjinScoring.wildcardKinds(indicator: $0.indicator.kind) }
    }
    private var hasMultipleDiscardWins: Bool { isSichuan || isShanghai || isChangsha || isSanma || isHongKongModern }
    private var remaining: Int {
        let reserve = switch ruleset {
        case .taiwanese16, .xiamen: 16
        case .zungJung: 14
        case .nanchang: 32
        case .wuhan: 10
        case .singapore: 15
        case .dutchNTS, .tianjin, .vietnameseClassical, .britishClassical, .wrightPatterson: deadWallTilesRemaining ?? 0
        default: 0
        }
        return max(0, wall.count - reserve)
    }
    private var canDrawKongReplacement: Bool {
        if usesSeparateDeadWall { return (deadWallTilesRemaining ?? 0) > 0 }
        if isWuhan { return remaining > 4 && wuhan?.seaDraw != true }
        if let riichi { return remaining > 0 && riichi.completedQuads < 4 }
        return remaining > 0 || isSingapore
    }
    private var setCount: Int { ruleset.rackSize == 16 ? 5 : 4 }
    private var choosesExchange: Bool { exchangeSelections != nil && result == nil }
    private var choosesMissingSuit: Bool { isSichuan && missingSuits.count < 4 && result == nil }
    private var openingFlowerClaimant: Seat? {
        guard isTaiwanese, result == nil, lastDraw?.isOpeningDeal == true, timeline.isEmpty,
              offer == nil, passedOpeningFlowers != true else { return nil }
        return Seat.allCases.first { $0 != dealer && flowers[$0.id].count == 8 }
    }

    private var activeSeats: Set<Seat> {
        let seats = Set(ruleset.seats)
        return isBloodFlow ? seats : seats.subtracting(wins.map(\.winner))
    }

    private func isBloodFlowLocked(_ seat: Seat) -> Bool {
        isBloodFlow && wins.contains { $0.winner == seat }
    }

    init(deck: [Tile], ruleset: FuzhouRuleset, dealer: Seat = .east, openingDouble: Bool = false,
         tianjinReserveCount: Int = 0, tailRoll: Int = 2, handList: ListedMahjongHandList? = nil) {
        self.ruleset = ruleset
        self.handList = handList?.edition == ruleset.handListEdition ? handList : nil
        self.dealer = dealer
        if isMCR { mcrFirstDealer = dealer }
        if isShanghai { knocking = Knocking(openingDouble: openingDouble) }
        if isAustralian { australian = AustralianWARound() }
        if isVietnamese { score = Array(repeating: 300, count: 4) }
        if ruleset == .taiwanese16 { score = Array(repeating: 30_000, count: 4) }
        if isRiichi { score = isSanma ? [35_000, 35_000, 35_000, 0] : Array(repeating: 30_000, count: 4) }
        if ruleset.handListEdition == nil || self.handList != nil {
            deal(deck, tianjinReserveCount: tianjinReserveCount, tailRoll: tailRoll)
        } else {
            result = .draw
        }
    }

    private mutating func deal(_ deck: [Tile], tianjinReserveCount: Int, tailRoll: Int = 2) {
        manilaIndicator = nil
        australian?.startHand()
        xiamen = nil
        malaysian = isMalaysian ? MalaysianKLRound() : nil
        vietnamese = isVietnamese ? VietnameseRound() : nil
        british = isBritish ? BritishRound(goulash: result.map { $0.winner == nil } ?? false) : nil
        hongKongModern = isHongKongModern ? HongKongModernRound() : nil
        americanCharleston = isAmerican || isWrightPatterson ? AmericanCharleston() : nil
        wrightPrevailingWind = handList?.wrightPattersonPoints?.drawsPrevailingWind == true ? Seat(rawValue: tailRoll - 1) : nil
        wall = deck.filter {
            if isSichuan || isChangsha { return $0.kind.suit.isNumbered }
            if isHarbin { return $0.kind.suit.isNumbered || $0.kind == HarbinScoring.redDragon }
            if isSanma { return SanmaScoring.usesTile($0) }
            if isMalaysian { return MalaysianKLScoring.isTile($0) }
            return isTaiwanese || isSingapore || isShanghai || isManila || isAustralian || isXiamen || isMCR || isNingbo || isVietnamese || isBritish || isHongKongModern || isAmerican || isWrightPatterson || !$0.kind.suit.isBonus
        }
        nanchang = nil
        if isNanchang, wall.count >= 34 {
            let stack = (tailRoll - 1) * 2
            let lower = wall.remove(at: stack + 1)
            let upper = wall.remove(at: stack)
            nanchang = NanchangRound(upper.kind, lower.kind)
        }
        wuhan = nil
        if isWuhan, !wall.isEmpty {
            wuhan = WuhanRound(laizi: WuhanScoring.wildcard(after: wall.removeFirst().kind))
        }
        ningbo = nil
        if isNingbo, !wall.isEmpty {
            let index = min(wall.count - 1, 2 * (tailRoll - 1))
            ningbo = NingboRound(indicator: wall.remove(at: index).kind)
        }
        guangdongHorse = isGuangdong && !wall.isEmpty ? wall.removeFirst() : nil
        harbin = isHarbin ? HarbinHand(luckyTile: wall.isEmpty ? nil : wall.removeFirst()) : nil
        changsha = nil
        deadWallTilesRemaining = if isDutchNTS || isBritish { 14 }
            else if isVietnamese { 26 }
            else { handList?.wrightPattersonPoints?.reserve }
        hangzhouFloats = isHangzhou ? [:] : nil
        tianjin = nil
        if isTianjin, wall.indices.contains(tianjinReserveCount) {
            deadWallTilesRemaining = tianjinReserveCount
            tianjin = TianjinHand(indicator: wall.remove(at: tianjinReserveCount))
        }
        if isRiichi, wall.count >= 14 {
            riichi = RiichiRound(deadWall: Array(wall.prefix(14)), deposits: riichi?.deposits ?? 0)
            wall.removeFirst(14)
            if isSanma {
                sanma = SanmaRound(startingDealer: sanma?.startingDealer ?? dealer)
                riichi?.replacementDraws = 0
                riichi?.visibleQuads = 0
            }
        }
        hands = Array(repeating: [], count: 4)
        melds = Array(repeating: [], count: 4)
        flowers = Array(repeating: [], count: 4)
        draws = Array(repeating: 0, count: 4)
        readyDeclarations = [:]
        passedOpeningFlowers = nil
        discards = Array(repeating: [], count: 4)
        declinedWins = Array(repeating: [:], count: 4)
        declinedPungs = Array(repeating: [], count: 4)
        hongKongPassedCalls = nil
        missingSuits = [:]
        exchangeSelections = isBloodFlow || british?.goulash == true ? [:] : nil
        singaporePayAll = isSingapore ? [:] : nil
        wins = []
        changes = Array(repeating: 0, count: 4)
        adjustments = []
        replacementKongSource = nil
        timeline = []
        blockedDiscards = []
        kongChain = 0
        kongAdjustmentStart = nil
        offer = nil
        feedback = [:]
        lastDraw = nil
        lastDrawWasKongReplacement = nil
        lastWallDiscard = nil
        result = nil
        current = dealer
        drawn = nil
        if isTianjin, tianjin == nil { result = .draw; return }
        if isRiichi, riichi == nil { result = .draw; return }
        guard remaining >= ruleset.seats.count * ruleset.rackSize + 1 else {
            result = .draw
            return
        }
        if isManila {
            for _ in 0..<2 {
                for offset in ruleset.seats.indices {
                    let seat = ruleset.advanced(from: dealer, by: offset)
                    for _ in 0..<8 { hands[seat.id].append(wall.removeLast()) }
                }
            }
            openManilaHand(roll: tailRoll)
        } else if isHongKongModern {
            for _ in 0..<4 {
                for offset in ruleset.seats.indices {
                    let seat = advanced(from: dealer, by: offset)
                    for _ in 0..<4 { hands[seat.id].append(wall.removeLast()) }
                }
            }
        } else if isMalaysian {
            openMalaysianHand()
        } else {
            for _ in 0..<ruleset.rackSize {
                for offset in ruleset.seats.indices {
                    hands[advanced(from: dealer, by: offset).id].append(wall.removeLast())
                }
            }
        }
        if isVietnamese, !openVietnameseBonuses() { finishHand(); return }
        if isHongKongModern {
            startHongKongModernOpening()
        } else if isXiamen {
            openXiamenHand(roll: tailRoll)
        } else if isTaiwanese {
            hands[dealer.id].append(wall.removeLast())
            guard replaceDealtFlowers() else { result = .draw; return }
            drawn = hands[dealer.id].removeLast()
            lastDraw = TableDraw(sequence: 1, seat: dealer, fromReserve: false,
                                 flowersReplaced: flowers[dealer.id].count, isOpeningDeal: true)
            draws[dealer.id] = 1
        } else if !isManila && !isMalaysian {
            if isSingapore || isShanghai || isAustralian || isMCR || isNingbo || usesDepletingFlowerReserve, !replaceDealtFlowers() {
                if result == nil { finishHand() }
                return
            }
            draw(opening: true)
        }
        if let nanchang {
            recordNanchangJing(racks: ruleset.seats.map { rack(for: $0).map(\.kind) },
                               kinds: nanchang.lowerKinds, reason: .nanchangLowerJing)
        }
        for seat in ruleset.seats { sort(seat) }
        if isChangsha {
            changsha = ChangshaRound(openingResponses: Set(Seat.allCases.filter {
                ChangshaScoring.openingBonuses(rack(for: $0)).isEmpty
            }))
        }
    }

    mutating func nextRound() {
        guard result != nil else { return }
        var random = SystemRandomNumberGenerator()
        let reserveCount = isTianjin ? TianjinScoring.reserveCount(using: &random) : 0
        let tailRoll = FuzhouMatch.tailRoll(for: ruleset, using: &random)
        if matchFinished {
            let newDealer = ruleset.usesRandomDealer ? ruleset.seats.randomElement() ?? .east : .east
            let openingDouble = isShanghai && Int.random(in: 1...6) == 1
            self = Self(deck: ruleset.tileSet.shuffled(), ruleset: ruleset, dealer: newDealer, openingDouble: openingDouble,
                        tianjinReserveCount: reserveCount, tailRoll: tailRoll, handList: handList)
        } else if isManila {
            if let winner = result?.winner { dealer = winner.advanced(FuzhouMatch.rollTwoDice(using: &random) - 1) }
            dealerTurns += 1
            handNumber += 1
            deal(ruleset.tileSet.shuffled(), tianjinReserveCount: 0, tailRoll: tailRoll)
        } else if isHongKongModern {
            if wins.contains(where: { $0.winner != dealer }) {
                hongKongDealerCarry = 0
            } else if wins.contains(where: { $0.winner == dealer }) {
                hongKongDealerCarry = (hongKongDealerCarry ?? 0) + 1
            }
            if !dealerRepeats {
                dealer = dealer.advanced(1)
                dealerTurns += 1
            }
            continuation = hongKongDealerCarry ?? 0
            handNumber += 1
            deal(ruleset.tileSet.shuffled(), tianjinReserveCount: 0)
        } else if isMCR {
            dealerTurns += 1
            handNumber += 1
            dealer = mcrSeating?[dealerTurns % 4] ?? dealer.advanced(1)
            deal(ruleset.tileSet.shuffled(), tianjinReserveCount: 0)
        } else if isRiichi {
            let repeats = dealerRepeats
            if !repeats {
                dealer = ruleset.advanced(from: dealer, by: 1)
                dealerTurns += 1
            }
            continuation = result?.winner == nil || repeats ? continuation + 1 : 0
            handNumber += 1
            deal(ruleset.tileSet.shuffled(), tianjinReserveCount: 0)
        } else {
            if dealerRepeats {
                continuation += 1
            } else {
                if isShanghai || isChangsha {
                    dealer = (wins.count > 1 ? wins.first?.source : wins.first?.winner) ?? dealer
                } else {
                    dealer = (isSichuan || isHangzhou ? wins.first?.winner : nil)
                        ?? ruleset.advanced(from: dealer, by: isVietnamese ? -1 : 1)
                }
                dealerTurns += 1
                continuation = 0
            }
            if let previous = knocking {
                let streak = result?.winner == nil ? previous.drawStreak + 1 : 0
                knocking = Knocking(drawStreak: streak,
                                    openingDouble: (streak > 0 && previous.openingDouble) || Int.random(in: 1...6) == 1)
            }
            handNumber += 1
            deal(ruleset.tileSet.shuffled(), tianjinReserveCount: reserveCount, tailRoll: tailRoll)
        }
    }

    func table(for viewer: Seat, revealsSettledHands: Bool) -> TableState {
        let step: TableState.Step = if result != nil { .finished }
            else if choosesExchange || americanCharleston != nil { .exchangeTiles }
            else if choosesMissingSuit { .chooseMissingSuit }
            else if openingFlowerClaimant != nil { .openingFlowerWin }
            else if choosingOpeningBonuses || choosesHongKongTing { .openingBonuses }
            else if hongKongModern?.flowerOffer != nil { .openingFlowerWin }
            else if changsha?.reveal != nil { .kongReveal }
            else if riichiTenpaiSeat != nil { .drawTenpai }
            else if offer != nil { .claim }
            else { .turn }
        let settled = if revealsSettledHands, let result {
            Dictionary(uniqueKeysWithValues: ruleset.seats.map { seat in
                if !isBloodFlow, let win = result.regional?.wins.first(where: { $0.winner == seat }), !win.isEightFlowersOnly {
                    return (seat, win.winningHand)
                }
                return (seat, rack(for: seat))
            }.filter { seat, _ in
                !isRiichi || result.winner != nil || riichi?.tenpaiDecisions?[seat] == true || viewer == seat
            })
        } else {
            nil as [Seat: [Tile]]?
        }
        let revealingSeats = ruleset == .riichi ? ruleset.seats.filter { riichi?.tenpaiDecisions?[$0] == true } : []
        let revealedTenpaiHands = revealingSeats.isEmpty ? nil
            : Dictionary(uniqueKeysWithValues: revealingSeats.map { ($0, rack(for: $0)) })
        let pending = offer?.claims.first { $0.seat == viewer }?.choice
        return TableState(
            viewer: viewer, hand: hands[viewer.id], drawn: current == viewer ? drawn : nil,
            gold: nil, remaining: remaining, dealer: dealer, continuation: continuation,
            roundNumber: handNumber, wind: prevailingWind, handNumber: dealerTurns % ruleset.seats.count + 1,
            matchFinished: matchFinished, current: riichiTenpaiSeat ?? current, step: step, offeredTile: offer?.tile,
            moves: legalMoves(for: viewer), players: ruleset.seats.map { seat in
                let kongPositions = ruleset.concealedKongBacks == nil && seat != viewer && result == nil
                    ? melds[seat.id].indices.filter { melds[seat.id][$0].kind == .concealedKong } : []
                let publicMelds = melds[seat.id].enumerated().filter { !kongPositions.contains($0.offset) }.map(\.element)
                return .init(seat: seat, rackCount: rack(for: seat).count, flowerCount: flowers[seat.id].count,
                             discards: discards[seat.id], melds: publicMelds,
                             score: score[seat.id] + (result == nil ? changes[seat.id] : 0),
                             exposedFlowers: flowers[seat.id], concealedKongPositions: kongPositions.isEmpty ? nil : kongPositions,
                             missingSuit: !choosesMissingSuit || seat == viewer ? missingSuits[seat] : nil,
                             alreadyWon: activeSeats.contains(seat) ? nil : true,
                             declaredReady: readyDeclarations[seat] != nil || knocking?.ready.contains(seat) == true
                                || harbin?.readyDiscards[seat] != nil || changsha?.readyKongs.contains(seat) == true
                                || riichi?.declarations[seat] != nil || australian?.fishing.contains(seat) == true
                                || british?.fishing[seat] != nil || hongKongModern?.ting[seat] != nil ? true : nil,
                             xiamenYoujin: xiamen?.youjin[seat],
                             bloodFlowWinningTiles: isBloodFlow ? wins.filter { $0.winner == seat }.map(\.winningTile) : nil,
                             winBlocked: seat == viewer && (knocking?.missedWin.contains(seat) == true
                                || tianjin?.blockedWinners.contains(seat) == true
                                || hongKongModern?.winBlocked.contains(seat) == true
                                || hongKongModern?.restrictedUntilDraw.contains(seat) == true) ? true : nil)
            }, result: result, settledHands: settled, rackCountsIncludeDrawnTile: true,
            discardTimeline: timeline, lastDraw: lastDraw, matchRuleset: ruleset,
            discardClaimFeedback: pending.flatMap { $0 == .pass ? nil : .pending($0) } ?? feedback[viewer],
            regionalDiscardWinners: publicDiscardWinners, isKongOffer: offer?.kong == nil ? nil : true,
            wildcardKinds: wildcardKinds,
            whiteDragonFloatCount: hangzhouFloats?[viewer]?.count,
            luckyTile: harbin?.readyDiscards[viewer] != nil ? harbin?.luckyTile?.kind : nil,
            openingBonuses: choosingOpeningBonuses && changsha?.openingResponses.contains(viewer) == false
                ? ChangshaScoring.openingBonuses(rack(for: viewer)).map(\.pattern) : nil,
            revealedOpeningTiles: changsha?.revealedOpeningTiles.isEmpty == false ? changsha?.revealedOpeningTiles : nil,
            kongRevealTiles: changsha?.reveal?.tiles,
            revealedTenpaiHands: revealedTenpaiHands,
            riichiDoraIndicators: riichi?.activeDora, riichiDepositPoints: riichi?.deposits,
            riichiDeclarationDiscards: riichi?.declarations.compactMapValues(\.sidewaysDiscard) ?? hongKongModern?.horizontalDiscards,
            viewerIsFuriten: isRiichi && isRiichiFuriten(viewer) ? true : nil,
            exposedNorthTiles: sanma?.northTiles,
            australianUsedHands: australian.map { $0.usedHands[viewer, default: []] },
            xiamenWhiteFace: xiamen?.indicator.kind == XiamenScoring.white ? nil : xiamen?.indicator.kind,
            nanchangLowerJing: nanchang?.lowerKinds, wuhanSeaDraw: wuhan?.seaDraw == true ? true : nil,
            seatingOrder: mcrSeating,
            ningboBaoPartners: ningbo == nil ? nil : NingboScoring.contracts(melds)[viewer]?.sorted { $0.id < $1.id },
            goulashExchangePass: choosesExchange ? british.map { $0.exchangePass + 1 } : nil,
            hongKongModernBalances: hongKongBalances,
            hongKongFlowerOffer: hongKongModern?.flowerOffer.map(hongKongFlowerTile),
            hongKongFlowerPattern: hongKongModern?.flowerOffer?.pattern,
            americanCharlestonStage: americanCharleston?.stage.rawValue,
            handListPrinting: handList?.printing
        )
    }

    private var publicDiscardWinners: [Tile.ID: [Seat]]? {
        let discardWins = wins.filter { $0.source != nil }
        guard !discardWins.isEmpty else { return nil }
        return Dictionary(grouping: discardWins, by: { $0.winningTile.id }).mapValues {
            $0.map(\.winner)
        }
    }

    func legalMoves(for seat: Seat) -> [Move] {
        if result != nil {
            guard isHongKongModern, !matchFinished else { return [] }
            return (hongKongBalances ?? []).filter { $0.debtor == seat && $0.wins >= 3 }
                .map { .cutHongKongDrag(creditor: $0.creditor) }
        }
        guard activeSeats.contains(seat) else { return [] }
        if let flower = hongKongModern?.flowerOffer {
            return seat == flower.winner ? [.win, .pass] : []
        }
        if let responses = hongKongModern?.openingResponses {
            return responses.contains(seat) ? [] : [.revealOpeningBonuses, .pass]
        }
        if let americanCharleston {
            return americanExchangeMoves(americanCharleston, for: seat)
        }
        if let declarer = riichiTenpaiSeat {
            guard seat == declarer else { return [] }
            return riichi?.declarations[seat] != nil ? [.revealTenpai] : [.revealTenpai, .pass]
        }
        if let reveal = changsha?.reveal { return reveal.moves(for: seat) }
        if choosingOpeningBonuses {
            return changsha?.openingResponses.contains(seat) == true ? [] : [.revealOpeningBonuses, .pass]
        }
        if let exchangeSelections {
            if isBritish {
                // East can take the win even if their exchange choice already arrived.
                let openingWin = seat == dealer && drawn.map { canWinByDraw(seat, tile: $0) } == true
                return (openingWin ? [.win] : []) + (exchangeSelections[seat] == nil ? britishExchangeChoices(for: seat) : [])
            }
            return exchangeSelections[seat] == nil ? exchangeMoves(for: seat) : []
        }
        if choosesMissingSuit {
            return missingSuits[seat] == nil ? Suit.allCases.filter(\.isNumbered).map(Move.chooseMissingSuit) : []
        }
        if let claimant = openingFlowerClaimant {
            return seat == claimant ? [.win, .pass] : []
        }
        if let offer {
            guard let claim = offer.claims.first(where: { $0.seat == seat && $0.choice == nil }) else { return [] }
            return claimChoices(claim, offered: offer.tile)
        }
        guard current == seat else { return [] }
        if wuhan?.seaDraw == true {
            if let drawn, canWinByDraw(seat, tile: drawn) { return [.win, .pass] }
            return [.pass]
        }
        let tiles = rack(for: seat)
        if isVietnamese {
            let heldFlowers = tiles.filter { VietnameseScoring.flower($0.kind) }
            if !heldFlowers.isEmpty {
                var options = canDrawKongReplacement ? heldFlowers.map { Move.replaceFlower($0.id) } : []
                if flowers[seat.id].isEmpty { options += heldFlowers.map { .discard($0.id) } }
                return options.isEmpty ? [.pass] : options
            }
        }
        let unwanted = tiles.filter { $0.kind.suit == missingSuits[seat] }
        let hasKnocked = knocking?.ready.contains(seat) == true
        let harbinReady = harbin?.readyDiscards[seat] != nil
        let changshaReady = changsha?.readyKongs.contains(seat) == true
        let riichiReady = riichi?.declarations[seat] != nil
        let standsPat = british?.standingDuringExchange.contains(seat) == true
        let locksWait = isBloodFlowLocked(seat) || hasKnocked || harbinReady || changshaReady || riichiReady
            || standsPat || hongKongModern?.ting[seat] != nil
        let discardsLastDraw = isChangsha && remaining == 0 && drawn != nil
        let mandatoryFollow = xiamenFollowDiscards(in: tiles)
        let discardable = if readyDeclarations[seat] != nil || locksWait || discardsLastDraw { [drawn].compactMap { $0 } }
            else if !mandatoryFollow.isEmpty { mandatoryFollow }
            else if isVietnamese && !flowers[seat.id].isEmpty { tiles.filter { $0.kind.suit != .khung } }
            else { unwanted.isEmpty ? tiles : unwanted }
        let harbinReadyMoves = isHarbin && !harbinReady
            ? harbinReadyingDiscards(in: discardable, melds: melds[seat.id]).map { Move.declareReady($0.id) }
            : []
        if harbin?.mustDeclareReady == seat { return harbinReadyMoves }
        var moves: [Move] = isSingapore && remaining == 0
            ? [.pass]
            : discardable.filter { !blockedDiscards.contains($0.kind) }.map { Move.discard($0.id) }
        if isShanghai, !hasKnocked {
            moves += discardable.filter { !blockedDiscards.contains($0.kind) }.compactMap { tile in
                let remainder = tiles.filter { $0.id != tile.id }.map(\.kind)
                return ShanghaiScoring.waits(in: remainder, melds: melds[seat.id]).isEmpty ? nil : .declareReady(tile.id)
            }
        }
        if isRiichi, !riichiReady, mayDeclareRiichi(seat) {
            moves += discardable.filter { !blockedDiscards.contains($0.kind) }.compactMap { tile in
                let remainder = tiles.filter { $0.id != tile.id }.map(\.kind)
                return riichiWaits(in: remainder, melds: melds[seat.id]).isEmpty ? nil : .declareReady(tile.id)
            }
        }
        moves += harbinReadyMoves
        if isAmerican {
            moves += americanRedemptions(in: tiles)
            if let (meld, called) = editableAmericanExposure(for: seat) {
                let exposedTiles = meld.tiles.filter { $0.id != called.id }
                let otherGroups = Array(americanOpenGroups(for: seat).dropLast())
                let options = americanExposures(offered: called, rack: exposedTiles + tiles, known: otherGroups)
                let currentJokers = meld.wildcardRepresentations?.count ?? 0
                moves += options.filter { option in
                    let jokers = if case .substitutedMeld(_, _, let replacements) = option { replacements.count } else { 0 }
                    return ordinaryMeld(in: option)?.kind != meld.kind || jokers != currentJokers
                }
            }
        }
        if let hongKongModern, hongKongModern.ting[seat] == nil && !hongKongModern.winBlocked.contains(seat) {
            moves += hongKongTingDiscards(in: discardable, by: seat)
        }
        if let british, !standsPat {
            moves += britishReadyDiscards(in: discardable, for: seat, goulash: british.goulash)
        }
        if let australian, !australian.fishing.contains(seat) {
            let used = australian.usedHands[seat, default: []]
            var waitsByDiscard: [TileKind: Bool] = [:]
            for tile in discardable {
                let ready = waitsByDiscard[tile.kind] ?? AustralianWAScoring.fishing(
                    concealed: tiles.filter { $0.id != tile.id }.map(\.kind), melds: melds[seat.id],
                    seatWind: seatWind(seat), limits: australianLimits, used: used
                )
                waitsByDiscard[tile.kind] = ready
                if ready { moves.append(.declareReady(tile.id)) }
            }
        }
        if let xiamen {
            if let entitled = xiamen.protectedSeat, entitled != seat {
                if let drawn, canWinByDraw(seat, tile: drawn) { moves.insert(.win, at: 0) }
                return moves
            }
            if let drawn, remaining > 0 {
                let stage = xiamen.youjin[seat, default: 0]
                for candidate in discardable where stage < 3 {
                    if stage == 0 && candidate.kind == xiamen.indicator.kind { continue }
                    if stage > 0 && candidate.kind != xiamen.indicator.kind { continue }
                    if stage == 2 && drawn.kind != xiamen.indicator.kind { continue }
                    if XiamenScoring.reachesYoujin(tiles.filter { $0.id != candidate.id }.map(\.kind),
                                                   sets: 5 - melds[seat.id].count, gold: xiamen.indicator.kind) {
                        moves.append(.declareYoujin(candidate.id))
                    }
                }
            }
        }
        if isMalaysian, remaining > 0 {
            moves += tiles.filter { $0.kind == MalaysianKLScoring.fei }.map { .offerFei($0.id) }
        }
        if canDrawKongReplacement, let wuhan {
            moves += tiles.filter { $0.kind == WuhanScoring.red || $0.kind == wuhan.laizi }
                .map { .replaceFlower($0.id) }
        }
        if isVietnamese, canDrawKongReplacement {
            moves += tiles.filter { VietnameseScoring.wildcardKinds.contains($0.kind) }.map { .replaceFlower($0.id) }
            moves += vietnameseRedemptions(in: tiles, by: seat)
        }
        if isMCR, remaining > 0 {
            moves += tiles.filter { $0.kind.suit.isBonus }.map { .replaceFlower($0.id) }
        }
        if isVietnamese, moves.isEmpty, !canDrawKongReplacement { return [.pass] }
        guard let drawn else { return moves }
        if isMalaysian {
            moves += melds[seat.id].compactMap { meld in
                meld.tiles.first(where: { meld.wildcardRepresentations?[$0.id] == drawn.kind })
                    .map { .raiseFei($0.id) }
            }
        }
        if xiamen?.openingThreeGold != nil {
            // East may take the win already on the opening deal or decline by discarding.
            // A replacement draw cannot take precedence over another seat's opening Three Golds.
            if lastDraw?.isOpeningDeal == true, canWinByDraw(seat, tile: drawn) {
                moves.insert(.win, at: 0)
            }
            return moves
        }
        if canWinByDraw(seat, tile: drawn) { moves.insert(.win, at: 0) }
        if isSanma, remaining > 0, !dealsFourKongDraw {
            let north = tiles.filter { $0.kind == SanmaScoring.north && (!riichiReady || $0.id == drawn.id) }
            moves += north.map { .extractNorth($0.id) }
            if draws[seat.id] == 1, !hasRiichiInterruption,
               Set(tiles.map(\.kind).filter(\.isTerminalOrHonor)).count >= 9 {
                moves.append(.abortNineTerminals)
            }
        }
        if isTaiwanese, mayDeclareReady(seat) {
            moves += discardable.compactMap { tile in
                let remainder = tiles.filter { $0.id != tile.id }.map(\.kind)
                return TaiwaneseScoring.waits(afterDiscard: remainder, melds: []).isEmpty ? nil : .declareReady(tile.id)
            }
        }
        if canDrawKongReplacement, !isAmerican, !standsPat, hongKongModern?.ting[seat] == nil,
           readyDeclarations[seat] == nil, xiamen?.youjin[seat] == nil {
            let wildcards = Set(wildcardKinds ?? [])
            let waits: (([TileKind], [Meld]) -> Set<TileKind>)? = if hasKnocked { ShanghaiScoring.waits }
                else if harbinReady { HarbinScoring.waits }
                else if changshaReady { ChangshaScoring.waits }
                else { nil }
            let grouped = Dictionary(grouping: tiles.filter {
                $0.kind.suit != missingSuits[seat] && (isNanchang || !wildcards.contains($0.kind))
                    && (!isWuhan || $0.kind != WuhanScoring.red) && (!isMCR || !$0.kind.suit.isBonus)
            }, by: { xiamenFace($0.kind) })
            moves += grouped.keys.sorted().compactMap { kind -> Move? in
                guard let tiles = grouped[kind], tiles.count == 4 else { return nil }
                if let waits, !preservesReadyWait(seat, by: .concealedKong, tiles: tiles, drawn: drawn, using: waits) { return nil }
                if riichiReady, !allowsRiichiQuad(seat, tiles: tiles, drawn: drawn) { return nil }
                if isBloodFlowLocked(seat), !preservesBloodFlowWait(seat, withKong: tiles, draw: drawn) { return nil }
                if isAustralian, !allowsAustralianMeld(.concealedKong, tiles: tiles, by: seat, source: nil) { return nil }
                return .meld(.concealedKong, tiles.map(\.id).sorted())
            }
            for group in melds[seat.id]
                where group.kind == .pung && (isXiamen || group.wildcardRepresentations?.isEmpty != false) {
                if british?.goulash == true { continue }
                if let tile = grouped[xiamenFace(group.tiles[0].kind)]?.first,
                   !(locksWait || isSingapore || isShanghai || isDutchNTS || isTianjin || isManila || isAustralian || isMalaysian || isGuangdong || isNanchang || isWuhan || isBritish) || tile.id == drawn.id {
                    if let waits, !preservesReadyWait(seat, by: .addedKong, tiles: [tile], drawn: drawn, using: waits) { continue }
                    if isShanghai { return moves.filter { $0 == .win } + [.meld(.addedKong, [tile.id])] }
                    moves.append(.meld(.addedKong, [tile.id]))
                }
            }
            if british?.goulash == true {
                moves += britishWildcardKongs(in: tiles, by: seat, drawn: drawn)
            }
            if isChangsha {
                let sealOptions = moves.compactMap { move -> Move? in
                    guard case let .meld(kind, ids) = move, kind.isKong,
                          canSealKong(kind, ids: ids, currentRack: tiles, by: seat) else { return nil }
                    return .sealKong(kind, ids)
                }
                if changshaReady { moves.removeAll { ordinaryMeld(in: $0)?.kind.isKong == true } }
                moves += sealOptions
            }
        }
        if isWrightPatterson {
            moves.removeAll { !validWrightPattersonExposure($0, by: seat, called: nil) }
        }
        return moves
    }

    @discardableResult
    mutating func apply(_ move: Move, by seat: Seat) -> Bool {
        guard legalMoves(for: seat).contains(move) else { return false }
        if americanCharleston != nil {
            applyAmericanCharleston(move, by: seat)
            return true
        }
        if case .cutHongKongDrag(let creditor) = move {
            cutHongKongDrag(creditor: creditor, debtor: seat)
            return true
        }
        if let flower = hongKongModern?.flowerOffer {
            resolveHongKongFlower(flower, takeWin: move == .win)
            return true
        }
        if choosesHongKongTing {
            if move == .revealOpeningBonuses {
                hongKongModern?.ting[seat] = .heavenly
                hongKongModern?.immediate.insert(seat)
            }
            hongKongModern?.openingResponses?.insert(seat)
            if hongKongModern?.openingResponses?.count == ruleset.seats.count {
                hongKongModern?.openingResponses = nil
                draw(opening: true)
            }
            return true
        }
        if riichiTenpaiSeat == seat {
            riichi?.tenpaiDecisions?[seat] = move == .revealTenpai
            advanceRiichiTenpai()
            return true
        }
        if choosingOpeningBonuses {
            applyOpeningBonus(move, seat: seat)
            return true
        }
        if changsha?.reveal != nil {
            applyKongReveal(move, seat: seat)
            return true
        }
        if openingFlowerClaimant == seat {
            if move == .pass {
                passedOpeningFlowers = true
            } else if let lastFlower = flowers[seat.id].last {
                // The dealer keeps the extra dealt tile in the recorded rack.
                gatherDraw()
                let win = RegionalWin(winner: seat, source: nil, kind: .selfDraw, winningTile: lastFlower,
                                      winningHand: flowers[seat.id].sorted { $0.kind < $1.kind },
                                      groups: [], lines: [.init(.eightFlowers, 8)], total: 8)
                recordWin(win, transfers: TaiwaneseScoring.transfers(winner: seat, source: nil, dealer: dealer,
                                                                     continuation: continuation, tai: nil, eightFlowers: true))
            }
            return true
        }
        if let index = offer?.claims.firstIndex(where: { $0.seat == seat && $0.choice == nil }) {
            offer?.claims[index].choice = move
            if isRiichi, riichi?.firstMeldClaim == nil, ordinaryMeld(in: move) != nil { riichi?.firstMeldClaim = seat }
            resolveOffer()
            return true
        }
        if choosesExchange, isBritish {
            applyBritishExchange(move, by: seat)
            return true
        }
        if let (meld, called) = editableAmericanExposure(for: seat), let group = ordinaryMeld(in: move) {
            let index = melds[seat.id].count - 1
            let representations = if case .substitutedMeld(_, _, let replacements) = move {
                Dictionary(uniqueKeysWithValues: replacements.map { ($0.id, $0.face) })
            } else {
                [Tile.ID: TileKind]()
            }
            hands[seat.id] += meld.tiles.filter { $0.id != called.id }
            let tiles = take(group.ids, from: seat) + [called]
            melds[seat.id][index] = Meld(kind: group.kind, tiles: tiles.sorted {
                (representations[$0.id] ?? $0.kind, $0.id) < (representations[$1.id] ?? $1.kind, $1.id)
            }, from: meld.from, wildcardRepresentations: representations.isEmpty ? nil : representations,
                wildcardMeldID: called.id)
            return true
        }
        switch move {
        case .exchangeTiles(let ids):
            exchangeSelections?[seat] = ids
            resolveExchange()
        case .chooseMissingSuit(let suit):
            missingSuits[seat] = suit
        case .discard(let id):
            discard(id, by: seat)
        case .declareYoujin(let id):
            let stage = min(3, (xiamen?.youjin[seat] ?? 0) + 1)
            xiamen?.youjin[seat] = stage
            if stage >= 2 { xiamen?.protectedSeat = seat }
            discard(id, by: seat, declaringReady: true)
        case .declareReady(let id):
            if isHongKongModern {
                declareHongKongTing(discard: id, by: seat)
                return true
            }
            if let british {
                let kept = rack(for: seat).filter { $0.id != id }
                self.british?.fishing[seat] = BritishScoring.waits(kept.map(\.kind), melds: melds[seat.id], goulash: british.goulash)
                if discards[seat.id].isEmpty && melds[seat.id].isEmpty { self.british?.originalCall.insert(seat) }
                discard(id, by: seat, declaringReady: true)
                return true
            }
            if isAustralian {
                australian?.fishing.insert(seat)
                discard(id, by: seat, declaringReady: true)
                return true
            }
            if isRiichi {
                let double = discards[seat.id].isEmpty && !hasRiichiInterruption
                riichi?.pendingDeclaration = .init(seat: seat, sidewaysDiscard: id, han: double ? 2 : 1)
                discard(id, by: seat, declaringReady: true)
                return true
            }
            if isHarbin {
                harbin?.readyDiscards[seat] = id
                harbin?.mustDeclareReady = nil
                discard(id, by: seat, declaringReady: true)
                return true
            }
            if isShanghai {
                knocking?.ready.insert(seat)
                discard(id, by: seat, declaringReady: true)
                return true
            }
            let original = hands[seat.id].map(\.kind)
            let waits = TaiwaneseScoring.waits(afterDiscard: original, melds: [])
            if seat == dealer {
                readyDeclarations[seat] = timeline.isEmpty ? .heavenly : .earthly
            } else {
                readyDeclarations[seat] = id == drawn?.id && !waits.isEmpty ? .heavenly : .earthly
            }
            discard(id, by: seat)
        case .win:
            guard let drawn else { return false }
            finishWin(seat, tile: drawn, source: nil)
            if isSichuan && result == nil { advance(from: seat) }
        case .pass where wuhan?.seaDraw == true:
            gatherDraw()
            advance(from: seat)
        case .pass where isVietnamese:
            gatherDraw()
            finishHand()
        case .replaceFlower(let id) where isVietnamese:
            let opening = vietnamese?.dealtTileIDs.contains(id) == true && discards[seat.id].isEmpty
                && draws[seat.id] <= 1 && melds[seat.id].isEmpty
            gatherDraw()
            guard let tile = take([id], from: seat).first else { return false }
            if opening { vietnamese?.openingBanked.insert(id) }
            flowers[seat.id].append(tile)
            draw(replacement: true, flowerReplacement: true)
        case .redeemJoker(let joker, using: let natural) where isAmerican:
            redeemAmericanJoker(joker, using: natural, by: seat)
        case .redeemJoker(let joker, using: let natural) where isVietnamese:
            gatherDraw()
            guard let tile = take([natural], from: seat).first,
                  let meld = melds[seat.id].firstIndex(where: { $0.wildcardRepresentations?[joker] != nil }),
                  let index = melds[seat.id][meld].tiles.firstIndex(where: { $0.id == joker }) else { return false }
            flowers[seat.id].append(melds[seat.id][meld].tiles[index])
            melds[seat.id][meld].tiles[index] = tile
            melds[seat.id][meld].wildcardRepresentations?.removeValue(forKey: joker)
            draw(replacement: true, flowerReplacement: true)
        case .replaceFlower(let id) where isMCR:
            gatherDraw()
            guard let tile = take([id], from: seat).first else { return false }
            flowers[seat.id].append(tile)
            draw(replacement: true, flowerReplacement: true)
        case .replaceFlower(let id) where isWuhan:
            gatherDraw()
            guard let tile = take([id], from: seat).first else { return false }
            flowers[seat.id].append(tile)
            replacementKongSource = nil
            draw(replacement: true)
        case .pass where isSingapore && remaining == 0:
            gatherDraw()
            finishHand()
        case .sealKong(let kind, let ids):
            guard let tile = rack(for: seat).first(where: { $0.id == ids.first }) else { return false }
            openOffer(for: tile, kong: .sealKong(kind, ids))
        case .extractNorth(let id):
            guard let tile = rack(for: seat).first(where: { $0.id == id }) else { return false }
            openOffer(for: tile, kong: move)
        case .offerFei(let id):
            gatherDraw()
            guard let tile = take([id], from: seat).first else { return false }
            flowers[seat.id].append(tile)
            draw(replacement: true, offeredFei: true)
        case .raiseFei(let id):
            guard let drawn,
                  let groupIndex = melds[seat.id].firstIndex(where: { $0.wildcardRepresentations?[id] == drawn.kind }),
                  let index = melds[seat.id][groupIndex].tiles.firstIndex(where: { $0.id == id })
            else { return false }
            let returned = melds[seat.id][groupIndex].tiles[index]
            melds[seat.id][groupIndex].tiles[index] = drawn
            melds[seat.id][groupIndex].wildcardRepresentations?.removeValue(forKey: id)
            self.drawn = returned
        case .abortNineTerminals:
            finishSanmaAbort(reason: .sanmaNineTerminals)
        case .substitutedMeld(let kind, let ids, _) where isBritish && kind.isKong:
            guard let tile = rack(for: seat).first(where: { $0.id == ids.first }) else { return false }
            openOffer(for: tile, kong: move)
        case .meld(let kind, let ids):
            guard let first = ids.first, let tile = rack(for: seat).first(where: { $0.id == first }) else {
                return false
            }
            if kind == .concealedKong || kind == .addedKong {
                markSkippedTaiwaneseSelfDraw(for: seat)
                markSkippedShanghaiSelfDraw(for: seat)
                if isHongKongModern { markHongKongSkippedDraw(for: seat) }
                openOffer(for: tile, kong: move)
            } else {
                return false
            }
        default:
            return false
        }
        return true
    }

    private func exchangeMoves(for seat: Seat) -> [Move] {
        let tiles = rack(for: seat)
        let bySuit = Dictionary(grouping: tiles, by: \.kind.suit)
        let groups = isBritish ? [tiles] : Suit.allCases.compactMap { bySuit[$0] }
        var moves: [Move] = []
        for group in groups {
            let ids = group.map(\.id).sorted()
            guard ids.count >= 3 else { continue }
            for first in 0..<(ids.count - 2) {
                for second in (first + 1)..<(ids.count - 1) {
                    for third in (second + 1)..<ids.count {
                        moves.append(.exchangeTiles([ids[first], ids[second], ids[third]]))
                    }
                }
            }
        }
        return moves
    }

    private mutating func resolveExchange() {
        guard let exchangeSelections, exchangeSelections.count == Seat.allCases.count else { return }
        let openingTile = drawn
        gatherDraw()
        let incomingFrom = british == nil
            ? Seat.allCases.map { $0.advanced(-1) }
            : Seat.allCases.map(britishExchangePartner)
        let outgoing = Seat.allCases.map { seat in
            let partner = incomingFrom[seat.id]
            if british?.standingDuringExchange.contains(seat) == true
                || british?.standingDuringExchange.contains(partner) == true { return [Tile]() }
            return take(exchangeSelections[seat, default: []], from: seat)
        }
        for seat in Seat.allCases {
            hands[seat.id] += outgoing[incomingFrom[seat.id].id]
            sort(seat)
        }
        // Keep the extra tile separate, including when an incoming tile replaces it.
        let kept = openingTile.flatMap { take([$0.id], from: dealer).first }
        let replacement = outgoing[incomingFrom[dealer.id].id].last
        drawn = kept ?? replacement.flatMap { take([$0.id], from: dealer).first }
        self.exchangeSelections = nil
        if let british, british.exchangePass < 2 {
            self.british?.exchangePass += 1
            beginBritishExchange()
        }
    }

    private func americanExchangeMoves(_ state: AmericanCharleston, for seat: Seat) -> [Move] {
        let canWinNow = seat == dealer
            && (state.stage == .firstRight || isAmerican && (state.stage == .secondRoundDecision || state.stage == .courtesy))
            && drawn.map { canWinByDraw(seat, tile: $0) } == true
        if state.stage == .secondRoundDecision {
            let vote: [Move] = state.secondVotes[seat] == nil ? [.americanContinueCharleston, .pass] : []
            return canWinNow ? [.win] + vote : vote
        }
        if state.selections[seat] != nil { return [] }
        let choices = rack(for: seat).filter { $0.kind != AmericanCharleston.joker }.map(\.id).sorted()
        var moves: [Move] = state.stage.minimum == 0 ? [.exchangeTiles([])] : []
        if canWinNow { moves.append(.win) }
        for first in choices.indices {
            if state.stage.minimum == 0 { moves.append(.exchangeTiles([choices[first]])) }
            for second in choices.indices.dropFirst(first + 1) {
                if state.stage.minimum == 0 { moves.append(.exchangeTiles([choices[first], choices[second]])) }
                for third in choices.indices.dropFirst(second + 1) {
                    moves.append(.exchangeTiles([choices[first], choices[second], choices[third]]))
                }
            }
        }
        return moves
    }

    private mutating func applyAmericanCharleston(_ move: Move, by seat: Seat) {
        guard var state = americanCharleston else { return }
        if move == .win, let drawn {
            americanCharleston = nil
            finishWin(seat, tile: drawn, source: nil)
            return
        }
        if state.stage == .secondRoundDecision {
            state.secondVotes[seat] = move == .americanContinueCharleston
            if move == .pass { state.stage = .courtesy }
            else if state.secondVotes.count == ruleset.seats.count { state.stage = .secondLeft }
            americanCharleston = state
            return
        }
        guard case .exchangeTiles(let ids) = move else { return }
        state.selections[seat] = ids
        guard state.selections.count == ruleset.seats.count else {
            americanCharleston = state
            return
        }
        if isAmerican, let completion = state.stage.dealerCompletion,
           !state.selections.values.contains(where: { $0.count == 3 }) {
            // No one supplied the last unseen tile. East completes the pass before receiving tiles.
            state.selections.removeValue(forKey: dealer)
            state.stage = completion
            americanCharleston = state
            return
        }
        let opening = drawn
        gatherDraw()
        let sent = state.selections.mapValues { ids in
            ids.compactMap { id in hands.lazy.flatMap { $0 }.first { $0.id == id } }
        }
        let received = AmericanCharleston.exchanges(sent, stage: state.stage)
        for seat in ruleset.seats {
            let incoming = received[seat, default: []]
            let given = sent[seat, default: []].prefix(incoming.count)
            _ = take(given.map(\.id), from: seat)
        }
        for seat in ruleset.seats {
            hands[seat.id] += received[seat, default: []]
            sort(seat)
        }
        let kept = opening.flatMap { take([$0.id], from: dealer).first }
        drawn = kept ?? received[dealer]?.last.flatMap { take([$0.id], from: dealer).first }
        if let next = state.stage.next, !isWrightPatterson || state.stage != .firstLeft {
            state.stage = next
            state.selections = [:]
            americanCharleston = state
        } else {
            americanCharleston = nil
        }
    }

    private func wrightPattersonOpenGroups(for seat: Seat) -> [ListedMahjongMatcher.OpenGroup] {
        melds[seat.id].map {
            .init(tiles: $0.tiles, representations: [:], isConcealed: $0.kind == .concealedKong,
                  takesReplacement: $0.kind.isKong)
        }
    }

    private func validWrightPattersonExposure(_ move: Move, by seat: Seat, called: Tile?) -> Bool {
        guard let group = ordinaryMeld(in: move), let handList else { return true }
        let picked = rack(for: seat).filter { group.ids.contains($0.id) } + [called].compactMap { $0 }
        var exposed = wrightPattersonOpenGroups(for: seat)
        if group.kind == .addedKong, let last = picked.first {
            guard let index = exposed.firstIndex(where: { $0.tiles.count == 3 && $0.tiles[0].kind == last.kind }) else { return false }
            exposed[index] = .init(tiles: exposed[index].tiles + [last], representations: [:], takesReplacement: true)
        } else {
            exposed.append(.init(tiles: picked, representations: [:], isConcealed: group.kind == .concealedKong,
                                 takesReplacement: group.kind.isKong))
        }
        return ListedMahjongMatcher.admitsOpenGroups(exposed, list: handList, joker: nil)
    }

    private func americanOpenGroups(for seat: Seat) -> [ListedMahjongMatcher.OpenGroup] {
        melds[seat.id].map { .init(tiles: $0.tiles, representations: $0.wildcardRepresentations ?? [:]) }
    }

    private func editableAmericanExposure(for seat: Seat) -> (Meld, Tile)? {
        // A joker exchange fills the separate draw slot. A discard replaces the last entry in the timeline.
        guard isAmerican, current == seat, drawn == nil, let discard = timeline.last,
              let meld = melds[seat.id].last, meld.from == discard.seat, meld.tiles.contains(discard.tile) else { return nil }
        return (meld, discard.tile)
    }

    private func americanExposures(offered: Tile, rack: [Tile], known: [ListedMahjongMatcher.OpenGroup]) -> [Move] {
        guard let handList else { return [] }
        let flower = offered.kind.suit == .flower || offered.kind.suit == .season
        let face: ListedMahjongHand.Face = flower ? .anyFlower : .tile(offered.kind)
        let naturals = rack.filter { ListedMahjongMatcher.matches($0.kind, face: face) }
        let jokers = rack.filter { $0.kind == AmericanCharleston.joker }
        let groupKinds: [MeldKind] = [.pung, .openKong, .americanQuint, .americanSextet]
        var moves: [Move] = []
        for (index, kind) in groupKinds.enumerated() {
            let need = index + 2
            for wildCount in 0...min(need, jokers.count) where need - wildCount <= naturals.count {
                let tiles = Array(naturals.prefix(need - wildCount) + jokers.prefix(wildCount))
                let subs = jokers.prefix(wildCount).map { TileSubstitution(id: $0.id, face: offered.kind) }
                let representatives = Dictionary(uniqueKeysWithValues: subs.map { ($0.id, $0.face) })
                let proposed = ListedMahjongMatcher.OpenGroup(tiles: tiles + [offered], representations: representatives)
                guard ListedMahjongMatcher.admitsOpenGroups(known + [proposed], list: handList, joker: AmericanCharleston.joker) else {
                    continue
                }
                let ids = tiles.map(\.id).sorted()
                moves.append(subs.isEmpty ? .meld(kind, ids) : .substitutedMeld(kind, ids, subs))
            }
        }
        return moves
    }

    private func americanRedemptions(in rack: [Tile]) -> [Move] {
        ruleset.seats.flatMap { owner in
            melds[owner.id].flatMap { meld in
                meld.tiles.filter { $0.kind == AmericanCharleston.joker }.flatMap { joker -> [Move] in
                    guard let face = meld.wildcardRepresentations?[joker.id] else { return [] }
                    let flower = face.suit == .flower || face.suit == .season
                    return rack.filter { ListedMahjongMatcher.matches($0.kind, face: flower ? .anyFlower : .tile(face)) }
                        .map { .redeemJoker(joker.id, using: $0.id) }
                }
            }
        }
    }

    private mutating func redeemAmericanJoker(_ id: Tile.ID, using natural: Tile.ID, by seat: Seat) {
        gatherDraw()
        guard let tile = take([natural], from: seat).first else { return }
        for owner in ruleset.seats {
            guard let group = melds[owner.id].firstIndex(where: { $0.wildcardRepresentations?[id] != nil }),
                  let index = melds[owner.id][group].tiles.firstIndex(where: { $0.id == id }) else { continue }
            drawn = melds[owner.id][group].tiles[index]
            melds[owner.id][group].tiles[index] = tile
            melds[owner.id][group].wildcardRepresentations?.removeValue(forKey: id)
            lastDraw = .init(sequence: (lastDraw?.sequence ?? 0) + 1, seat: seat, fromReserve: false, flowersReplaced: 0)
            return
        }
    }

    private func britishReadyDiscards(in tiles: [Tile], for seat: Seat, goulash: Bool) -> [Move] {
        var waitsByFace: [TileKind: Set<TileKind>] = [:]
        return tiles.compactMap { tile in
            if waitsByFace[tile.kind] == nil {
                let remainder = tiles.filter { $0.id != tile.id }.map(\.kind)
                waitsByFace[tile.kind] = BritishScoring.waits(remainder, melds: melds[seat.id], goulash: goulash)
            }
            guard let waits = waitsByFace[tile.kind], !waits.isEmpty else { return nil }
            if british?.fishing[seat] == waits && tile.id == drawn?.id { return nil }
            return .declareReady(tile.id)
        }
    }

    private func britishExchangePartner(_ seat: Seat) -> Seat {
        let offset = ruleset.offset(of: seat, from: dealer)
        return advanced(from: dealer, by: offset ^ [2, 1, 3][british?.exchangePass ?? 0])
    }

    private func britishExchangeChoices(for seat: Seat) -> [Move] {
        let partnerStands = british?.standingDuringExchange.contains(britishExchangePartner(seat)) == true
        if partnerStands { return [] }
        let tiles = rack(for: seat)
        if seat == dealer {
            return exchangeMoves(for: seat) + britishReadyDiscards(in: tiles, for: seat, goulash: true)
        }
        let waits = BritishScoring.waits(tiles.map(\.kind), melds: [], goulash: true)
        return exchangeMoves(for: seat) + (waits.isEmpty ? [] : [.pass])
    }

    private mutating func beginBritishExchange() {
        var skipped: [Seat: [Tile.ID]] = [:]
        for seat in Seat.allCases where british?.standingDuringExchange.contains(seat) == true {
            skipped[seat] = []
            skipped[britishExchangePartner(seat)] = []
        }
        exchangeSelections = skipped
        resolveExchange()
    }

    private mutating func applyBritishExchange(_ move: Move, by seat: Seat) {
        switch move {
        case .win:
            if let drawn { finishWin(seat, tile: drawn, source: nil) }
            return
        case .exchangeTiles(let ids):
            exchangeSelections?[seat] = ids
        case .pass, .declareReady:
            let other = britishExchangePartner(seat)
            let kept: [Tile]
            if case .declareReady(let id) = move {
                // East keeps 13 tiles and discards the announced tile once the passes are over.
                let full = rack(for: seat)
                kept = full.filter { $0.id != id }
                gatherDraw()
                drawn = take([id], from: seat).first
            } else {
                kept = rack(for: seat)
            }
            british?.fishing[seat] = BritishScoring.waits(kept.map(\.kind), melds: [], goulash: true)
            british?.originalCall.insert(seat)
            british?.standingDuringExchange.insert(seat)
            exchangeSelections?[seat] = []
            exchangeSelections?[other] = []
        default:
            return
        }
        resolveExchange()
    }

    private func britishWildcardClaims(for seat: Seat, tile: Tile) -> [Move] {
        let hand = hands[seat.id]
        let wild = BritishScoring.wild
        let groups = Dictionary(grouping: hand.filter { $0.kind != wild }, by: \.kind)
        let jokers = hand.filter { $0.kind == wild }
        let faces = tile.kind == wild ? groups.keys.sorted() : [tile.kind]
        let alreadyMelded = Set(melds[seat.id].compactMap(\.representedFirstFace))
        var result: [Move] = []
        for face in faces where !alreadyMelded.contains(face) {
            let natural = groups[face, default: []]
            for kind: MeldKind in [.pung, .openKong] where kind == .pung || canDrawKongReplacement {
                let needed = kind == .pung ? 2 : 3
                let maxWild = (kind == .pung ? 1 : 2) - (tile.kind == wild ? 1 : 0)
                for count in 0...maxWild where count <= jokers.count && needed - count <= natural.count {
                    let taken = Array(natural.prefix(needed - count) + jokers.prefix(count))
                    let substitutions = (taken + [tile]).filter { $0.kind == wild }.map { TileSubstitution(id: $0.id, face: face) }
                    let ids = taken.map(\.id).sorted()
                    result.append(substitutions.isEmpty ? .meld(kind, ids) : .substitutedMeld(kind, ids, substitutions))
                }
            }
        }
        return result
    }

    private func britishWildcardKongs(in tiles: [Tile], by seat: Seat, drawn: Tile) -> [Move] {
        let wild = BritishScoring.wild
        let jokers = tiles.filter { $0.kind == wild }
        let byFace = Dictionary(grouping: tiles.filter { $0.kind != wild }, by: \.kind)
        let existing = melds[seat.id]
        let used = Set(existing.compactMap(\.representedFirstFace))
        var result: [Move] = []
        for face in byFace.keys.sorted() where !used.contains(face) {
            let natural = byFace[face, default: []]
            for count in 1...2 where count <= jokers.count && natural.count >= 4 - count {
                let substitutions = jokers.prefix(count).map { TileSubstitution(id: $0.id, face: face) }
                let ids = (natural.prefix(4 - count).map(\.id) + substitutions.map(\.id)).sorted()
                result.append(.substitutedMeld(.concealedKong, ids, substitutions))
            }
        }
        for pung in existing where pung.kind == .pung {
            guard let face = pung.representedFirstFace else { continue }
            if drawn.kind == face { result.append(.meld(.addedKong, [drawn.id])) }
            if drawn.kind == wild {
                result.append(.substitutedMeld(.addedKong, [drawn.id], [.init(id: drawn.id, face: face)]))
            }
        }
        return result
    }

    private func preservesBloodFlowWait(_ seat: Seat, withKong tiles: [Tile], draw: Tile) -> Bool {
        guard tiles.contains(draw), let missing = missingSuits[seat] else { return false }
        let ids = Set(tiles.map(\.id))
        let before = hands[seat.id].map(\.kind)
        let after = hands[seat.id].filter { !ids.contains($0.id) }.map(\.kind)
        let groups = melds[seat.id]
        let withKong = groups + [Meld(kind: .concealedKong, tiles: tiles, from: nil)]
        return Set(sichuanWaits(before, melds: groups, missing: missing))
            == Set(sichuanWaits(after, melds: withKong, missing: missing))
    }

    private func preservesReadyWait(_ seat: Seat, by kind: MeldKind, tiles: [Tile], drawn: Tile,
                                    using waits: ([TileKind], [Meld]) -> Set<TileKind>) -> Bool {
        guard tiles.contains(drawn) else { return false }
        var afterMelds = melds[seat.id]
        if kind == .concealedKong {
            afterMelds.append(Meld(kind: kind, tiles: tiles, from: nil))
        } else if let index = afterMelds.firstIndex(where: { $0.kind == .pung && $0.tiles[0].kind == drawn.kind }) {
            afterMelds[index].kind = kind
            afterMelds[index].tiles.append(drawn)
        } else {
            return false
        }
        let removed = Set(tiles.map(\.id))
        let before = hands[seat.id].map(\.kind)
        let after = hands[seat.id].filter { !removed.contains($0.id) }.map(\.kind)
        let original = waits(before, melds[seat.id])
        return !original.isEmpty && original == waits(after, afterMelds)
    }

    private func harbinReadyingDiscards(in tiles: [Tile], melds: [Meld]) -> [Tile] {
        guard !melds.isEmpty, melds.count < 4 else { return [] }
        var eligible: [TileKind: Bool] = [:]
        return tiles.filter { tile in
            if let cached = eligible[tile.kind] { return cached }
            let rest = tiles.filter { $0.id != tile.id }.map(\.kind)
            let ready = !HarbinScoring.waits(rest, melds: melds).isEmpty
            eligible[tile.kind] = ready
            return ready
        }
    }

    private func mayDeclareReady(_ seat: Seat) -> Bool {
        guard readyDeclarations[seat] == nil, melds[seat.id].isEmpty else { return false }
        if seat == dealer {
            // The extra dealt tile precedes the dealer's first draw from the wall.
            return (timeline.isEmpty && draws[seat.id] == 1)
                || (timeline.count == 4 && draws[seat.id] == 2 && discards[seat.id].count == 1)
        }
        return discards[seat.id].isEmpty && draws[seat.id] == 1 && timeline.count < 5
    }

    private func canClaimEightFlowers(_ seat: Seat) -> Bool {
        guard isTaiwanese, flowers[seat.id].count == 8, let lastDraw, lastDraw.seat == seat else { return false }
        return lastDraw.isOpeningDeal == true || lastDraw.flowersReplaced > 0
    }

    private func canWinByDraw(_ seat: Seat, tile: Tile) -> Bool {
        if canClaimEightFlowers(seat) { return true }
        if isTaiwanese, !declinedWins[seat.id].isEmpty { return false }
        return scoredWin(seat, tile: tile, source: nil) != nil
    }

    private mutating func discard(_ id: Tile.ID, by seat: Seat, declaringReady: Bool = false) {
        markSkippedTaiwaneseSelfDraw(for: seat)
        if !declaringReady { markSkippedShanghaiSelfDraw(for: seat) }
        if isHongKongModern {
            if !declaringReady {
                markHongKongSkippedDraw(for: seat)
                hongKongModern?.immediate.remove(seat)
            }
            if hongKongModern?.ting[seat] != nil && hongKongModern?.horizontalDiscards[seat] == nil {
                hongKongModern?.horizontalDiscards[seat] = id
            }
        }
        if (isSichuan || isChangsha), remaining == 0, drawn?.id == id { lastWallDiscard = id }
        if var declaration = riichi?.declarations[seat] {
            if declaration.sidewaysDiscard == nil { declaration.sidewaysDiscard = id }
            declaration.ippatsu = false
            riichi?.declarations[seat] = declaration
        }
        showPendingSanmaKanDora()
        if isHangzhou {
            let tiles = rack(for: seat)
            if remaining > 0, tiles.first(where: { $0.id == id })?.kind == HangzhouScoring.wildcard,
               HangzhouScoring.canFloat(afterDiscard: tiles.filter { $0.id != id }.map(\.kind), melds: melds[seat.id]) {
                let previous = hangzhouFloats?[seat]
                hangzhouFloats?[seat] = .init(count: min(3, (previous?.count ?? 0) + 1),
                                                 kongChain: max(kongChain, previous?.kongChain ?? 0))
            } else {
                hangzhouFloats?[seat] = nil
            }
        }
        if xiamen != nil {
            if !declaringReady {
                xiamen?.youjin.removeValue(forKey: seat)
                if xiamen?.protectedSeat == seat { xiamen?.protectedSeat = nil }
            }
            if drawn?.id != id { xiamen?.heavenlyReady.remove(seat) }
            if let winner = xiamen?.openingThreeGold {
                finishXiamenOpeningThreeGold(for: winner)
                return
            }
        }
        if isBritish && drawn?.id != id && !discards[seat.id].isEmpty {
            british?.originalCall.remove(seat)
            if !declaringReady { british?.fishing.removeValue(forKey: seat) }
        }
        let clearsSanmaFuriten = isDiscardAfterForwardSanmaPong(by: seat)
        gatherDraw()
        guard let tile = take([id], from: seat).first else { return }
        if clearsSanmaFuriten { riichi?.temporaryFuriten.remove(seat) }
        keepAustralianFishingIfReady(seat)
        if let wuhan, tile.kind == WuhanScoring.red || tile.kind == wuhan.laizi {
            self.wuhan?.discardedBonuses[seat, default: []].append(tile)
        }
        if tile.kind == xiamen?.indicator.kind { xiamen?.goldDiscarded.insert(seat) }
        if isTianjin, wildcardKinds?.contains(tile.kind) == true { tianjin?.blockedWinners.insert(seat) }
        if isTaiwanese, declinedWins[seat.id][tile.kind] == nil { declinedWins[seat.id] = [:] }
        if isVietnamese, VietnameseScoring.flower(tile.kind) || tile.kind.suit == .khung {
            vietnamese?.thrownBonuses[seat, default: []].append(tile)
        }
        discards[seat.id].append(tile)
        timeline.append(TableDiscard(seat: seat, tile: tile))
        updateHarbinLuckyTile()
        if ruleset == .hongKongClassical { markHongKongCallPassed(tile.kind, for: seat) }
        feedback = [:]
        blockedDiscards = []
        openOffer(for: tile)
    }

    private func isDiscardAfterForwardSanmaPong(by seat: Seat) -> Bool {
        // A pong from the preceding seat replaces this seat's normal draw. Use the recorded
        // discard and meld so the clearing rule also applies after resuming before discarding.
        guard isSanma, drawn == nil, let called = timeline.last,
              advanced(from: called.seat, by: 1) == seat,
              let meld = melds[seat.id].last, meld.kind == .pung, meld.from == called.seat else { return false }
        return meld.tiles.contains(called.tile)
    }

    private mutating func markSkippedShanghaiSelfDraw(for seat: Seat) {
        guard knocking?.ready.contains(seat) == true, let drawn, canWinByDraw(seat, tile: drawn) else { return }
        knocking?.missedWin.insert(seat)
    }

    private mutating func markSkippedTaiwaneseSelfDraw(for seat: Seat) {
        guard isTaiwanese, declinedWins[seat.id].isEmpty, let drawn,
              let win = scoredWin(seat, tile: drawn, source: nil) else { return }
        markMissedTaiwaneseWait(for: seat, offeredTile: drawn.kind, value: win.total)
    }

    private mutating func markMissedTaiwaneseWait(for seat: Seat, offeredTile: TileKind, value: Int) {
        let waits = TaiwaneseScoring.waits(afterDiscard: hands[seat.id].map(\.kind), melds: melds[seat.id])
        for tile in waits.union([offeredTile]) { declinedWins[seat.id][tile] = value }
    }

    mutating func settleRestoredDiscard() -> Bool {
        guard offer != nil else { return false }
        resolveOffer()
        return offer == nil
    }

    func hasComputerMove(excluding humans: Set<Seat>) -> Bool {
        forcedShanghaiDiscard != nil || candidates.contains { !humans.contains($0) && !legalMoves(for: $0).isEmpty }
    }

    func nextComputerMove(excluding humans: Set<Seat>) -> (Seat, Move)? {
        if let discard = forcedShanghaiDiscard { return (current, discard) }
        for seat in candidates where !humans.contains(seat) {
            let moves = legalMoves(for: seat)
            if isAmerican || isWrightPatterson, let move = listedHandComputerMove(moves, for: seat) { return (seat, move) }
            if moves.contains(.revealTenpai) { return (seat, .revealTenpai) }
            if moves.contains(.revealOpeningBonuses) { return (seat, .revealOpeningBonuses) }
            if changsha?.reveal != nil {
                if let win = moves.first(where: { if case .claimKongReveal(_, .win) = $0 { true } else { false } }) {
                    return (seat, win)
                }
                if moves.contains(.pass) { return (seat, .pass) }
            }
            if let americanCharleston {
                if moves.contains(.win) { return (seat, .win) }
                if americanCharleston.stage == .secondRoundDecision {
                    if moves.contains(.americanContinueCharleston) { return (seat, .americanContinueCharleston) }
                } else if moves.contains(.exchangeTiles([])) {
                    return (seat, .exchangeTiles([]))
                } else {
                    let rack = rack(for: seat)
                    let candidates = rack.filter { $0.kind != AmericanCharleston.joker }.sorted {
                        (utility($0, in: rack), $0.id) < (utility($1, in: rack), $1.id)
                    }
                    let pass = Move.exchangeTiles(candidates.prefix(3).map(\.id).sorted())
                    if moves.contains(pass) { return (seat, pass) }
                }
            }
            if hongKongModern?.flowerOffer != nil && moves.contains(.win) { return (seat, .win) }
            if choosesHongKongTing && moves.contains(.revealOpeningBonuses) { return (seat, .revealOpeningBonuses) }
            if choosesExchange {
                let tiles = rack(for: seat)
                if isBritish {
                    if moves.contains(.win) { return (seat, .win) }
                    if moves.contains(.pass) { return (seat, .pass) }
                    if let ready = moves.first(where: { if case .declareReady = $0 { true } else { false } }) {
                        return (seat, ready)
                    }
                    let unwanted = tiles.sorted { (utility($0, in: tiles), $0.id) < (utility($1, in: tiles), $1.id) }
                    let exchange = Move.exchangeTiles(unwanted.prefix(3).map(\.id).sorted())
                    if moves.contains(exchange) { return (seat, exchange) }
                }
                let groups = Dictionary(grouping: tiles, by: \.kind.suit).values.filter { $0.count >= 3 }
                let choices = groups.map { group in
                    group.sorted { (utility($0, in: tiles), $0.id) < (utility($1, in: tiles), $1.id) }
                }.min {
                    ($0.count, $0[0].kind.suit.rawValue) < ($1.count, $1[0].kind.suit.rawValue)
                }
                if let choices { return (seat, .exchangeTiles(choices.prefix(3).map(\.id).sorted())) }
            }
            if choosesMissingSuit {
                let tileCounts = Dictionary(grouping: rack(for: seat), by: \.kind.suit).mapValues(\.count)
                let options = Suit.allCases.filter(\.isNumbered)
                if let suit = options.min(by: {
                    (tileCounts[$0, default: 0], $0.rawValue) < (tileCounts[$1, default: 0], $1.rawValue)
                }) { return (seat, .chooseMissingSuit(suit)) }
            }
            if moves.contains(.win) { return (seat, .win) }
            if isHongKongModern, let ready = moves.first(where: {
                if case .declareReady = $0 { return true }
                return false
            }) { return (seat, ready) }
            if isVietnamese, let replacement = moves.first(where: { move in
                guard case .replaceFlower(let id) = move else { return false }
                return rack(for: seat).contains { $0.id == id && VietnameseScoring.flower($0.kind) }
            }) {
                return (seat, replacement)
            }
            if isVietnamese, let redemption = moves.first(where: { if case .redeemJoker = $0 { true } else { false } }) {
                return (seat, redemption)
            }
            if isMCR, let replacement = moves.first(where: { if case .replaceFlower = $0 { true } else { false } }) {
                return (seat, replacement)
            }
            if isWuhan, let kong = moves.first(where: { move in
                guard case .replaceFlower(let id) = move else { return false }
                return rack(for: seat).contains { $0.id == id && $0.kind == WuhanScoring.red }
            }) {
                return (seat, kong)
            }
            if isXiamen, let float = moves.first(where: { if case .declareYoujin = $0 { true } else { false } }) {
                return (seat, float)
            }
            if isMalaysian, let raised = moves.first(where: { if case .raiseFei = $0 { true } else { false } }) {
                return (seat, raised)
            }
            if isMalaysian, rack(for: seat).count(where: { $0.kind == MalaysianKLScoring.fei }) >= 2,
               let offered = moves.first(where: { if case .offerFei = $0 { true } else { false } }) {
                return (seat, offered)
            }
            if isSanma, let takeNorth = moves.first(where: {
                if case .extractNorth = $0 { true } else { false }
            }) { return (seat, takeNorth) }
            if isChangsha, let kong = moves.first(where: {
                if case .sealKong = $0 { true } else { false }
            }) { return (seat, kong) }
            if let kong = moves.first(where: { if case .meld(let kind, _) = $0 { kind.isKong } else { false } }) {
                return (seat, kong)
            }
            if isShanghai || isHarbin || isRiichi || isAustralian,
               let ready = moves.first(where: { if case .declareReady = $0 { true } else { false } }) {
                return (seat, ready)
            }
            if isHarbin, let chow = moves.first(where: {
                if case .meld(.readyChow, _) = $0 { true } else { false }
            }) { return (seat, chow) }
            if moves.contains(.pass) {
                // Keep a concealed hand unless a pung advances either a value honor or an all-pungs hand.
                let patterns = melds[seat.id]
                if isWuhan, WuhanScoring.opened(patterns).isEmpty,
                   let call = moves.first(where: { move in
                       let kind = ordinaryMeld(in: move)?.kind
                       return kind == .pung || kind == .chow
                   }) {
                    return (seat, call)
                }
                let eligiblePung = moves.first { move in
                    guard ordinaryMeld(in: move)?.kind == .pung, let tile = offer?.tile else { return false }
                    return isSichuan || tile.kind.suit == .dragon
                        || tile.kind == TileKind(.wind, seatWind(seat).id + 1)
                        || tile.kind == TileKind(.wind, prevailingWind.id + 1)
                        || (!patterns.isEmpty && patterns.allSatisfy { $0.kind != .chow })
                }
                return (seat, eligiblePung ?? .pass)
            }
            let allowed = Set(moves.compactMap { move in if case .discard(let id) = move { id } else { nil } })
            let tiles = rack(for: seat)
            let legal = tiles.filter { allowed.contains($0.id) }
            if let tile = legal.min(by: { (utility($0, in: tiles), $0.id) < (utility($1, in: tiles), $1.id) }) {
                return (seat, .discard(tile.id))
            }
        }
        return nil
    }

    private func listedHandComputerMove(_ moves: [Move], for seat: Seat) -> Move? {
        guard !moves.isEmpty, let handList else { return nil }
        if moves.contains(.win) { return .win }
        if let redemption = moves.first(where: { if case .redeemJoker = $0 { true } else { false } }) {
            return redemption
        }
        let tiles = rack(for: seat)
        let open = isAmerican ? americanOpenGroups(for: seat) : wrightPattersonOpenGroups(for: seat)
        let joker = isAmerican ? AmericanCharleston.joker : nil
        guard let target = ListedMahjongMatcher.nearestHand(tiles, open: open, list: handList, joker: joker) else { return nil }
        func preference(_ tile: Tile) -> (Int, Int, Int) {
            (target.progress.kept.contains(tile.id) ? 1 : 0, utility(tile, in: tiles), tile.id)
        }

        if let state = americanCharleston {
            let candidates = tiles.filter { $0.kind != joker }
                .sorted { preference($0) < preference($1) }
            let spare = candidates.count { !target.progress.kept.contains($0.id) }
            if state.stage == .secondRoundDecision {
                return spare >= 3 ? .americanContinueCharleston : .pass
            }
            let count = state.stage.minimum == 0 ? min(3, spare) : 3
            let pass = Move.exchangeTiles(candidates.prefix(count).map(\.id).sorted())
            return moves.contains(pass) ? pass : nil
        }

        if let offered = offer?.tile, moves.contains(.pass) {
            var best = Move.pass
            var fewestMissing = target.progress.missing
            for move in moves {
                guard let meld = ordinaryMeld(in: move) else { continue }
                let ids = Set(meld.ids)
                let faces: [Tile.ID: TileKind]
                if case .substitutedMeld(_, _, let substitutions) = move {
                    faces = Dictionary(uniqueKeysWithValues: substitutions.map { ($0.id, $0.face) })
                } else {
                    faces = [:]
                }
                let exposure = ListedMahjongMatcher.OpenGroup(
                    tiles: tiles.filter { ids.contains($0.id) } + [offered], representations: faces,
                    takesReplacement: isWrightPatterson && meld.kind.isKong)
                guard let after = ListedMahjongMatcher.progress(toward: target.hand,
                    with: tiles.filter { !ids.contains($0.id) }, open: open + [exposure], joker: joker),
                    after.missing < fewestMissing else { continue }
                best = move
                fewestMissing = after.missing
            }
            return best
        }

        if isWrightPatterson, let kong = moves.first(where: { ordinaryMeld(in: $0)?.kind.isKong == true }) { return kong }
        let discard = tiles.filter { moves.contains(.discard($0.id)) }.min { preference($0) < preference($1) }
        return discard.map { .discard($0.id) }
    }

    private var forcedShanghaiDiscard: Move? {
        guard isShanghai, offer == nil, knocking?.ready.contains(current) == true, let drawn else { return nil }
        let discard = Move.discard(drawn.id)
        return legalMoves(for: current) == [discard] ? discard : nil
    }

    private var candidates: [Seat] {
        if result != nil { return [] }
        if americanCharleston != nil { return ruleset.seats }
        if let flower = hongKongModern?.flowerOffer { return [flower.winner] }
        if let responses = hongKongModern?.openingResponses { return ruleset.seats.filter { !responses.contains($0) } }
        if let seat = riichiTenpaiSeat { return [seat] }
        if let reveal = changsha?.reveal { return reveal.respondingSeats }
        if choosingOpeningBonuses { return Seat.allCases.filter { changsha?.openingResponses.contains($0) == false } }
        if let exchangeSelections { return Seat.allCases.filter { exchangeSelections[$0] == nil } }
        if choosesMissingSuit { return Seat.allCases.filter { missingSuits[$0] == nil } }
        if let claimant = openingFlowerClaimant { return [claimant] }
        return offer?.claims.map(\.seat) ?? [current]
    }

    private func utility(_ tile: Tile, in tiles: [Tile]) -> Int {
        if isWuhan, tile.kind == WuhanScoring.red { return -1 }
        if isVietnamese, VietnameseScoring.wildcardKinds.contains(tile.kind) { return 24 }
        if british?.goulash == true, tile.kind == BritishScoring.wild { return 24 }
        if isAmerican, tile.kind == AmericanCharleston.joker { return 30 }
        if wildcardKinds?.contains(tile.kind) == true { return 24 }
        return tiles.reduce(0) { value, other in
            guard other.id != tile.id, other.kind.suit == tile.kind.suit else { return value }
            let distance = abs(other.kind.rank - tile.kind.rank)
            if distance == 0 { return value + 6 }
            if tile.kind.suit.isNumbered, distance <= 2 { return value + (distance == 1 ? 3 : 1) }
            return value
        }
    }

    private func claimChoices(_ claim: Claim, offered: Tile) -> [Move] {
        guard isSanma, let pung = claim.moves.firstIndex(where: {
            if case .meld(.pung, _) = $0 { return true }
            return false
        }) else { return claim.moves }
        let matching = hands[claim.seat.id].filter { $0.kind == offered.kind }
        let ordinary = matching.filter { !SanmaScoring.redFives.contains($0.id) }
        guard matching.count == 3, ordinary.count == 2 else { return claim.moves }
        // Add the ordinary pair at projection and validation time. Persisted offer windows
        // that originally stored only the red-containing option gain the same choice.
        let withoutRed = Move.meld(.pung, ordinary.map(\.id))
        guard !claim.moves.contains(withoutRed) else { return claim.moves }
        var moves = claim.moves
        moves.insert(withoutRed, at: pung + 1)
        return moves
    }

    private mutating func openOffer(for tile: Tile, kong: Move? = nil) {
        feedback = [:]
        riichi?.firstMeldClaim = nil
        let claims = ruleset.seats.indices.dropFirst().compactMap { offset -> Claim? in
            let seat = advanced(from: current, by: offset)
            guard activeSeats.contains(seat) else { return nil }
            let moves = self.claims(for: seat, tile: tile, kong: kong)
            return moves.isEmpty ? nil : Claim(seat: seat, moves: moves + [.pass])
        }
        // Singapore forbids pong on an earlier matching discard since this player's last move.
        if isSingapore, kong == nil {
            for seat in ruleset.seats where seat != current {
                declinedPungs[seat.id].insert(tile.kind)
            }
        }
        offer = Offer(tile: tile, kong: kong, claims: claims)
        resolveOffer()
    }

    private func claims(for seat: Seat, tile: Tile, kong: Move?) -> [Move] {
        if isAmerican {
            guard tile.kind != AmericanCharleston.joker else { return [] }
            let win = scoredWin(seat, tile: tile, source: current) == nil ? [] : [Move.win]
            return win + americanExposures(offered: tile, rack: hands[seat.id], known: americanOpenGroups(for: seat))
        }
        if (!isNanchang && !isBritish && wildcardKinds?.contains(tile.kind) == true) || xiamen?.protectedSeat != nil || (isMCR && tile.kind.suit.isBonus)
            || (isWuhan && tile.kind == WuhanScoring.red) || (isNingbo && tile.kind.suit.isBonus) { return [] }
        var moves: [Move] = []
        let repeatsSingaporeDiscard = isSingapore && timeline.last { $0.seat == seat }?.tile.kind == tile.kind
        if let win = scoredWin(seat, tile: tile, source: current, kong: kong) {
            let canClaimWin: Bool
            if isBloodFlow || isZungJung || isShanghai || isDutchNTS || isHangzhou || isHarbin || isChangsha || isRiichi || isManila || isAustralian || isMalaysian || isXiamen || isGuangdong {
                canClaimWin = true
            } else if isSichuan {
                let waivedPayout = declinedWins[seat.id].values.max() ?? 0
                canClaimWin = sichuanSettlement(for: seat, win: win).deltas[seat.id] > waivedPayout
            } else if isVietnamese {
                canClaimWin = declinedWins[seat.id][tile.kind] == nil
            } else if isNingbo {
                canClaimWin = declinedWins[seat.id].isEmpty
            } else if isWuhan || isMCR || isBritish || isHongKongModern || isWrightPatterson {
                canClaimWin = true
            } else if isNanchang {
                canClaimWin = win.total > (declinedWins[seat.id].values.max() ?? 0)
            } else if isTaiwanese {
                canClaimWin = declinedWins[seat.id].isEmpty
            } else if isSingapore {
                canClaimWin = declinedWins[seat.id][tile.kind] == nil
                    && !repeatsSingaporeDiscard
            } else {
                canClaimWin = declinedWins[seat.id][tile.kind] == nil
            }
            if canClaimWin { moves.append(.win) }
        }
        guard kong == nil, remaining > 0, melds[seat.id].count < setCount, readyDeclarations[seat] == nil,
              harbin?.readyDiscards[seat] == nil,
              british?.standingDuringExchange.contains(seat) != true, hongKongModern?.ting[seat] == nil,
              changsha?.readyKongs.contains(seat) != true,
              riichi?.declarations[seat] == nil,
              !dealsFourKongDraw,
              !isBloodFlowLocked(seat), knocking?.ready.contains(seat) != true,
              tile.kind.suit != missingSuits[seat] else { return moves }
        let natural = xiamenFace(tile.kind)
        if british?.goulash == true {
            moves += britishWildcardClaims(for: seat, tile: tile)
            return moves
        }
        if isVietnamese {
            moves += vietnameseClaims(for: seat, tile: tile, canChow: seat == advanced(from: current, by: 1))
            return moves
        }
        let matches = hands[seat.id].filter { xiamenFace($0.kind) == natural
            && $0.kind != xiamen?.indicator.kind
        }
        if matches.count >= 3, canDrawKongReplacement,
           allowsAustralianMeld(.openKong, tiles: Array(matches.prefix(3)) + [tile], by: seat, source: current) {
            let ids = matches.prefix(3).map(\.id)
            moves.append(.meld(.openKong, ids))
            if isChangsha, canSealKong(.openKong, ids: ids, currentRack: hands[seat.id], by: seat, offered: tile) {
                moves.append(.sealKong(.openKong, ids))
            }
        }
        let repeatWouldCreateLiability = ruleset == .hongKongClassical
            && hongKongPassedCalls?[seat]?.contains(tile.kind) == true
            && makesHongKongLiability(for: seat, claiming: tile.kind)
        if matches.count >= 2, !declinedPungs[seat.id].contains(tile.kind),
           !repeatsSingaporeDiscard, !repeatWouldCreateLiability,
           tianjin?.blockedWinners.contains(seat) != true,
           allowsAustralianMeld(.pung, tiles: Array(matches.prefix(2)) + [tile], by: seat, source: current) {
            let ids = Array(matches.prefix(2)).map(\.id)
            if hands[seat.id].contains(where: {
                !ids.contains($0.id)
                    && (isBritish || isHongKongModern || isWrightPatterson || isTaiwanese || isZungJung || isSingapore || isDutchNTS || isHangzhou || isTianjin || isHarbin || isManila || isAustralian || isMalaysian || isXiamen || isGuangdong || isNanchang || isMCR || (isNingbo && melds[seat.id].count == 3) || $0.kind != tile.kind)
            }) {
                moves.append(.meld(.pung, ids))
            }
        }
        let canChow = seat == advanced(from: current, by: 1)
        let allowsChow = !isBritish || !melds[seat.id].contains { $0.kind.isChow }
        if !isSichuan, !isTianjin, !isSanma, !isGuangdong, allowsChow,
           canChow || isHarbin, natural.suit.isNumbered, !repeatsSingaporeDiscard, !repeatWouldCreateLiability {
            for start in max(1, natural.rank - 2)...min(7, natural.rank) {
                let ranks = (start..<(start + 3)).filter { $0 != natural.rank }
                let kinds = ranks.map { TileKind(natural.suit, $0) }
                if isManila, kinds.contains(where: { $0 == manilaIndicator?.kind }) { continue }
                let taken = kinds.compactMap { kind in hands[seat.id].first {
                    xiamenFace($0.kind) == kind && $0.kind != xiamen?.indicator.kind
                        && $0.kind != wuhan?.laizi && ningbo?.wildcards.contains($0.kind) != true
                } }
                guard taken.count == 2 else { continue }
                let ids = taken.map(\.id)
                let forbidden: Set<TileKind> = if isShanghai { [tile.kind] }
                    else if isXiamen { [] }
                    else { chowDiscardRestriction(taken, suit: tile.kind.suit) }
                if canChow, allowsAustralianMeld(.chow, tiles: taken + [tile], by: seat, source: current),
                   hands[seat.id].contains(where: {
                    !ids.contains($0.id)
                        && (isBritish || isHongKongModern || isWrightPatterson || isTaiwanese || isZungJung || isSingapore || isDutchNTS || isHangzhou || isHarbin || isManila || isAustralian || isMalaysian || isNanchang || isWuhan || isMCR || (isNingbo && melds[seat.id].count == 3) || !forbidden.contains($0.kind))
                }) {
                    moves.append(.meld(.chow, ids))
                }
                if isHarbin {
                    let groups = melds[seat.id] + [Meld(kind: .chow, tiles: taken + [tile], from: current)]
                    let remaining = hands[seat.id].filter { !ids.contains($0.id) }
                    if !harbinReadyingDiscards(in: remaining, melds: groups).isEmpty {
                        moves.append(.meld(.readyChow, ids))
                    }
                }
            }
        }
        if isNanchang, canChow, tile.kind.suit.isHonor {
            for chow in NanchangScoring.honorChows where chow.contains(tile.kind) {
                let taken = chow.filter { $0 != tile.kind }.compactMap { kind in
                    hands[seat.id].first { $0.kind == kind }
                }
                if taken.count == 2 { moves.append(.meld(.chow, taken.map(\.id))) }
            }
        }
        if isMalaysian {
            moves += feiClaims(for: seat, against: tile, canChow: canChow, matching: matches)
        }
        if isWrightPatterson {
            moves.removeAll { !validWrightPattersonExposure($0, by: seat, called: tile) }
        }
        return moves
    }

    private func vietnameseClaims(for seat: Seat, tile: Tile, canChow: Bool) -> [Move] {
        guard !VietnameseScoring.flower(tile.kind) else { return [] }
        let hand = hands[seat.id]
        var moves: [Move] = []
        let matches = hand.filter { $0.kind == tile.kind }
        if matches.count == 3, canDrawKongReplacement {
            moves.append(.meld(.openKong, matches.map(\.id)))
        }
        let wild = VietnameseScoring.wildcardKinds
        let hasWild = wild.contains(tile.kind) || hand.contains { wild.contains($0.kind) }
        var seen: Set<Move> = Set(moves)
        for template in SubstitutedHand.groups {
            let kind: MeldKind = template.kind == .sequence ? .chow : .pung
            if kind.isChow && !canChow { continue }
            if kind == .pung && declinedPungs[seat.id].contains(tile.kind) { continue }
            for first in template.faces.indices where (tile.kind == template.faces[first]
                || (hasWild && VietnameseScoring.canRepresent(tile.kind, template.faces[first]))) {
                if template.faces.firstIndex(of: template.faces[first]) != first { continue }
                let needs = template.faces.indices.filter { $0 != first }.map { template.faces[$0] }
                for left in vietnameseTiles(in: hand, representing: needs[0]) {
                    for right in vietnameseTiles(in: hand.filter { $0.id != left.id }, representing: needs[1]) {
                        let ids = [left.id, right.id].sorted()
                        let substitutions = zip([tile, left, right], [template.faces[first]] + needs).compactMap { tile, face in
                            tile.kind == face ? nil : TileSubstitution(id: tile.id, face: face)
                        }.sorted { $0.id < $1.id }
                        let move = substitutions.isEmpty ? Move.meld(kind, ids) : .substitutedMeld(kind, ids, substitutions)
                        if seen.insert(move).inserted { moves.append(move) }
                    }
                }
            }
        }
        return moves
    }

    private func vietnameseTiles(in tiles: [Tile], representing face: TileKind) -> [Tile] {
        var seen: Set<TileKind> = []
        return tiles.filter { tile in
            (tile.kind == face || VietnameseScoring.canRepresent(tile.kind, face)) && seen.insert(tile.kind).inserted
        }
    }

    private func vietnameseRedemptions(in tiles: [Tile], by seat: Seat) -> [Move] {
        guard let drawn else { return [] }
        return melds[seat.id].filter { $0.kind == .pung && $0.from != nil }.flatMap { meld in
            meld.tiles.flatMap { joker -> [Move] in
                guard let represented = meld.wildcardRepresentations?[joker.id] else { return [] }
                let freelyReplaceable = joker.kind == VietnameseScoring.anything || joker.kind == VietnameseScoring.number
                return tiles.filter { $0.kind == represented && (freelyReplaceable || drawn.id == $0.id) }
                    .map { .redeemJoker(joker.id, using: $0.id) }
            }
        }
    }

    private func feiClaims(for seat: Seat, against tile: Tile, canChow: Bool, matching: [Tile]) -> [Move] {
        let fei = hands[seat.id].filter { $0.kind == MalaysianKLScoring.fei }
        guard let first = fei.first else { return [] }
        var moves: [Move] = []
        let alreadyExposed = melds[seat.id].contains { meld in
            meld.kind == .pung && meld.tiles.first.map { MalaysianKLScoring.representedFace(of: $0, in: meld) } == tile.kind
        }
        if !alreadyExposed {
            if let natural = matching.first { moves.append(.feiMeld(.pung, [natural.id, first.id].sorted(), tile.kind)) }
            if fei.count >= 2 { moves.append(.feiMeld(.pung, fei.prefix(2).map(\.id).sorted(), tile.kind)) }
        }
        if canChow, tile.kind.suit == .circles {
            for start in max(1, tile.kind.rank - 2)...min(7, tile.kind.rank) {
                let ranks = (start..<(start + 3)).filter { $0 != tile.kind.rank }
                for (index, rank) in ranks.enumerated() {
                    if let natural = hands[seat.id].first(where: { $0.kind == TileKind(.circles, rank) }) {
                        moves.append(.feiMeld(.chow, [natural.id, first.id].sorted(), .init(.circles, ranks[1 - index])))
                    }
                }
            }
        }
        return moves
    }

    private mutating func resolveOffer() {
        guard let offer else { return }
        if hasMultipleDiscardWins, offer.claims.contains(where: { $0.moves.contains(.win) && $0.choice == nil }) { return }
        // The order of the seats breaks ties; only an unresolved claim that can take priority keeps the window open.
        let leading = offer.claims.enumerated().compactMap { index, claim -> (Int, Int, Claim)? in
            if claim.choice == .pass { return nil }
            let choices = claim.choice.map { [$0] } ?? claim.moves
            let rank = isDutchNTS && choices.contains(.win)
                ? scoredWin(claim.seat, tile: offer.tile, source: current, kong: offer.kong)?.discardWinPriority ?? 3
                : riichi?.firstMeldClaim == claim.seat ? 3 : choices.map(priority).max() ?? 0
            return (rank, -index, claim)
        }.max { ($0.0, $0.1) < ($1.0, $1.1) }?.2
        if let leading, leading.choice == nil { return }

        let source = current
        if isRiichi { resolveRiichiDiscard(offer, chosen: leading?.choice, source: source) }
        for claim in offer.claims {
            if claim.moves.contains(.win), claim.choice != .win, knocking?.ready.contains(claim.seat) == true {
                knocking?.missedWin.insert(claim.seat)
            }
            if !isBloodFlow, !isZungJung, !isShanghai, !isDutchNTS, !isHangzhou, !isHarbin, !isChangsha, !isRiichi, !isWuhan, !isMCR,
               claim.moves.contains(.win), claim.choice != .win,
               let pass = scoredWin(claim.seat, tile: offer.tile, source: source, kong: offer.kong) {
                if isTaiwanese {
                    markMissedTaiwaneseWait(for: claim.seat, offeredTile: offer.tile.kind, value: pass.total)
                } else {
                    let value = isSichuan ? sichuanSettlement(for: claim.seat, win: pass).deltas[claim.seat.id] : pass.total
                    declinedWins[claim.seat.id][offer.tile.kind] = value
                }
            }
            if isHongKongModern, claim.choice != .win, claim.moves.contains(.win), claim.choice != nil {
                restrictHongKongWin(for: claim.seat)
            }
            if claim.choice == .pass {
                if (isSichuan && !isBloodFlow || isNingbo || isVietnamese || isHongKongModern), claim.moves.contains(where: {
                    ordinaryMeld(in: $0)?.kind == .pung
                }) {
                    declinedPungs[claim.seat.id].insert(offer.tile.kind)
                }
                if ruleset == .hongKongClassical,
                   claim.moves.contains(where: {
                       switch $0 {
                       case .meld(.pung, _), .meld(.chow, _): true
                       default: false
                       }
                   }) {
                    markHongKongCallPassed(offer.tile.kind, for: claim.seat)
                }
            }
        }
        self.offer = nil
        if hasMultipleDiscardWins, offer.claims.contains(where: { $0.choice == .win }) {
            if offer.kong != nil {
                if !isBloodFlow, let start = kongAdjustmentStart, kongChain > 0 {
                    for adjustment in adjustments[start...] {
                        changes[adjustment.receiver.id] -= adjustment.amount
                        changes[adjustment.payer.id] += adjustment.amount
                    }
                    adjustments.removeSubrange(start...)
                }
                gatherDraw()
                _ = take([offer.tile.id], from: source)
            }
            let winningClaims = offer.claims.filter { $0.choice == .win }
            for claim in winningClaims {
                finishWin(claim.seat, tile: offer.tile, source: source, kong: offer.kong,
                          discardWinners: winningClaims.count)
            }
            if isShanghai || isChangsha || isSanma || isHongKongModern { finishHand() }
            else if result == nil { advance(from: source) }
            return
        }
        if let leading, let move = leading.choice {
            for other in offer.claims where other.seat != leading.seat {
                if let choice = other.choice, choice != .pass {
                    feedback[other.seat] = .overridden(choice, by: move)
                }
            }
            if move == .win {
                if offer.kong != nil {
                    gatherDraw()
                    _ = take([offer.tile.id], from: source)
                }
                finishWin(leading.seat, tile: offer.tile, source: source, kong: offer.kong)
                return
            }
            if let claim = ordinaryMeld(in: move) {
                let (kind, ids, seals) = claim
                if isSingapore {
                    declinedWins[leading.seat.id] = [:]
                    declinedPungs[leading.seat.id] = []
                    if kind != .chow && singaporeMakesPayAll(winner: leading.seat, tile: offer.tile.kind) {
                        singaporePayAll?[leading.seat] = source
                    }
                }
                discards[source.id].removeAll { $0.id == offer.tile.id }
                if isHongKongModern {
                    if hongKongModern?.horizontalDiscards[source] == offer.tile.id {
                        hongKongModern?.horizontalDiscards.removeValue(forKey: source)
                    }
                    interruptHongKongOpeningOrTing()
                }
                let taken = take(ids, from: leading.seat)
                var meld = Meld(kind: kind == .readyChow ? .chow : kind,
                                tiles: (taken + [offer.tile]).sorted { $0.kind < $1.kind }, from: source)
                if case .feiMeld(_, _, let face) = move {
                    let representations = Dictionary(uniqueKeysWithValues: taken
                        .filter { $0.kind == MalaysianKLScoring.fei }.map { ($0.id, face) })
                    meld.wildcardRepresentations = representations
                    meld.tiles.sort {
                        (representations[$0.id] ?? $0.kind, $0.id) < (representations[$1.id] ?? $1.kind, $1.id)
                    }
                    meld.wildcardMeldID = meld.tiles[0].id
                }
                if case .substitutedMeld(_, _, let substitutions) = move {
                    let faces = Dictionary(uniqueKeysWithValues: substitutions.map { ($0.id, $0.face) })
                    meld.wildcardRepresentations = faces
                    meld.tiles.sort { (faces[$0.id] ?? $0.kind, $0.id) < (faces[$1.id] ?? $1.kind, $1.id) }
                    meld.wildcardMeldID = meld.tiles[0].id
                    vietnamese?.exposedJokers.insert(leading.seat)
                }
                if isAmerican { meld.wildcardMeldID = offer.tile.id }
                if isXiamen { setXiamenFaces(&meld) }
                melds[leading.seat.id].append(meld)
                xiamen?.heavenlyReady.remove(leading.seat)
                xiamen?.youjin.removeValue(forKey: leading.seat)
                current = leading.seat
                if isNanchang {
                    declinedWins[current.id] = [:]
                    if kind.isKong { payNanchangJingKong(offer.tile.kind) }
                }
                keepAustralianFishingIfReady(current)
                british?.originalCall.remove(current)
                british?.fishing.removeValue(forKey: current)
                if isRiichi { riichiClaimedMeld(kind, tile: offer.tile, by: current, source: source) }
                if kind == .readyChow { harbin?.mustDeclareReady = leading.seat }
                updateHarbinLuckyTile()
                kongChain = 0
                if kind.isKong && !isAmerican {
                    replacementKongSource = source
                    if isSichuan {
                        kongAdjustmentStart = adjustments.count
                        recordTransfer(2, to: current, from: source, reason: .kong)
                    } else if isSingapore {
                        payEachOpponent(2, to: current, reason: .kong)
                    } else if isTianjin {
                        payTianjinKong(1)
                    } else if isMalaysian || isGuangdong {
                        recordTransfer(isGuangdong ? 3 : 4, to: current, from: source, reason: .kong)
                    }
                    if seals { revealChangshaKong() }
                    else { draw(replacement: true, sanmaReplacement: isSanma ? .openQuad : nil) }
                } else if ruleset == .hongKongClassical || isRiichi {
                    blockedDiscards = kind == .pung ? [offer.tile.kind] : chowDiscardRestriction(taken, suit: offer.tile.kind.suit)
                } else if isNingbo && melds[current.id].count < 4 {
                    blockedDiscards = kind == .pung ? [offer.tile.kind] : chowDiscardRestriction(taken, suit: offer.tile.kind.suit)
                } else if isShanghai && kind == .chow {
                    blockedDiscards = [offer.tile.kind]
                }
                return
            }
        }
        if let kong = offer.kong.flatMap(ordinaryMeld) {
            let substitutions: [TileSubstitution]
            if case .substitutedMeld(_, _, let faces)? = offer.kong { substitutions = faces }
            else { substitutions = [] }
            completeKong(kong.kind, ids: kong.ids, seals: kong.seals, substitutions: substitutions)
        } else if case .extractNorth(let id)? = offer.kong {
            completeNorthExtraction(id)
        } else if dealsFourKongDraw, offer.kong == nil {
            finishSanmaAbort(reason: .sanmaFourQuads)
        } else {
            advance(from: source)
        }
    }

    private mutating func advance(from source: Seat) {
        let active = activeSeats
        let nextSeats = (1...ruleset.seats.count).map { advanced(from: source, by: $0) }
        guard let next = nextSeats.first(where: { active.contains($0) }) else { return }
        current = next
        kongChain = 0
        kongAdjustmentStart = nil
        replacementKongSource = nil
        draw()
    }

    private func priority(_ move: Move) -> Int {
        if isHongKongModern {
            if move == .win { return 4 }
            if let meld = ordinaryMeld(in: move) { return meld.kind.isChow ? 1 : 3 }
        }
        if british?.goulash == true {
            if move == .win { return 4 }
            if ordinaryMeld(in: move) != nil { return 3 }
        }
        if isVietnamese {
            if move == .win { return 1_000 }
            if let meld = ordinaryMeld(in: move) {
                if meld.kind.isKong { return 500 }
                if meld.kind.isChow { return 1 }
                if case .substitutedMeld(_, _, let substitutions) = move {
                    let tiles = rack(for: current) + hands.flatMap { $0 } + [offer?.tile].compactMap { $0 }
                    let strengths = substitutions.compactMap { sub in
                        tiles.first { $0.id == sub.id }.map { VietnameseScoring.strength($0.kind) }
                    }
                    return 400 - substitutions.count * 100 - strengths.reduce(0, +)
                }
                return 400
            }
        }
        if isMalaysian {
            switch move {
            case .win: return 4
            case .feiMeld(let kind, _, _): return kind.priority
            case .meld(let kind, _): return kind.isChow ? 1 : 3
            default: return 0
            }
        }
        if move == .win { return isHarbin || isRiichi ? 4 : 3 }
        if let meld = ordinaryMeld(in: move) { return meld.kind.priority }
        return 0
    }

    private mutating func markHongKongCallPassed(_ kind: TileKind, for seat: Seat) {
        if hongKongPassedCalls == nil { hongKongPassedCalls = [:] }
        hongKongPassedCalls?[seat, default: []].insert(kind)
    }

    private func makesHongKongLiability(for seat: Seat, claiming tile: TileKind) -> Bool {
        let groups = melds[seat.id]
        return groups.count == 3 || (tile.suit == .dragon && groups.count { $0.tiles[0].kind.suit == .dragon } == 2)
    }

    private func chowDiscardRestriction(_ taken: [Tile], suit: Suit) -> Set<TileKind> {
        Set((1...9).compactMap { rank in
            let ranks = Set(taken.map(\.kind.rank) + [rank])
            guard ranks.count == 3, let top = ranks.max(), let bottom = ranks.min(), top - bottom == 2 else {
                return nil
            }
            return TileKind(suit, rank)
        })
    }

    private mutating func completeKong(_ kind: MeldKind, ids: [Tile.ID], seals: Bool = false,
                                       substitutions: [TileSubstitution] = []) {
        showPendingSanmaKanDora()
        let addedOnDraw = drawn.map { ids.contains($0.id) } == true
        gatherDraw()
        let tiles = take(ids, from: current)
        if isTaiwanese, let tile = tiles.first, declinedWins[current.id][tile.kind] == nil {
            declinedWins[current.id] = [:]
        }
        let newFaces = Dictionary(uniqueKeysWithValues: substitutions.map { ($0.id, $0.face) })
        if kind == .addedKong, let tile = tiles.first,
           let index = melds[current.id].firstIndex(where: { meld in
               guard meld.kind == .pung, let first = meld.tiles.first else { return false }
               if isBritish {
                   return meld.representedFirstFace == (newFaces[tile.id] ?? tile.kind)
               }
               return xiamenFace(first.kind) == xiamenFace(tile.kind)
           }) {
            melds[current.id][index].kind = .addedKong
            melds[current.id][index].tiles.append(tile)
            if !newFaces.isEmpty {
                var faces = melds[current.id][index].wildcardRepresentations ?? [:]
                faces.merge(newFaces) { _, new in new }
                melds[current.id][index].wildcardRepresentations = faces
            }
        } else {
            var meld = Meld(kind: kind, tiles: tiles, from: nil)
            if !newFaces.isEmpty { meld.wildcardRepresentations = newFaces }
            melds[current.id].append(meld)
        }
        if isHongKongModern {
            interruptHongKongOpeningOrTing()
            if kind == .concealedKong { payEachOpponent(5, to: current, reason: .kong) }
        }
        if isBritish {
            british?.fishing.removeValue(forKey: current)
            british?.originalCall.remove(current)
        }
        if isXiamen {
            xiamen?.heavenlyReady.remove(current)
            let kind = tiles.first.map { xiamenFace($0.kind) }
            if let index = melds[current.id].firstIndex(where: {
                $0.kind.isKong && $0.tiles.first.map { xiamenFace($0.kind) } == kind
            }) {
                var meld = melds[current.id][index]
                setXiamenFaces(&meld)
                melds[current.id][index] = meld
            }
        }
        replacementKongSource = nil
        riichi?.cancelIppatsu()
        updateHarbinLuckyTile()
        keepAustralianFishingIfReady(current)
        if isSichuan {
            kongAdjustmentStart = adjustments.count
            if isBloodFlow || kind != .addedKong || addedOnDraw {
                for seat in activeSeats.sorted(by: { $0.id < $1.id }) where seat != current {
                    recordTransfer(kind == .addedKong ? 1 : 2, to: current, from: seat, reason: .kong)
                }
            }
        } else if isSingapore, kind == .addedKong {
            payEachOpponent(2, to: current, reason: .kong)
        } else if isTianjin {
            payTianjinKong(kind == .concealedKong ? 2 : 1)
        } else if isManila {
            payEachOpponent(kind == .concealedKong ? 50 : 25, to: current, reason: .kong)
        } else if isMalaysian {
            payEachOpponent(kind == .concealedKong ? 4 : 2, to: current, reason: .kong)
        } else if isGuangdong {
            payEachOpponent(kind == .concealedKong ? 2 : 1, to: current, reason: .kong)
        }
        if let tile = tiles.first, isNanchang { payNanchangJingKong(tile.kind) }
        if seals { revealChangshaKong() }
        else { draw(replacement: true, sanmaReplacement: isSanma ? (kind == .concealedKong ? .closedQuad : .openQuad) : nil) }
    }

    private mutating func payNanchangJingKong(_ kind: TileKind) {
        if nanchang?.upperKinds.contains(kind) == true {
            payEachOpponent(14, to: current, reason: .nanchangJingKong)
        }
    }

    private mutating func recordNanchangJing(racks: [[TileKind]], kinds: [TileKind], reason: RegionalScoreTransfer.Reason) {
        for transfer in NanchangScoring.jingTransfers(racks: racks, melds: melds, kinds: kinds, reason: reason) {
            recordTransfer(transfer.amount, to: transfer.receiver, from: transfer.payer, reason: transfer.reason)
        }
    }

    private mutating func payTianjinKong(_ amount: Int) {
        for seat in Seat.allCases where seat != current {
            recordTransfer(amount, to: current, from: seat, reason: .kong)
        }
    }

    private mutating func updateHarbinLuckyTile() {
        while let luckyTile = harbin?.luckyTile {
            let matchingDiscards = timeline.filter { $0.tile.kind == luckyTile.kind }.map(\.tile.id)
            let matchingMelds = melds.flatMap { $0 }.filter { $0.kind != .concealedKong }
                .flatMap(\.tiles).filter { $0.kind == luckyTile.kind }.map(\.id)
            guard Set(matchingDiscards + matchingMelds).count >= 3 else { return }
            discards[dealer.id].append(luckyTile)
            harbin?.luckyTile = wall.isEmpty ? nil : wall.removeFirst()
        }
    }

    private func ordinaryMeld(in move: Move) -> (kind: MeldKind, ids: [Tile.ID], seals: Bool)? {
        switch move {
        case .meld(let kind, let ids): (kind, ids, false)
        case .sealKong(let kind, let ids): (kind, ids, true)
        case .feiMeld(let kind, let ids, _), .substitutedMeld(let kind, let ids, _): (kind, ids, false)
        default: nil
        }
    }

    private func mayDeclareRiichi(_ seat: Seat) -> Bool {
        guard drawn != nil, melds[seat.id].allSatisfy({ $0.kind == .concealedKong }) else { return false }
        return !isSanma || (remaining >= ruleset.seats.count && score[seat.id] + changes[seat.id] >= 1_000
                            && !dealsFourKongDraw)
    }

    private func riichiWaits(in hand: [TileKind], melds: [Meld]) -> Set<TileKind> {
        RiichiScoring.waits(in: hand, melds: melds, isSanma: isSanma)
    }

    private func allowsRiichiQuad(_ seat: Seat, tiles: [Tile], drawn: Tile) -> Bool {
        guard tiles.contains(drawn) else { return false }
        if isSanma {
            return preservesReadyWait(seat, by: .concealedKong, tiles: tiles, drawn: drawn, using: riichiWaits)
        }
        let ids = Set(tiles.map(\.id))
        let after = hands[seat.id].filter { !ids.contains($0.id) }.map(\.kind)
        let afterMelds = melds[seat.id] + [Meld(kind: .concealedKong, tiles: tiles, from: nil)]
        return RiichiScoring.allowsClosedQuad(drawn.kind, before: hands[seat.id].map(\.kind), after: after,
                                             melds: melds[seat.id], afterMelds: afterMelds)
    }

    private func isRiichiFuriten(_ seat: Seat, waits: Set<TileKind>? = nil) -> Bool {
        if riichi?.temporaryFuriten.contains(seat) == true || riichi?.persistentFuriten.contains(seat) == true { return true }
        let waits = waits ?? riichiWaits(in: hands[seat.id].map(\.kind), melds: melds[seat.id])
        return timeline.contains { $0.seat == seat && waits.contains($0.tile.kind) }
    }

    private mutating func resolveRiichiDiscard(_ offer: Offer, chosen: Move?, source: Seat) {
        if ordinaryMeldIsConcealed(offer.kong) == false {
            for seat in ruleset.seats where seat != source && offer.claims.first(where: { $0.seat == seat })?.choice != .win {
                if RiichiScoring.completes(hands[seat.id].map(\.kind), with: offer.tile.kind, melds: melds[seat.id]) {
                    riichi?.setMissedWin(for: seat)
                }
            }
        }
        if let pending = riichi?.pendingDeclaration {
            if chosen != .win {
                riichi?.declarations[pending.seat] = pending
                changes[pending.seat.id] -= 1_000
                riichi?.deposits += 1_000
            }
            riichi?.pendingDeclaration = nil
        }
        riichi?.firstMeldClaim = nil
    }

    private func ordinaryMeldIsConcealed(_ move: Move?) -> Bool {
        guard let move else { return false }
        return ordinaryMeld(in: move)?.kind == .concealedKong
    }

    private mutating func riichiClaimedMeld(_ kind: MeldKind, tile: Tile, by seat: Seat, source: Seat) {
        if riichi?.declarations[source]?.sidewaysDiscard == tile.id { riichi?.declarations[source]?.sidewaysDiscard = nil }
        riichi?.cancelIppatsu()
        if !isSanma { riichi?.temporaryFuriten.remove(seat) }
        let exposed = melds[seat.id]
        if !isSanma, kind == .openKong, exposed.count(where: { $0.kind.isKong }) == 4 {
            riichi?.responsibilities[seat, default: [:]][.fourKongs] = source
        }
        if kind == .pung || kind == .openKong {
            if tile.kind.suit == .dragon, exposed.count(where: { $0.tiles.first?.kind.suit == .dragon }) == 3 {
                riichi?.responsibilities[seat, default: [:]][.bigDragons] = source
            } else if tile.kind.suit == .wind, exposed.count(where: { $0.tiles.first?.kind.suit == .wind }) == 4 {
                riichi?.responsibilities[seat, default: [:]][.bigWinds] = source
            }
        }
    }

    private mutating func startRiichiTenpai() {
        if isSanma {
            finishSanmaExhaustiveDraw()
            return
        }
        riichi?.tenpaiDecisions = [:]
        advanceRiichiTenpai()
    }

    private mutating func advanceRiichiTenpai() {
        while let seat = riichiTenpaiSeat {
            let waits = riichiWaits(in: hands[seat.id].map(\.kind), melds: melds[seat.id])
            if !waits.isEmpty { return }
            riichi?.tenpaiDecisions?[seat] = false
        }
        let tenpai = Set(riichi?.tenpaiDecisions?.filter(\.value).keys.map { $0 } ?? [])
        changes = zip(changes, RiichiScoring.notenTransfers(tenpai: tenpai)).map(+)
        finishHand()
    }

    private mutating func showPendingSanmaKanDora() {
        guard let pending = sanma?.pendingKanDora, pending > 0 else { return }
        let visible = riichi?.visibleQuads ?? 0
        riichi?.visibleQuads = visible + pending
        sanma?.pendingKanDora = 0
    }

    private mutating func completeNorthExtraction(_ id: Tile.ID) {
        showPendingSanmaKanDora()
        gatherDraw()
        guard let north = take([id], from: current).first else { return }
        sanma?.northTiles[current, default: []].append(north)
        riichi?.cancelIppatsu()
        draw(replacement: true, sanmaReplacement: .north)
    }

    private mutating func finishSanmaAbort(reason: RegionalPattern) {
        sanma?.abortiveDraw = reason
        gatherDraw()
        finishHand()
    }

    private mutating func finishSanmaExhaustiveDraw() {
        let table = ruleset.seats
        let decisions = table.map { seat in
            (seat, !riichiWaits(in: hands[seat.id].map(\.kind), melds: melds[seat.id]).isEmpty)
        }
        riichi?.tenpaiDecisions = Dictionary(uniqueKeysWithValues: decisions)
        let nagashi = table.filter { seat in
            let thrown = timeline.filter { $0.seat == seat }
            return !thrown.isEmpty && thrown.count == discards[seat.id].count && thrown.allSatisfy { $0.tile.kind.isTerminalOrHonor }
        }
        sanma?.nagashi = nagashi
        if nagashi.isEmpty {
            let tenpai = Set(decisions.filter(\.1).map(\.0))
            changes = zip(changes, SanmaScoring.notenTransfers(tenpai: tenpai)).map(+)
        } else {
            for winner in nagashi {
                let payment = SanmaScoring.transfers(base: 2_000, winner: winner, source: nil, dealer: dealer,
                                                     honba: continuation, pot: 0, liable: nil)
                changes = zip(changes, payment).map(+)
            }
        }
        finishHand()
    }

    private mutating func applyOpeningBonus(_ move: Move, seat: Seat) {
        changsha?.openingResponses.insert(seat)
        guard move == .revealOpeningBonuses else { return }
        let bonuses = ChangshaScoring.openingBonuses(rack(for: seat))
        let tiles = bonuses.flatMap(\.revealed)
        let unique = Dictionary(grouping: tiles, by: \.id).values.compactMap(\.first)
        changsha?.revealedOpeningTiles[seat] = unique.sorted { ($0.kind, $0.id) < ($1.kind, $1.id) }
        for payer in Seat.allCases where payer != seat {
            let base = payer == dealer || seat == dealer ? 2 : 1
            recordTransfer(bonuses.count * base, to: seat, from: payer, reason: .openingBonus)
        }
    }

    private func canSealKong(_ kind: MeldKind, ids: [Tile.ID], currentRack: [Tile], by seat: Seat,
                             offered: Tile? = nil) -> Bool {
        guard remaining >= 2 else { return false }
        let taken = currentRack.filter { ids.contains($0.id) }
        var groups = melds[seat.id]
        if kind == .addedKong, let tile = taken.first,
           let index = groups.firstIndex(where: { $0.kind == .pung && $0.tiles[0].kind == tile.kind }) {
            groups[index].kind = .addedKong
            groups[index].tiles.append(tile)
        } else {
            groups.append(Meld(kind: kind, tiles: taken + [offered].compactMap { $0 }, from: offered == nil ? nil : current))
        }
        let concealed = currentRack.filter { !ids.contains($0.id) }.map(\.kind)
        return !ChangshaScoring.waits(concealed, melds: groups).isEmpty
    }

    private mutating func revealChangshaKong() {
        let tiles = [wall.removeFirst(), wall.removeFirst()]
        changsha?.readyKongs.insert(current)
        changsha?.reveal = .init(player: current, tiles: tiles, playerWins: [])
        let ownWins = tiles.filter { scoredWin(current, tile: $0, source: nil) != nil }
        changsha?.reveal?.playerWins = ownWins.map { .claimKongReveal($0.id, .win) }
        if ownWins.isEmpty { offerChangshaKongTilesToOpponents() }
    }

    private mutating func offerChangshaKongTilesToOpponents() {
        guard let reveal = changsha?.reveal else { return }
        let source = reveal.player
        for tile in reveal.tiles {
            discards[source.id].append(tile)
            timeline.append(TableDiscard(seat: source, tile: tile))
        }
        let responses = (1...3).compactMap { offset -> ChangshaRound.KongReveal.Response? in
            let seat = source.advanced(offset)
            let moves = reveal.tiles.flatMap { tile in
                claims(for: seat, tile: tile, kong: nil).compactMap { move -> Move? in
                    switch move {
                    case .win: .claimKongReveal(tile.id, .win)
                    case .meld(let kind, let ids): .claimKongReveal(tile.id, .meld(kind, ids))
                    case .sealKong(let kind, let ids): .claimKongReveal(tile.id, .sealKong(kind, ids))
                    default: nil
                    }
                }
            }
            return moves.isEmpty ? nil : .init(seat: seat, moves: moves + [.pass])
        }
        changsha?.reveal?.responses = responses
        resolveChangshaKongReveal()
    }

    private mutating func applyKongReveal(_ move: Move, seat: Seat) {
        guard let reveal = changsha?.reveal else { return }
        if let responses = reveal.responses {
            guard let index = responses.firstIndex(where: { $0.seat == seat }) else { return }
            changsha?.reveal?.responses?[index].choice = move
            resolveChangshaKongReveal()
        } else if case .claimKongReveal(let id, .win) = move, let tile = reveal.tiles.first(where: { $0.id == id }) {
            finishWin(seat, tile: tile, source: nil)
            changsha?.reveal = nil
        } else {
            offerChangshaKongTilesToOpponents()
        }
    }

    private mutating func resolveChangshaKongReveal() {
        guard let reveal = changsha?.reveal, reveal.isResolved else { return }
        let source = reveal.player
        if !reveal.winners.isEmpty {
            for win in reveal.winners {
                if let tile = reveal.tiles.first(where: { $0.id == win.tileID }) {
                    finishWin(win.seat, tile: tile, source: source)
                }
            }
            changsha?.reveal = nil
            finishHand()
            return
        }
        changsha?.reveal = nil
        guard let leading = reveal.leadingResolvedClaim, case .claimKongReveal(let id, let choice) = leading.move,
              let tile = reveal.tiles.first(where: { $0.id == id }) else {
            advance(from: source)
            return
        }
        let claim: (kind: MeldKind, ids: [Tile.ID], seals: Bool)
        switch choice {
        case .meld(let kind, let ids): claim = (kind, ids, false)
        case .sealKong(let kind, let ids): claim = (kind, ids, true)
        case .win: return
        }
        discards[source.id].removeAll { $0.id == id }
        let taken = take(claim.ids, from: leading.seat)
        let set = (taken + [tile]).sorted { $0.kind < $1.kind }
        melds[leading.seat.id].append(Meld(kind: claim.kind, tiles: set, from: source))
        current = leading.seat
        kongChain = 0
        if claim.seals { revealChangshaKong() }
        else if claim.kind.isKong { draw(replacement: true) }
    }

    private mutating func draw(replacement: Bool = false, opening: Bool = false,
                               sanmaReplacement: SanmaReplacement? = nil, offeredFei: Bool = false, flowerReplacement: Bool = false) {
        if isHongKongModern {
            drawHongKongModern(replacement: replacement, opening: opening, flowerReplacement: flowerReplacement)
            return
        }
        guard replacement && usesSeparateDeadWall ? canDrawKongReplacement && !wall.isEmpty : remaining > 0 else {
            if isBloodFlow { settleBloodFlowDraw() }
            else if isSichuan { settleSichuanDraw() }
            else if isRiichi { startRiichiTenpai() }
            else if isSingapore || isTianjin || isChangsha || isManila || isAustralian || isMalaysian || isGuangdong || isNanchang || isWuhan || isMCR || isNingbo || isVietnamese || usesDepletingFlowerReserve { finishHand() }
            else { result = .draw }
            return
        }
        if !replacement, remaining <= 4 { wuhan?.seaDraw = true }
        var tile: Tile
        if replacement, let riichi {
            if let sanmaReplacement {
                let priorDraws = riichi.replacementDraws ?? 0
                tile = riichi.replacementTiles[priorDraws]
                self.riichi?.replacementDraws = priorDraws + 1
                self.riichi?.replacementTiles.append(wall.removeFirst())
                if sanmaReplacement != .north {
                    self.riichi?.completedQuads += 1
                    if sanmaReplacement == .openQuad { sanma?.pendingKanDora += 1 }
                    else { self.riichi?.visibleQuads = (riichi.visibleQuads ?? 0) + 1 }
                }
            } else {
                tile = riichi.replacementTiles[riichi.completedQuads]
                self.riichi?.completedQuads += 1
                _ = wall.removeFirst()
            }
        } else {
            tile = replacement ? wall.removeFirst() : wall.removeLast()
        }
        if replacement && usesSeparateDeadWall { deadWallTilesRemaining = (deadWallTilesRemaining ?? 0) - 1 }
        markVietnameseDraw(tile, by: current)
        if isVietnamese && opening {
            vietnamese?.dealtTileIDs.insert(tile.id)
            if VietnameseScoring.flower(tile.kind) || tile.kind.suit == .khung { vietnamese?.dealtBonuses.insert(current) }
        }
        let priorKongs = kongChain
        var flowersReplaced = flowerReplacement ? (lastDraw?.flowersReplaced ?? 0) + 1 : 0
        if isTaiwanese || isSingapore || isShanghai || isManila || isAustralian || isMalaysian || isXiamen || isNingbo || usesDepletingFlowerReserve || (isMCR && opening) {
            while replacesAsBonus(tile) {
                if isSingapore { exposeSingaporeBonus(tile, for: current) }
                else if isShanghai { exposeShanghaiFlower(tile, for: current) }
                else if isManila { exposeManilaBonus(tile, for: current) }
                else if isMalaysian { exposeMalaysianBonus(tile, for: current) }
                else { flowers[current.id].append(tile) }
                if result != nil { return }
                flowersReplaced += 1
                guard usesDepletingFlowerReserve ? canDrawKongReplacement && !wall.isEmpty : remaining > 0 else {
                    if isSingapore || isManila || isAustralian || isMalaysian || isNingbo || usesDepletingFlowerReserve { finishHand() }
                    else { result = .draw }
                    return
                }
                tile = wall.removeFirst()
                if usesDepletingFlowerReserve { deadWallTilesRemaining = (deadWallTilesRemaining ?? 0) - 1 }
            }
            if flowersReplaced > 0 { kongChain = 0 }
        }
        let kongReplacement = replacement && !offeredFei && !flowerReplacement
        if offeredFei || flowerReplacement { kongChain = 0 }
        if kongReplacement, flowersReplaced == 0 { kongChain += 1 }
        malaysian?.offeredFeiReplacement = offeredFei
        malaysian?.kongFlower = kongReplacement && (priorKongs > 0 || flowersReplaced > 0)
        if !replacement { draws[current.id] += 1 }
        drawn = tile
        riichi?.temporaryFuriten.remove(current)
        lastDrawWasKongReplacement = kongReplacement ? true : nil
        if !isTaiwanese { declinedWins[current.id] = [:] }
        declinedPungs[current.id] = []
        xiamen?.goldDiscarded.remove(current)
        hongKongPassedCalls?.removeValue(forKey: current)
        lastDraw = TableDraw(sequence: (lastDraw?.sequence ?? 0) + 1, seat: current,
                             fromReserve: replacement || flowersReplaced > 0,
                             flowersReplaced: flowersReplaced, isOpeningDeal: opening)
        if isManila { finishManilaPopEye(for: current) }
    }

    private mutating func startHongKongModernOpening() {
        var replacements: [Seat] = []
        for offset in ruleset.seats.indices {
            let seat = advanced(from: dealer, by: offset)
            let bonuses = hands[seat.id].filter { $0.kind.suit.isBonus }
            flowers[seat.id] = bonuses
            hands[seat.id].removeAll { $0.kind.suit.isBonus }
            replacements += Array(repeating: seat, count: bonuses.count)
        }
        hongKongModern?.openingReplacements = replacements
        if let lastSeat = replacements.last, let last = flowers[lastSeat.id].last {
            offerHongKongFlower(last, resumesOpening: true, isDealerDraw: false)
        }
        continueHongKongModernOpening()
    }

    private mutating func continueHongKongModernOpening() {
        while var state = hongKongModern, state.flowerOffer == nil {
            if state.openingReplacements.isEmpty {
                if state.nextOpeningReplacements.isEmpty { break }
                state.openingReplacements = state.nextOpeningReplacements
                state.nextOpeningReplacements = []
            }
            guard !wall.isEmpty else { finishHand(); return }
            let seat = state.openingReplacements.removeFirst()
            let tile = wall.removeFirst()
            if tile.kind.suit.isBonus { state.nextOpeningReplacements.append(seat) }
            hongKongModern = state
            if tile.kind.suit.isBonus {
                flowers[seat.id].append(tile)
                offerHongKongFlower(tile, resumesOpening: true, isDealerDraw: false)
            } else {
                hands[seat.id].append(tile)
            }
        }
        guard hongKongModern?.flowerOffer == nil else { return }
        for seat in ruleset.seats { sort(seat) }
        let unavailable = Set(ruleset.seats.filter { seat in
            HongKongModernScoring.waits(hands[seat.id].map(\.kind), melds: []).isEmpty
        })
        if unavailable.count < ruleset.seats.count {
            hongKongModern?.openingResponses = unavailable
        } else {
            draw(opening: true)
        }
    }

    private mutating func drawHongKongModern(replacement: Bool, opening: Bool, flowerReplacement: Bool) {
        guard !wall.isEmpty else { finishHand(); return }
        if !replacement {
            draws[current.id] += 1
            hongKongModern?.restrictedUntilDraw.remove(current)
            hongKongModern?.replacementChain = 0
            declinedPungs[current.id] = []
            kongChain = 0
        } else {
            hongKongModern?.replacementChain += 1
            if !flowerReplacement { kongChain += 1 }
        }
        let tile = replacement ? wall.removeFirst() : wall.removeLast()
        if tile.kind.suit.isBonus {
            flowers[current.id].append(tile)
            offerHongKongFlower(tile, resumesOpening: false, isDealerDraw: opening)
            if hongKongModern?.flowerOffer == nil {
                drawHongKongModern(replacement: true, opening: opening, flowerReplacement: true)
            }
            return
        }
        drawn = tile
        let replacements = hongKongModern?.replacementChain ?? 0
        let flowerCount = flowerReplacement ? max(1, replacements - kongChain) : 0
        lastDraw = TableDraw(sequence: (lastDraw?.sequence ?? 0) + 1, seat: current, fromReserve: replacement,
                             flowersReplaced: flowerCount, isOpeningDeal: opening)
        lastDrawWasKongReplacement = replacement && !flowerReplacement ? true : nil
    }

    private mutating func offerHongKongFlower(_ last: Tile, resumesOpening: Bool, isDealerDraw: Bool) {
        guard hongKongModern?.acceptedFlowerAward == false,
              flowers.reduce(0, { $0 + $1.count }) == 8,
              let winner = ruleset.seats.first(where: { flowers[$0.id].count >= 7 }) else { return }
        let payer = ruleset.seats.first { $0 != winner && flowers[$0.id].count == 1 }
        hongKongModern?.flowerOffer = .init(winner: winner, payer: payer, last: last,
                                           resumesOpening: resumesOpening, isDealerDraw: isDealerDraw)
    }

    private func hongKongFlowerTile(_ offer: HongKongModernRound.FlowerOffer) -> Tile {
        offer.payer.flatMap { flowers[$0.id].first } ?? offer.last
    }

    private mutating func resolveHongKongFlower(_ offer: HongKongModernRound.FlowerOffer, takeWin: Bool) {
        hongKongModern?.flowerOffer = nil
        hongKongModern?.acceptedFlowerAward = true
        if takeWin {
            let flower = hongKongFlowerTile(offer)
            var tiles = flowers[offer.winner.id]
            if !tiles.contains(flower) { tiles.append(flower) }
            tiles.sort { $0.kind < $1.kind }
            let win = RegionalWin(winner: offer.winner, source: offer.payer,
                kind: offer.payer == nil ? .selfDraw : .discard, winningTile: flower, winningHand: tiles,
                groups: [], lines: [.init(offer.pattern, offer.points)], total: offer.points)
            recordWin(win, transfers: [0, 0, 0, 0])
            if result == nil { finishHand() }
            return
        }
        if let payer = offer.payer {
            recordTransfer(offer.points, to: offer.winner, from: payer, reason: .hkFlowerAward)
        } else {
            payEachOpponent(offer.points, to: offer.winner, reason: .hkFlowerAward)
        }
        if offer.resumesOpening {
            continueHongKongModernOpening()
        } else {
            draw(replacement: true, opening: offer.isDealerDraw, flowerReplacement: true)
        }
    }

    private func hongKongTingDiscards(in tiles: [Tile], by seat: Seat) -> [Move] {
        var readyByFace: [TileKind: Bool] = [:]
        return tiles.compactMap { tile in
            let ready = readyByFace[tile.kind] ?? !HongKongModernScoring.waits(
                tiles.filter { $0.id != tile.id }.map(\.kind), melds: melds[seat.id]).isEmpty
            readyByFace[tile.kind] = ready
            return ready ? .declareReady(tile.id) : nil
        }
    }

    private mutating func declareHongKongTing(discard id: Tile.ID, by seat: Seat) {
        markHongKongSkippedDraw(for: seat)
        let closed = melds[seat.id].allSatisfy { $0.kind == .concealedKong }
        let firstDiscard = discards[seat.id].isEmpty && timeline.count < 4
        let uninterrupted = hongKongModern?.interruptedOpening == false
        let declaration: HongKongModernRound.Ting
        if seat == dealer, timeline.isEmpty, uninterrupted, id == drawn?.id {
            declaration = .heavenly
        } else if firstDiscard, closed, uninterrupted {
            declaration = .earthly
        } else if firstDiscard, drawn == nil, melds[seat.id].count == 1,
                  melds.reduce(0, { $0 + $1.count }) == 1 {
            declaration = .firstCall
        } else {
            declaration = closed ? .closed : .open
        }
        hongKongModern?.ting[seat] = declaration
        hongKongModern?.immediate.insert(seat)
        discard(id, by: seat, declaringReady: true)
    }

    private mutating func markHongKongSkippedDraw(for seat: Seat) {
        if let drawn, scoredWin(seat, tile: drawn, source: nil) != nil { restrictHongKongWin(for: seat) }
    }

    private mutating func restrictHongKongWin(for seat: Seat) {
        if hongKongModern?.ting[seat] != nil { hongKongModern?.winBlocked.insert(seat) }
        else { hongKongModern?.restrictedUntilDraw.insert(seat) }
    }

    private mutating func interruptHongKongOpeningOrTing() {
        hongKongModern?.interruptedOpening = true
        hongKongModern?.immediate = []
    }

    private mutating func settleHongKongBalances() {
        let settled = HongKongModernSettlement.settle(hongKongBalances ?? [], wins: wins.map { win in
            .init(seat: win.winner, source: win.source, points: win.total, flower: win.isEightFlowersOnly)
        }, dealer: dealer, carry: hongKongDealerCarry ?? 0)
        hongKongBalances = settled.outstanding
        for payment in settled.payments where payment.amount > 0 {
            recordTransfer(payment.amount, to: payment.balance.creditor, from: payment.balance.debtor,
                           reason: payment.kicked ? .hkKickHalf : .hkCollectDrag)
        }
        if dealerTurns == 15 && !wins.isEmpty && !wins.contains(where: { $0.winner == dealer }) {
            for debt in settled.outstanding {
                recordTransfer(debt.amount, to: debt.creditor, from: debt.debtor, reason: .hkCollectDrag)
            }
            hongKongBalances = []
        }
    }

    private mutating func cutHongKongDrag(creditor: Seat, debtor: Seat) {
        guard let index = hongKongBalances?.firstIndex(where: { $0.creditor == creditor && $0.debtor == debtor }),
              let balance = hongKongBalances?.remove(at: index) else { return }
        recordTransfer(balance.amount, to: creditor, from: debtor, reason: .hkCutDrag)
        score[creditor.id] += balance.amount
        score[debtor.id] -= balance.amount
        result?.regional?.transfers = changes
        result?.regional?.adjustments = adjustments
    }

    private func allowsAustralianMeld(_ kind: MeldKind, tiles: [Tile], by seat: Seat, source: Seat?) -> Bool {
        guard let australian else { return true }
        let proposed = Meld(kind: kind, tiles: tiles, from: source)
        return AustralianWAScoring.allows(melds: melds[seat.id] + [proposed], seatWind: seatWind(seat),
                                          limits: australianLimits, used: australian.usedHands[seat, default: []])
    }

    private mutating func keepAustralianFishingIfReady(_ seat: Seat) {
        guard let australian, australian.fishing.contains(seat) else { return }
        if !AustralianWAScoring.fishing(concealed: hands[seat.id].map(\.kind), melds: melds[seat.id],
                                         seatWind: seatWind(seat), limits: australianLimits,
                                         used: australian.usedHands[seat, default: []]) {
            self.australian?.fishing.remove(seat)
        }
    }

    private func xiamenFace(_ kind: TileKind) -> TileKind {
        xiamen.map { XiamenScoring.naturalFace(kind, gold: $0.indicator.kind) } ?? kind
    }

    private func setXiamenFaces(_ meld: inout Meld) {
        let faces = Dictionary(uniqueKeysWithValues: meld.tiles.compactMap { tile -> (Tile.ID, TileKind)? in
            let represented = xiamenFace(tile.kind)
            return represented == tile.kind ? nil : (tile.id, represented)
        })
        meld.wildcardRepresentations = faces.isEmpty ? nil : faces
        meld.tiles.sort { (faces[$0.id] ?? $0.kind, $0.id) < (faces[$1.id] ?? $1.kind, $1.id) }
    }

    private func xiamenFollowDiscards(in tiles: [Tile]) -> [Tile] {
        guard let xiamen else { return [] }
        let prior = Set(timeline.filter { $0.tile.kind != xiamen.indicator.kind }.map { xiamenFace($0.tile.kind) })
        let honors = tiles.filter { $0.kind != xiamen.indicator.kind && xiamenFace($0.kind).suit.isHonor }
        return Dictionary(grouping: honors, by: { xiamenFace($0.kind) }).values.compactMap { matching in
            guard matching.count == 1, let tile = matching.first, prior.contains(xiamenFace(tile.kind)) else { return nil }
            return tile
        }.sorted { $0.id < $1.id }
    }

    private mutating func openXiamenHand(roll: Int) {
        hands[dealer.id].append(wall.removeLast())
        guard replaceDealtFlowers() else { result = .draw; return }
        while remaining > 0 {
            let index = min(roll - 1, wall.count - 1)
            let indicator = wall.remove(at: index)
            if indicator.kind.suit.isBonus {
                flowers[dealer.id].append(indicator)
            } else {
                xiamen = XiamenRound(indicator: indicator)
                break
            }
        }
        guard let gold = xiamen?.indicator.kind else { result = .draw; return }
        drawn = hands[dealer.id].removeLast()
        lastDraw = TableDraw(sequence: 1, seat: dealer, fromReserve: false,
                             flowersReplaced: flowers[dealer.id].count, isOpeningDeal: true)
        draws[dealer.id] = 1
        for seat in ruleset.seats where seat != dealer {
            if XiamenScoring.hasWait(hands[seat.id].map(\.kind), melds: 0, gold: gold) {
                xiamen?.heavenlyReady.insert(seat)
            }
            if hands[seat.id].count(where: { $0.kind == gold }) == 3 {
                xiamen?.openingThreeGold = seat
            }
        }
        if let winner = xiamen?.openingThreeGold,
           drawn.map({ !canWinByDraw(dealer, tile: $0) }) == true {
            finishXiamenOpeningThreeGold(for: winner)
        }
    }

    private mutating func finishXiamenOpeningThreeGold(for seat: Seat) {
        guard let gold = xiamen?.indicator.kind,
              let tile = hands[seat.id].first(where: { $0.kind == gold }),
              let score = XiamenScoring.score(concealed: hands[seat.id].map(\.kind), melds: [],
                                              flowers: flowers[seat.id], gold: gold, dealer: false,
                                              continuation: continuation, win: .threeGold) else { return }
        gatherDraw()
        let win = RegionalWin(winner: seat, source: nil, kind: .selfDraw, winningTile: tile,
                              winningHand: hands[seat.id], groups: [], lines: score.lines, total: score.perPayer)
        let payers = Set(ruleset.seats.filter { $0 != seat })
        settleXiamenWater(winner: seat, gold: gold)
        recordWin(win, transfers: SichuanScoring.transfer(score.perPayer, to: seat, from: payers))
    }

    private mutating func settleXiamenWater(winner: Seat, gold: TileKind) {
        let losing = ruleset.seats.filter { $0 != winner }
        let standings = losing.map { seat in
            (seat, XiamenScoring.water(hands[seat.id].map(\.kind), melds: melds[seat.id], flowers: flowers[seat.id], gold: gold))
        }
        for (receiver, high) in standings {
            for (payer, low) in standings where high > low {
                recordTransfer(high - low, to: receiver, from: payer, reason: .xiamenWaterDifference)
            }
        }
    }

    private mutating func openMalaysianHand() {
        let order = ruleset.seats.indices.map { ruleset.advanced(from: dealer, by: $0) }
        for _ in 0..<3 {
            for seat in order {
                for _ in 0..<4 { hands[seat.id].append(wall.removeLast()) }
            }
        }
        for seat in order { hands[seat.id].append(wall.removeLast()) }
        guard wall.count >= 2 else { finishHand(); return }
        hands[dealer.id].append(wall.remove(at: wall.count - 2))
        for seat in order {
            let fei = hands[seat.id].filter { $0.kind == MalaysianKLScoring.fei }
            if fei.count == 4, let tile = fei.last {
                finishMalaysianImmediate(.malaysianOpeningFei, for: seat, tile: tile, winningHand: fei)
                return
            }
        }
        guard replaceDealtFlowers() else {
            if result == nil { finishHand() }
            return
        }
        drawn = hands[dealer.id].removeLast()
        lastDraw = TableDraw(sequence: 1, seat: dealer, fromReserve: false,
                             flowersReplaced: flowers[dealer.id].count, isOpeningDeal: true)
        draws[dealer.id] = 1
    }

    private mutating func exposeMalaysianBonus(_ tile: Tile, for seat: Seat) {
        let numbered = tile.kind.suit == .flower || tile.kind.suit == .season
        if numbered, let collector = ruleset.seats.first(where: { $0 != seat
            && MalaysianKLScoring.numberedBonusCount(flowers[$0.id]) == 7 }) {
            flowers[collector.id].append(tile)
            finishMalaysianImmediate(.malaysianSevenRobs, for: collector, tile: tile,
                                     winningHand: flowers[collector.id].filter { $0.kind.suit == .flower || $0.kind.suit == .season })
            return
        }
        flowers[seat.id].append(tile)
        if numbered, MalaysianKLScoring.numberedBonusCount(flowers[seat.id]) == 8 {
            finishMalaysianImmediate(.eightFlowers, for: seat, tile: tile,
                                     winningHand: flowers[seat.id].filter { $0.kind.suit == .flower || $0.kind.suit == .season })
        }
    }

    private mutating func finishMalaysianImmediate(_ pattern: RegionalPattern, for seat: Seat, tile: Tile, winningHand: [Tile]) {
        let amount = 10
        let win = RegionalWin(winner: seat, source: nil, kind: .selfDraw, winningTile: tile,
                              winningHand: winningHand, groups: [], lines: [.init(pattern, amount)], total: amount)
        recordWin(win, transfers: MalaysianKLScoring.transfers(paidFan: amount, winner: seat, source: nil))
    }

    private mutating func openManilaHand(roll: Int) {
        hands[dealer.id].append(wall.removeLast())
        let order = ruleset.seats.indices.map { ruleset.advanced(from: dealer, by: $0) }
        while order.contains(where: { hands[$0.id].contains(where: ManilaScoring.bonus) }) {
            for seat in order {
                let bonuses = hands[seat.id].filter(ManilaScoring.bonus)
                hands[seat.id].removeAll(where: ManilaScoring.bonus)
                for bonus in bonuses {
                    exposeManilaBonus(bonus, for: seat)
                    guard !wall.isEmpty else { finishHand(); return }
                    hands[seat.id].append(wall.removeFirst())
                }
            }
        }
        for seat in order where flowers[seat.id].count <= 1 {
            payEachOpponent(ManilaScoring.openingFlowers, to: seat, reason: .openingBonus)
        }
        guard let lastIndex = wall.indices.last else { finishHand(); return }
        let start = min(2 * (roll - 1), lastIndex)
        guard let index = wall.indices[start...].first(where: { !ManilaScoring.bonus(wall[$0]) })
            ?? wall.indices[..<start].first(where: { !ManilaScoring.bonus(wall[$0]) }) else {
            finishHand()
            return
        }
        manilaIndicator = wall.remove(at: index)
        drawn = hands[dealer.id].removeLast()
        lastDraw = TableDraw(sequence: 1, seat: dealer, fromReserve: false,
                             flowersReplaced: flowers[dealer.id].count, isOpeningDeal: true)
        draws[dealer.id] = 1
        for seat in order {
            finishManilaPopEye(for: seat)
            if result != nil { return }
        }
    }

    private mutating func exposeManilaBonus(_ tile: Tile, for seat: Seat) {
        flowers[seat.id].append(tile)
        if ManilaScoring.flowerMilestones.contains(flowers[seat.id].count) {
            payEachOpponent(25, to: seat, reason: .manilaFlowerMilestone)
        }
    }

    private mutating func finishManilaPopEye(for seat: Seat) {
        guard let joker = manilaIndicator?.kind else { return }
        let rack = rack(for: seat)
        let jokers = rack.filter { $0.kind == joker }
        guard jokers.count == 3, let tile = jokers.last else { return }
        if current != seat { gatherDraw() }
        let amount = ManilaScoring.popEye
        let win = RegionalWin(winner: seat, source: nil, kind: .selfDraw, winningTile: tile,
                              winningHand: rack, groups: [], lines: [.init(.manilaPopEye, amount)], total: amount)
        recordWin(win, transfers: ManilaScoring.transfers(amount, winner: seat, source: nil))
    }

    private mutating func openVietnameseBonuses() -> Bool {
        for offset in ruleset.seats.indices {
            let seat = advanced(from: dealer, by: offset)
            vietnamese?.dealtTileIDs.formUnion(hands[seat.id].map(\.id))
            if hands[seat.id].contains(where: { VietnameseScoring.flower($0.kind) || $0.kind.suit == .khung }) {
                vietnamese?.dealtBonuses.insert(seat)
            }
            for tile in hands[seat.id] { markVietnameseDraw(tile, by: seat) }
            for index in hands[seat.id].indices {
                while VietnameseScoring.flower(hands[seat.id][index].kind) {
                    guard canDrawKongReplacement, !wall.isEmpty else { return false }
                    let flower = hands[seat.id][index]
                    flowers[seat.id].append(flower)
                    vietnamese?.openingBanked.insert(flower.id)
                    let replacement = wall.removeFirst()
                    deadWallTilesRemaining = (deadWallTilesRemaining ?? 0) - 1
                    hands[seat.id][index] = replacement
                    markVietnameseDraw(replacement, by: seat)
                    vietnamese?.dealtTileIDs.insert(replacement.id)
                }
            }
        }
        return true
    }

    private mutating func markVietnameseDraw(_ tile: Tile, by seat: Seat) {
        if isVietnamese, tile.kind.suit.isHonor || tile.kind.suit.isBonus || tile.kind.suit == .khung {
            vietnamese?.heldHonorsOrBonuses.insert(seat)
        }
    }

    private mutating func replaceDealtFlowers() -> Bool {
        for offset in ruleset.seats.indices {
            let seat = advanced(from: dealer, by: offset)
            let initialIDs = isSingapore ? Set(hands[seat.id].map(\.id)) : []
            for index in hands[seat.id].indices {
                while replacesAsBonus(hands[seat.id][index]) {
                    let tile = hands[seat.id][index]
                    if isSingapore || isShanghai || isMalaysian {
                        hands[seat.id].remove(at: index)
                        if isSingapore { exposeSingaporeBonus(tile, for: seat, initialIDs: initialIDs) }
                        else if isShanghai { exposeShanghaiFlower(tile, for: seat) }
                        else { exposeMalaysianBonus(tile, for: seat) }
                        guard result == nil, remaining > 0 else { return false }
                        hands[seat.id].insert(wall.removeFirst(), at: index)
                    } else {
                        guard usesDepletingFlowerReserve ? canDrawKongReplacement && !wall.isEmpty : remaining > 0 else { return false }
                        flowers[seat.id].append(tile)
                        hands[seat.id][index] = wall.removeFirst()
                        if usesDepletingFlowerReserve { deadWallTilesRemaining = (deadWallTilesRemaining ?? 0) - 1 }
                    }
                }
            }
        }
        return true
    }

    private func replacesAsBonus(_ tile: Tile) -> Bool {
        if ningbo?.wildcards.contains(tile.kind) == true { return false }
        return tile.kind.suit.isBonus || (isShanghai && tile.kind.suit == .dragon) || (isManila && ManilaScoring.bonus(tile))
    }

    private mutating func exposeShanghaiFlower(_ tile: Tile, for seat: Seat) {
        flowers[seat.id].append(tile)
        let naturalFlowers = flowers[seat.id].filter { $0.kind.suit.isBonus }
        guard naturalFlowers.count == 8 else { return }
        let win = RegionalWin(winner: seat, source: nil, kind: .selfDraw, winningTile: tile,
                              winningHand: naturalFlowers, groups: [], lines: [.init(.eightFlowers, 40)], total: 40)
        let payments = ShanghaiScoring.transfers(points: win.total, winner: seat, source: nil, robbedKong: false,
                                                 contracts: shanghaiContracts(for: seat), discarderKnocked: false)
        recordWin(win, transfers: payments)
    }

    private mutating func exposeSingaporeBonus(_ tile: Tile, for seat: Seat, initialIDs: Set<Tile.ID> = []) {
        let kind = tile.kind
        let collector = kind.suit == .animal ? nil : Seat.allCases.first {
            flowers[$0.id].count(where: { $0.kind.suit != .animal }) == 7
        }
        let recipient = collector ?? seat
        let windRank = seatWind(recipient).id + 1
        let partner: TileKind?
        if kind.suit == .animal {
            partner = TileKind(.animal, kind.rank.isMultiple(of: 2) ? kind.rank - 1 : kind.rank + 1)
        } else if kind.rank == windRank {
            partner = TileKind(kind.suit == .flower ? .season : .flower, kind.rank)
        } else {
            partner = nil
        }
        if let partner, let prior = flowers[recipient.id].first(where: { $0.kind == partner }) {
            let openingPair = initialIDs.contains(tile.id) && initialIDs.contains(prior.id)
            payEachOpponent(openingPair ? 4 : 2, to: recipient, reason: .bonusPair)
        }
        flowers[recipient.id].append(tile)
        if flowers[recipient.id].count(where: { $0.kind.suit == kind.suit }) == 4 {
            payEachOpponent(4, to: recipient, reason: .bonusSet)
        }
        if collector != nil {
            let source = recipient == seat ? nil : seat
            let line = source == nil ? RegionalScoreLine(.eightFlowers, 12) : .init(.sevenFlowers, 10)
            let win = RegionalWin(winner: recipient, source: source, kind: source == nil ? .selfDraw : .discard,
                                  winningTile: tile, winningHand: flowers[recipient.id].filter { $0.kind.suit != .animal },
                                  groups: [], lines: [line], total: SingaporeScoring.fanLimit)
            let payments = SingaporeScoring.transfers(fan: win.total, winner: recipient, source: source, liable: nil)
            recordWin(win, transfers: payments)
        }
    }

    private mutating func payEachOpponent(_ amount: Int, to seat: Seat, reason: RegionalScoreTransfer.Reason) {
        for payer in ruleset.seats where payer != seat {
            recordTransfer(amount, to: seat, from: payer, reason: reason)
        }
    }

    private func singaporeMakesPayAll(winner: Seat, tile: TileKind) -> Bool {
        let pungs = melds[winner.id].filter { $0.kind != .chow }.map { $0.tiles[0].kind }
        if tile.suit == .dragon, pungs.count(where: { $0.suit == .dragon }) == 2 { return true }
        if tile.suit == .wind, pungs.count(where: { $0.suit == .wind }) == 3 { return true }
        let ownWind = seatWind(winner)
        let start = SingaporeScoring.visibleLines(bonuses: flowers[winner.id], pungs: pungs, seatWind: ownWind,
                                                 prevailingWind: prevailingWind).reduce(0) { $0 + $1.value }
        let added = SingaporeScoring.visibleLines(bonuses: [], pungs: [tile], seatWind: ownWind,
                                                 prevailingWind: prevailingWind).reduce(0) { $0 + $1.value }
        return added > 0 && start + added >= SingaporeScoring.fanLimit
    }

    private func singaporeLiability(winner: Seat, source: Seat?, tile: Tile, win: ScoredHand) -> Seat? {
        if let source, !win.context.robbedKong {
            let winningPung = win.shape.groups.contains { $0.kind == .triplet && $0.tiles[0] == tile.kind }
            let fullSuit = win.lines.contains { $0.pattern == .fullFlush }
                && melds[winner.id].count >= 3
                && melds[winner.id].allSatisfy { $0.tiles[0].kind.suit == tile.kind.suit }
            let fresh = remaining < 4 && !timeline.contains { $0.tile.id != tile.id && $0.tile.kind == tile.kind }
            if fullSuit || fresh || (winningPung && singaporeMakesPayAll(winner: winner, tile: tile.kind)) {
                return source
            }
        }
        guard let feeder = singaporePayAll?[winner], source == nil || source == feeder else { return nil }
        return feeder
    }

    private func rack(for seat: Seat) -> [Tile] {
        hands[seat.id] + (seat == current ? [drawn].compactMap { $0 } : [])
    }

    private mutating func gatherDraw() {
        if let drawn { hands[current.id].append(drawn) }
        drawn = nil
    }

    private mutating func take(_ ids: [Tile.ID], from seat: Seat) -> [Tile] {
        let selected = Set(ids)
        let tiles = hands[seat.id].filter { selected.contains($0.id) }
        hands[seat.id].removeAll { selected.contains($0.id) }
        sort(seat)
        return tiles
    }

    private mutating func sort(_ seat: Seat) {
        hands[seat.id].sort { ($0.kind, $0.id) < ($1.kind, $1.id) }
    }

    private func seatWind(_ seat: Seat) -> Seat {
        if isMCR {
            return Seat.allCases.first { advanced(from: dealer, by: $0.id) == seat } ?? .east
        }
        return Seat(rawValue: ruleset.offset(of: seat, from: dealer)) ?? .east
    }

    private func scoredWin(_ seat: Seat, tile: Tile, source: Seat?, kong: Move? = nil, discardWinners: Int = 1)
        -> ScoredHand? {
        var context = RegionalWinContext(winningTile: tile.kind, source: source,
                                         seatWind: seatWind(seat), prevailingWind: prevailingWind)
        context.robbedKong = kong != nil
        context.lastTile = remaining == 0 && (!isSichuan || isBloodFlow || source == nil || lastWallDiscard == tile.id)
        context.afterFlower = source == nil && (isSingapore || lastDraw?.isOpeningDeal != true)
            && (lastDraw?.flowersReplaced ?? 0) > 0
        // A kong claimed directly from a discard does not earn Taiwan's replacement bonus.
        context.kongChain = isTaiwanese && replacementKongSource != nil ? 0 : kongChain
        let noMelds = melds.allSatisfy(\.isEmpty)
        let noOpenCalls = melds.allSatisfy { groups in groups.allSatisfy { $0.kind == .concealedKong } }
        if noMelds || (isTaiwanese && noOpenCalls) {
            if source == nil, seat == dealer, timeline.isEmpty, noMelds {
                context.opening = .dealerDeal
            } else if (isTaiwanese || isVietnamese), source == nil, seat != dealer, draws[seat.id] == 1,
                      lastDrawWasKongReplacement != true, timeline.count <= 3 {
                context.opening = .firstCircuit
            } else if isTaiwanese, source != nil, kong == nil, timeline.count <= 4 {
                context.opening = .firstDiscard
            } else if source == dealer, timeline.count == 1, kong == nil {
                context.opening = .firstDiscard
            } else if isSichuan, source == nil, seat == dealer.advanced(1), timeline.count == 1 {
                context.opening = .firstCircuit
            }
        }
        let concealed = (hands[seat.id] + [tile]).map(\.kind)
        if isAmerican, let handList {
            let open = americanOpenGroups(for: seat)
            let tiles = hands[seat.id] + [tile]
            guard let match = ListedMahjongMatcher.best(tiles, open: open, list: handList, joker: AmericanCharleston.joker) else {
                return nil
            }
            let groups = match.groups.enumerated().map { index, tiles in
                let definitions = match.groupsToMatch[index].faces
                let representations = Dictionary(uniqueKeysWithValues: tiles.indices.compactMap { index -> (Int, TileKind)? in
                    guard tiles[index].kind == AmericanCharleston.joker else { return nil }
                    switch definitions[0] {
                    case .tile(let kind): return (index, kind)
                    case .anyFlower: return (index, TileKind(.flower, 1))
                    }
                })
                let kind: RegionalHand.Group.Kind = if tiles.count == 2 && definitions[0] == definitions[1] { .pair }
                    else if tiles.count == 3 && Set(definitions).count == 1 { .triplet } else { .special }
                return RegionalHand.Group(kind: kind, tiles: tiles.map(\.kind),
                                          wildcardFaces: representations.isEmpty ? nil : representations)
            }
            let jokerless = match.hand.earnsJokerlessBonus
                && !(tiles + open.flatMap(\.tiles)).contains { $0.kind == AmericanCharleston.joker }
            var lines = [RegionalScoreLine(.americanCardValue, match.hand.points)]
            if jokerless { lines.append(.init(.americanJokerless, match.hand.points)) }
            let shape = RegionalHand(form: .regular, groups: groups)
            let winningGroup = match.groups.firstIndex { $0.contains(tile) }
            return ScoredHand(shape: shape, lines: lines, total: lines.reduce(0) { $0 + $1.value }, context: context,
                              winningGroup: winningGroup, importedHandID: match.hand.handID)
        }
        if isWrightPatterson, let handList, let points = handList.wrightPattersonPoints {
            if let kong, ordinaryMeld(in: kong)?.kind != .addedKong { return nil }
            let tiles = hands[seat.id] + [tile]
            func score(_ match: ListedMahjongMatcher.Match) -> (base: Int, doubles: Int, total: Int, winningGroup: Int?) {
                WrightPattersonScoring.winningValue(match, melds: melds[seat.id], flowers: flowers[seat.id],
                                                    points: points, tile: tile, context: context)
            }
            guard let match = ListedMahjongMatcher.best(tiles, open: wrightPattersonOpenGroups(for: seat),
                                                       list: handList, joker: nil, selfDraw: context.selfDraw,
                                                       score: { score($0).total }) else { return nil }
            let groups = match.groups.map { tiles in
                let kinds = tiles.map(\.kind).sorted()
                let kind: RegionalHand.Group.Kind = if kinds.count == 2, kinds[0] == kinds[1] { .pair }
                    else if kinds.count == 3, kinds[0] == kinds[1], kinds[1] == kinds[2] { .triplet }
                    else if kinds.count == 3, kinds[0].suit.isNumbered,
                            kinds.allSatisfy({ $0.suit == kinds[0].suit }),
                            kinds[0].rank + 1 == kinds[1].rank, kinds[1].rank + 1 == kinds[2].rank { .sequence }
                    else { .special }
                return RegionalHand.Group(kind: kind, tiles: kinds)
            }
            let value = score(match)
            let lines = value.total == match.hand.declaredLimit
                ? [RegionalScoreLine(.wrightNamedLimit, value.total)]
                : [.init(.wrightBase, value.base), .init(.wrightDoubles, value.doubles)]
            return .init(shape: .init(form: .regular, groups: groups), lines: lines, total: value.total,
                         context: context, winningGroup: value.winningGroup,
                         importedHandID: match.hand.handID)
        }
        if let hongKongModern {
            guard !hongKongModern.winBlocked.contains(seat), !hongKongModern.restrictedUntilDraw.contains(seat),
                  kong.map({ ordinaryMeld(in: $0)?.kind == .addedKong }) ?? true else { return nil }
            if hongKongModern.interruptedOpening || kong != nil { context.opening = .none }
            else if context.opening == .none, timeline.count <= (source == nil ? 3 : 4) { context.opening = .firstCircuit }
            context.afterFlower = source == nil && (lastDraw?.flowersReplaced ?? 0) > 0
            let rivers = discards.reduce(0) { $0 + $1.count } - (source != nil && kong == nil ? 1 : 0)
            let conditions = HongKongModernScoring.Conditions(context: context,
                ting: hongKongModern.ting[seat], immediate: hongKongModern.immediate.contains(seat),
                rivers: rivers, consecutiveReplacements: hongKongModern.replacementChain,
                discardWinners: discardWinners)
            guard let score = HongKongModernScoring.best(concealed: concealed, melds: melds[seat.id],
                                                          flowers: flowers[seat.id], conditions: conditions) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.total, context: context,
                              winningGroup: score.winningGroup)
        }
        if let british {
            if let kong, ordinaryMeld(in: kong)?.kind != .addedKong { return nil }
            if source == nil { context.afterFlower = (lastDraw?.flowersReplaced ?? 0) > 0 }
            let conditions = BritishScoring.Conditions(context: context, goulash: british.goulash,
                                                       originalCall: british.originalCall.contains(seat))
            guard let score = BritishScoring.best(concealed: concealed, melds: melds[seat.id],
                                                  flowers: flowers[seat.id], conditions: conditions) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.total,
                              context: context, winningGroup: score.winningGroup)
        }
        if let vietnamese {
            if let kong {
                guard case .meld(.addedKong, _) = kong else { return nil }
            }
            let conditions = VietnameseScoring.Conditions(context: context,
                dealtBonus: vietnamese.dealtBonuses.contains(seat),
                everHeldHonorsOrBonuses: vietnamese.heldHonorsOrBonuses.contains(seat),
                everExposedJoker: vietnamese.exposedJokers.contains(seat),
                openingBanked: vietnamese.openingBanked, thrownBonuses: vietnamese.thrownBonuses[seat, default: []].map(\.kind),
                noCallsYet: noMelds)
            guard let score = VietnameseScoring.best(concealed: concealed, melds: melds[seat.id],
                                                       bonuses: flowers[seat.id], conditions: conditions) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.phan, context: context,
                              winningGroup: score.winningGroup)
        }
        if let ningbo {
            if let kong {
                guard case .meld(.addedKong, _) = kong else { return nil }
            }
            guard let score = NingboScoring.best(concealed: concealed, melds: melds[seat.id], flowers: flowers[seat.id],
                wildcards: ningbo.wildcards, context: context) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.tai, context: context,
                              winningGroup: score.winningGroup)
        }
        if isMCR {
            if let kong {
                guard case .meld(.addedKong, _) = kong else { return nil }
            }
            let exposed = discards.flatMap { $0 } + melds.flatMap { seat in
                seat.filter { $0.kind != .concealedKong }.flatMap(\.tiles)
            }
            let lastCopy = Set(exposed.filter { $0.id != tile.id && $0.kind == tile.kind }.map(\.id)).count == 3
            guard let score = MCRScoring.best(concealed: concealed, melds: melds[seat.id], flowers: flowers[seat.id].count,
                context: context, lastCopy: lastCopy) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.total, context: context,
                              winningGroup: score.winningGroup)
        }
        if let wuhan {
            if let kong {
                guard case .meld(.addedKong, _) = kong,
                      seat == ruleset.advanced(from: current, by: 1) else { return nil }
            }
            guard let score = WuhanScoring.best(concealed: concealed, melds: melds[seat.id],
                laizi: wuhan.laizi, context: context, seaDraw: wuhan.seaDraw) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.base, context: context, wuhanScore: score)
        }
        if let nanchang {
            if let kong {
                guard case .meld(.addedKong, _) = kong else { return nil }
            }
            let kinds = Set(nanchang.upperKinds)
            let otherSeatsHaveJing = ruleset.seats.filter { $0 != seat }.contains { other in
                let tiles = rack(for: other) + melds[other.id].flatMap(\.tiles)
                return tiles.contains { $0.id != tile.id && kinds.contains($0.kind) }
            }
            guard let score = NanchangScoring.best(concealed: concealed, melds: melds[seat.id],
                wildcards: kinds, otherSeatsHaveJing: otherSeatsHaveJing, winner: seat, dealer: dealer, context: context)
            else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.transfers[seat.id],
                              context: context, winningGroup: score.winningGroup, nanchangTransfers: score.transfers)
        }
        if isGuangdong {
            if source != nil {
                guard case .meld(.addedKong, _)? = kong else { return nil }
            }
            guard let score = GuangdongScoring.best(concealed: concealed, melds: melds[seat.id], context: context) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.perPayer, context: context)
        }
        if let xiamen {
            let gold = xiamen.indicator.kind
            if source != nil && (concealed.contains(gold) || xiamen.goldDiscarded.contains(seat) || kong != nil) { return nil }
            let kind: XiamenScoring.Win
            if source == nil, seat == dealer, timeline.isEmpty, draws[seat.id] == 1 {
                kind = XiamenScoring.completes(concealed, sets: 5, gold: gold) ? .heavenly
                    : concealed.count(where: { $0 == gold }) == 3 ? .threeGold : .selfDraw
            } else if source == nil, let stage = xiamen.youjin[seat] {
                kind = .youjin(stage)
            } else if xiamen.heavenlyReady.contains(seat) {
                kind = .heavenlyReady
            } else {
                kind = source == nil ? .selfDraw : .discard
            }
            guard let score = XiamenScoring.score(concealed: concealed, melds: melds[seat.id], flowers: flowers[seat.id],
                                                  gold: gold, dealer: seat == dealer, continuation: continuation,
                                                  win: kind) else { return nil }
            let group = if case .youjin = kind { score.shape.groups.firstIndex { $0.kind == .pair } } else { nil as Int? }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.perPayer, context: context,
                              winningGroup: group)
        }
        if let malaysian {
            if let kong {
                guard case .meld(.addedKong, _) = kong else { return nil }
            }
            let conditions = MalaysianKLScoring.Conditions(context: context,
                afterBonus: context.selfDraw && (context.afterFlower || malaysian.offeredFeiReplacement),
                afterKong: context.selfDraw && kongChain > 0 && !malaysian.offeredFeiReplacement,
                kongFlower: context.selfDraw && malaysian.kongFlower,
                heavenly: context.selfDraw && seat == dealer && timeline.isEmpty,
                earthly: source == dealer && kong == nil && seat != dealer && timeline.count == 1)
            guard let score = MalaysianKLScoring.best(concealed: concealed, melds: melds[seat.id],
                                                       bonuses: flowers[seat.id], conditions: conditions) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.paidFan, context: context,
                              malaysianBomb: score.bomb)
        }
        if let australian {
            guard australian.fishing.contains(seat),
                  let fit = AustralianWAScoring.win(concealed: concealed, melds: melds[seat.id], seatWind: seatWind(seat),
                                                    limits: australianLimits, used: australian.usedHands[seat, default: []])
            else { return nil }
            var lines: [RegionalScoreLine] = [.init(.standardWin, 6)]
            if context.selfDraw { lines.append(.init(.selfDraw, 2)) }
            lines += AustralianWAScoring.bonusLines(flowers: flowers[seat.id], seatWind: seatWind(seat),
                                                   melds: melds[seat.id], fishing: false, winning: true)
            return ScoredHand(shape: fit.shape, lines: lines, total: lines.reduce(0) { $0 + $1.value },
                              context: context, australianHandNumber: fit.number)
        }
        if isManila {
            guard kong == nil, let joker = manilaIndicator?.kind,
                  let score = ManilaScoring.best(concealed: concealed, melds: melds[seat.id],
                                                  flowers: flowers[seat.id].count, joker: joker,
                                                  beforeFifthDiscard: timeline.count < 5) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context)
        }
        if isSichuan {
            if case .meld(.concealedKong, _)? = kong { return nil }
            guard let missing = missingSuits[seat],
                  let score = SichuanScoring.best(concealed: concealed, melds: melds[seat.id], missing: missing,
                                                  opening: context.opening, bloodFlow: isBloodFlow ? context : nil) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context)
        }
        if isTaiwanese {
            if case .meld(.concealedKong, _)? = kong { return nil }
            let score = TaiwaneseScoring.best(concealed: concealed, melds: melds[seat.id], flowers: flowers[seat.id],
                                               ready: readyDeclarations[seat], context: context)
            if let score {
                return ScoredHand(shape: score.shape, lines: score.lines, total: score.tai, context: context,
                                  winningGroup: score.winningGroup)
            }
            guard source == nil, canClaimEightFlowers(seat) else { return nil }
            return ScoredHand(shape: RegionalHand(form: .regular, groups: []), lines: [],
                              total: 0, context: context)
        }
        if isZungJung {
            if case .meld(.concealedKong, _)? = kong { return nil }
            // Robbing a kong and winning on the final discard are distinct events.
            if kong != nil { context.lastTile = false }
            guard let score = ZungJungScoring.best(concealed: concealed, melds: melds[seat.id], context: context) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context,
                              winningGroup: score.winningGroup)
        }
        if isSingapore {
            if case .meld(.concealedKong, _)? = kong { return nil }
            guard let score = SingaporeScoring.best(concealed: concealed, melds: melds[seat.id],
                                                    bonuses: flowers[seat.id], context: context) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.fan, context: context)
        }
        if let knocking {
            if case .meld(.concealedKong, _)? = kong { return nil }
            if context.selfDraw, seat != dealer, draws[seat.id] == 1, noMelds {
                context.opening = .firstCircuit
            }
            guard !knocking.missedWin.contains(seat),
                  knocking.ready.contains(seat) || context.opening == .dealerDeal || context.opening == .firstCircuit,
                  let score = ShanghaiScoring.best(concealed: concealed, melds: melds[seat.id], flowers: flowers[seat.id],
                                                   context: context, drawStreak: knocking.drawStreak,
                                                   rolledDouble: knocking.openingDouble) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context)
        }
        if isDutchNTS {
            if case .meld(.concealedKong, _)? = kong { return nil }
            guard let score = DutchNTSScoring.best(concealed: concealed, melds: melds[seat.id], context: context) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context,
                              winningGroup: score.completingGroup, discardWinPriority: score.winsPriority)
        }
        if isHangzhou {
            if let source, kong != nil || tile.kind == HangzhouScoring.wildcard || (seat != dealer && source != dealer) {
                return nil
            }
            guard let score = HangzhouScoring.best(beforeWin: hands[seat.id].map(\.kind), melds: melds[seat.id],
                                                   context: context, floating: hangzhouFloats?[seat]) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.multiplier, context: context,
                              winningGroup: score.winningGroup)
        }
        if isTianjin {
            guard source == nil, tianjin?.blockedWinners.contains(seat) != true,
                  let wildcardKinds,
                  let score = TianjinScoring.best(beforeWin: hands[seat.id].map(\.kind), melds: melds[seat.id],
                                                 winningTile: tile.kind, wildcards: Set(wildcardKinds),
                                                 afterKong: kongChain > 0) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.points, context: context,
                              winningGroup: score.winningGroup)
        }
        if isHarbin {
            if case .meld(.concealedKong, _)? = kong { return nil }
            guard harbin?.readyDiscards[seat] != nil else { return nil }
            let lucky = source == nil && tile.kind == harbin?.luckyTile?.kind
            guard let score = HarbinScoring.best(concealed: hands[seat.id].map(\.kind), melds: melds[seat.id],
                                                 tile: tile.kind, luckyDraw: lucky) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.multiplier, context: context,
                              winningGroup: score.closingGroup)
        }
        if isChangsha {
            if let kong, ordinaryMeld(in: kong)?.kind == .concealedKong { return nil }
            var events: [RegionalPattern] = []
            if kong != nil { events.append(.robbingKong) }
            else if changsha?.reveal != nil { events.append(source == nil ? .afterKong : .afterKongDiscard) }
            else if source == nil, remaining == 0, lastDrawWasKongReplacement != true { events.append(.lastDraw) }
            else if lastWallDiscard == tile.id { events.append(.lastDiscard) }
            guard let score = ChangshaScoring.best(concealed: concealed, melds: melds[seat.id], events: events) else { return nil }
            return ScoredHand(shape: score.shape, lines: score.lines, total: score.basePoints, context: context)
        }
        if let riichi {
            if ordinaryMeldIsConcealed(kong) { return nil }
            if source != nil {
                guard RiichiScoring.completes(hands[seat.id].map(\.kind), with: tile.kind, melds: melds[seat.id]),
                      !isRiichiFuriten(seat) else { return nil }
            }
            let declaration = riichi.declarations[seat]
            var conditions = RiichiScoring.Conditions(winningTile: tile.kind, selfDraw: source == nil,
                                                        seatWind: context.seatWind, roundWind: prevailingWind)
            conditions.isSanma = isSanma
            conditions.readyHan = declaration?.han ?? 0
            conditions.ippatsu = declaration?.ippatsu == true
            let dora = isSanma ? SanmaScoring.dora(after:) : RiichiScoring.dora(after:)
            conditions.dora = riichi.activeDora.map { dora($0.kind) }
            if declaration != nil { conditions.uraDora = riichi.activeUra.map { dora($0.kind) } }
            conditions.robbedQuad = kong.flatMap(ordinaryMeld) != nil
            conditions.afterQuad = source == nil && lastDrawWasKongReplacement == true
            conditions.finalDraw = source == nil && remaining == 0 && !conditions.afterQuad
            conditions.finalDiscard = source != nil && remaining == 0 && kong == nil
            if isSanma {
                let tiles = hands[seat.id] + [tile] + melds[seat.id].flatMap(\.tiles)
                conditions.redFives = tiles.count { SanmaScoring.redFives.contains($0.id) }
                conditions.northExtras = sanma?.northTiles[seat]?.count ?? 0
            }
            if !hasRiichiInterruption {
                if context.opening == .dealerDeal { conditions.opening = .heaven }
                else if source == nil, seat != dealer, draws[seat.id] == 1 { conditions.opening = .earth }
                else if !isSanma, source != nil, draws[seat.id] == 0 { conditions.opening = .man }
            }
            guard let score = RiichiScoring.best(concealed: concealed, melds: melds[seat.id], conditions: conditions) else { return nil }
            let lines = score.hanLines + (score.fu == 0 ? [] : [.init(.riichiFu, score.fu)])
            return ScoredHand(shape: score.shape, lines: lines, total: score.base, context: context,
                              winningGroup: score.winningGroup, riichiYakuman: score.yakuman)
        }
        let orphansOnly: Bool
        if case .meld(.concealedKong, _)? = kong { orphansOnly = true }
        else { orphansOnly = false }
        guard let score = HongKongScoring.best(concealed: concealed,
                                               melds: melds[seat.id], context: context, orphansOnly: orphansOnly) else {
            return nil
        }
        return ScoredHand(shape: score.shape, lines: score.lines, total: score.faan, context: context)
    }

    private func liableSeat(for winner: Seat) -> Seat? {
        guard kongChain == 0 else { return nil }
        var seat: Seat?
        var dragonCount = 0
        for (index, meld) in melds[winner.id].enumerated() {
            let dragon = meld.tiles[0].kind.suit == .dragon
            if dragon { dragonCount += 1 }
            if let source = meld.from, index == 3 || (dragon && dragonCount == 3) { seat = source }
        }
        return seat
    }

    private func shanghaiContracts(for winner: Seat) -> Set<Seat> {
        Set(Seat.allCases.filter { seat in
            seat != winner && (melds[winner.id].count { $0.from == seat } >= 3
                || melds[seat.id].count { $0.from == winner } >= 3)
        })
    }

    private func sichuanSettlement(for winner: Seat, win: ScoredHand) -> (deltas: [Int], lines: [RegionalScoreLine]) {
        if isBloodFlow {
            let payers = win.context.source.map { Set([$0]) } ?? activeSeats.subtracting([winner])
            let amount = win.total + (win.context.selfDraw ? 1 : 0)
            return (SichuanScoring.transfer(amount, to: winner, from: payers), [])
        }
        return SichuanScoring.settlement(base: win.total, winner: winner, context: win.context,
                                         active: activeSeats, kongDiscarder: replacementKongSource)
    }

    private mutating func finishWin(_ winner: Seat, tile: Tile, source: Seat?, kong: Move? = nil,
                                    discardWinners: Int = 1) {
        guard let win = scoredWin(winner, tile: tile, source: source, kong: kong, discardWinners: discardWinners) else { return }
        var winningTile = tile
        var hand = (hands[winner.id] + [tile]).sorted { ($0.kind, $0.id) < ($1.kind, $1.id) }
        var shapeGroups = win.shape.groups
        let transfers: [Int]
        var handValues: [Seat: Int]?
        var lines = win.lines
        if isSichuan {
            let outcome = sichuanSettlement(for: winner, win: win)
            transfers = outcome.deltas
            lines += outcome.lines
        } else if isTaiwanese {
            let eightFlowers = source == nil && canClaimEightFlowers(winner)
            let hasRegularWin = !win.shape.groups.isEmpty && declinedWins[winner.id].isEmpty
            if !hasRegularWin {
                lines = []
                hand = flowers[winner.id].sorted { ($0.kind, $0.id) < ($1.kind, $1.id) }
                shapeGroups = []
                winningTile = flowers[winner.id].last ?? tile
            }
            if eightFlowers { lines.append(.init(.eightFlowers, 8)) }
            transfers = TaiwaneseScoring.transfers(winner: winner, source: source, dealer: dealer,
                                                  continuation: continuation, tai: hasRegularWin ? win.total : nil,
                                                  eightFlowers: eightFlowers)
        } else if isZungJung {
            let responsible = ZungJungScoring.responsibleSeat(winner: winner, source: source, winningTile: tile,
                                                            discards: timeline)
            transfers = ZungJungScoring.transfers(points: win.total, winner: winner, responsible: responsible)
        } else if isSingapore {
            let liable = singaporeLiability(winner: winner, source: source, tile: tile, win: win)
            transfers = SingaporeScoring.transfers(fan: win.total, winner: winner, source: source, liable: liable,
                                                   asSelfDraw: win.shape.form == .thirteenOrphans)
        } else if isWrightPatterson, let points = handList?.wrightPattersonPoints {
            let values = ruleset.seats.map { seat in
                if seat == winner { return win.total }
                let sets = WrightPattersonScoring.sets(concealed: hands[seat.id].map(\.kind), melds: melds[seat.id])
                return points.handValue(sets: sets, flowers: flowers[seat.id], wind: seatWind(seat),
                    prevailing: prevailingWind, win: false, selfDraw: false, namedLimit: nil).total
            }
            handValues = Dictionary(uniqueKeysWithValues: zip(ruleset.seats, values))
            transfers = BritishScoring.transfers(values: values, winner: winner, dealer: dealer)
        } else if isAmerican {
            transfers = AmericanMahjongSettlement.transfers(points: win.total, winner: winner, source: source, jokerlessBonus: false)
        } else if isHongKongModern {
            // Record this hand's points in the drag ledger after all winners are known.
            transfers = [0, 0, 0, 0]
        } else if let british {
            let values = Seat.allCases.map { seat in
                if seat == winner { return win.total }
                return BritishScoring.losingValue(tiles: hands[seat.id].map(\.kind), melds: melds[seat.id],
                    flowers: flowers[seat.id], fishing: british.fishing[seat], seatWind: seatWind(seat),
                    prevailingWind: prevailingWind, originalCall: british.originalCall.contains(seat), goulash: british.goulash)
            }
            transfers = BritishScoring.transfers(values: values, winner: winner, dealer: dealer)
            handValues = Dictionary(uniqueKeysWithValues: zip(Seat.allCases, values))
        } else if isVietnamese {
            let bonusDiscard = source != nil && (VietnameseScoring.flower(tile.kind) || tile.kind.suit == .khung)
            if bonusDiscard { lines.append(.init(.vietLiabilityBonus, 6)) }
            let liable = bonusDiscard ? source : vietnameseLiability(winner: winner, source: source, win: win)
            transfers = VietnameseScoring.transfers(phan: win.total + (bonusDiscard ? 6 : 0), winner: winner,
                                                    source: source, liable: liable)
        } else if isNingbo {
            let partners = NingboScoring.contracts(melds)[winner, default: []]
            transfers = NingboScoring.transfers(tai: win.total, winner: winner, source: source,
                partners: partners, kongSource: kongChain > 0 ? replacementKongSource : nil, robbed: kong != nil)
        } else if isMCR {
            transfers = MCRScoring.transfers(fan: win.total, winner: winner, source: source)
        } else if let wuhan, let score = win.wuhanScore {
            let doubles = ruleset.seats.map { seat in
                WuhanScoring.tableDoubles(melds: melds[seat.id],
                    bonuses: flowers[seat.id] + wuhan.discardedBonuses[seat, default: []], laizi: wuhan.laizi)
            }
            let liable = wuhanLiability(winner: winner, source: source, score: score, robbed: kong != nil, laizi: wuhan.laizi)
            transfers = WuhanScoring.transfers(score: score, winner: winner, source: source, dealer: dealer,
                                                doubles: doubles, liable: liable, robbed: kong != nil)
        } else if let nanchangTransfers = win.nanchangTransfers {
            transfers = nanchangTransfers
        } else if isGuangdong {
            transfers = GuangdongScoring.winTransfers(points: win.total, winner: winner,
                liable: source ?? (kongChain > 0 ? replacementKongSource : nil))
        } else if let xiamen {
            settleXiamenWater(winner: winner, gold: xiamen.indicator.kind)
            transfers = SichuanScoring.transfer(win.total, to: winner, from: Set(ruleset.seats.filter { $0 != winner }))
        } else if isMalaysian {
            let openHonors = melds[winner.id].count { meld in
                (meld.kind == .pung || meld.kind == .openKong || meld.kind == .addedKong)
                    && meld.tiles.first.map { MalaysianKLScoring.representedFace(of: $0, in: meld).suit.isHonor } == true
            }
            transfers = MalaysianKLScoring.transfers(paidFan: win.total, winner: winner, source: source,
                dangerous: source != nil && tile.kind.suit.isHonor && win.malaysianBomb && openHonors >= 2)
        } else if let number = win.australianHandNumber {
            australian?.recordWin(number, for: winner)
            transfers = [0, 0, 0, 0]
        } else if isManila {
            transfers = ManilaScoring.transfers(win.total, winner: winner, source: source)
        } else if let knocking {
            transfers = ShanghaiScoring.transfers(points: win.total, winner: winner, source: source,
                                                   robbedKong: kong != nil, contracts: shanghaiContracts(for: winner),
                                                   discarderKnocked: source.map { knocking.ready.contains($0) } == true)
        } else if isDutchNTS {
            let values = Seat.allCases.map { seat in
                seat == winner ? win.total : DutchNTSScoring.settleLosingHand(hands[seat.id].map(\.kind),
                    melds: melds[seat.id], seatWind: seatWind(seat), prevailingWind: prevailingWind)
            }
            transfers = DutchNTSScoring.transfers(values: values, winner: winner, dealer: dealer)
            handValues = Dictionary(uniqueKeysWithValues: zip(Seat.allCases, values))
        } else if isHangzhou {
            transfers = HangzhouScoring.transfers(multiplier: win.total, winner: winner, source: source, dealer: dealer)
        } else if isTianjin {
            transfers = Seat.allCases.map { $0 == winner ? 3 * win.total : -win.total }
        } else if isHarbin {
            let called = source.flatMap { harbin?.readyDiscards[$0] }
            let concealed = Set(Seat.allCases.filter { seat in melds[seat.id].allSatisfy { $0.kind == .concealedKong } })
            transfers = HarbinScoring.transfers(winner: winner, source: source,
                readyBeforeDiscard: called != nil && called != tile.id, concealedSeats: concealed, multiplier: win.total)
        } else if isChangsha {
            if wins.isEmpty {
                let birds = wall.suffix(2).reversed()
                changsha?.birds = Array(birds)
                wall.removeLast(min(2, wall.count))
            }
            transfers = ChangshaScoring.transfers(base: win.total, winner: winner, source: source,
                                                 dealer: dealer, birds: changsha?.birds.map(\.kind) ?? [])
        } else if let riichi {
            let liabilities = win.riichiYakuman?.compactMap { riichi.responsibilities[winner]?[$0] } ?? []
            if isSanma {
                let first = wins.isEmpty
                transfers = SanmaScoring.transfers(base: win.total, winner: winner, source: source, dealer: dealer,
                                                   honba: first ? continuation : 0, pot: riichi.deposits,
                                                   liable: liabilities.first)
            } else {
                transfers = RiichiScoring.transfers(base: win.total, winner: winner, source: source, dealer: dealer,
                                                    honba: continuation, pot: riichi.deposits, liabilities: liabilities)
            }
            self.riichi?.deposits = 0
        } else {
            transfers = HongKongScoring.transfers(faan: win.total, winner: winner, context: win.context,
                                                 liable: liableSeat(for: winner))
        }
        let reserveWinner = win.winningGroup != nil && !shapeGroups.isEmpty
        var available = Dictionary(grouping: hand.filter { !reserveWinner || $0.id != winningTile.id }, by: \.kind)
        var groups: [RegionalTileGroup] = []
        for (index, group) in shapeGroups.enumerated() {
            var usesWinner = reserveWinner && index == win.winningGroup
            let tiles = group.tiles.compactMap { kind -> Tile? in
                if usesWinner, kind == winningTile.kind {
                    usesWinner = false
                    return winningTile
                }
                return available[kind]?.popLast()
            }
            let representations = group.wildcardFaces.map { faces in
                Dictionary(uniqueKeysWithValues: tiles.indices.compactMap { index in
                    faces[index].map { (tiles[index].id, $0) }
                })
            }
            groups.append(RegionalTileGroup(kind: group.kind, tiles: tiles, wildcardRepresentations: representations))
        }
        let total = if isTaiwanese { lines.reduce(0) { $0 + $1.value } }
            else if isBloodFlow { win.total + (source == nil ? 1 : 0) }
            else if isVietnamese { lines.reduce(0) { $0 + $1.value } }
            else { win.total }
        let info = RegionalWin(winner: winner, source: source, kind: source == nil ? .selfDraw : .discard,
                               winningTile: winningTile, winningHand: hand, groups: groups, lines: lines,
                               total: total, australianHandNumber: win.australianHandNumber, importedHandID: win.importedHandID)
        recordWin(info, transfers: transfers, handValues: handValues)
    }

    private func vietnameseLiability(winner: Seat, source: Seat?, win: ScoredHand) -> Seat? {
        let open = melds[winner.id].filter { $0.from != nil }
        let patterns = Set(win.lines.map(\.pattern))
        let fullSuit = open.lazy.flatMap(\.tiles).first(where: { $0.kind.suit.isNumbered })?.kind.suit
        let conditions: [(RegionalPattern, Int, (TileKind) -> Bool)] = [
            (.bigDragons, 2, { $0.suit == .dragon }),
            (.bigWinds, 3, { $0.suit == .wind }),
            (.smallWinds, 3, { $0.suit == .wind }),
            (.fullFlush, 3, { $0.suit == fullSuit }),
            (.allTerminals, 3, { $0.isTerminal }),
            (.allHonors, 3, { $0.suit.isHonor }),
        ]
        for (pattern, threshold, allowed) in conditions where patterns.contains(pattern) {
            let qualifying = open.filter { meld in
                meld.tiles.allSatisfy { allowed(VietnameseScoring.representedFace(of: $0, in: meld)) }
            }
            let winningGroup = win.winningGroup.map { win.shape.groups[$0] }
            let completesDangerousGroup = switch pattern {
            case .bigDragons, .bigWinds:
                allowed(win.context.winningTile) && winningGroup?.kind == .triplet
            case .smallWinds:
                allowed(win.context.winningTile) && winningGroup?.kind == .pair
            default:
                true // The Nine-Tile rule also covers a deal-in that completes the hand.
            }
            let feeder = qualifying.count > threshold ? qualifying[threshold].from
                : qualifying.count == threshold && completesDangerousGroup ? source : nil
            guard let feeder else { continue }
            if feeder == source {
                let holdsOnlyDangerous = rack(for: feeder).allSatisfy { allowed($0.kind) }
                let neverCalledSafeTiles = melds[feeder.id].allSatisfy { $0.tiles.allSatisfy { allowed($0.kind) } }
                if holdsOnlyDangerous && neverCalledSafeTiles { continue }
            }
            return feeder
        }
        return nil
    }

    private func wuhanLiability(winner: Seat, source: Seat?, score: WuhanScoring.Score,
                                robbed: Bool, laizi: TileKind) -> Seat? {
        if robbed { return source }
        let open = WuhanScoring.opened(melds[winner.id])
        if score.pureSuit, open.count >= 3 { return open[2].from }
        if score.allCalled, let source {
            let waiting = hands[source.id].map(\.kind)
            let ready = RegionalHand.kinds.contains { face in
                guard face != laizi, face != WuhanScoring.red else { return false }
                let context = RegionalWinContext(winningTile: face, source: winner,
                                                seatWind: seatWind(source), prevailingWind: prevailingWind)
                return WuhanScoring.best(concealed: waiting + [face], melds: melds[source.id], laizi: laizi,
                                         context: context, seaDraw: false) != nil
            }
            if !ready { return source }
        }
        return nil
    }

    private mutating func recordWin(_ win: RegionalWin, transfers: [Int], handValues: [Seat: Int]? = nil) {
        wins.append(win)
        changes = zip(changes, transfers).map(+)
        drawn = nil
        if !hasMultipleDiscardWins || ((isShanghai || isChangsha || isSanma || isHongKongModern) && win.source == nil)
            || (isSichuan && !isBloodFlow && wins.count == 3) {
            finishHand(handValues: handValues)
        }
    }

    private mutating func recordTransfer(_ amount: Int, to receiver: Seat, from payer: Seat,
                                         reason: RegionalScoreTransfer.Reason) {
        guard receiver != payer else { return }
        adjustments.append(.init(payer: payer, receiver: receiver, amount: amount, reason: reason))
        changes[payer.id] -= amount
        changes[receiver.id] += amount
    }

    private mutating func settleSichuanDraw() {
        let remaining = activeSeats.sorted { $0.id < $1.id }
        let kongs = adjustments.filter { $0.reason == .kong && activeSeats.contains($0.receiver) }
        for kong in kongs {
            recordTransfer(kong.amount, to: kong.payer, from: kong.receiver, reason: .kongRefund)
        }

        let threeSuitSeats = remaining.filter { seat in
            Set((hands[seat.id] + melds[seat.id].flatMap(\.tiles)).map(\.kind.suit)).count == 3
        }
        let ordinary = remaining.filter { !threeSuitSeats.contains($0) }
        for payer in threeSuitSeats {
            for receiver in ordinary { recordTransfer(8, to: receiver, from: payer, reason: .missingSuit) }
        }

        let readiness = Dictionary(uniqueKeysWithValues: ordinary.map { seat in (seat, listeningValue(seat)) })
        for payer in remaining where readiness[payer, default: 0] == 0 {
            for receiver in ordinary {
                if let value = readiness[receiver], value > 0 {
                    recordTransfer(value, to: receiver, from: payer, reason: .notReady)
                }
            }
        }
        finishHand()
    }

    private func listeningValue(_ seat: Seat) -> Int {
        guard let missing = missingSuits[seat] else { return 0 }
        let concealed = hands[seat.id].map(\.kind)
        let groups = melds[seat.id]
        return possibleSichuanWaits(concealed, melds: groups, missing: missing).compactMap { tile in
            let context = RegionalWinContext(winningTile: tile, source: nil, seatWind: seatWind(seat), prevailingWind: prevailingWind)
            return SichuanScoring.best(concealed: concealed + [tile], melds: groups, missing: missing,
                                       bloodFlow: isBloodFlow ? context : nil)?.points
        }.max() ?? 0
    }

    private func sichuanWaits(_ concealed: [TileKind], melds: [Meld], missing: Suit) -> [TileKind] {
        possibleSichuanWaits(concealed, melds: melds, missing: missing).filter { tile in
            !RegionalHand.shapes(concealed + [tile], sets: 4, exposed: melds.count, sevenPairs: true).isEmpty
        }
    }

    private func possibleSichuanWaits(_ concealed: [TileKind], melds: [Meld], missing: Suit) -> [TileKind] {
        let known = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        guard known.allSatisfy({ $0.suit != missing }) else { return [] }
        return Suit.allCases.filter { $0.isNumbered && $0 != missing }.flatMap { suit in
            (1...9).map { TileKind(suit, $0) }
        }.filter { tile in known.count(where: { $0 == tile }) < 4 }
    }

    private mutating func settleBloodFlowDraw() {
        let pigs = Seat.allCases.filter { seat in hands[seat.id].contains { $0.kind.suit == missingSuits[seat] } }
        let eligible = Seat.allCases.filter { !pigs.contains($0) }
        for payer in pigs {
            for receiver in eligible { recordTransfer(16, to: receiver, from: payer, reason: .missingSuit) }
        }
        let values = eligible.map { (seat: $0, value: listeningValue($0)) }
        for payer in values where payer.value == 0 && !isBloodFlowLocked(payer.seat) {
            for receiver in values where receiver.value > 0 {
                recordTransfer(receiver.value, to: receiver.seat, from: payer.seat, reason: .notReady)
            }
        }
        finishHand()
    }

    private mutating func settleGuangdongHorse(_ tile: Tile, winner: RegionalWin?) {
        var base = adjustments
        if let winner {
            let paid = GuangdongScoring.winTransfers(points: winner.total, winner: winner.winner,
                liable: winner.source ?? (kongChain > 0 ? replacementKongSource : nil))
            base += ruleset.seats.filter { paid[$0.id] < 0 }.map { payer in
                RegionalScoreTransfer(payer: payer, receiver: winner.winner, amount: -paid[payer.id], reason: .guangdongHorse)
            }
        }
        let horse = GuangdongScoring.horseSeat(tile.kind, dealer: dealer)
        for transfer in GuangdongScoring.horseTransfers(base: base, horse: horse, dealer: dealer) {
            recordTransfer(transfer.amount, to: transfer.receiver, from: transfer.payer, reason: transfer.reason)
        }
    }

    private mutating func finishHand(handValues: [Seat: Int]? = nil) {
        let winner = wins.first
        if let horse = guangdongHorse { settleGuangdongHorse(horse, winner: winner) }
        if isHongKongModern { settleHongKongBalances() }
        if let nanchang {
            let racks = ruleset.seats.map { seat in
                (winner?.winner == seat ? winner?.winningHand ?? [] : rack(for: seat)).map(\.kind)
            }
            recordNanchangJing(racks: racks, kinds: nanchang.upperKinds, reason: .nanchangUpperJing)
        }
        var handValues = handValues
        if let australian {
            changes = Seat.allCases.map { seat in
                if let winner, seat == winner.winner { return winner.total }
                return AustralianWAScoring.bonusLines(flowers: flowers[seat.id], seatWind: seatWind(seat),
                    melds: melds[seat.id], fishing: australian.fishing.contains(seat), winning: false)
                    .reduce(0) { $0 + $1.value }
            }
            handValues = Dictionary(uniqueKeysWithValues: zip(Seat.allCases, changes))
        }
        var finalScores = zip(score, changes).map(+)
        let tenpai = riichi?.tenpaiDecisions.map { Set($0.filter(\.value).keys) }
        let ura = wins.contains { riichi?.declarations[$0.winner] != nil } ? riichi?.activeUra : nil
        var uma: [Seat: Int]?
        if let sanma {
            let repeats = wins.contains { $0.winner == dealer }
                || (winner == nil && (tenpai?.contains(dealer) == true || sanma.abortiveDraw != nil))
            if SanmaScoring.finished(scores: finalScores, handIndex: dealerTurns, dealer: dealer,
                                     startingDealer: sanma.startingDealer, repeats: repeats) {
                let positions = SanmaScoring.positions(scores: finalScores, startingDealer: sanma.startingDealer)
                uma = Dictionary(uniqueKeysWithValues: zip(positions, [35_000, 0, -20_000]))
                if let first = positions.first, let pot = riichi?.deposits {
                    finalScores[first.id] += pot
                    changes[first.id] += pot
                    riichi?.deposits = 0
                }
            }
        } else if isRiichi, dealerTurns == 7, winner.map({ $0.winner != dealer }) ?? (tenpai?.contains(dealer) != true) {
            uma = Dictionary(uniqueKeysWithValues: zip(Seat.allCases, RiichiScoring.uma(for: finalScores)))
        }
        result = RoundResult(winner: winner?.winner, kind: winner?.kind, source: winner?.source,
                             winningTile: winner?.winningTile, winningHand: winner?.winningHand ?? [], lines: [],
                             regional: RegionalSettlement(wins: wins, transfers: changes,
                                                          adjustments: adjustments.isEmpty ? nil : adjustments,
                                                          handValues: handValues,
                                                          changshaBirds: changsha?.birds.isEmpty == false ? changsha?.birds : nil,
                                                          riichiUraIndicators: ura, riichiTenpai: tenpai, riichiUma: uma,
                                                          sanmaNagashi: sanma?.nagashi.isEmpty == false ? sanma?.nagashi : nil,
                                                          sanmaAbortReason: sanma?.abortiveDraw,
                                                          guangdongHorse: guangdongHorse,
                                                          guangdongHorseSeat: guangdongHorse.map {
                                                              GuangdongScoring.horseSeat($0.kind, dealer: dealer)
                                                          },
                                                          mcrTablePoints: isMCR && dealerTurns == 15
                                                            ? MCRScoring.tablePoints(scores: finalScores) : nil))
        score = finalScores
    }
}
