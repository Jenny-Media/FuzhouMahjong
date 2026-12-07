/// World Riichi rules, 2025 edition. The result retains a winning decomposition for the scorecard.
/// Source: https://www.worldriichi.org/wrc-rules
enum RiichiScoring {
    enum Opening { case none, heaven, earth, man }

    struct Conditions {
        let winningTile: TileKind
        let selfDraw: Bool
        let seatWind: Seat
        let roundWind: Seat
        var readyHan = 0
        var ippatsu = false
        var opening = Opening.none
        var robbedQuad = false
        var afterQuad = false
        var finalDraw = false
        var finalDiscard = false
        var dora: [TileKind] = []
        var uraDora: [TileKind] = []
        var isSanma = false
        var northExtras = 0
        var redFives = 0
    }

    struct Score {
        let shape: RegionalHand
        let winningGroup: Int?
        let hanLines: [RegionalScoreLine]
        let fu: Int
        let base: Int
        var yakuman: [RegionalPattern] = []
    }

    private struct SetGroup {
        let kind: RegionalHand.Group.Kind
        let tiles: [TileKind]
        let hidden: Bool
        let quad: Bool
    }

    static func waits(in rack: [TileKind], melds: [Meld], isSanma: Bool = false) -> Set<TileKind> {
        let known = isSanma ? rack : rack + melds.flatMap { $0.tiles.map(\.kind) }
        return Set(RegionalHand.kinds.filter { tile in
            known.count(where: { $0 == tile }) < 4 && !winningShapes(rack + [tile], melds: melds).isEmpty
        })
    }

    static func completes(_ rack: [TileKind], with tile: TileKind, melds: [Meld]) -> Bool {
        !winningShapes(rack + [tile], melds: melds).isEmpty
    }

    private static func winningShapes(_ rack: [TileKind], melds: [Meld]) -> [RegionalHand] {
        RegionalHand.shapes(rack, sets: 4, exposed: melds.count, sevenPairs: true, thirteenOrphans: true).filter {
            $0.form != .sevenPairs || Set($0.groups.map { $0.tiles[0] }).count == 7
        }
    }

    static func allowsClosedQuad(_ kind: TileKind, before: [TileKind], after: [TileKind],
                                 melds: [Meld], afterMelds: [Meld]) -> Bool {
        let ready = waits(in: before, melds: melds)
        guard !ready.isEmpty, ready == waits(in: after, melds: afterMelds) else { return false }
        for candidate in RegionalHand.kinds {
            let shapes = RegionalHand.shapes(before + [candidate], sets: 4, exposed: melds.count,
                                              sevenPairs: true, thirteenOrphans: true,
                                              allowsOverfullKindForStructure: true)
            for shape in shapes {
                if shape.form == .sevenPairs, Set(shape.groups.map { $0.tiles[0] }).count != 7 { continue }
                guard shape.groups.contains(where: { $0.kind == .triplet && $0.tiles[0] == kind }) else { return false }
            }
        }
        return true
    }

    static func dora(after indicator: TileKind) -> TileKind {
        let rank = indicator.suit == .dragon ? [3, 1, 2][indicator.rank - 1]
            : indicator.rank % indicator.suit.rankCount + 1
        return TileKind(indicator.suit, rank)
    }

    static func best(concealed: [TileKind], melds: [Meld], conditions: Conditions) -> Score? {
        let shapes = winningShapes(concealed, melds: melds)
        let all = concealed + melds.flatMap { $0.tiles.map(\.kind) }
        let hidden = melds.allSatisfy { $0.kind == .concealedKong }
        return shapes.flatMap { shape -> [Score] in
            if shape.form == .thirteenOrphans {
                return [score(shape, winningGroup: nil, yakuman: [.thirteenOrphans] + openingLimits(conditions))]
            }
            return shape.groups.indices.filter { shape.groups[$0].tiles.contains(conditions.winningTile) }.compactMap { index in
                evaluate(shape, winningGroup: index, concealed: concealed, melds: melds,
                         all: all, hidden: hidden, conditions: conditions)
            }
        }.max { ($0.base, $0.yakuman.count, $0.hanLines.reduce(0) { $0 + $1.value }, $0.fu)
            < ($1.base, $1.yakuman.count, $1.hanLines.reduce(0) { $0 + $1.value }, $1.fu) }
    }

