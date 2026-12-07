import Foundation

/// One concrete interpretation of a hand from an edition-specific list.
/// Different suit or rank choices are represented by separate entries with the same hand ID.
struct ListedMahjongHand: Codable, Equatable, Sendable {
    enum Face: Codable, Hashable, Sendable, Comparable {
        case tile(TileKind)
        case anyFlower

        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            let code = try box.decode(String.self)
            guard let face = Self(code: code) else {
                throw DecodingError.dataCorruptedError(in: box, debugDescription: "Unknown tile code")
            }
            self = face
        }

        init?(code: String) {
            if code == "F" {
                self = .anyFlower
                return
            }
            if let index = Self.winds.firstIndex(of: code) {
                self = .tile(TileKind(.wind, index + 1))
                return
            }
            if let index = Self.dragons.firstIndex(of: code) {
                self = .tile(TileKind(.dragon, index + 1))
                return
            }
            if let codeSuit = code.first, let suit = Self.suits[codeSuit],
               let rank = Int(code.dropFirst()), (1...suit.rankCount).contains(rank) {
                self = .tile(TileKind(suit, rank))
                return
            }
            return nil
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.singleValueContainer()
            let code: String
            switch self {
            case .anyFlower: code = "F"
            case .tile(let tile):
                if tile.suit == .wind { code = Self.winds[tile.rank - 1] }
                else if tile.suit == .dragon { code = Self.dragons[tile.rank - 1] }
                else if let suit = Self.suits.first(where: { $0.value == tile.suit }) {
                    code = "\(suit.key)\(tile.rank)"
                } else {
                    throw EncodingError.invalidValue(tile, .init(codingPath: box.codingPath, debugDescription: "Unknown tile code"))
                }
            }
            try box.encode(code)
        }

        private static let suits: [Character: Suit] = ["C": .characters, "D": .circles, "B": .bamboo, "F": .flower, "S": .season]
        private static let winds = ["E", "S", "W", "N"]
        private static let dragons = ["RD", "GD", "WD"]

        static func < (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.tile(let first), .tile(let second)): return first < second
            case (.tile, .anyFlower): return true
            case (.anyFlower, _): return false
            }
        }
    }

    struct Group: Codable, Equatable, Hashable, Sendable {
        let faces: [Face]
        let canExpose: Bool
        let allowsJokers: Bool
        var replacementKong: Bool? = nil

        var isIdentical: Bool { Set(faces).count == 1 }
    }

    let handID: String
    let points: Int
    enum Shape: String, Codable, Sendable { case regular, concealedPungs }

    let groups: [Group]
    let requiresConcealed: Bool
    var jokerlessBonus: Bool? = nil
    var shape: Shape? = nil
    var declaredLimit: Int? = nil
    var wrightPattersonDoubles: WrightPattersonHandDoubles? = nil

    var count: Int { groups.reduce(0) { $0 + $1.faces.count - ($1.replacementKong == true ? 1 : 0) } }

    var earnsJokerlessBonus: Bool { jokerlessBonus != false && groups.contains(where: \.allowsJokers) }
}

public struct ListedMahjongHandList: Codable, Equatable, Sendable {
    static let maximumHands = 12_000

    public enum Edition: String, Codable, Sendable {
        case nationalMahJonggLeague, wrightPatterson
    }

    public let edition: Edition
    public let printing: String
    let hands: [ListedMahjongHand]
    var wrightPattersonPoints: WrightPattersonPointTable? = nil
    private let authored: (literalCount: Int, templates: [ListedMahjongHandImport.Template])?

    init(edition: Edition, printing: String, hands: [ListedMahjongHand],
         wrightPattersonPoints: WrightPattersonPointTable? = nil,
         authored: (literalCount: Int, templates: [ListedMahjongHandImport.Template])? = nil) {
        self.edition = edition
        self.printing = printing
        self.hands = hands
        self.wrightPattersonPoints = wrightPattersonPoints
        self.authored = authored
    }

    private enum CodingKeys: String, CodingKey { case edition, printing, hands, wrightPattersonPoints, handTemplates }

