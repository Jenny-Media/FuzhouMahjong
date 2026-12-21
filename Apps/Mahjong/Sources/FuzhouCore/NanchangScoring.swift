struct NanchangRound: Codable, Equatable, Sendable {
    let upperIndicator: TileKind
    let lowerIndicator: TileKind

    var upperKinds: [TileKind] { [upperIndicator, NanchangScoring.successor(of: upperIndicator)] }
    var lowerKinds: [TileKind] { [lowerIndicator, NanchangScoring.successor(of: lowerIndicator)] }

    init(_ upperIndicator: TileKind, _ lowerIndicator: TileKind) {
        self.upperIndicator = upperIndicator
        self.lowerIndicator = lowerIndicator
    }
}

/// Tongcheng's upper/lower Jing table, with wildcards available without a prior Jing discard.
enum NanchangScoring {
    struct Score {
        let shape: RegionalHand
        let lines: [RegionalScoreLine]
        let transfers: [Int]
        let winningGroup: Int?
    }

    private static let winds = (1...4).map { TileKind(.wind, $0) }
    private static let dragons = (1...3).map { TileKind(.dragon, $0) }
    private static let honors = winds + dragons
    static let honorChows = winds.indices.map { skip in winds.indices.filter { $0 != skip }.map { winds[$0] } } + [dragons]

    private static let spreadRanks = (0..<512).compactMap { mask -> [Int]? in
        guard mask & (mask << 1) == 0, mask & (mask << 2) == 0 else { return nil }
        return (1...9).filter { mask & (1 << ($0 - 1)) != 0 }
    }

    static func successor(of indicator: TileKind) -> TileKind {
        TileKind(indicator.suit, indicator.rank % indicator.suit.rankCount + 1)
    }

    static func jingValue(_ tiles: [TileKind], kinds: [TileKind]) -> Int {
        tiles.reduce(0) { sum, tile in
            sum + (tile == kinds[0] ? 2 : tile == kinds[1] ? 1 : 0)
        }
    }

    static func jingTransfers(racks: [[TileKind]], melds: [[Meld]], kinds: [TileKind],
                              reason: RegionalScoreTransfer.Reason) -> [RegionalScoreTransfer] {
        let values = racks.indices.map { seat in
            let exposed = melds[seat].filter { meld in
                !meld.kind.isKong || meld.tiles.first.map { !kinds.contains($0.kind) } == true
            }
            return jingValue(racks[seat] + exposed.flatMap { $0.tiles.map(\.kind) }, kinds: kinds)
        }
        let soleOwner = values.count(where: { $0 > 0 }) == 1
        let kongValues = melds.map { rack in
            rack.reduce(0) { sum, meld in
                guard meld.kind.isKong else { return sum }
                // A four-Jing kong pays its own fixed award.
                if let first = meld.tiles.first, kinds.contains(first.kind) { return sum }
                return sum + (meld.kind == .concealedKong ? 2 : 1)
            }
        }
        return Seat.allCases.flatMap { first in
            Seat.allCases.dropFirst(first.id + 1).compactMap { second in
                let difference = values[first.id] + kongValues[first.id] - values[second.id] - kongValues[second.id]
                guard difference != 0 else { return nil }
                let receiver = difference > 0 ? first : second
                let payer = difference > 0 ? second : first
                let multiplier = (values[receiver.id] > 5 ? 2 : 1)
                    * (soleOwner && values[receiver.id] > 0 ? 2 : 1)
                return RegionalScoreTransfer(payer: payer, receiver: receiver,
                                             amount: abs(difference) * multiplier, reason: reason)
            }
        }
    }

