public enum JunqiVariant: String, CaseIterable, Codable, Sendable {
    case flip, hidden, open, teamHidden, teamOpen

    public var seatCount: Int {
        switch self {
        case .flip, .hidden, .open: 2
        case .teamHidden, .teamOpen: 4
        }
    }
}

public enum JunqiRank: String, CaseIterable, Codable, Sendable {
    case flag, mine, bomb, engineer, platoon, company, battalion, regiment, brigade, division, army, commander

    static let armySet: [Self] = [
        .flag, .mine, .mine, .mine, .bomb, .bomb,
        .engineer, .engineer, .engineer, .platoon, .platoon, .platoon,
        .company, .company, .company, .battalion, .battalion, .regiment, .regiment,
        .brigade, .brigade, .division, .division, .army, .commander,
    ]

    var mobile: Bool { self != .mine && self != .flag }

    var strength: Int {
        switch self {
        case .flag, .mine, .bomb: 0
        case .engineer: 1
        case .platoon: 2
        case .company: 3
        case .battalion: 4
        case .regiment: 5
        case .brigade: 6
        case .division: 7
        case .army: 8
        case .commander: 9
        }
    }
}

public struct JunqiPiece: Equatable, Codable, Sendable, Hashable {
    /// A face-down piece has neither field. A deployed opponent has an owner but no rank.
    public let owner: Int?
    public let rank: JunqiRank?

    public init(owner: Int?, rank: JunqiRank?) {
        self.owner = owner
        self.rank = rank
    }
}

public enum JunqiMove: Equatable, Codable, Sendable {
    /// A complete layout in the order of board.home(for:). Swaps stay on the player's device.
    case deploy([JunqiRank])
    case flip(Int)
    case move(from: Int, to: Int)
    case resign
}

public enum JunqiBattle: String, Codable, Sendable {
    case attackerWins, defenderWins, bothRemoved, flagCaptured

    static func resolve(_ attacker: JunqiRank, against defender: JunqiRank) -> Self {
        if defender == .flag { return .flagCaptured }
        if attacker == .bomb || defender == .bomb { return .bothRemoved }
        if defender == .mine { return attacker == .engineer ? .attackerWins : .defenderWins }
        if attacker == defender { return .bothRemoved }
        return attacker.strength > defender.strength ? .attackerWins : .defenderWins
    }
}

/// Public events contain no deployment layout or combat ranks.
public enum JunqiEvent: Equatable, Codable, Sendable {
    case deployed
    case flipped(Int)
    case moved(from: Int, to: Int, battle: JunqiBattle?)
    case resigned(Int)
}

public enum JunqiResult: Equatable, Codable, Sendable {
    /// In team games the opposite seat wins with the named player.
    case win(Int)
    case draw
}