    public init(from decoder: Decoder) throws {
        self = try ListedMahjongHandImport(from: decoder).expanded()
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(edition, forKey: .edition)
        try values.encode(printing, forKey: .printing)
        try values.encodeIfPresent(wrightPattersonPoints, forKey: .wrightPattersonPoints)
        if let authored {
            try values.encode(authored.templates, forKey: .handTemplates)
            if authored.literalCount > 0 { try values.encode(Array(hands.prefix(authored.literalCount)), forKey: .hands) }
        } else {
            try values.encode(hands, forKey: .hands)
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.edition == rhs.edition && lhs.printing == rhs.printing && lhs.hands == rhs.hands
            && lhs.wrightPattersonPoints == rhs.wrightPattersonPoints
    }

    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 4_000_000 else { throw Invalid.listSize }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    public enum Invalid: Error, Equatable {
        case missingPrinting
        case listSize
        case pointsTable
        case template(Int)
        case hand(Int)
        case group(hand: Int, group: Int)
        case conflictingPoints(String)
    }

    /// Checks incoming edition data before any game uses it. This is format validation.
    func validate() throws {
        guard !printing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, printing.count <= 80 else {
            throw Invalid.missingPrinting
        }
        guard (1...Self.maximumHands).contains(hands.count) else { throw Invalid.listSize }
        if edition == .wrightPatterson {
            guard wrightPattersonPoints?.isValid == true else { throw Invalid.pointsTable }
        } else if wrightPattersonPoints != nil {
            throw Invalid.pointsTable
        }
        var known: [String: (Int, Bool, Bool, Int?, WrightPattersonHandDoubles?)] = [:]
        for (handIndex, hand) in hands.enumerated() {
            guard !hand.handID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  hand.handID.count <= 80, (0...100_000).contains(hand.points),
                  edition == .wrightPatterson || (hand.points > 0 && hand.shape == nil && hand.declaredLimit == nil),
                  hand.declaredLimit.map({ (1...100_000).contains($0) }) ?? true,
                  hand.wrightPattersonDoubles.map({ edition == .wrightPatterson && $0.isValid }) ?? true,
                  hand.shape != .concealedPungs || hand.requiresConcealed,
                  hand.shape == nil ? hand.count == 14 : hand.groups.isEmpty else {
                throw Invalid.hand(handIndex)
            }
            let scoring = (hand.points, hand.requiresConcealed, hand.jokerlessBonus ?? true,
                           hand.declaredLimit, hand.wrightPattersonDoubles)
            if let prior = known[hand.handID], prior != scoring {
                throw Invalid.conflictingPoints(hand.handID)
            }
            known[hand.handID] = scoring
            for (groupIndex, group) in hand.groups.enumerated() {
                func tileExists(_ face: ListedMahjongHand.Face) -> Bool {
                    switch face {
                    case .tile(let tile):
                        return tile.suit.rawValue <= Suit.dragon.rawValue && (1...tile.suit.rankCount).contains(tile.rank)
                    case .anyFlower:
                        return edition == .nationalMahJonggLeague
                    }
                }
                let eligibleCount = edition == .nationalMahJonggLeague ? 1...6 : 1...5
                guard eligibleCount.contains(group.faces.count), group.faces.allSatisfy(tileExists),
                      !group.canExpose || !hand.requiresConcealed,
                      group.replacementKong != true || edition == .wrightPatterson && group.faces.count == 4 && group.isIdentical,
                      !group.allowsJokers || edition == .nationalMahJonggLeague
                        && group.faces.count >= 3 && group.isIdentical else {
                    throw Invalid.group(hand: handIndex, group: groupIndex)
                }
                if edition == .nationalMahJonggLeague && group.canExpose
                    && (group.faces.count < 3 || !group.isIdentical) {
                    throw Invalid.group(hand: handIndex, group: groupIndex)
                }
            }
        }
    }
}

enum ListedMahjongMatcher {
    typealias Face = ListedMahjongHand.Face

    struct OpenGroup {
        let tiles: [Tile]
        let representations: [Tile.ID: TileKind]
        var isConcealed: Bool = false
        var takesReplacement: Bool = false
    }

    struct Match {
        let hand: ListedMahjongHand
        let groups: [[Tile]]
        let groupsToMatch: [ListedMahjongHand.Group]
    }

    struct Progress {
        let kept: Set<Tile.ID>
        let missing: Int
        let missingNaturals: Int
    }

    private struct RackAvailability {
        // Imported hand definitions use exact numbered and honor tiles and one shared flower code.
        private static let flowerSlot = Suit.allCases.count * 9
        private var counts = Array(repeating: 0, count: flowerSlot + 1)
        private var jokers = 0

        init(_ tiles: [Tile], joker: TileKind?) {
            for tile in tiles {
                if tile.kind == joker { jokers += 1 }
                else { counts[Self.slot(for: tile.kind)] += 1 }
            }
        }