    static func best(concealed: [TileKind], melds: [Meld], wildcards: Set<TileKind>, otherSeatsHaveJing: Bool,
                     winner: Seat, dealer: Seat, context: RegionalWinContext) -> Score? {
        let sets = 4 - melds.count
        let natural = candidates(concealed, sets: sets, melds: melds, wildcards: [])
        let possible = concealed.contains(where: wildcards.contains)
            ? natural + candidates(concealed, sets: sets, melds: melds, wildcards: wildcards)
            : natural
        // The final tile is appended by the table and is the one being offered for the win.
        let waits = jingWaits(concealed: Array(concealed.dropLast()), sets: sets, wildcards: wildcards,
                              allPungsPossible: melds.allSatisfy { !$0.kind.isChow })
        let waitingPatterns = Set(waits.map(\.pattern))
        let normalScores = possible.compactMap { candidate -> Score? in
            let isNatural = candidate.groups.allSatisfy { $0.wildcardFaces?.isEmpty != false }
            // A wait that needs a Jing for the pair is self-draw only. A printed-face win remains legal.
            if !context.selfDraw, waitingPatterns.contains(candidate.pattern), !isNatural { return nil }
            return score(candidate, natural: isNatural, jingWait: false, winningGroup: nil,
                         otherSeatsHaveJing: otherSeatsHaveJing, winner: winner, dealer: dealer, context: context)
        }
        let waitScores = context.selfDraw ? waits.map { wait in
            score(wait.completing(with: context.winningTile),
                  natural: natural.contains { $0.pattern == wait.pattern },
                  jingWait: true, winningGroup: wait.groups.count - 1,
                  otherSeatsHaveJing: otherSeatsHaveJing, winner: winner, dealer: dealer, context: context)
        } : []
        return (normalScores + waitScores).max { $0.transfers[winner.id] < $1.transfers[winner.id] }
    }

    private struct Candidate {
        let pattern: RegionalPattern
        let multiplier: Int
        let form: RegionalHand.Form
        let groups: [RegionalHand.Group]

        func completing(with tile: TileKind) -> Candidate {
            let rest = Array(groups.dropLast())
            guard let jing = groups.last?.tiles.first else { return self }
            let pair = RegionalHand.Group(kind: .pair, tiles: [jing, tile], wildcardFaces: jing == tile ? nil : [0: tile])
            return Candidate(pattern: pattern, multiplier: multiplier, form: form, groups: rest + [pair])
        }
    }

    private static func candidates(_ tiles: [TileKind], sets: Int, melds: [Meld],
                                   wildcards: Set<TileKind>) -> [Candidate] {
        var result: [Candidate] = []
        if let groups = WildcardHand.groups(tiles, wildcards: wildcards, sets: sets,
                                            using: .nanchang, showsSubstitutions: true) {
            result.append(Candidate(pattern: .standardWin, multiplier: 1, form: .regular, groups: groups))
        }
        if melds.allSatisfy({ !$0.kind.isChow }),
           let groups = WildcardHand.groups(tiles, wildcards: wildcards, sets: sets,
                                            using: .pungs, showsSubstitutions: true) {
            result.append(Candidate(pattern: .allPungs, multiplier: 4, form: .regular, groups: groups))
        }
        if melds.isEmpty, let groups = pairs(tiles, wildcards: wildcards) {
            result.append(Candidate(pattern: .sevenPairs, multiplier: 2, form: .sevenPairs, groups: groups))
        }
        if melds.isEmpty {
            for sevenStars in [true, false] {
                if let group = spread(tiles, wildcards: wildcards, requiresAllHonors: sevenStars) {
                    result.append(Candidate(pattern: sevenStars ? .nanchangSevenStars : .nanchangThirteenBroken,
                                            multiplier: sevenStars ? 4 : 2, form: .regular, groups: [group]))
                    break
                }
            }
        }
        return result
    }

    private static func pairs(_ tiles: [TileKind], wildcards: Set<TileKind>) -> [RegionalHand.Group]? {
        var wild = tiles.filter(wildcards.contains).sorted()
        let byKind = Dictionary(grouping: tiles.filter { !wildcards.contains($0) }, by: { $0 })
        var result: [RegionalHand.Group] = []
        for face in byKind.keys.sorted() {
            let count = byKind[face, default: []].count
            result += (0..<(count / 2)).map { _ in .init(kind: .pair, tiles: [face, face]) }
            if count % 2 != 0 {
                guard let jing = wild.popLast() else { return nil }
                result.append(.init(kind: .pair, tiles: [face, jing], wildcardFaces: [1: face]))
            }
        }
        while let first = wild.popLast() {
            guard let second = wild.popLast() else { return nil }
            result.append(.init(kind: .pair, tiles: [first, second], wildcardFaces: first == second ? nil : [1: first]))
        }
        return result
    }