    private static func openingLimits(_ conditions: Conditions) -> [RegionalPattern] {
        switch conditions.opening {
        case .heaven: [.heavenlyWin]
        case .earth: [.earthlyWin]
        default: []
        }
    }

    private static func score(_ shape: RegionalHand, winningGroup: Int?, yakuman: [RegionalPattern]) -> Score {
        Score(shape: shape, winningGroup: winningGroup, hanLines: yakuman.map { .init($0, 1) },
              fu: 0, base: 8_000 * yakuman.count, yakuman: yakuman)
    }

    private static func evaluate(_ shape: RegionalHand, winningGroup: Int, concealed: [TileKind], melds: [Meld],
                                 all: [TileKind], hidden: Bool, conditions: Conditions) -> Score? {
        let marked = shape.groups.enumerated().map { index, group in
            SetGroup(kind: group.kind, tiles: group.tiles,
                     hidden: index != winningGroup || conditions.selfDraw, quad: false)
        } + melds.map { meld in
            SetGroup(kind: meld.kind.isChow ? .sequence : .triplet, tiles: meld.tiles.map(\.kind),
                     hidden: meld.kind == .concealedKong, quad: meld.kind.isKong)
        }
        let sequences = marked.filter { $0.kind == .sequence }
        let triplets = marked.filter { $0.kind == .triplet }
        let quads = triplets.count(where: \.quad)
        let darkTriplets = triplets.count(where: \.hidden)
        let winds = triplets.count { $0.tiles[0].suit == .wind }
        let dragons = triplets.count { $0.tiles[0].suit == .dragon }
        let pair = marked.first { $0.kind == .pair }?.tiles.first
        let values = [TileKind(.wind, conditions.seatWind.id + 1), TileKind(.wind, conditions.roundWind.id + 1)]
        func isValue(_ kind: TileKind) -> Bool { kind.suit == .dragon || values.contains(kind) }
        let startKinds = sequences.map { $0.tiles[0] }
        let setsWithEnds = marked.allSatisfy { $0.tiles.contains(where: \.isTerminalOrHonor) }
        let honors = all.contains { $0.suit.isHonor }
        let anyTerminal = all.contains(where: \.isTerminal)
        let numberedSuits = Set(all.filter { $0.suit.isNumbered }.map(\.suit))

        var limits = openingLimits(conditions)
        if all.allSatisfy({ ($0.suit == .bamboo && [2, 3, 4, 6, 8].contains($0.rank)) || $0 == TileKind(.dragon, 2) }) {
            limits.append(.riichiAllGreen)
        }
        if darkTriplets == 4 { limits.append(.concealedPungs) }
        if quads == 4 { limits.append(.fourKongs) }
        if all.allSatisfy(\.isTerminal) { limits.append(.allTerminals) }
        if all.allSatisfy({ $0.suit.isHonor }) { limits.append(.allHonors) }
        if dragons == 3 { limits.append(.bigDragons) }
        if winds == 4 { limits.append(.bigWinds) }
        else if winds == 3, pair?.suit == .wind { limits.append(.smallWinds) }
        if melds.isEmpty, RegionalHand.isNineGates(concealed, winningTile: conditions.winningTile, requiresNineSidedWait: false) {
            limits.append(.nineGates)
        }
        if !limits.isEmpty { return score(shape, winningGroup: winningGroup, yakuman: limits) }

        let wait = shape.groups[winningGroup]
        let edge = wait.kind == .sequence && ((wait.tiles[0].rank == 1 && conditions.winningTile.rank == 3)
            || (wait.tiles[0].rank == 7 && conditions.winningTile.rank == 7))
        let waitFu = wait.kind == .pair || edge || (wait.kind == .sequence && wait.tiles[1] == conditions.winningTile) ? 2 : 0
        let pinfu = hidden && sequences.count == 4 && waitFu == 0 && pair.map(isValue) == false
        var lines: [RegionalScoreLine] = []
        if conditions.readyHan == 2 { lines.append(.init(.riichiDoubleReady, 2)) }
        else if conditions.readyHan == 1 { lines.append(.init(.riichiReady, 1)) }
        if conditions.ippatsu { lines.append(.init(.riichiIppatsu, 1)) }
        if hidden, conditions.selfDraw { lines.append(.init(.noCallsSelfDraw, 1)) }
        if pinfu { lines.append(.init(.riichiPinfu, 1)) }
        if all.allSatisfy({ !$0.isTerminalOrHonor }) { lines.append(.init(.noTerminals, 1)) }
        if conditions.robbedQuad { lines.append(.init(.robbingKong, 1)) }
        if conditions.afterQuad { lines.append(.init(.afterKong, 1)) }
        if conditions.finalDraw { lines.append(.init(.lastDraw, 1)) }
        if conditions.finalDiscard { lines.append(.init(.lastDiscard, 1)) }
        if dragons > 0 { lines.append(.init(.dragonPungs, dragons)) }
        if triplets.contains(where: { $0.tiles[0] == values[0] }) { lines.append(.init(.seatWind, 1)) }
        if triplets.contains(where: { $0.tiles[0] == values[1] }) { lines.append(.init(.prevailingWind, 1)) }

        if hidden {
            let twinSequences = Dictionary(grouping: startKinds, by: { $0 }).values.reduce(0) { $0 + $1.count / 2 }
            if twinSequences == 2 { lines.append(.init(.twoIdenticalSequencesTwice, 3)) }
            else if twinSequences == 1 { lines.append(.init(.twoIdenticalSequences, 1)) }
        }
        if shape.form == .sevenPairs { lines.append(.init(.sevenPairs, 2)) }
        if triplets.count == 4 { lines.append(.init(.allPungs, 2)) }
        if darkTriplets == 3 { lines.append(.init(.threeConcealedPungs, 2)) }
        if quads == 3 { lines.append(.init(.threeKongs, 2)) }
        if dragons == 2, pair?.suit == .dragon { lines.append(.init(.smallDragons, 2)) }
        if hasThreeSuits(startKinds) { lines.append(.init(.threeSimilarSequences, hidden ? 2 : 1)) }
        if hasThreeSuits(triplets.map { $0.tiles[0] }) { lines.append(.init(.threeSimilarTriplets, 2)) }
        if numberedSuits.contains(where: { suit in [1, 4, 7].allSatisfy { startKinds.contains(TileKind(suit, $0)) } }) {
            lines.append(.init(.nineTileStraight, hidden ? 2 : 1))
        }
        if anyTerminal, honors, all.allSatisfy(\.isTerminalOrHonor) { lines.append(.init(.mixedTerminalsAndHonors, 2)) }
        else if setsWithEnds, !sequences.isEmpty {
            lines.append(honors ? .init(.mixedOutside, hidden ? 2 : 1) : .init(.pureOutside, hidden ? 3 : 2))
        }
        if numberedSuits.count == 1 {
            lines.append(honors ? .init(.halfFlush, hidden ? 3 : 2) : .init(.fullFlush, hidden ? 6 : 5))
        }

        let fu = shape.form == .sevenPairs ? 25 : minipoints(marked, conditions: conditions, hidden: hidden,
                                                             pairValue: pair.map(isValue) == true, pinfu: pinfu, waitFu: waitFu)
        if !lines.isEmpty {
            let markedTiles = all + Array(repeating: SanmaScoring.north, count: conditions.northExtras)
            let dora = conditions.dora.reduce(0) { count, tile in count + markedTiles.count(where: { $0 == tile }) }
            let ura = conditions.uraDora.reduce(0) { count, tile in count + markedTiles.count(where: { $0 == tile }) }
            if dora > 0 { lines.append(.init(.riichiDora, dora)) }
            if ura > 0 { lines.append(.init(.riichiUraDora, ura)) }
            if conditions.northExtras > 0 { lines.append(.init(.sanmaNorthDora, conditions.northExtras)) }
            if conditions.redFives > 0 { lines.append(.init(.sanmaRedDora, conditions.redFives)) }
        }
        let handBase = lines.isEmpty ? 0 : base(han: lines.reduce(0) { $0 + $1.value }, fu: fu,
                                               roundsUpToMangan: !conditions.isSanma)
        if conditions.opening == .man, hidden, handBase < 2_000 {
            return Score(shape: shape, winningGroup: winningGroup,
                         hanLines: [.init(.humanWin, 5)], fu: 0, base: 2_000)
        }
        guard handBase > 0 else { return nil }
        return Score(shape: shape, winningGroup: winningGroup, hanLines: lines, fu: fu, base: handBase)
    }