        func shortfall(in groups: [ListedMahjongHand.Group]) -> (missing: Int, naturals: Int) {
            var counts = counts
            var missingNaturals = 0
            var jokerSlots = 0
            for allowsJokers in [false, true] {
                for group in groups where group.allowsJokers == allowsJokers {
                    for face in group.faces {
                        let slot = switch face {
                        case .tile(let kind): Self.slot(for: kind)
                        case .anyFlower: Self.flowerSlot
                        }
                        if counts[slot] > 0 { counts[slot] -= 1 }
                        else if allowsJokers { jokerSlots += 1 }
                        else { missingNaturals += 1 }
                    }
                }
            }
            return (missingNaturals + max(0, jokerSlots - jokers), missingNaturals)
        }

        private static func slot(for tile: TileKind) -> Int {
            if tile.suit == .flower || tile.suit == .season { return flowerSlot }
            return tile.suit.rawValue * 9 + tile.rank - 1
        }
    }

    static func nearestHand(_ rack: [Tile], open: [OpenGroup], list: ListedMahjongHandList, joker: TileKind?)
        -> (hand: ListedMahjongHand, progress: Progress)? {
        let available = RackAvailability(rack, joker: joker)
        let concealed = open.allSatisfy(\.isConcealed)
        var best: (hand: ListedMahjongHand, rank: (Int, Int, Int))?
        for hand in list.hands where hand.shape == nil && (!hand.requiresConcealed || concealed) {
            assignExposures(in: hand, after: open, joker: joker) { remaining in
                let shortfall = available.shortfall(in: remaining)
                let rank = (shortfall.missing, shortfall.naturals, -(hand.declaredLimit ?? hand.points))
                if best.map({ rank < $0.rank }) ?? true { best = (hand, rank) }
                return shortfall.missing == 0
            }
        }
        guard let hand = best?.hand, let kept = progress(toward: hand, with: rack, open: open, joker: joker) else { return nil }
        return (hand, kept)
    }

    static func progress(toward hand: ListedMahjongHand, with rack: [Tile], open: [OpenGroup], joker: TileKind?) -> Progress? {
        guard hand.shape == nil, !hand.requiresConcealed || open.allSatisfy(\.isConcealed) else { return nil }
        let rackNaturals = rack.filter { $0.kind != joker }
        let rackJokers = rack.filter { $0.kind == joker }
        var best: Progress?
        assignExposures(in: hand, after: open, joker: joker) { remaining in
            var naturals = rackNaturals
            var jokers = rackJokers
            var kept: Set<Tile.ID> = []
            var missing = 0
            var missingNaturals = 0
            for allowsJokers in [false, true] {
                let faces = remaining.filter { $0.allowsJokers == allowsJokers }.flatMap(\.faces).sorted()
                for face in faces {
                    if let index = naturals.firstIndex(where: { matches($0.kind, face: face) }) {
                        kept.insert(naturals.remove(at: index).id)
                    } else if allowsJokers, let tile = jokers.popLast() {
                        kept.insert(tile.id)
                    } else {
                        missing += 1
                        if !allowsJokers { missingNaturals += 1 }
                    }
                }
            }
            if best.map({ (missing, missingNaturals) < ($0.missing, $0.missingNaturals) }) ?? true {
                best = Progress(kept: kept, missing: missing, missingNaturals: missingNaturals)
            }
            return missing == 0
        }
        return best
    }

    static func best(_ tiles: [Tile], open: [OpenGroup], list: ListedMahjongHandList, joker: TileKind?,
                     selfDraw: Bool = true, score: ((Match) -> Int)? = nil) -> Match? {
        // Wright-Patterson's declared kongs use a replacement tile. NMJL counts every physical tile.
        let replacements = open.count(where: \.takesReplacement)
        guard tiles.count + open.reduce(0, { $0 + $1.tiles.count }) - replacements == 14 else { return nil }
        let naturals = tiles.filter { $0.kind != joker }
        let jokers = tiles.filter { $0.kind == joker }
        let available = RackAvailability(tiles, joker: joker)
        var best: (value: Int, match: Match)?
        let jokerless = jokers.isEmpty && !open.contains { $0.tiles.contains { $0.kind == joker } }
        for hand in list.hands {
            let listedValue = if list.edition == .wrightPatterson { hand.declaredLimit ?? hand.points }
                else { hand.points * (jokerless && hand.earnsJokerlessBonus ? 2 : 1) }
            if score == nil, let best, best.value >= listedValue { continue }
            if hand.requiresConcealed {
                guard !open.contains(where: { !$0.isConcealed }),
                      list.edition != .wrightPatterson || selfDraw else { continue }
            }

            func consider(_ groups: [[Tile]], definitions: [ListedMahjongHand.Group]) {
                let match = Match(hand: hand, groups: groups, groupsToMatch: definitions)
                let value = score?(match) ?? listedValue
                if best.map({ value > $0.value }) ?? true { best = (value, match) }
            }

            if let shape = hand.shape {
                for groups in naturalGroups(tiles, exposed: open, shape: shape) {
                    consider(groups, definitions: [])
                }
            } else {
                assignExposures(in: hand, after: open, joker: joker) { remaining in
                    guard available.shortfall(in: remaining).missing == 0,
                          let fit = fit(naturals: naturals, jokers: jokers, to: remaining) else { return false }
                    consider(fit, definitions: remaining)
                    return score == nil
                }
            }
        }
        return best?.match
    }

