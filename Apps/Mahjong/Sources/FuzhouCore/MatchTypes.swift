import Foundation

public enum Seat: Int, CaseIterable, Codable, Identifiable, Sendable {
    case east, south, west, north

    public var id: Int { rawValue }
    public func advanced(_ count: Int) -> Seat { Seat.allCases[(rawValue + count + 4) % 4] }
}

public enum FuzhouRuleset: String, Codable, Hashable, Sendable {
    case pureSuit, oldThree, legacy
    case hongKongClassical = "hongKongClassical.v1"
    case sichuanBloodBattle = "sichuanBloodBattle.v1"
    case taiwanese16 = "taiwanese16.v1"
    case sichuanBloodFlow = "sichuanBloodFlow.v1"
    case zungJung = "zungJung.v3.3"
    case singapore = "singapore.v1"
    case shanghaiKnocking = "shanghaiKnocking.v1"
    case dutchNTS = "dutchNTS.2019"
    case hangzhou = "hangzhou.2020"
    case tianjin = "tianjin.v1"
    case harbin = "harbin.jj"
    case changsha = "changsha.v1"
    case riichi = "riichi.wrc2025"
    case sanma = "sanma.tenhou"
    case filipinoManila = "filipino.manila2023"
    case australianWA = "australian.wa2025"
    case malaysianKL = "malaysian.kl2026"
    case xiamen = "xiamen.kaiyun"
    case guangdongPushDown = "guangdong.jj2011"
    case nanchang = "nanchang.tongcheng"
    case wuhan = "wuhan.bianfeng2017"
    case mcr = "mcr.wmo2006"
    case ningbo = "ningbo.tongcheng3"
    case vietnameseClassical = "vietnamese.classical160"
    case britishClassical = "british.bmja"
    case hongKongModern16 = "hongKongModern.hkma2025"
    case americanNMJL = "american.nmjl"
    case wrightPatterson = "wrightPatterson.greenBook"

    public static let regionalRulesets: [Self] = [
        .hongKongClassical, .sichuanBloodBattle, .sichuanBloodFlow, .taiwanese16, .zungJung, .singapore,
        .shanghaiKnocking, .dutchNTS, .hangzhou, .tianjin, .harbin, .changsha, .riichi, .sanma, .filipinoManila,
        .australianWA, .malaysianKL, .xiamen, .guangdongPushDown, .nanchang, .wuhan, .mcr, .ningbo, .vietnameseClassical, .britishClassical, .hongKongModern16,
    ]
    public static let importedRulesets: [Self] = [.americanNMJL, .wrightPatterson]

    /// A remembered setup choice can predate the current playable catalog.
    public var newTableSelection: Self { self == .legacy || handListEdition != nil ? .pureSuit : self }

    public var isFuzhou: Bool { !Self.regionalRulesets.contains(self) && handListEdition == nil }

    public var handListEdition: ListedMahjongHandList.Edition? {
        switch self {
        case .americanNMJL: .nationalMahJonggLeague
        case .wrightPatterson: .wrightPatterson
        default: nil
        }
    }
    public var isSichuan: Bool { self == .sichuanBloodBattle || self == .sichuanBloodFlow }
    public var rackSize: Int { isFuzhou || self == .taiwanese16 || self == .filipinoManila || self == .xiamen || self == .hongKongModern16 ? 16 : 13 }
    var tileSet: [Tile] {
        switch self {
        case .singapore: Tile.singaporeSet
        case .sanma: SanmaScoring.tileSet
        case .malaysianKL: MalaysianKLScoring.tileSet
        case .vietnameseClassical: VietnameseScoring.tileSet
        case .americanNMJL: AmericanCharleston.tileSet
        default: Tile.fullSet
        }
    }
    public var seats: [Seat] {
        switch self {
        case .sanma: SanmaScoring.seats
        case .malaysianKL: MalaysianKLScoring.seats
        default: Seat.allCases
        }
    }
    public var usesRiichiRules: Bool { self == .riichi || self == .sanma }

