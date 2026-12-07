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
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Unknown tile code")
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

        var isIdentical: Bool { Set(faces).count == 1 }
    }

    let handID: String
    let points: Int
    let groups: [Group]
    let requiresConcealed: Bool
    var jokerlessBonus: Bool? = nil

    var count: Int { groups.reduce(0) { $0 + $1.faces.count } }
}

public struct ListedMahjongHandList: Codable, Equatable, Sendable {
    public enum Edition: String, Codable, Sendable {
        case nationalMahJonggLeague, wrightPatterson
    }

    public let edition: Edition
    public let printing: String
    let hands: [ListedMahjongHand]

    public static func read(_ data: Data) throws -> Self {
        guard data.count <= 4_000_000 else { throw Invalid.listSize }
        let card = try JSONDecoder().decode(Self.self, from: data)
        try card.validate()
        return card
    }

    enum Invalid: Error, Equatable {
        case missingPrinting
        case listSize
        case hand(Int)
        case group(hand: Int, group: Int)
        case conflictingPoints(String)
    }

    /// Checks incoming edition data before any game uses it. This is format validation.
    func validate() throws {
        guard !printing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, printing.count <= 80 else {
            throw Invalid.missingPrinting
        }
        guard (1...12_000).contains(hands.count) else { throw Invalid.listSize }
        var known: [String: (Int, Bool, Bool)] = [:]
        for (handIndex, hand) in hands.enumerated() {
            guard !hand.handID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  hand.handID.count <= 80, (1...100_000).contains(hand.points), hand.count == 14 else {
                throw Invalid.hand(handIndex)
            }
            if let prior = known[hand.handID], prior != (hand.points, hand.requiresConcealed, hand.jokerlessBonus ?? true) {
                throw Invalid.conflictingPoints(hand.handID)
            }
            known[hand.handID] = (hand.points, hand.requiresConcealed, hand.jokerlessBonus ?? true)
            for (groupIndex, group) in hand.groups.enumerated() {
                func tileExists(_ face: ListedMahjongHand.Face) -> Bool {
                    switch face {
                    case .tile(let tile):
                        let last = edition == .nationalMahJonggLeague ? Suit.dragon : Suit.season
                        return tile.suit.rawValue <= last.rawValue && (1...tile.suit.rankCount).contains(tile.rank)
                    case .anyFlower:
                        return edition == .nationalMahJonggLeague
                    }
                }
                let eligibleCount = edition == .nationalMahJonggLeague ? 1...6 : 1...5
                guard eligibleCount.contains(group.faces.count), group.faces.allSatisfy(tileExists),
                      !group.canExpose || !hand.requiresConcealed,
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
    }

    struct Match {
        let hand: ListedMahjongHand
        let groups: [[Tile]]
        let groupsToMatch: [ListedMahjongHand.Group]
    }

    static func best(_ tiles: [Tile], open: [OpenGroup], list: ListedMahjongHandList, joker: TileKind?) -> Match? {
        guard tiles.count + open.reduce(0, { $0 + $1.tiles.count }) == 14 else { return nil }
        let naturals = tiles.filter { $0.kind != joker }
        let jokers = tiles.filter { $0.kind == joker }
        var best: (value: Int, match: Match)?
        let jokerless = jokers.isEmpty && !open.contains { $0.tiles.contains { $0.kind == joker } }
        for hand in list.hands {
            let value = hand.points * (jokerless && hand.jokerlessBonus != false ? 2 : 1)
            guard best.map({ value > $0.value }) ?? true, !hand.requiresConcealed || open.isEmpty,
                  let remaining = remainingGroups(in: hand, after: open, joker: joker),
                  let fit = fit(naturals: naturals, jokers: jokers, to: remaining) else { continue }
            best = (value, Match(hand: hand, groups: fit, groupsToMatch: remaining))
        }
        return best?.match
    }

    /// Checks the shape and number of exposures without revealing anything about a hidden rack.
    static func admitsOpenGroups(_ open: [OpenGroup], list: ListedMahjongHandList, joker: TileKind?) -> Bool {
        list.hands.contains { !$0.requiresConcealed && remainingGroups(in: $0, after: open, joker: joker) != nil }
    }

    private static func remainingGroups(in hand: ListedMahjongHand, after open: [OpenGroup], joker: TileKind?)
        -> [ListedMahjongHand.Group]? {
        func assign(_ pending: ArraySlice<OpenGroup>, into groups: [ListedMahjongHand.Group])
            -> [ListedMahjongHand.Group]? {
            guard let shown = pending.first else { return groups }
            for index in groups.indices where groups[index].canExpose && groups[index].faces.count == shown.tiles.count {
                let group = groups[index]
                let faces = shown.tiles.compactMap { tile -> TileKind? in
                    if tile.kind == joker && group.allowsJokers { return shown.representations[tile.id] }
                    return tile.kind == joker ? nil : tile.kind
                }
                guard faces.count == shown.tiles.count, matchNaturals(faces, needs: group.faces) else { continue }
                var rest = groups
                rest.remove(at: index)
                if let matches = assign(pending.dropFirst(), into: rest) { return matches }
            }
            return nil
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