    private static func jingWaits(concealed: [TileKind], sets: Int, wildcards: Set<TileKind>,
                                  allPungsPossible: Bool) -> [Candidate] {
        let templates: [(RegionalPattern, Int, WildcardHand.Sets)] = allPungsPossible
            ? [(.standardWin, 1, .nanchang), (.allPungs, 4, .pungs)]
            : [(.standardWin, 1, .nanchang)]
        var waits: [Candidate] = []
        for jing in Set(concealed).intersection(wildcards).sorted() {
            var remainder = concealed
            guard let index = remainder.firstIndex(of: jing) else { continue }
            remainder.remove(at: index)
            let pair = RegionalHand.Group(kind: .pair, tiles: [jing])
            if sets == 4, let groups = pairs(remainder, wildcards: wildcards) {
                waits.append(Candidate(pattern: .sevenPairs, multiplier: 2, form: .sevenPairs, groups: groups + [pair]))
            }
            for (pattern, multiplier, template) in templates {
                if let groups = WildcardHand.groups(remainder, wildcards: wildcards, sets: sets, needsPair: false,
                                                    using: template, showsSubstitutions: true) {
                    waits.append(Candidate(pattern: pattern, multiplier: multiplier, form: .regular, groups: groups + [pair]))
                }
            }
        }
        return waits
    }

    private static func spread(_ tiles: [TileKind], wildcards: Set<TileKind>,
                               requiresAllHonors: Bool) -> RegionalHand.Group? {
        guard tiles.count == 14 else { return nil }
        var fixed: [TileKind] = []
        var wild: [TileKind] = []
        for tile in tiles.sorted() {
            if !wildcards.contains(tile) || (requiresAllHonors && tile.suit.isHonor && !fixed.contains(tile)) {
                fixed.append(tile)
            } else {
                wild.append(tile)
            }
        }
        let fixedFaces = Set(fixed)
        guard fixed.count == fixedFaces.count,
              !requiresAllHonors || honors.allSatisfy(fixedFaces.contains) else { return nil }
        var choices = honors.filter { !fixedFaces.contains($0) }
        for suit in [Suit.characters, .circles, .bamboo] {
            let ranks = Set(fixed.filter { $0.suit == suit }.map(\.rank))
            guard let extensionRanks = spreadRanks.filter({ ranks.isSubset(of: $0) }).max(by: { $0.count < $1.count })
            else { return nil }
            choices += extensionRanks.filter { !ranks.contains($0) }.map { TileKind(suit, $0) }
        }
        guard choices.count >= wild.count else { return nil }
        let representation = Dictionary(uniqueKeysWithValues: zip(wild, choices).enumerated().compactMap {
            index, faces in faces.0 == faces.1 ? nil : (fixed.count + index, faces.1)
        })
        return RegionalHand.Group(kind: .special, tiles: fixed + wild,
                                  wildcardFaces: representation.isEmpty ? nil : representation)
    }

    private static func score(_ candidate: Candidate, natural: Bool, jingWait: Bool, winningGroup: Int?,
                              otherSeatsHaveJing: Bool, winner: Seat, dealer: Seat,
                              context: RegionalWinContext) -> Score {
        var lines = [RegionalScoreLine(candidate.pattern, candidate.multiplier)]
        if natural {
            lines.append(.init(otherSeatsHaveJing ? .nanchangGerman : .nanchangDoubleGerman, otherSeatsHaveJing ? 2 : 4))
        }
        if jingWait { lines.append(.init(.nanchangJingWait, 2)) }
        if context.opening == .dealerDeal && context.selfDraw {
            lines.append(.init(.heavenlyWin, 20))
        } else if context.opening == .firstDiscard && !context.selfDraw {
            lines.append(.init(.earthlyWin, 20))
        } else if context.selfDraw {
            lines.append(.init(.selfDraw, 2))
        }
        if context.selfDraw && context.kongChain > 0 { lines.append(.init(.afterKong, 2)) }
        if context.robbedKong { lines.append(.init(.robbingKong, 2)) }
        let base = lines.reduce(1) { $0 * $1.value }
        let bonus = natural || jingWait ? 5 : 0
        var transfers = Seat.allCases.map { seat -> Int in
            guard seat != winner else { return 0 }
            let dealerBoost = seat == dealer || winner == dealer ? 2 : 1
            let activePayer = context.source == seat && context.opening != .firstDiscard
            let discardBoost = activePayer && !context.robbedKong ? 2 : 1
            let paysSupplement = context.selfDraw || context.robbedKong || seat == context.source
            return -(base * dealerBoost * discardBoost + (paysSupplement ? bonus : 0))
        }
        transfers[winner.id] = -transfers.reduce(0, +)
        return Score(shape: RegionalHand(form: candidate.form, groups: candidate.groups), lines: lines,
                     transfers: transfers, winningGroup: winningGroup)
    }
}