    /// Backed positions in a public concealed kong. Nil keeps the entire kong private from opponents.
    public var concealedKongBacks: Set<Int>? {
        switch self {
        case .riichi, .sanma, .australianWA: [0, 3]
        case .vietnameseClassical: [1]
        case .hongKongClassical, .zungJung, .singapore, .tianjin: []
        default: nil
        }
    }

    public func advanced(from seat: Seat, by distance: Int) -> Seat {
        let seats = seats
        let index = seats.firstIndex(of: seat) ?? 0
        return seats[(index + distance % seats.count + seats.count) % seats.count]
    }

    public func offset(of seat: Seat, from origin: Seat) -> Int {
        let seats = seats
        return (seat.id - origin.id + seats.count) % seats.count
    }
    var usesRandomDealer: Bool {
        switch self {
        case .sichuanBloodFlow, .shanghaiKnocking, .hangzhou, .tianjin, .changsha, .riichi, .sanma, .filipinoManila, .australianWA, .malaysianKL, .xiamen, .mcr, .ningbo, .vietnameseClassical, .britishClassical, .hongKongModern16: true
        default: false
        }
    }

    public static let builtIn: [Self] = [.pureSuit, .oldThree]
}

public struct FuzhouHouseRules: Codable, Hashable, Identifiable, Sendable {
    public enum DiscardPayment: String, CaseIterable, Codable, Sendable {
        case discarder, allOpponents
    }

    public enum Flush: String, CaseIterable, Codable, Sendable {
        case disabled, wildcard, faceValue
    }

    public enum GoldIndicators: String, CaseIterable, Codable, Sendable {
        case suitedOnly, includeWinds, includeDragons, includeHonors

        public var includesWinds: Bool { self == .includeWinds || self == .includeHonors }
        public var includesDragons: Bool { self == .includeDragons || self == .includeHonors }

        public var revealsBeforeFlowers: Bool { self != .suitedOnly }

        public func allows(_ kind: TileKind) -> Bool {
            switch kind.suit {
            case .wind: includesWinds
            case .dragon: includesDragons
            case .flower, .season, .animal, .face, .fei, .emperorFlower, .empressFlower, .khung, .americanJoker: false
            default: true
            }
        }
    }

    public let id: UUID
    public var name: String
    public var keepDealerOnDraw: Bool
    public var discardPayment: DiscardPayment
    public var flush: Flush
    public var stackBonuses: Bool
    private var additionalGoldIndicators: GoldIndicators?

    public var goldIndicators: GoldIndicators {
        get { additionalGoldIndicators ?? .suitedOnly }
        set { additionalGoldIndicators = newValue == .suitedOnly ? nil : newValue }
    }

    public init(name: String, keepDealerOnDraw: Bool = false, discardPayment: DiscardPayment = .discarder,
                flush: Flush = .wildcard, stackBonuses: Bool = false, goldIndicators: GoldIndicators = .suitedOnly) {
        id = UUID()
        self.name = name
        self.keepDealerOnDraw = keepDealerOnDraw
        self.discardPayment = discardPayment
        self.flush = flush
        self.stackBonuses = stackBonuses
        self.goldIndicators = goldIndicators
    }

    var baseRuleset: FuzhouRuleset { flush == .disabled ? .oldThree : .pureSuit }
}

public enum MeldKind: String, Codable, CaseIterable, Sendable {
    case chow, pung, openKong, concealedKong, addedKong
    case readyChow, americanQuint, americanSextet

    public var isChow: Bool { self == .chow || self == .readyChow }
    var isKong: Bool { self == .openKong || self == .concealedKong || self == .addedKong }
    var priority: Int { self == .readyChow ? 3 : isChow ? 1 : 2 }
}

