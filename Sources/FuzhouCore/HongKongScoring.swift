/// Stable pattern identifiers are sent over the wire. Each device displays them in its own language.
public enum RegionalPattern: String, Codable, Sendable {
    case allSequences, selfDraw, dragonPungs, seatWind, prevailingWind, terminalsAndHonors
    case robbingKong, afterKong, lastDraw, concealed, halfFlush, allPungs, smallDragons, bigDragons
    case fullFlush, allHonors, smallWinds, bigWinds, concealedPungs, fourKongs, allTerminals
    case heavenlyWin, earthlyWin, thirteenOrphans, consecutiveKongs, nineGates
    case sevenPairs, goldenHook, roots, standardWin, afterKongDiscard, lastDiscard
    case humanWin, noCallsSelfDraw, seatFlowers, flowerSet, taiwaneseReplacementWin
    case edgeWait, closedWait, pairWait, halfWait, allCalled, threeConcealedPungs, fiveConcealedPungs
    case heavenlyReady, earthlyReady, eightFlowers
    case terminalInEveryGroup
    case noTerminals, smallThreeWinds, bigThreeWinds, twoConcealedPungs, oneKong, twoKongs, threeKongs
    case twoIdenticalSequences, twoIdenticalSequencesTwice, threeIdenticalSequences, fourIdenticalSequences
    case threeSimilarSequences, smallThreeSimilarTriplets, threeSimilarTriplets, nineTileStraight
    case threeConsecutiveTriplets, fourConsecutiveTriplets, mixedOutside, pureOutside, mixedTerminalsAndHonors
    case pingWu, animals, animalSet, seasonSet, sevenFlowers, replacementWin
    case shanghaiFlowers, shanghaiSingleWait, shanghaiDrawStreak, shanghaiOpeningDouble, shanghaiPurePungs, shanghaiWindPungs
    case ntsBasePoints, ntsHandDoubles, ntsHiddenTreasure, ntsPlumBlossom, ntsMoonlitSea, ntsJadeHand
    case ntsWindingSnake, ntsHonorTwins, ntsPureTwins, ntsVeryCleanTwins, ntsCleanTwins
    case ntsPekingCourt, ntsWindSnake, ntsDragonSnake
    case hangzhouWhiteWait, hangzhouFloat, hangzhouLuxuryPairs, hangzhouNaturalPairs
    case tianjinCatchFive, tianjinFiveAndDragon, tianjinOwnDragon, tianjinNatural, tianjinWildcardWait
    case harbinLuckyDraw, harbinDoubleLucky
    case changshaAll258, changshaOpeningQuad, changshaOpeningNo258, changshaOpeningMissingSuit, changshaOpeningTwoPungs
    case riichiReady, riichiDoubleReady, riichiIppatsu, riichiPinfu, riichiAllGreen
    case riichiDora, riichiUraDora, riichiFu
    case sanmaNorthDora, sanmaRedDora, sanmaNineTerminals, sanmaFourQuads
    case waFishing, waKongs
    case xiamenBase, xiamenWater, xiamenGoldWater, xiamenHeavenlyReady, xiamenThreeGold, xiamenYoujin
    case malaysianClosedDiscard, malaysianMoonGrab, malaysianKongFlower, malaysianFourFei
    case malaysianNoFlowers, malaysianOnesNines, malaysianNorth, malaysianFaceTiles, malaysianOfferedFei
    case malaysianFaceSet, malaysianDotPairs, malaysianClosedPungs, malaysianOpeningFei, malaysianSevenRobs
    case mcrShiftedPairs, mcrPureTerminalChows, mcrFourPureShiftedChows, mcrGreaterKnitted
    case mcrAllEvenPungs, mcrUpperTiles, mcrMiddleTiles, mcrLowerTiles
    case mcrThreeSuitTerminalChows, mcrPureShiftedChows, mcrAllFives, mcrLesserKnitted
    case mcrKnittedStraight, mcrUpperFour, mcrLowerFour, mcrMixedStraight
    case mcrReversibleTiles, mcrMixedShiftedPungs, mcrChickenHand, mcrTwoConcealedKongs
    case mcrMixedShiftedChows, mcrAllTypes, mcrTwoDragonPungs, mcrTwoOpenKongs
    case mcrLastCopy, mcrTileHog, mcrDoublePung, mcrConcealedKong
    case mcrMixedDoubleChow, mcrShortStraight, mcrTwoTerminalChows, mcrTerminalPung
    case mcrOpenKong, mcrOneVoidedSuit, mcrNoHonors, mcrFlowers
    case vietNoFlowersNoLeaves, vietThrowingBonuses, vietJokerFree, vietNaturalMosquito, vietMosquito
    case vietBankedJoker, vietJokerSet, vietLiabilityBonus, vietSingleWait
    case britishBaseScore, britishDoubles, britishFlowerValue, britishPurity, britishBuriedTreasure
    case britishImperialJade, britishHeadsAndTails, britishThreeScholars, britishWindsAndDragons
    case britishFourBlessings, britishFourfoldPlenty, britishAllPairHonors, britishKnitting
    case britishTripleKnitting, britishWrigglingSnake, britishTwofoldFortune
    case hkOpenTing, hkClosedTing, hkFirstCallTing, hkRobbingAFlower, hkHonorSet, hkMatchingHonor
    case hkImmediateWin, hkFourDiscards, hkSevenDiscards, hkTenDiscards, hkDoubleWin, hkTripleWin
    case hkReplacementChain, hkFlowerDraw, hkTrueSingle, hkApparentSingle, hkTwoPairsWait, hk258Eyes
    case hkGrandAllChows, hkFiveNaturalPungs, hkOrphanGates, hkSixteenIsolated, hkSixteenGates
    case hkIsolatedTriples, hkIsolatedStraight, hkNoHonors, hkNoFlowers, hkNoHonorsOrFlowers
    case hkMissingFive, hkMissingSuit, hkMixedCommonRank, hkPureCommonRank, hkChicken, hkDuck
    case hkLiGu, hkEightPairWait, hkWindPairs, hkDragonPairs, hkSameRankPairs
    case hkPairs3, hkPairs4, hkPairs5, hkPairs6, hkPairs7, hkPairs8
    case hkBigFiveKinds, hkBigSevenKinds, hkSmallFiveKinds, hkSmallSevenKinds
    case hkFourInTwo, hkFourInThree, hkFourInFour, hkEightUnkanned, hkTwelveUnkanned
    case hkFourMatchingChows, hkFiveMatchingChows, hkPureSteps3, hkPureSteps4, hkPureSteps5
    case hkMixedSteps3, hkMixedSteps4, hkMixedSteps5, hkLeapingChows, hkGoldenGate, hkTerminalPungs
    case hkRun2, hkRun5, hkMinorRun3, hkMinorRun4, hkMinorRun5, hkMinorRun6
    case hkMixedRun3, hkMixedRun4, hkMixedRun5, hkMixedMinorRun3, hkMixedMinorRun4, hkMixedMinorRun5, hkMixedMinorRun6
    case hkDoubleSimilarChows, hkDoubleTerminalChows, hkDoubleTerminalPungs, hkDoubleSimilarPungs, hkDoubleConsecutivePungs
    case americanCardValue, americanJokerless
    case wrightBase, wrightDoubles, wrightNamedLimit
    case ningboHard, ningboCaishenWait, ningboTwoPairsWait, ningboThreeCaishen
    case wuhanAllJiang, wuhanHardWin
    case nanchangThirteenBroken, nanchangSevenStars, nanchangJingWait, nanchangGerman, nanchangDoubleGerman
    case manilaPopEye, manilaNoFlowers, manilaJokerWait, manilaBeforeFifth
}