    private static func hasThreeSuits(_ marks: [TileKind]) -> Bool {
        Dictionary(grouping: marks.filter { $0.suit.isNumbered }, by: \.rank)
            .values.contains { Set($0.map(\.suit)).count == 3 }
    }

    private static func minipoints(_ groups: [SetGroup], conditions: Conditions, hidden: Bool,
                                   pairValue: Bool, pinfu: Bool, waitFu: Int) -> Int {
        if pinfu && conditions.selfDraw { return 20 }
        let pair = groups.first { $0.kind == .pair }?.tiles.first
        let doubleWind = conditions.seatWind == conditions.roundWind && pair == TileKind(.wind, conditions.seatWind.id + 1)
        let pairFu = pairValue ? (conditions.isSanma && doubleWind ? 4 : 2) : 0
        var total = 20 + waitFu + pairFu
        if conditions.selfDraw { total += 2 }
        else if hidden { total += 10 }
        for group in groups where group.kind == .triplet {
            total += 2 * (group.tiles[0].isTerminalOrHonor ? 2 : 1) * (group.hidden ? 2 : 1) * (group.quad ? 4 : 1)
        }
        return max(30, (total + 9) / 10 * 10)
    }

    static func base(han: Int, fu: Int, roundsUpToMangan: Bool = true) -> Int {
        switch han {
        case 13...: 8_000
        case 11...12: 6_000
        case 8...10: 4_000
        case 6...7: 3_000
        case 5: 2_000
        default:
            switch fu << (han + 2) {
            case 1_920 where roundsUpToMangan: 2_000
            case let value: min(2_000, value)
            }
        }
    }