public struct Meld: Equatable, Codable, Identifiable, Sendable {
    public var id: Int { wildcardMeldID ?? tiles[0].id }
    public var kind: MeldKind
    public var tiles: [Tile]
    public var from: Seat?
    public var wildcardRepresentations: [Tile.ID: TileKind]? = nil
    var wildcardMeldID: Tile.ID? = nil

    var hasValidTileCount: Bool {
        switch kind {
        case .chow, .readyChow, .pung: tiles.count == 3
        case .openKong, .concealedKong, .addedKong: tiles.count == 4
        case .americanQuint: tiles.count == 5
        case .americanSextet: tiles.count == 6
        }
    }

    public var representedFirstFace: TileKind? {
        tiles.first.map { wildcardRepresentations?[$0.id] ?? $0.kind }
    }
}

public struct TileSubstitution: Equatable, Codable, Hashable, Sendable {
    public let id: Tile.ID
    public let face: TileKind
}

public enum Move: Equatable, Codable, Hashable, Sendable {
    case discard(Int)
    case meld(MeldKind, [Int])
    case replaceFlower(Int)
    case chooseMissingSuit(Suit)
    case exchangeTiles([Int])
    case declareReady(Int)
    case declareYoujin(Int)
    case revealOpeningBonuses
    case revealTenpai
    case extractNorth(Int)
    case offerFei(Int)
    case raiseFei(Int)
    case feiMeld(MeldKind, [Int], TileKind)
    case substitutedMeld(MeldKind, [Int], [TileSubstitution])
    case redeemJoker(Tile.ID, using: Tile.ID)
    case abortNineTerminals
    case cutHongKongDrag(creditor: Seat)
    case americanContinueCharleston
    case sealKong(MeldKind, [Int])
    case claimKongReveal(Int, KongRevealClaim)
    case win
    case pass
}

public enum KongRevealClaim: Equatable, Codable, Hashable, Sendable {
    case win
    case meld(MeldKind, [Int])
    case sealKong(MeldKind, [Int])
}

public enum DiscardClaimFeedback: Equatable, Codable, Sendable {
    case pending(Move)
    case overridden(Move, by: Move)
}

public enum WinKind: String, Codable, Sendable { case selfDraw, discard, robGold }

public enum WinPattern: String, Codable, Identifiable, Sendable {
    case robGold, threeGold, goldenPair, pureSuit

    public var id: Self { self }

    public var title: String {
        switch self {
        case .robGold: "抢金"
        case .threeGold: "三金倒"
        case .goldenPair: "金雀（金对）"
        case .pureSuit: "清一色"
        }
    }

    public var bonus: Int {
        switch self {
        case .robGold: 30
        case .threeGold: 40
        case .goldenPair: 60
        case .pureSuit: 240
        }
    }
}

public struct RegionalTileGroup: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case sequence, triplet, pair, special }
    public let kind: Kind
    public let tiles: [Tile]
    public var wildcardRepresentations: [Tile.ID: TileKind]? = nil

    init(kind: RegionalHand.Group.Kind, tiles: [Tile], wildcardRepresentations: [Tile.ID: TileKind]? = nil) {
        self.kind = switch kind {
        case .sequence: .sequence
        case .triplet: .triplet
        case .pair: .pair
        case .special: .special
        }
        self.tiles = tiles
        self.wildcardRepresentations = wildcardRepresentations
    }
}

public struct RegionalWin: Codable, Equatable, Sendable {
    public let winner: Seat
    public let source: Seat?
    public let kind: WinKind
    public let winningTile: Tile
    public let winningHand: [Tile]
    public let groups: [RegionalTileGroup]
    public let lines: [RegionalScoreLine]
    public let total: Int
    public var australianHandNumber: Int? = nil
    public var importedHandID: String? = nil

    var isEightFlowersOnly: Bool {
        groups.isEmpty && lines.contains { $0.pattern == .eightFlowers || $0.pattern == .sevenFlowers || $0.pattern == .malaysianSevenRobs || $0.pattern == .hkRobbingAFlower }
    }
}

