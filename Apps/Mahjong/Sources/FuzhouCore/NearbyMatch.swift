import Foundation

public struct RoomPlayer: Equatable, Codable, Identifiable, Sendable {
    public var id: Seat { seat }
    public var seat: Seat
    public var name: String
    public var connected: Bool
}

public struct RoomUpdate: Equatable, Codable, Sendable {
    public struct MoveReceipt: Equatable, Codable, Sendable {
        public let id: UUID
        public let accepted: Bool

        public init(id: UUID, accepted: Bool) {
            self.id = id
            self.accepted = accepted
        }
    }

    public var viewer: Seat
    public var players: [RoomPlayer]
    public var revision: Int
    public var table: TableState?
    public var paused: Bool
    var matchRuleset: FuzhouRuleset? = nil
    public var houseRules: FuzhouHouseRules? = nil
    /// Lets guests see the host's draw rule in the lobby before the first deal.
    public var resetsStreakOnPassingDraw: Bool? = nil
    public var revealsSettledHands: Bool? = nil
    public var moveReceipt: MoveReceipt? = nil
    /// Sent only to clients that negotiated in-place rule changes.
    public var approvedConfiguration: UUID? = nil
    public var handListPrinting: String? = nil

    public var ruleset: FuzhouRuleset { matchRuleset ?? table?.ruleset ?? .legacy }
}

/// Identifies the response window used by the host's move validation and the clients' pending controls.
package struct TableResponseWindow: Equatable, Sendable {
    package let round: Int
    package let step: TableState.Step
    package let current: Seat
    package let tile: Tile?
    private let kongRevealTiles: [Tile]?
    private let goulashExchangePass: Int?
    private let hongKongFlowerOffer: Tile?
    private let americanCharlestonStage: Int?

    package init?(_ table: TableState?) {
        guard let table, table.isResponseWindow else { return nil }
        round = table.roundNumber
        step = table.step
        current = table.current
        tile = table.offeredTile
        kongRevealTiles = table.kongRevealTiles
        goulashExchangePass = table.goulashExchangePass
        hongKongFlowerOffer = table.hongKongFlowerOffer
        americanCharlestonStage = table.americanCharlestonStage
    }
}

/// The host owns the wall and validates moves. A guest receives only their projected update.
public struct NearbyMatch: Codable, Sendable {
    private struct Reservation: Codable, Sendable {
        var key: UUID
        var player: RoomPlayer
    }

    private var reservations: [Reservation]
    private var match: FuzhouMatch?
    public let ruleset: FuzhouRuleset
    private let houseRules: FuzhouHouseRules?
    private let handList: ListedMahjongHandList?
    public let revealsSettledHands: Bool
    private var settledPlayerNames: [Seat: String]?
    private var moveFloor = 0
    public private(set) var revision = 0

    public var players: [RoomPlayer] { reservations.map(\.player).sorted { $0.seat.id < $1.seat.id } }
    public var started: Bool { match != nil }
    public var usesCustomRules: Bool { houseRules != nil }
    public var paused: Bool { started && reservations.contains { !$0.player.connected } }
    public var canStart: Bool {
        !started && reservations.count >= 2 && (ruleset.handListEdition == nil || handList?.edition == ruleset.handListEdition)
    }
    public var humanSeats: Set<Seat> { Set(reservations.map(\.player.seat)) }

    public init(hostName: String, ruleset: FuzhouRuleset = .pureSuit, houseRules: FuzhouHouseRules? = nil,
                revealsSettledHands: Bool = false, handList: ListedMahjongHandList? = nil) {
        self.houseRules = ruleset.isFuzhou ? houseRules : nil
        self.ruleset = self.houseRules?.baseRuleset ?? ruleset
        self.revealsSettledHands = revealsSettledHands
        self.handList = handList
        reservations = [Reservation(key: UUID(), player: .init(seat: .east, name: hostName, connected: true))]
    }

    /// Only the host checkpoint contains private keys and the full match. A peer gets RoomUpdate.
    package var savedRound: Int? { match?.roundNumber }
    package var savedHouseRules: FuzhouHouseRules? { houseRules }

    package var validCheckpoint: Bool {
        let seats = humanSeats
        return reservations.first?.player.seat == .east && reservations.first?.player.connected == true
            && seats.count == reservations.count && seats.isSubset(of: ruleset.seats)
            && Set(reservations.map(\.key)).count == reservations.count
            && revision >= 0 && revision < Int.max - 1 && (0...revision).contains(moveFloor)
            && (match == nil || (match?.ruleset == ruleset && match?.houseRules == houseRules &&
                                 match?.validHostedState == true))
            && (houseRules == nil || houseRules?.baseRuleset == ruleset)
            && handList?.edition == ruleset.handListEdition
    }

    /// As on ordinary disconnect, only dealt seats are reserved across a restart.
    package mutating func reopen() {
        if started {
            for index in reservations.indices.dropFirst() { reservations[index].player.connected = false }
        } else {
            reservations = Array(reservations.prefix(1))
        }
        bump()
    }