    static func transfers(base: Int, winner: Seat, source: Seat?, dealer: Seat, honba: Int,
                          pot: Int, liabilities: [Seat]) -> [Int] {
        let opponents = Seat.allCases.filter { $0 != winner }
        var transfers = Array(repeating: 0, count: Seat.allCases.count)
        func payment(_ amount: Int, by payer: Seat) {
            let rounded = (amount + 99) / 100 * 100
            transfers[payer.id] -= rounded
            transfers[winner.id] += rounded
        }
        let ronMultiplier = winner == dealer ? 6 : 4
        let ordinary = base - liabilities.count * 8_000
        if let source {
            payment(ordinary * ronMultiplier + honba * 300, by: source)
            for feeder in liabilities {
                payment(4_000 * ronMultiplier, by: source)
                payment(4_000 * ronMultiplier, by: feeder)
            }
        } else {
            for feeder in liabilities { payment(8_000 * ronMultiplier, by: feeder) }
            if ordinary == 0, liabilities.count == 1, let feeder = liabilities.first {
                payment(honba * 300, by: feeder)
            } else {
                for payer in opponents {
                    let share = winner == dealer || payer == dealer ? 2 : 1
                    payment(ordinary * share + honba * 100, by: payer)
                }
            }
        }
        transfers[winner.id] += pot
        return transfers
    }

    static func notenTransfers(tenpai: Set<Seat>) -> [Int] {
        let count = tenpai.count
        guard count > 0, count < Seat.allCases.count else { return Array(repeating: 0, count: Seat.allCases.count) }
        return Seat.allCases.map { tenpai.contains($0) ? 3_000 / count : -3_000 / (Seat.allCases.count - count) }
    }

    static func uma(for scores: [Int]) -> [Int] {
        let order = Seat.allCases.sorted { scores[$0.id] > scores[$1.id] }
        let adjustments = [15_000, 5_000, -5_000, -15_000]
        var totals = Array(repeating: 0, count: Seat.allCases.count)
        var index = 0
        while index < order.count {
            let score = scores[order[index].id]
            let end = order[index...].firstIndex { scores[$0.id] != score } ?? order.endIndex
            let average = adjustments[index..<end].reduce(0, +) / (end - index)
            for seat in order[index..<end] { totals[seat.id] = average }
            index = end
        }
        return totals
    }
}