public struct RegionalScoreTransfer: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        case kong, kongRefund, missingSuit, notReady, bonusPair, bonusSet, openingBonus
        case manilaFlowerMilestone, xiamenWaterDifference, guangdongHorse
        case nanchangLowerJing, nanchangUpperJing, nanchangJingKong
        case hkFlowerAward, hkCollectDrag, hkKickHalf, hkCutDrag
    }
    public let payer: Seat
    public let receiver: Seat
    public let amount: Int
    public let reason: Reason
}

public struct RegionalSettlement: Codable, Equatable, Sendable {
    public let wins: [RegionalWin]
    var transfers: [Int]
    public var adjustments: [RegionalScoreTransfer]? = nil
    public var handValues: [Seat: Int]? = nil
    public var changshaBirds: [Tile]? = nil
    public var riichiUraIndicators: [Tile]? = nil
    public var riichiTenpai: Set<Seat>? = nil
    public var riichiUma: [Seat: Int]? = nil
    public var sanmaNagashi: [Seat]? = nil
    public var sanmaAbortReason: RegionalPattern? = nil
    public var guangdongHorse: Tile? = nil
    public var guangdongHorseSeat: Seat? = nil
    public var mcrTablePoints: [Seat: Double]? = nil

    public func delta(for seat: Seat) -> Int { transfers[seat.id] }
}

public struct RoundResult: Equatable, Codable, Sendable {
    public struct Line: Equatable, Codable, Identifiable, Sendable {
        public enum Kind: Equatable, Sendable {
            case base, flowers(Int), openKong, concealedKong, dealerStreak, fullBloom(Int), goldTiles(Int)
            case robGold, threeGold, goldenPair, pureSuit
            case singleFlower, legacyGoldenPair, goldenDragon, allSequences, heavenlyWin, earthlyWin

            fileprivate var savedName: String {
                switch self {
                case .base: "基础分"
                case .flowers(let count): "花牌（\(count) 张）"
                case .openKong: "明杠"
                case .concealedKong: "暗杠"
                case .dealerStreak: "连庄"
                case .fullBloom(let count): "满花（\(count) 组）"
                case .goldTiles(let count): "金牌（\(count) 张）"
                case .robGold: WinPattern.robGold.title
                case .threeGold: WinPattern.threeGold.title
                case .goldenPair: WinPattern.goldenPair.title
                case .pureSuit: WinPattern.pureSuit.title
                case .singleFlower: "独花"
                case .legacyGoldenPair: "金对"
                case .goldenDragon: "金龙"
                case .allSequences: "平胡"
                case .heavenlyWin: "天胡"
                case .earthlyWin: "地胡"
                }
            }

            private static let fixedKindsBySavedName: [String: Self] = {
                let kinds: [Self] = [.base, .openKong, .concealedKong, .dealerStreak, .robGold, .threeGold,
                                     .goldenPair, .pureSuit, .singleFlower, .legacyGoldenPair, .goldenDragon,
                                     .allSequences, .heavenlyWin, .earthlyWin]
                return Dictionary(uniqueKeysWithValues: kinds.map { ($0.savedName, $0) })
            }()

            fileprivate init?(savedName: String) {
                if let kind = Self.fixedKindsBySavedName[savedName] {
                    self = kind
                    return
                }

                let parts = savedName.split(separator: "（", maxSplits: 1)
                guard parts.count == 2, let countText = parts[1].split(separator: " ").first,
                      let count = Int(countText), count >= 0,
                      let kind = [Self.flowers(count), .fullBloom(count), .goldTiles(count)]
                          .first(where: { $0.savedName == savedName }) else { return nil }
                self = kind
            }

            init(pattern: WinPattern) {
                switch pattern {
                case .robGold: self = .robGold
                case .threeGold: self = .threeGold
                case .goldenPair: self = .goldenPair
                case .pureSuit: self = .pureSuit
                }
            }
        }