    /// Checks the shape and number of exposures without revealing anything about a hidden rack.
    static func admitsOpenGroups(_ open: [OpenGroup], list: ListedMahjongHandList, joker: TileKind?) -> Bool {
        list.hands.contains { hand in
            if hand.requiresConcealed && open.contains(where: { !$0.isConcealed }) { return false }
            if hand.shape == .regular { return open.count <= 4 }
            return assignExposures(in: hand, after: open, joker: joker) { _ in true }
        }
    }

    private static func naturalGroups(_ rack: [Tile], exposed: [OpenGroup], shape: ListedMahjongHand.Shape) -> [[[Tile]]] {
        let patterns = RegionalHand.shapes(rack.map(\.kind), sets: 4, exposed: exposed.count)
        let byFace = Dictionary(grouping: rack, by: \.kind)
        return patterns.compactMap { pattern in
            if shape == .concealedPungs,
               !exposed.isEmpty || pattern.groups.contains(where: { $0.kind == .sequence }) { return nil }
            var physical = byFace
            return pattern.groups.map { group in
                group.tiles.compactMap { face in physical[face]?.popLast() }
            }
        }
    }

    /// Stop once the caller accepts an assignment. A natural exposure may fit several rows in the same hand.
    @discardableResult
    private static func assignExposures(in hand: ListedMahjongHand, after open: [OpenGroup], joker: TileKind?,
                                        accept: ([ListedMahjongHand.Group]) -> Bool) -> Bool {
        func assign(_ pending: ArraySlice<OpenGroup>, into groups: [ListedMahjongHand.Group]) -> Bool {
            guard let shown = pending.first else { return accept(groups) }
            var tried: Set<ListedMahjongHand.Group> = []
            for index in groups.indices where groups[index].faces.count == shown.tiles.count
                && (groups[index].canExpose || shown.isConcealed && groups[index].replacementKong == true) {
                let group = groups[index]
                guard (group.replacementKong == true) == shown.takesReplacement,
                      tried.insert(group).inserted else { continue }
                let faces = shown.tiles.compactMap { tile -> TileKind? in
                    if tile.kind == joker && group.allowsJokers { return shown.representations[tile.id] }
                    return tile.kind == joker ? nil : tile.kind
                }
                guard faces.count == shown.tiles.count, matchNaturals(faces, needs: group.faces) else { continue }
                var rest = groups
                rest.remove(at: index)
                if assign(pending.dropFirst(), into: rest) { return true }
            }
            return false
        }
        return assign(open[...], into: hand.groups)
    }

    private static func fit(naturals: [Tile], jokers: [Tile], to groups: [ListedMahjongHand.Group]) -> [[Tile]]? {
        let requirements = groups.enumerated().flatMap { index, group in
            group.faces.map { (index: index, face: $0, jokerOK: group.allowsJokers) }
        }.sorted { first, second in
            // Fill slots that need natural tiles before slots a joker may satisfy.
            (first.jokerOK ? 1 : 0, first.face, first.index) < (second.jokerOK ? 1 : 0, second.face, second.index)
        }
        var possible = naturals
        var wildcards = jokers
        var assignments = Array(repeating: [Tile](), count: groups.count)
        for requirement in requirements {
            if let index = possible.firstIndex(where: { matches($0.kind, face: requirement.face) }) {
                assignments[requirement.index].append(possible.remove(at: index))
            } else if requirement.jokerOK, let tile = wildcards.popLast() {
                assignments[requirement.index].append(tile)
            } else {
                return nil
            }
        }
        guard possible.isEmpty, wildcards.isEmpty else { return nil }
        return assignments
    }

    private static func matchNaturals(_ tiles: [TileKind], needs: [Face]) -> Bool {
        var possible = tiles
        for face in needs.sorted() {
            guard let index = possible.firstIndex(where: { matches($0, face: face) }) else { return false }
            possible.remove(at: index)
        }
        return possible.isEmpty
    }

    static func matches(_ tile: TileKind, face: Face) -> Bool {
        switch face {
        case .tile(let expected): return tile == expected
        case .anyFlower: return tile.suit == .flower || tile.suit == .season
        }
    }
}