    package func ownsSeat(_ key: UUID) -> Bool {
        reservations.contains { $0.player.seat != .east && $0.key == key }
    }

    /// Replace the waiting rules without moving or recreating a human reservation.
    package func changingRules(to selection: FuzhouRuleset, houseRules: FuzhouHouseRules?,
                               reveal: Bool) -> Self? {
        guard !started, selection == selection.newTableSelection,
              selection.isFuzhou || houseRules == nil,
              humanSeats.isSubset(of: selection.seats), let owner = reservations.first else { return nil }
        var next = Self(hostName: owner.player.name, ruleset: selection, houseRules: houseRules,
                        revealsSettledHands: reveal)
        next.reservations = reservations
        next.revision = revision
        next.bump()
        return next
    }

    public mutating func join(key: UUID, name: String, acceptsHandReview: Bool = false) -> Seat? {
        guard !revealsSettledHands || acceptsHandReview else { return nil }
        if let index = reservations.firstIndex(where: { $0.key == key && $0.player.seat != .east }) {
            reservations[index].player.connected = true
            bump()
            return reservations[index].player.seat
        }
        guard !started, let seat = ruleset.seats.first(where: { !humanSeats.contains($0) }) else { return nil }
        reservations.append(.init(key: key, player: .init(seat: seat, name: Self.normalizedName(name), connected: true)))
        bump()
        return seat
    }

    public mutating func disconnect(_ seat: Seat) {
        guard seat != .east, let index = reservations.firstIndex(where: { $0.player.seat == seat }) else { return }
        if started {
            reservations[index].player.connected = false
        } else {
            reservations.remove(at: index)
        }
        bump()
    }

    public mutating func release(_ seat: Seat) -> Bool {
        guard seat != .east, let index = reservations.firstIndex(where: { $0.player.seat == seat }) else {
            return false
        }
        reservations.remove(at: index)
        bump()
        return true
    }

    public mutating func start() -> Bool {
        var random = SystemRandomNumberGenerator()
        return start(using: &random)
    }

    package mutating func start(using random: inout some RandomNumberGenerator) -> Bool {
        guard canStart else { return false }
        match = FuzhouMatch(using: &random, ruleset: ruleset, houseRules: houseRules, handList: handList)
        recordSettlementNames()
        bump()
        return true
    }

    public func update(for seat: Seat) -> RoomUpdate {
        var table = match?.table(for: seat, revealsSettledHands: revealsSettledHands)
        table?.settledPlayerNames = settledPlayerNames
        return RoomUpdate(viewer: seat, players: players, revision: revision, table: table,
                          paused: paused, matchRuleset: ruleset, houseRules: houseRules,
                          resetsStreakOnPassingDraw: started ? nil : true, revealsSettledHands: revealsSettledHands ? true : nil,
                          handListPrinting: handList?.printing)
    }

    @discardableResult
    public mutating func submit(_ move: Move, seat: Seat, basedOn revision: Int) -> Bool {
        guard !paused, (moveFloor...self.revision).contains(revision), humanSeats.contains(seat) else { return false }
        return apply(move, seat: seat)
    }

    public var computerHasMove: Bool {
        !paused && match?.hasComputerMove(excluding: humanSeats) == true
    }

    public mutating func advanceComputer() -> Bool {
        guard !paused, let (seat, move) = match?.nextComputerMove(excluding: humanSeats) else { return false }
        return apply(move, seat: seat)
    }

    public mutating func nextHand() -> Bool {
        guard !paused, match?.result != nil else { return false }
        match?.nextRound()
        recordSettlementNames()
        bump()
        return true
    }

    private mutating func apply(_ move: Move, seat: Seat) -> Bool {
        let before = TableResponseWindow(match?.table(for: seat))
        guard match?.apply(move, by: seat) == true else { return false }
        let after = TableResponseWindow(match?.table(for: seat))
        recordSettlementNames()
        bump(preserveWindow: before != nil && before == after)
        return true
    }

    private mutating func recordSettlementNames() {
        settledPlayerNames = revealsSettledHands && match?.result != nil
            ? Dictionary(uniqueKeysWithValues: reservations.map { ($0.player.seat, $0.player.name) })
            : nil
    }

    private mutating func bump(preserveWindow: Bool = false) {
        revision += 1
        if !preserveWindow { moveFloor = revision }
    }

    public static func normalizedName(_ name: String, fallback: String = "牌友") -> String {
        let whitespace: CharacterSet = .whitespacesAndNewlines
        let filtered = name.filter { character in
            !character.isNewline && !character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control }
        }.trimmingCharacters(in: whitespace)
        let clean = String(filtered.prefix(12)).trimmingCharacters(in: whitespace)
        let hasVisibleContent = clean.unicodeScalars.contains {
            !$0.properties.isDefaultIgnorableCodePoint && !whitespace.contains($0)
        }
        return hasVisibleContent ? clean : fallback
    }
}