        public var id: String { name }
        // Saves and nearby messages use these existing encoded fields. The UI renders Kind in its app language.
        public var name: String
        public var points: Int
        public var kind: Kind? { Kind(savedName: name) }

        init(name: String, points: Int) {
            self.name = name
            self.points = points
        }

        init(_ kind: Kind, points: Int) {
            self.init(name: kind.savedName, points: points)
        }
    }

    public var winner: Seat?
    public var kind: WinKind?
    /// The sole payer, when the settlement charges one player.
    public var source: Seat?
    public var winningTile: Tile?
    public var winningHand: [Tile] = []
    public var lines: [Line]
    var matchedPatterns: [WinPattern]? = nil
    var pureSuitUsesFaceValues: Bool? = nil
    public var regional: RegionalSettlement? = nil
    public var patterns: [WinPattern] { matchedPatterns ?? [] }
    public var points: Int { lines.reduce(0) { $0 + $1.points } }
    public var isEightFlowersOnly: Bool {
        regional?.wins.first { $0.winner == winner }?.isEightFlowersOnly == true
    }

    public func delta(for seat: Seat) -> Int {
        if let regional { return regional.delta(for: seat) }
        guard let winner else { return 0 }
        if seat == winner { return points * (source == nil ? 3 : 1) }
        return source == nil || source == seat ? -points : 0
    }

    public func displaying(_ win: RegionalWin) -> Self {
        var preview = self
        preview.winner = win.winner
        preview.kind = win.kind
        preview.source = win.source
        preview.winningTile = win.winningTile
        preview.winningHand = win.winningHand
        return preview
    }

    static let draw = Self(winner: nil, kind: nil, source: nil, winningTile: nil, lines: [])
}

public struct TableDiscard: Equatable, Codable, Identifiable, Sendable {
    public var id: Tile.ID { tile.id }
    public let seat: Seat
    public let tile: Tile

    public init(seat: Seat, tile: Tile) {
        self.seat = seat
        self.tile = tile
    }
}

/// Public draw metadata. The drawn tile itself is sent only to its owner.
public struct TableDraw: Equatable, Codable, Sendable {
    public var sequence: Int
    public var seat: Seat
    public var fromReserve: Bool
    public var flowersReplaced: Int
    /// True for the dealer's extra tile dealt before the gold reveal.
    public var isOpeningDeal: Bool? = nil
}

public struct TableState: Equatable, Codable, Sendable {
    public struct Player: Equatable, Codable, Identifiable, Sendable {
        public var id: Seat { seat }
        public var seat: Seat
        public var rackCount: Int
        public var flowerCount: Int
        public var discards: [Tile]
        public var melds: [Meld]
        public var score: Int
        /// Flowers already shown at this seat. Older hosts supply only the count.
        public var exposedFlowers: [Tile]? = nil
        /// Positions of concealed kongs whose tiles are withheld from this viewer.
        public var concealedKongPositions: [Int]? = nil
        public var missingSuit: Suit? = nil
        public var alreadyWon: Bool? = nil
        public var declaredReady: Bool? = nil
        public var xiamenYoujin: Int? = nil
        public var bloodFlowWinningTiles: [Tile]? = nil
        public var winBlocked: Bool? = nil

        public var meldCount: Int { melds.count + (concealedKongPositions?.count ?? 0) }
    }
    public enum Step: String, Codable, Sendable {
        case opening, turn, claim, finished, chooseMissingSuit, openingFlowerWin, exchangeTiles
        case openingBonuses, kongReveal, drawTenpai
    }