public struct RegionalScoreLine: Codable, Equatable, Sendable {
    public let pattern: RegionalPattern
    public let value: Int

    init(_ pattern: RegionalPattern, _ value: Int) {
        self.pattern = pattern
        self.value = value
    }
}

struct RegionalWinContext {
    enum Opening { case none, dealerDeal, firstDiscard, firstCircuit }
    let winningTile: TileKind
    let source: Seat?
    let seatWind: Seat
    let prevailingWind: Seat
    var robbedKong = false
    var kongChain = 0
    var lastTile = false
    var afterFlower = false
    var opening = Opening.none

    var selfDraw: Bool { source == nil }
}

/// Hong Kong Mahjong Association Chinese Classical Mahjong, 136-tile preset.
enum HongKongScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        var faan: Int { min(10, lines.reduce(0) { $0 + $1.value }) }
    }

    static func best(concealed: [TileKind], melds: [Meld], context: RegionalWinContext,
                     orphansOnly: Bool = false) -> Score? {
        let shapes = RegionalHand.shapes(concealed, sets: 4, exposed: melds.count, thirteenOrphans: true)
        let allTiles = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let suits = Set(allTiles.filter { $0.suit.isNumbered }.map(\.suit))
        let honors = allTiles.contains { $0.suit.isHonor }
        return shapes.compactMap { shape in
            guard !orphansOnly || shape.form == .thirteenOrphans else { return nil }
            let lines = lines(for: shape, concealed: concealed, melds: melds, allTiles: allTiles,
                              suits: suits, honors: honors, context: context)
            let score = Score(shape: shape, lines: lines)
            return score.faan >= 3 ? score : nil
        }.max { a, b in a.faan < b.faan }
    }

    private static func lines(for shape: RegionalHand, concealed: [TileKind], melds: [Meld],
                              allTiles: [TileKind], suits: Set<Suit>, honors: Bool,
                              context: RegionalWinContext) -> [RegionalScoreLine] {
        let pungs = shape.groups.filter { $0.kind == .triplet }.map { $0.tiles[0] }
            + melds.filter { $0.kind != .chow }.map { $0.tiles[0].kind }
        let pair = shape.groups.first { $0.kind == .pair }?.tiles.first
        let dragons = pungs.count { $0.suit == .dragon }
        let winds = pungs.count { $0.suit == .wind }
        let concealedPungs = shape.groups.filter { $0.kind == .triplet }
        var score: [RegionalScoreLine] = []
        let limits: [(RegionalPattern, Bool)] = [
            (.thirteenOrphans, shape.form == .thirteenOrphans),
            (.allHonors, suits.isEmpty),
            (.smallWinds, winds == 3 && pair?.suit == .wind),
            (.bigWinds, winds == 4),
            (.concealedPungs, concealedPungs.count == 4 && (context.selfDraw || pair == context.winningTile)),
            (.fourKongs, melds.count(where: { $0.kind.isKong }) == 4),
            (.allTerminals, allTiles.allSatisfy(\.isTerminal)),
            (.heavenlyWin, context.opening == .dealerDeal && context.selfDraw),
            (.earthlyWin, context.opening == .firstDiscard && !context.selfDraw),
            (.consecutiveKongs, context.selfDraw && context.kongChain >= 2),
            (.nineGates, melds.isEmpty && RegionalHand.isNineGates(
                concealed, winningTile: context.winningTile, requiresNineSidedWait: !context.selfDraw
            )),
        ]
        if let limit = limits.first(where: { $0.1 }) { return [.init(limit.0, 10)] }

        if pungs.isEmpty { score.append(.init(.allSequences, 1)) }
        if context.selfDraw { score.append(.init(.selfDraw, 1)) }
        if dragons > 0 { score.append(.init(.dragonPungs, dragons)) }
        if pungs.contains(TileKind(.wind, context.seatWind.id + 1)) { score.append(.init(.seatWind, 1)) }
        if pungs.contains(TileKind(.wind, context.prevailingWind.id + 1)) { score.append(.init(.prevailingWind, 1)) }
        if allTiles.allSatisfy(\.isTerminalOrHonor) { score.append(.init(.terminalsAndHonors, 1)) }
        if context.robbedKong { score.append(.init(.robbingKong, 1)) }
        if context.selfDraw, context.kongChain > 0 { score.append(.init(.afterKong, 1)) }
        if context.selfDraw, context.lastTile { score.append(.init(.lastDraw, 1)) }
        if melds.isEmpty { score.append(.init(.concealed, 1)) }
        if suits.count == 1 { score.append(honors ? .init(.halfFlush, 3) : .init(.fullFlush, 7)) }
        if pungs.count == 4 { score.append(.init(.allPungs, 3)) }
        if dragons == 2, pair?.suit == .dragon { score.append(.init(.smallDragons, 3)) }
        if dragons == 3 { score.append(.init(.bigDragons, 5)) }
        return score
    }

    static func transfers(faan: Int, winner: Seat, context: RegionalWinContext, liable: Seat?) -> [Int] {
        // HKMA table for a base stake of 100, with a three-faan minimum and ten-faan cap.
        let discard = [32, 64, 96, 128, 192, 256, 384, 512][min(10, max(3, faan)) - 3]
        let selfDrawShare = discard / 2
        var transfers = Array(repeating: 0, count: Seat.allCases.count)
        if context.robbedKong, let source = context.source {
            transfers[source.id] = -3 * selfDrawShare
        } else if let source = context.source {
            transfers[source.id] = -discard
        } else if let liable {
            transfers[liable.id] = -3 * selfDrawShare
        } else {
            for seat in Seat.allCases where seat != winner { transfers[seat.id] = -selfDrawShare }
        }
        transfers[winner.id] = -transfers.reduce(0, +)
        return transfers
    }
}