    public var viewer: Seat
    public var hand: [Tile]
    public var drawn: Tile?
    public var gold: Tile?
    public var remaining: Int
    public var dealer: Seat
    public var continuation: Int
    public var roundNumber: Int
    public var wind: Seat
    public var handNumber: Int
    public var matchFinished: Bool
    public var current: Seat
    public var step: Step
    public var offeredTile: Tile?
    public var moves: [Move]
    public var players: [Player]
    public var result: RoundResult?
    /// Final concealed tiles by seat, available only for a finished hand with review enabled.
    public var settledHands: [Seat: [Tile]]? = nil
    /// Human seat names at settlement, retained while the finished hand is available.
    public var settledPlayerNames: [Seat: String]? = nil
    /// Set by hosts that count a player's separate draw in Player.rackCount.
    public var rackCountsIncludeDrawnTile: Bool? = nil
    public var discardTimeline: [TableDiscard]? = nil
    public var lastDraw: TableDraw? = nil
    var matchRuleset: FuzhouRuleset? = nil
    public var houseRules: FuzhouHouseRules? = nil
    /// The dealer may trade one of these tiles for the flipped indicator when declaring 抢金.
    public var robGoldDiscardIDs: [Tile.ID]? = nil
    /// Only the table viewer's own discard claim is reported here.
    public var discardClaimFeedback: DiscardClaimFeedback? = nil
    /// Public flowers the dealer collected while flipping for gold, in reveal order.
    public var openingIndicatorFlowerIDs: [Tile.ID]? = nil
    /// Absent on older tables that added to the streak on a draw, even when the deal passed.
    public var resetsStreakOnPassingDraw: Bool? = nil
    /// Public winners for each physical tile claimed from another seat.
    public var regionalDiscardWinners: [Tile.ID: [Seat]]? = nil
    public var isKongOffer: Bool? = nil
    public var wildcardKinds: [TileKind]? = nil
    public var whiteDragonFloatCount: Int? = nil
    public var luckyTile: TileKind? = nil
    public var openingBonuses: [RegionalPattern]? = nil
    public var revealedOpeningTiles: [Seat: [Tile]]? = nil
    public var kongRevealTiles: [Tile]? = nil
    /// Ready racks explicitly turned face-up in a WRC Riichi exhaustive draw.
    public var revealedTenpaiHands: [Seat: [Tile]]? = nil
    public var riichiDoraIndicators: [Tile]? = nil
    public var riichiDepositPoints: Int? = nil
    public var riichiDeclarationDiscards: [Seat: Tile.ID]? = nil
    public var viewerIsFuriten: Bool? = nil
    public var exposedNorthTiles: [Seat: [Tile]]? = nil
    public var australianUsedHands: Set<Int>? = nil
    public var xiamenWhiteFace: TileKind? = nil
    public var nanchangLowerJing: [TileKind]? = nil
    public var wuhanSeaDraw: Bool? = nil
    var seatingOrder: [Seat]? = nil
    public var ningboBaoPartners: [Seat]? = nil
    public var goulashExchangePass: Int? = nil
    public var hongKongModernBalances: [HongKongModernBalance]? = nil
    public var hongKongFlowerOffer: Tile? = nil
    public var hongKongFlowerPattern: RegionalPattern? = nil
    public var americanCharlestonStage: Int? = nil
    public var handListPrinting: String? = nil

    public var seats: [Seat] { seatingOrder ?? ruleset.seats }

    public func advanced(from seat: Seat, by distance: Int) -> Seat {
        guard let seatingOrder, let index = seatingOrder.firstIndex(of: seat) else {
            return ruleset.advanced(from: seat, by: distance)
        }
        let count = seatingOrder.count
        return seatingOrder[(index + distance % count + count) % count]
    }

    public var ruleset: FuzhouRuleset { matchRuleset ?? .legacy }

    public var isResponseWindow: Bool {
        step == .opening || step == .claim || step == .chooseMissingSuit || step == .openingFlowerWin || step == .exchangeTiles
            || step == .openingBonuses || step == .kongReveal || step == .drawTenpai
    }

    /// A nil entry represents four face-down tiles, including when an older host sent their faces.
    public func displayedMelds(for player: Player) -> [Meld?] {
        let hidesConcealedKongs = ruleset.concealedKongBacks == nil && step != .finished && player.seat != viewer
        var melds: [Meld?] = player.melds.map { meld in
            hidesConcealedKongs && meld.kind == .concealedKong ? nil : meld
        }
        for position in player.concealedKongPositions ?? [] where (0...melds.count).contains(position) {
            melds.insert(nil, at: position)
        }
        return melds
    }

    /// Identifies a move while treating the settlement reveal as a change in visibility.
    public func meldChange(since before: Self) -> (seat: Seat, kind: MeldKind, meld: Meld?)? {
        guard roundNumber == before.roundNumber, viewer == before.viewer else { return nil }
        for (old, new) in zip(before.players, players) {
            if let meld = new.melds.first(where: {
                (new.seat == viewer || $0.kind != .concealedKong) && !old.melds.contains($0)
            }) {
                return (new.seat, meld.kind, meld)
            }
            if new.meldCount > old.meldCount {
                return (new.seat, .concealedKong, nil)
            }
        }
        return nil
    }

    public func concealedCount(for player: Player) -> Int {
        if rackCountsIncludeDrawnTile == true { return player.rackCount }
        if player.seat == viewer { return hand.count + (drawn == nil ? 0 : 1) }
        // Both older formats used protocol v1. Some included the draw, others sent only the rack.
        // A chow or pung already leaves an extra tile in the rack before the claimant discards.
        guard player.seat == current, player.rackCount == FuzhouMatch.rackSize - 3 * player.meldCount else {
            return player.rackCount
        }
        let dealerHoldsExtra = player.seat == dealer && lastDraw?.isOpeningDeal == true
        switch step {
        case .turn: return player.rackCount + 1
        case .opening where dealerHoldsExtra: return player.rackCount + 1
        case .finished where dealerHoldsExtra && result?.kind == .robGold && result?.winner != dealer:
            return player.rackCount + 1
        default: return player.rackCount
        }
    }

    public func canSubmit(_ move: Move) -> Bool {
        if moves.contains(move) { return true }
        guard step == .opening, viewer == dealer, moves.contains(.win), case .discard(let id) = move else { return false }
        return robGoldDiscardIDs?.contains(id) == true
    }

    public var canDeclareThreeGold: Bool {
        guard ruleset != .legacy, step == .turn, let drawn, let gold else { return false }
        return WinningHand.hasThreeGold((hand + [drawn]).map(\.kind), gold: gold.kind)
    }

    public var kongOfferTile: Tile? { step == .claim && isKongOffer == true ? offeredTile : nil }

    public var latestDiscard: TableDiscard? {
        if step == .claim, isKongOffer != true, let offeredTile { return TableDiscard(seat: current, tile: offeredTile) }
        return discardTimeline?.last
    }

    public func isGold(_ tile: Tile) -> Bool { gold.map { tile.kind.matchesGold($0.kind) } ?? false }
    public func isRedFive(_ tile: Tile) -> Bool { ruleset == .sanma && SanmaScoring.redFives.contains(tile.id) }

    // Gold discards cannot be claimed, so they remain in the player's pond for the hand.
    public var viewerMustSelfDraw: Bool {
        players.first(where: { $0.seat == viewer })?.discards.contains(where: isGold) == true
    }

    public func wind(for seat: Seat) -> Seat {
        if let seatingOrder, let position = seatingOrder.firstIndex(of: seat),
           let dealerIndex = seatingOrder.firstIndex(of: dealer) {
            return Seat(rawValue: (position - dealerIndex + seatingOrder.count) % seatingOrder.count) ?? .east
        }
        return Seat(rawValue: ruleset.offset(of: seat, from: dealer)) ?? .east
    }

    public var isOpeningLayout: Bool {
        result == nil && players.allSatisfy { $0.discards.isEmpty && $0.meldCount == 0 }
    }
}
