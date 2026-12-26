import CryptoKit
import Foundation
import FuzhouCore
import Network
import Observation
import PlayTogetherKit

public struct DiscoveredRoom: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    let endpoint: NWEndpoint
    let publicKey: Data
    public var advertisedRuleset: FuzhouRuleset? = nil
    public var advertisesCustomRules = false
    var configuration: UUID?

    public var code: String { NearbyService.shortCode(for: id) }
}

private extension TableResponseWindow {
    func matchesSettledDiscard(in table: TableState) -> Bool {
        guard step == .claim, let tile, table.roundNumber == round,
              table.step == .turn || table.step == .finished else { return false }
        return table.latestDiscard == TableDiscard(seat: current, tile: tile)
    }

    func overridingMove(in table: TableState) -> Move? {
        guard let tile, matchesSettledDiscard(in: table) else { return nil }
        if let result = table.result, result.kind == .discard, result.winningTile == tile,
           let winner = result.winner, winner != table.viewer { return .win }
        for player in table.players where player.seat != table.viewer {
            if let meld = player.melds.first(where: { $0.from == current && $0.tiles.contains(tile) }) {
                return .meld(meld.kind, meld.tiles.filter { $0 != tile }.map(\.id).sorted())
            }
        }
        return nil
    }
}

@MainActor
@Observable
public final class NearbySession: MatchSession {
    public enum Recovery: Equatable, Sendable { case reconnecting, unavailable }
    public typealias InviteSearch = InvitationState

    public struct RoomSwitch: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let from: UUID
        public let to: UUID
    }

    public enum Notice: Equatable, Sendable {
        case discoveryWaiting, discoveryFailed, hostingLocked, hostUnverified, joining
        case searchingForInvite, invitedRoomUnavailable, startLocked, leaveUnconfirmed
        case hostingWaiting, hostingFailed, roomUnreachable, seatReleased, roomFullOrStarted, hostClosed, joinFailed
        case incompatibleRules, rulesChanged
    }

    public enum SeatStorageIssue: Equatable, Sendable {
        case readFailed, clearFailed, saveFailed
    }

    static let discovery = NearbyService(type: "_fuzhou._tcp", inviteScheme: "fuzhou-mahjong",
                                         inviteHosts: ["join", "join-regional"], supportedVersions: ["1", "2"])
    static let service = discovery.type
    private let advertises: Bool
    private let recoveryTimeout: Duration
    private let invitations: InvitationLookup<DiscoveredRoom>
    private let moveReplyTimeout: Duration

    private struct GuestSeat: Codable, Equatable {
        let roomID: UUID
        let hostKey: Data
        let hostName: String
        let seatKey: UUID
        let guestName: String
        var confirmed: Bool? = false // Absent in the two legacy file layouts.
        var acceptsHandReview: Bool? = nil
        var approvedConfiguration: UUID? = nil // Absent on older seats and never-edited tables.
    }

    private struct PendingInvite {
        let id = UUID()
        let roomID: UUID
        let name: @MainActor () -> String
        var previousRoomID: UUID? = nil
        var previewsRules = false
        var approvedRoom: DiscoveredRoom?
    }

    private struct SeatArchive: Codable {
        let version: Int
        let rooms: [GuestSeat] // Most recently selected last.

        private enum Keys: String, CodingKey { case version, rooms, roomID, confirmed, pending }

        init(_ rooms: [GuestSeat]) {
            version = 1
            self.rooms = rooms
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Keys.self)
            if fields.contains(.version) || fields.contains(.rooms) {
                version = try fields.decode(Int.self, forKey: .version)
                rooms = try fields.decode([GuestSeat].self, forKey: .rooms)
            } else {
                // Before multiple rooms, the file held a single seat or a confirmed/pending pair.
                version = 1
                if fields.contains(.roomID) {
                    var seat = try GuestSeat(from: decoder)
                    seat.confirmed = true
                    rooms = [seat]
                } else if fields.contains(.confirmed) || fields.contains(.pending) {
                    var confirmed = try fields.decodeIfPresent(GuestSeat.self, forKey: .confirmed)
                    var pending = try fields.decodeIfPresent(GuestSeat.self, forKey: .pending)
                    confirmed?.confirmed = true
                    pending?.confirmed = false
                    rooms = [confirmed, pending].compactMap { $0 }
                } else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
            guard version == 1, !rooms.isEmpty, Set(rooms.map(\.roomID)).count == rooms.count,
                  rooms.allSatisfy({ $0.hostKey.count == 32 && $0.confirmed != nil }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    private let hostSlot: MahjongHostSlot?
    public private(set) var savedHost: SavedMahjongTable?
    public private(set) var hostSaveError: HostSaveError?
    public private(set) var proposal: TableProposal?
    public private(set) var changeIssue: TableChangeIssue?
    public var selectedHostRules: TableRules? {
        guard let host else { return nil }
        return TableRules(host.selectedRuleset, houseRules: update?.houseRules, reveal: host.match.revealsSettledHands)
    }

    private let seatFile: URL?
    private var seats: [GuestSeat] = []
    private var needsSeatRead = false
    public private(set) var automaticallyReturning = false
    public var earlierRooms: [(id: UUID, name: String)] {
        seats.dropLast().reversed().map { ($0.roomID, $0.hostName) }
    }

    private func seat(in room: UUID) -> GuestSeat? { seats.first { $0.roomID == room } }
    private var returningToSeat = false
    public private(set) var seatStorageIssue: SeatStorageIssue?
    public var lastRoomName: String? { seats.last?.hostName }
    private var unconfirmedRoomID: UUID?
    public var unconfirmedDeparture: String? {
        guard let unconfirmedRoomID, let room = seat(in: unconfirmedRoomID) else { return nil }
        return "\(room.hostName) · \(room.roomID.uuidString.prefix(4))"
    }

    public func dismissUnconfirmedDeparture() { unconfirmedRoomID = nil }

    @ObservationIgnored private let hostingAllowed: @MainActor () -> Bool

    public convenience init(hostingAllowed: @escaping @MainActor () -> Bool) {
        let file = URL.applicationSupportDirectory.appending(path: "FuzhouMahjong/Nearby/guest-seat.json")
        self.init(loopback: false, seatFile: file, hostSlot: .device, hostingAllowed: hostingAllowed)
    }

    init(loopback: Bool, recoveryTimeout: Duration = .seconds(15), inviteTimeout: Duration = .seconds(15),
         moveReplyTimeout: Duration = .seconds(4), seatFile: URL? = nil,
         hostSlot: MahjongHostSlot? = nil,
         hostingAllowed: @escaping @MainActor () -> Bool = { true }) {
        self.hostSlot = hostSlot
        self.hostingAllowed = hostingAllowed
        self.seatFile = seatFile
        advertises = !loopback
        self.recoveryTimeout = recoveryTimeout
        invitations = InvitationLookup(timeout: inviteTimeout)
        self.moveReplyTimeout = moveReplyTimeout
        readSeats()
        refreshSavedHost()
    }

    @discardableResult
    private func readSeats() -> Bool {
        guard let seatFile else { return true }
        do {
            seats = try JSONDecoder().decode(SeatArchive.self, from: Data(contentsOf: seatFile)).rooms
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            seats = []
        } catch {
            needsSeatRead = true
            seatStorageIssue = .readFailed
            return false
        }
        needsSeatRead = false
        seatStorageIssue = nil
        return true
    }

    var loopbackRoom: DiscoveredRoom? {
        guard !advertises, let host, let port = listener?.port, port != .any else { return nil }
        return DiscoveredRoom(id: host.id, name: host.name, endpoint: .hostPort(host: "127.0.0.1", port: port),
                              publicKey: host.agreementKey.publicKey.rawRepresentation,
                              advertisedRuleset: host.match.ruleset, advertisesCustomRules: host.match.usesCustomRules,
                              configuration: host.configuration)
    }

    private enum GuestMessage: Codable {
        case join(UUID, String, supportsHandReview: Bool?, acceptsHandReview: Bool?, supportedRegionalRules: [String]?,
                  supportsChanges: Bool?, configuration: UUID?)
        case decision(UUID, Bool)
        case move(Move, Int, id: UUID?)
        case leave
    }

    private enum HostMessage: Codable {
        case update(RoomUpdate)
        case proposal(TableProposal?)
        case rulesChanged
        case handReviewConfirmationRequired
        case incompatibleRules
        case rejected
        case closed
    }

    private struct Link {
        let wire: NearbyChannel
        var seat: Seat?
        var supportedChanges: Set<String>?
        var joinSent = false
    }

    private struct Submission {
        let id = UUID()
        let move: Move
        let revision: Int
        let window: TableResponseWindow?
        var acknowledged = false
    }

    private var browser: NearbyBrowser?
    private var listener: NearbyListener?
    private var host: HostedTable?
    private var links: [UUID: Link] = [:]
    private var guest: Link?
    private var target: DiscoveredRoom?
    private var seatKey = UUID()
    private var guestName = ""
    private var pendingInvite: PendingInvite?
    private var inviteAfterLeaving: PendingInvite?
    private var inviteJoiningDeferred = false
    private var retry: Task<Void, Never>?
    private var recoveryDeadline: Task<Void, Never>?
    private var computerTurn: Task<Void, Never>?
    private var wantsDiscovery = false
    private var suspended = false
    private var didConnect = false
    private var leaving = false
    private var leaveDeadline: Task<Void, Never>?
    private var submission: Submission?
    private var submissionTimeout: Task<Void, Never>?
    private var overriddenSubmission: (window: TableResponseWindow, feedback: DiscardClaimFeedback)?

    public private(set) var rooms: [DiscoveredRoom] = []
    public private(set) var update: RoomUpdate?
    public private(set) var connected = false
    public private(set) var needsHandReviewConfirmation = false
    public private(set) var revision = 0
    public private(set) var notice: Notice?
    public private(set) var openingRound: Int?
    public private(set) var recovery: Recovery?
    public var inviteSearch: InviteSearch? { invitations.state }
    public private(set) var latestInvitationID: UUID?
    public var roomSwitch: RoomSwitch? {
        guard inviteSearch == .confirmSwitch || inviteSearch == .switchUnavailable,
              let pendingInvite, let from = pendingInvite.previousRoomID else { return nil }
        return RoomSwitch(id: pendingInvite.id, from: from, to: pendingInvite.roomID)
    }
    public var inviteDestination: DiscoveredRoom? { invitations.destination(in: rooms) }
    public var inviteNeedsRulesPreview: Bool { pendingInvite?.previewsRules == true }
    public var rackOrder: [Tile.ID]?

    public var table: TableState? {
        guard var table = update?.table else { return nil }
        if table.discardClaimFeedback == nil, let overriddenSubmission,
           overriddenSubmission.window.matchesSettledDiscard(in: table) {
            table.discardClaimFeedback = overriddenSubmission.feedback
        }
        return table
    }
    public var moveStatus: TableMoveStatus? {
        submission.map { $0.acknowledged ? .waitingForResolution : .sending }
    }
    public var players: [RoomPlayer] { update?.players ?? [] }
    public var paused: Bool { suspended || (host == nil && !connected) || update?.paused == true }
    public var canAdvance: Bool { host != nil }
    public var computerHasMove: Bool { !paused && host?.match.computerHasMove == true }
    public var managesComputerTurns: Bool { true }
    public var isBrowsing: Bool { browser != nil }
    public var isHost: Bool { host != nil }
    public var isInRoom: Bool { host != nil || target != nil }
    public var switchingHost: Bool { host != nil && target != nil }
    public var roomCode: String? { roomID.map { NearbyService.shortCode(for: $0) } }
    public var roomName: String? { host?.name ?? target?.name }
    public var roomID: UUID? { host?.id ?? target?.id }
    /// The current hosted room once it has become available to other players.
    public var readyHostedRoomID: UUID? { host?.becameReady == true ? host?.id : nil }
    /// The host's selection before a custom Fuzhou preset is applied to the match.
    public var hostedRulesetSelection: FuzhouRuleset? { host?.selectedRuleset }
    public var canStart: Bool { !suspended && !switchingHost && proposal == nil && host?.match.canStart == true }

    public func browse() {
        wantsDiscovery = true
        guard advertises, !suspended, browser == nil else { return }
        let search = NearbyBrowser(service: Self.discovery)
        browser = search
        search.start(stateChanged: { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if !isInRoom, inviteSearch == nil { notice = nil }
            case .waiting:
                if !isInRoom { notice = .discoveryWaiting }
            case .failed:
                notice = .discoveryFailed
                closeBrowser()
            }
        }, roomsChanged: { [weak self] results in
            guard let self else { return }
            var available: [UUID: DiscoveredRoom] = [:]
            for result in results {
                guard result.id != host?.id, let room = Self.discoveredRoom(from: result) else { continue }
                available[room.id] = room
            }
            discoveredRoomsChanged(available)
        })
    }

    public func stopBrowsing() {
        wantsDiscovery = false
        cancelInviteSearch()
        closeBrowser()
    }

    private func closeBrowser() {
        let current = browser
        browser = nil
        current?.cancel()
        rooms = []
    }

    public func refreshSavedHost() {
        guard let hostSlot, host == nil else { return }
        do {
            savedHost = try hostSlot.load()?.preview
            hostSaveError = nil
        } catch {
            savedHost = nil
            hostSaveError = error as? HostSaveError ?? .unavailable
        }
    }

    /// Only an explicit discard may remove an unreadable or newer checkpoint.
    public func discardUnreadableHost() {
        guard let hostSlot, !isInRoom, hostSaveError == .invalid || hostSaveError == .incompatible else { return }
        let previous = hostSaveError
        refreshSavedHost()
        guard previous == hostSaveError else { return }
        do {
            try hostSlot.storage.remove()
            hostSaveError = nil
        } catch { hostSaveError = .unavailable }
    }

    public func discardSavedHost(_ expected: SavedMahjongTable) {
        guard let hostSlot, !isInRoom else { return }
        do {
            guard try hostSlot.load()?.preview == expected else { refreshSavedHost(); return }
            try hostSlot.storage.remove()
            refreshSavedHost()
        } catch { hostSaveError = error as? HostSaveError ?? .unavailable }
    }

    public func resumeHost(_ expected: SavedMahjongTable) {
        guard let hostSlot, !isInRoom, !suspended else { return }
        do {
            guard var current = try hostSlot.load(), current.preview == expected else {
                refreshSavedHost()
                return
            }
            // A purchased start remains playable if a trial expires during the hand.
            guard current.match.started || hostingAllowed() else { notice = .hostingLocked; return }
            beginLobbyChoice()
            current.match.reopen()
            hostSlot.owner = self
            host = current
            savedHost = nil
            hostSaveError = nil
            notice = nil
            publish(current.match.update(for: .east), resuming: true)
            openListener()
            scheduleComputerTurn()
        } catch {
            hostSaveError = error as? HostSaveError ?? .unavailable
        }
    }

    public func create(name: String, ruleset: FuzhouRuleset = .pureSuit, houseRules: FuzhouHouseRules? = nil,
                       revealsSettledHands: Bool = false, handList: ListedMahjongHandList? = nil,
                       replacing expected: SavedMahjongTable? = nil) {
        beginLobbyChoice()
        guard !isInRoom else { return }
        guard ruleset.handListEdition == nil || handList?.edition == ruleset.handListEdition else { return }
        guard hostingAllowed() else { notice = .hostingLocked; return }
        let name = NearbyMatch.normalizedName(name)
        let match = NearbyMatch(hostName: name, ruleset: ruleset, houseRules: houseRules,
                                revealsSettledHands: revealsSettledHands, handList: handList)
        let next = HostedTable(name: name, selectedRuleset: ruleset, match: match)
        if let hostSlot {
            do {
                // Compare the confirmed preview and replace in one write. Never delete then create.
                guard try hostSlot.load()?.preview == expected else {
                    refreshSavedHost()
                    return
                }
                try hostSlot.storage.write(next.encoded(), creating: expected == nil)
                hostSlot.owner = self
                hostSaveError = nil
                savedHost = nil
            } catch {
                hostSaveError = error as? HostSaveError ?? .unavailable
                return
            }
        }
        host = next
        notice = nil
        publish(next.match.update(for: .east))
        openListener()
    }

    /// Every published change, including accepted guest actions and AI moves, must be durable.
    /// If storage fails, disconnect without sending "closed" or acknowledging uncommitted state.
    private func checkpoint() -> Bool {
        guard let hostSlot, let host else { return true }
        do {
            try hostSlot.storage.write(host.encoded(), creating: false)
            hostSaveError = nil
            return true
        } catch {
            resetRoom()
            refreshSavedHost()
            hostSaveError = .unavailable
            return false
        }
    }

    public func join(_ room: DiscoveredRoom, name: String) {
        beginLobbyChoice()
        startJoin(room, name: { name })
    }

    private func startJoin(_ room: DiscoveredRoom, switching: Bool = false, name: @MainActor () -> String) {
        guard !isInRoom || (switching && isHost && target == nil), !needsSeatRead || readSeats() else { return }
        cancelInviteSearch()
        let previous = seat(in: room.id)
        guard previous == nil || previous?.hostKey == room.publicKey else {
            automaticallyReturning = false
            notice = .hostUnverified
            return
        }
        returningToSeat = previous != nil
        target = room
        guestName = previous?.guestName ?? NearbyMatch.normalizedName(name())
        seatKey = previous?.seatKey ?? UUID()
        didConnect = false
        notice = .joining
        connect(room)
    }

    public func confirmHandReview() {
        guard needsHandReviewConfirmation, let target,
              let index = seats.firstIndex(where: { $0.roomID == target.id }) else { return }
        let room = rooms.first { $0.id == target.id && $0.publicKey == target.publicKey } ?? target
        guard isSameInvitationRoom(target, as: room) else {
            declineHandReview()
            notice = .rulesChanged
            return
        }
        let previous = seats[index]
        seats[index].acceptsHandReview = true
        seats[index].approvedConfiguration = target.configuration
        guard persistSeats() else {
            // Retrying storage after a cancellation must not grant consent.
            seats[index] = previous
            return
        }
        needsHandReviewConfirmation = false
        notice = .joining
        connect(room)
    }

    public func declineHandReview() {
        guard needsHandReviewConfirmation else { return }
        endJoinAttempt()
    }

    /// Keep the existing listener, match and save until admission to the destination succeeds.
    private func endJoinAttempt() {
        if needsHandReviewConfirmation, let target, seat(in: target.id)?.confirmed == false {
            forgetSeat(in: target.id)
        }
        guard switchingHost else { resetRoom(); return }
        let attempt = guest
        guest = nil
        target = nil
        returningToSeat = false
        needsHandReviewConfirmation = false
        notice = nil
        attempt?.wire.close()
    }

    public func cancelHostSwitch() {
        guard switchingHost else { return }
        // A dealt seat may be waiting even if the first update never arrived.
        if guest?.joinSent == true { unconfirmedRoomID = target?.id }
        endJoinAttempt()
    }

    public func resumeLastRoom(automatically: Bool = false) {
        guard !isInRoom, !needsSeatRead || readSeats(), let last = seats.last else { return }
        if automatically && pendingInvite != nil { return }
        beginLobbyChoice()
        automaticallyReturning = automatically
        findRoom(PendingInvite(roomID: last.roomID, name: { last.guestName }))
    }

    /// An explicit lobby action takes priority until an automatic return is acknowledged.
    public func beginLobbyChoice() {
        if automaticallyReturning, let target {
            // The host can have resumed this seat before its first reply reaches us.
            unconfirmedRoomID = target.id
            resetRoom()
        }
        automaticallyReturning = false
        cancelInviteSearch()
    }

    public func forgetLastRoom() {
        beginLobbyChoice()
        guard !isInRoom, let last = seats.last else { return }
        forgetSeat(in: last.roomID)
    }

    private func forgetSeat(in room: UUID) {
        guard seat(in: room) != nil else { return }
        if unconfirmedRoomID == room { unconfirmedRoomID = nil }
        seats.removeAll { $0.roomID == room }
        persistSeats()
    }

    public func retrySeatStorage() {
        if needsSeatRead { readSeats() }
        else if isInRoom, seatStorageIssue == .saveFailed { _ = checkRoomSwitchStorage() }
        else if seatStorageIssue != nil { persistSeats() }
    }

    private func checkRoomSwitchStorage(for destination: UUID? = nil) -> Bool {
        if let seatFile, seats.isEmpty, seatStorageIssue != .clearFailed,
           FileManager.default.fileExists(atPath: seatFile.path), !readSeats() { return false }
        if let destination, let saved = seat(in: destination),
           let discovered = rooms.first(where: { $0.id == destination }), saved.hostKey != discovered.publicKey {
            notice = .hostUnverified
            return false
        }
        guard let seatFile else { return true }
        if !seats.isEmpty { return persistSeats() }
        if seatStorageIssue == .clearFailed, !persistSeats() { return false }
        // An empty history has no archive to rewrite. Exercise the same atomic write in
        // its directory without recording a seat before the guest contacts a host.
        do {
            let probe = seatFile.deletingLastPathComponent().appending(path: ".seat-write-\(UUID().uuidString)")
            try writeNearbyData(Data(count: 4096), to: probe)
            try FileManager.default.removeItem(at: probe)
            seatStorageIssue = nil
            return true
        } catch {
            seatStorageIssue = .saveFailed
            return false
        }
    }

    @discardableResult
    private func persistSeats() -> Bool {
        guard !needsSeatRead else { return false }
        guard let seatFile else { return true }
        do {
            if seats.isEmpty {
                do { try FileManager.default.removeItem(at: seatFile) }
                catch let error as CocoaError where error.code == .fileNoSuchFile {}
            } else {
                try writeNearbyData(JSONEncoder().encode(SeatArchive(seats)), to: seatFile)
            }
            seatStorageIssue = nil
            return true
        } catch {
            seatStorageIssue = seats.last == nil ? .clearFailed : .saveFailed
            return false
        }
    }

    public func joinInvite(_ id: UUID, name: String) {
        joinInvite(id, name: { name })
    }

    /// Reads the current nickname when a room is found and a new seat is needed.
    public func joinInvite(_ id: UUID, name: @escaping @MainActor () -> String, previewsRules: Bool = false) {
        cancelHostSwitch()
        if roomID == id {
            if roomSwitch != nil { cancelInviteSearch() }
            return
        }
        let unansweredOffer = roomSwitch
        let invite = PendingInvite(roomID: id, name: name, previousRoomID: roomID ?? unansweredOffer?.from,
                                   previewsRules: previewsRules)
        if leaving {
            // A later link must not redirect a switch the player already confirmed.
            if inviteAfterLeaving == nil { inviteAfterLeaving = invite }
            return
        }
        latestInvitationID = invite.id
        beginLobbyChoice()
        if isInRoom || unansweredOffer != nil {
            pendingInvite = invite
            invitations.begin(roomID: invite.roomID, switching: true)
            if previewsRules {
                advanceInviteSearch()
                browse()
            }
        } else {
            findRoom(invite)
        }
    }

    public func confirmInvite(_ id: UUID, previewedRoom: DiscoveredRoom) {
        guard inviteSearch == .confirmJoin, pendingInvite?.id == id, !suspended, !inviteJoiningDeferred,
              let invite = pendingInvite, let room = inviteDestination,
              isSameInvitationRoom(previewedRoom, as: room) else { return }
        startJoin(room, name: invite.name)
    }

    public func respond(to offer: RoomSwitch, switchTables: Bool, previewedRoom: DiscoveredRoom? = nil) {
        guard roomSwitch == offer, var invite = pendingInvite else { return }
        if switchTables, invite.previewsRules {
            guard !suspended, let previewedRoom, let room = inviteDestination,
                  isSameInvitationRoom(previewedRoom, as: room) else { return }
            invite.approvedRoom = room
        }
        if switchTables, needsSeatRead, !readSeats() { return }
        if switchTables, isInRoom, !checkRoomSwitchStorage(for: offer.to) { return }
        if !isInRoom, seat(in: offer.from) != nil { unconfirmedRoomID = offer.from }
        cancelInviteSearch()
        guard switchTables else { return }
        if isHost, let destination = invite.approvedRoom ?? rooms.first(where: { $0.id == offer.to }) {
            startJoin(destination, switching: true, name: invite.name)
        } else if isHost && hostSlot != nil {
            notice = .invitedRoomUnavailable
        } else if isInRoom {
            inviteAfterLeaving = invite
            leave()
        } else {
            findRoom(invite)
        }
    }

    private func findRoom(_ invite: PendingInvite) {
        guard !isInRoom, !needsSeatRead || readSeats() else { return }
        pendingInvite = invite
        invitations.begin(roomID: invite.roomID)
        notice = .searchingForInvite
        advanceInviteSearch()
        if pendingInvite != nil { browse() }
    }

    /// Keeps a discovered invitation pending while the player edits their nickname.
    public func setInviteJoiningDeferred(_ deferred: Bool) {
        guard inviteJoiningDeferred != deferred else { return }
        inviteJoiningDeferred = deferred
        if !deferred { advanceInviteSearch() }
    }

    public func retryInviteSearch() {
        guard let pendingInvite else { return }
        if roomSwitch != nil {
            invitations.retry()
            advanceInviteSearch()
            browse()
        } else {
            beginLobbyChoice()
            findRoom(pendingInvite)
        }
    }

    public func cancelInviteSearch() {
        if notice == .searchingForInvite || notice == .invitedRoomUnavailable || notice == .rulesChanged ||
            (roomSwitch != nil && notice == .hostUnverified) {
            notice = nil
        }
        pendingInvite = nil
        invitations.cancel()
    }

    private func advanceInviteSearch() {
        guard let pendingInvite, !suspended, roomSwitch != nil || !isInRoom else { return }
        let previous = inviteSearch
        // A history action names the host, but it does not show the current variant.
        let changedSinceLastVisit: Bool
        if let saved = seat(in: pendingInvite.roomID), let destination = inviteDestination,
           saved.hostKey == destination.publicKey {
            changedSinceLastVisit = saved.approvedConfiguration != destination.configuration
        } else {
            changedSinceLastVisit = false
        }
        let room = invitations.resolve(in: rooms, needsPreview: pendingInvite.previewsRules || changedSinceLastVisit,
                                       deferred: inviteJoiningDeferred, isApproved: {
            isSameInvitationRoom(pendingInvite.approvedRoom, as: $0)
        }, timedOut: { [weak self] in
            if self?.inviteSearch == .unavailable { self?.notice = .invitedRoomUnavailable }
        })
        if let room {
            startJoin(room, name: pendingInvite.name)
        } else if previous == .confirmJoin && inviteSearch == .searching {
            notice = .searchingForInvite
        } else if inviteSearch == .confirmJoin && !inviteJoiningDeferred {
            latestInvitationID = pendingInvite.id
            notice = changedSinceLastVisit ? .rulesChanged : nil
        }
    }

    private func isSameInvitationRoom(_ preview: DiscoveredRoom?, as room: DiscoveredRoom) -> Bool {
        guard let preview else { return false }
        return preview.id == room.id && preview.publicKey == room.publicKey
            && preview.advertisedRuleset == room.advertisedRuleset
            && preview.advertisesCustomRules == room.advertisesCustomRules
            && preview.configuration == room.configuration
    }

    public func changeRestriction(for rules: TableRules) -> TableChangeIssue? {
        guard let host, !host.match.started, proposal == nil, !switchingHost, !suspended else { return .inProgress }
        guard rules != selectedHostRules else { return nil }
        guard host.match.humanSeats.isSubset(of: rules.selection.seats) else { return .occupiedSeat }
        let seated = links.values.filter { $0.seat != nil }
        guard seated.count == host.match.players.count - 1, seated.allSatisfy({ link in
            guard let supported = link.supportedChanges else { return false }
            return rules.selection.isFuzhou || supported.contains(rules.selection.rawValue)
        }) else { return .incompatiblePlayer }
        return nil
    }

    @discardableResult
    public func propose(_ rules: TableRules, roomID: UUID, revision: Int) -> Bool {
        guard let host, host.id == roomID, host.match.revision == revision else {
            changeIssue = .rosterChanged
            return false
        }
        if let issue = changeRestriction(for: rules) { changeIssue = issue; return false }
        changeIssue = nil
        guard rules != selectedHostRules else { return true }
        let voters = host.match.humanSeats.subtracting([.east])
        if voters.isEmpty {
            applyRules(rules, revision: revision)
            return self.host?.id == roomID && changeIssue == nil
        }
        proposal = TableProposal(id: UUID(), rules: rules, revision: revision, waiting: voters)
        sendProposal()
        return true
    }

    public func respondToProposal(_ id: UUID, accept: Bool) {
        guard connected, let viewer = update?.viewer, proposal?.id == id,
              proposal?.waiting.contains(viewer) == true else { return }
        _ = sendToHost(.decision(id, accept))
    }

    public func withdrawProposal(_ id: UUID) {
        guard isHost, proposal?.id == id else { return }
        cancelProposal(nil)
    }

    private func sendProposal() {
        for link in Array(links.values) where link.seat != nil && link.supportedChanges != nil {
            sendToGuest(.proposal(proposal), wire: link.wire)
        }
    }

    private func cancelProposal(_ issue: TableChangeIssue?) {
        proposal = nil
        changeIssue = issue
        sendProposal()
    }

    private func applyRules(_ rules: TableRules, revision: Int) {
        guard let current = host, current.match.revision == revision,
              let next = current.match.changingRules(to: rules.selection, houseRules: rules.houseRules,
                                                     reveal: rules.reveal) else {
            cancelProposal(.rosterChanged)
            return
        }
        proposal = nil
        host?.selectedRuleset = rules.selection
        host?.match = next
        host?.configuration = UUID()
        broadcast()
        guard host != nil else { return }
        sendProposal()
        // Re-publish the v1/v2 discovery record. Accepted channels are independent of the listener.
        stopListener()
        openListener()
    }

    public func startMatch() {
        var random = SystemRandomNumberGenerator()
        startMatch(using: &random)
    }

    func startMatch(using random: inout some RandomNumberGenerator) {
        guard hostingAllowed() else { notice = .startLocked; return }
        guard canStart, listener != nil, host?.match.start(using: &random) == true else { return }
        broadcast()
    }

    public func submit(_ move: Move) -> Bool {
        guard !paused, submission == nil, let update, update.table?.canSubmit(move) == true else { return false }
        var submitted = Submission(move: move, revision: update.revision, window: TableResponseWindow(update.table))
        if host != nil {
            guard host?.match.submit(move, seat: .east, basedOn: update.revision) == true else { return false }
            if submitted.window != nil {
                submitted.acknowledged = true
                submission = submitted
            }
            return broadcast()
        }
        guard let wireID = guest?.wire.id, sendToHost(.move(move, update.revision, id: submitted.id)) else { return false }
        submission = submitted
        let id = submitted.id
        submissionTimeout = Task { [weak self, moveReplyTimeout] in
            do { try await Task.sleep(for: moveReplyTimeout) } catch { return }
            guard let self, submission?.id == id, submission?.acknowledged == false,
                  connected, let wire = guest?.wire, wire.id == wireID else { return }
            // Rejoining replaces the old link on the host before it sends a fresh table.
            // Keep the submission so that snapshot can tell us whether the host recorded it.
            wire.close()
        }
        return true
    }

    private func clearSubmission() {
        submissionTimeout?.cancel()
        submissionTimeout = nil
        submission = nil
    }

    private func reconcileSubmission(with update: RoomUpdate) {
        if let previous = overriddenSubmission,
           update.table.map({ previous.window.matchesSettledDiscard(in: $0) }) != true {
            overriddenSubmission = nil
        }
        guard var submission else { return }
        let receipt = update.moveReceipt.flatMap { $0.id == submission.id ? $0 : nil }
        if let window = submission.window, TableResponseWindow(update.table) != window {
            // A higher-priority claim can settle before this guest's move reaches the host.
            if let table = update.table, table.discardClaimFeedback == nil, submission.move != .pass,
               let winner = window.overridingMove(in: table) {
                overriddenSubmission = (window, .overridden(submission.move, by: winner))
            }
            clearSubmission()
            return
        }
        if receipt?.accepted == false { clearSubmission(); return }
        if submission.window != nil {
            // Older hosts omit receipts. Their projection removes your move once it is recorded.
            let recorded = update.revision > submission.revision && update.table?.canSubmit(submission.move) == false
            if !submission.acknowledged, receipt?.accepted == true || recorded {
                submission.acknowledged = true
                self.submission = submission
                submissionTimeout?.cancel()
                submissionTimeout = nil
            }
            // A Goulash dealer can still take an opening win after responding to the exchange.
            if submission.acknowledged, let table = update.table,
               table.goulashExchangePass != nil, table.moves == [.win] {
                clearSubmission()
            }
        } else if receipt != nil || (update.revision > submission.revision && update.table?.canSubmit(submission.move) != true) {
            clearSubmission()
        }
    }

    public func advanceComputer() {
        if !paused, host?.match.advanceComputer() == true { broadcast() }
    }

    public func finishOpening(_ round: Int) {
        guard openingRound == round else { return }
        openingRound = nil
        scheduleComputerTurn()
    }

    public func nextHand() {
        if host != nil, hostingAllowed(), !paused, host?.match.nextHand() == true { broadcast() }
    }

    public func substitute(_ seat: Seat) {
        guard host?.match.players.contains(where: { $0.seat == seat && !$0.connected }) == true,
              host?.match.release(seat) == true else { return }
        broadcast()
    }

    public func setBackgrounded(_ inBackground: Bool) {
        guard suspended != inBackground else { return }
        suspended = inBackground
        revision += 1
        computerTurn?.cancel()
        computerTurn = nil
        if suspended {
            cancelHostSwitch()
            openingRound = nil
            closeBrowser()
            invitations.pause()
            stopListener()
            retry?.cancel()
            retry = nil
            recoveryDeadline?.cancel()
            recoveryDeadline = nil
            let connections = links.values.map(\.wire)
            connections.forEach { $0.close() }
            guest?.wire.close()
        } else if host != nil {
            openListener()
        } else if target != nil {
            browse()
            if didConnect { beginRecovery() }
            else { tryReconnect() }
        }
        if !suspended, wantsDiscovery { browse() }
        if !suspended {
            advanceInviteSearch()
            scheduleComputerTurn()
        }
    }

    public func retryRecovery() {
        guard recovery == .unavailable, !suspended else { return }
        recovery = nil
        beginRecovery()
    }

    public func returnToLobby() {
        guard host == nil, target != nil, !connected else { return }
        resetRoom()
    }

    private func endHostedTable() -> Bool {
        do {
            try hostSlot?.storage.remove()
        } catch {
            hostSaveError = .unavailable
            return false
        }
        hostSaveError = nil
        let closing = Array(links.values)
        for link in closing where link.seat != nil { sendToGuest(.closed, wire: link.wire) }
        links = [:]
        closing.forEach { $0.wire.finishSending() }
        if hostSlot?.owner === self { hostSlot?.owner = nil }
        host = nil
        stopListener()
        computerTurn?.cancel()
        computerTurn = nil
        proposal = nil
        changeIssue = nil
        clearSubmission()
        overriddenSubmission = nil
        rackOrder = nil
        openingRound = nil
        update = nil
        return true
    }

    public func leave() {
        guard !leaving else { return }
        if host != nil {
            cancelHostSwitch()
            if endHostedTable() { finishLeaving(confirmed: true) }
            else { inviteAfterLeaving = nil }
            return
        }
        // An explicit exit releases the guest seat. A transport loss keeps it reserved.
        if connected, let wire = guest?.wire, sendToHost(.leave) {
            leaving = true
            // Keep receiving until the host confirms that it released this seat.
            leaveDeadline = Task { [weak wire] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                wire?.close()
            }
            return
        }
        if needsHandReviewConfirmation, let roomID, seat(in: roomID)?.confirmed == false {
            // The host requested consent before it assigned this first-time guest a seat.
            forgetSeat(in: roomID)
        }
        let hasSavedSeat = target.flatMap { seat(in: $0.id) } != nil
        finishLeaving(confirmed: !hasSavedSeat)
    }

    private func finishLeaving(confirmed: Bool) {
        let next = inviteAfterLeaving
        if !confirmed, next != nil { unconfirmedRoomID = roomID }
        resetRoom()
        if let next {
            latestInvitationID = next.id
            findRoom(next)
        } else if !confirmed {
            notice = .leaveUnconfirmed
        }
    }

    private func resetRoom() {
        inviteAfterLeaving = nil
        if hostSlot?.owner === self { hostSlot?.owner = nil }
        host = nil
        proposal = nil
        changeIssue = nil
        target = nil
        update = nil
        needsHandReviewConfirmation = false
        clearSubmission()
        overriddenSubmission = nil
        openingRound = nil
        rackOrder = nil
        // If the current table ends independently, its invitation still belongs to the player.
        if roomSwitch == nil { cancelInviteSearch() }
        computerTurn?.cancel()
        computerTurn = nil
        connected = false
        leaving = false
        leaveDeadline?.cancel()
        leaveDeadline = nil
        didConnect = false
        returningToSeat = false
        automaticallyReturning = false
        retry?.cancel()
        retry = nil
        clearRecovery()
        stopListener()
        let connections = links.values.map(\.wire)
        links = [:]
        connections.forEach { $0.close() }
        let departing = guest
        guest = nil
        departing?.wire.close()
        notice = nil
        revision += 1
    }

    static func discoveredRoom(from txt: NWTXTRecord, endpoint: NWEndpoint) -> DiscoveredRoom? {
        guard let room = discovery.advertisement(from: txt, endpoint: endpoint) else { return nil }
        return discoveredRoom(from: room)
    }

    private static func discoveredRoom(from room: NearbyService.Advertisement) -> DiscoveredRoom? {
        let rawRules = room.record["rules"]
        let ruleset = rawRules.flatMap(FuzhouRuleset.init(rawValue:))
        guard room.version == "1" || ruleset != nil, rawRules == nil || ruleset != nil else { return nil }
        return DiscoveredRoom(id: room.id, name: NearbyMatch.normalizedName(room.name),
                              endpoint: room.endpoint, publicKey: room.publicKey, advertisedRuleset: ruleset,
                              advertisesCustomRules: ruleset?.isFuzhou == true && room.record["custom"] == "1",
                              configuration: room.record["config"].flatMap(UUID.init(uuidString:)))
    }

    func discoveredRoomsChanged(_ available: [UUID: DiscoveredRoom]) {
        rooms = available.values.sorted { ($0.name, $0.code) < ($1.name, $1.code) }
        advanceInviteSearch()
        if let target, let discovered = available[target.id], discovered.publicKey == target.publicKey, guest == nil {
            tryReconnect()
        }
    }

    static func roomTXTRecord(id: UUID, name: String, publicKey: Data, ruleset: FuzhouRuleset? = nil,
                              usesCustomRules: Bool = false, configuration: UUID? = nil) -> NWTXTRecord {
        // Version 1.5.1 only discovers v1 records and can only join Fuzhou games.
        // Advertise regional tables with v2 so those clients skip them before joining.
        let version = switch ruleset {
        case nil, .legacy, .pureSuit, .oldThree: "1"
        default: "2"
        }
        var fields: [String: String] = [:]
        if let ruleset { fields["rules"] = ruleset.rawValue }
        fields["config"] = configuration?.uuidString
        if usesCustomRules, ruleset?.isFuzhou == true { fields["custom"] = "1" }
        return discovery.record(id: id, name: name, publicKey: publicKey, version: version, metadata: fields) {
            NearbyMatch.normalizedName($0)
        }
    }

    private func openListener() {
        guard let host, !suspended, listener == nil else { return }
        do {
            let open = NearbyListener()
            let txt = advertises ? Self.roomTXTRecord(id: host.id, name: host.name,
                                                      publicKey: host.agreementKey.publicKey.rawRepresentation,
                                                      ruleset: host.match.ruleset, usesCustomRules: host.match.usesCustomRules,
                                                      configuration: host.configuration) : nil
            try open.start(service: Self.discovery, room: host.id, key: host.agreementKey, advertisement: txt,
                           stateChanged: { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    notice = nil
                    if !advertises { self.host?.becameReady = true }
                case .advertised:
                    self.host?.becameReady = true
                case .waiting:
                    notice = .hostingWaiting
                case .failed:
                    notice = .hostingFailed
                    stopListener()
                }
            }, accept: { [weak self] channel in
                guard let self else { channel.close(); return }
                accept(channel)
            })
            listener = open
        } catch {
            notice = .hostingFailed
        }
    }

    private func stopListener() {
        let open = listener
        listener = nil
        open?.cancel()
    }

    private func accept(_ wire: NearbyChannel) {
        guard links.count < 8 else { wire.close(); return }
        links[wire.id] = Link(wire: wire)
        wire.received = { [weak self] wire, data in self?.hostReceived(data, from: wire) }
        wire.ended = { [weak self] wire in self?.hostLost(wire) }
        wire.start()
    }

    private func hostReceived(_ data: Data, from wire: NearbyChannel) {
        guard let host, let link = links[wire.id] else { wire.close(); return }
        do {
            switch try JSONDecoder().decode(GuestMessage.self, from: data) {
            case let .join(key, name, supportsHandReview, acceptsHandReview, supportedRegionalRules, supportsChanges, configuration):
                guard link.seat == nil else { wire.close(); return }
                if supportsChanges == true, configuration != host.configuration, !host.match.ownsSeat(key) {
                    sendToGuest(.rulesChanged, wire: wire)
                    return
                }
                if supportsChanges != true, !host.match.started, host.hasStaleLegacyJoin(key) {
                    // A legacy rejection forgets the stale key. A manual join uses a fresh one.
                    sendToGuest(.rejected, wire: wire)
                    return
                }
                if !host.match.ruleset.isFuzhou, supportedRegionalRules?.contains(host.match.ruleset.rawValue) != true {
                    sendToGuest(supportedRegionalRules == nil ? .rejected : .incompatibleRules, wire: wire)
                    return
                }
                if host.match.revealsSettledHands, supportsHandReview == true, acceptsHandReview != true {
                    // The prompt outlives this connection and can span a host restart.
                    if supportsChanges != true, self.host?.rememberLegacyJoin(key) == true, !checkpoint() { return }
                    sendToGuest(.handReviewConfirmationRequired, wire: wire)
                    return
                }
                guard let seat = self.host?.match.join(key: key, name: name,
                                                       acceptsHandReview: supportsHandReview == true && acceptsHandReview == true) else {
                    sendToGuest(.rejected, wire: wire)
                    return
                }
                if supportsChanges != true { self.host?.rememberLegacyJoin(key) }
                for previous in Array(links.values) where previous.seat == seat && previous.wire.id != wire.id {
                    links.removeValue(forKey: previous.wire.id)
                    previous.wire.close()
                }
                links[wire.id]?.seat = seat
                if supportsChanges == true && supportsHandReview == true {
                    links[wire.id]?.supportedChanges = Set(supportedRegionalRules ?? [])
                }
                wire.accepted()
                broadcast()
            case let .decision(id, accepted):
                guard let seat = link.seat, link.supportedChanges != nil, proposal?.id == id,
                      proposal?.waiting.contains(seat) == true else { return }
                guard accepted else { cancelProposal(.declined); return }
                proposal?.waiting.remove(seat)
                if let proposal, proposal.waiting.isEmpty {
                    applyRules(proposal.rules, revision: proposal.revision)
                } else {
                    sendProposal()
                }
            case let .move(move, basedOn, id):
                guard let seat = link.seat else { wire.close(); return }
                if self.host?.match.submit(move, seat: seat, basedOn: basedOn) == true {
                    broadcast(receipt: id.map { RoomUpdate.MoveReceipt(id: $0, accepted: true) }, to: seat)
                } else if var update = self.host?.match.update(for: seat) {
                    update.moveReceipt = id.map { RoomUpdate.MoveReceipt(id: $0, accepted: false) }
                    sendToGuest(.update(update), wire: wire)
                }
            case .leave:
                guard let seat = link.seat else { wire.close(); return }
                _ = self.host?.match.release(seat)
                links[wire.id]?.seat = nil
                broadcast()
                if self.host != nil { sendToGuest(.closed, wire: wire) }
            }
        } catch {
            wire.close()
        }
    }

    private func hostLost(_ wire: NearbyChannel) {
        if let link = links.removeValue(forKey: wire.id), let seat = link.seat {
            host?.match.disconnect(seat)
            broadcast()
        }
    }

    @discardableResult
    private func broadcast(receipt: RoomUpdate.MoveReceipt? = nil, to recipient: Seat? = nil) -> Bool {
        guard let host, checkpoint() else { return false }
        if let proposal, proposal.revision != host.match.revision { cancelProposal(.rosterChanged) }
        publish(host.match.update(for: .east))
        for link in Array(links.values) {
            if let seat = link.seat {
                var update = host.match.update(for: seat)
                if link.supportedChanges != nil { update.approvedConfiguration = host.configuration }
                if seat == recipient { update.moveReceipt = receipt }
                sendToGuest(.update(update), wire: link.wire)
            }
        }
        scheduleComputerTurn()
        return true
    }

    private func scheduleComputerTurn() {
        computerTurn?.cancel()
        computerTurn = nil
        guard computerHasMove, openingRound == nil, let roomID = host?.id else { return }
        let expectedRevision = update?.revision
        let delay = table?.step == .turn ? Int.random(in: 1150...1420) : Int.random(in: 220...360)
        computerTurn = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard let self, !Task.isCancelled, host?.id == roomID,
                  update?.revision == expectedRevision, openingRound == nil, computerHasMove else { return }
            computerTurn = nil
            advanceComputer()
        }
    }

    private func sendToGuest(_ message: HostMessage, wire: NearbyChannel) {
        guard links[wire.id] != nil else { return }
        if !wire.send(message) { wire.close() }
    }

    private func prepareSeatForJoin(_ room: DiscoveredRoom) -> Bool {
        if seat(in: room.id) != nil {
            return seatStorageIssue == nil || persistSeats()
        }
        // The host may reserve this key even if its first reply never arrives.
        seats.append(GuestSeat(roomID: room.id, hostKey: room.publicKey, hostName: room.name,
                               seatKey: seatKey, guestName: guestName))
        return persistSeats()
    }

    private func connect(_ room: DiscoveredRoom) {
        guard guest == nil, !suspended, let target else { return }
        // Discovery may refresh the endpoint, but it cannot approve different rules.
        guard didConnect || isSameInvitationRoom(target, as: room) else {
            endJoinAttempt()
            notice = .rulesChanged
            return
        }
        do {
            let wire = try NearbyChannel(connectingTo: room.endpoint, room: room.id, hostKey: room.publicKey)
            guest = Link(wire: wire)
            wire.opened = { [weak self] wire in
                guard let self, guest?.wire.id == wire.id else { return }
                let saved = seat(in: room.id)
                let consent = saved?.approvedConfiguration == target.configuration ? saved?.acceptsHandReview : nil
                let join = GuestMessage.join(seatKey, guestName, supportsHandReview: true,
                                             acceptsHandReview: consent,
                                             supportedRegionalRules: (FuzhouRuleset.regionalRulesets + FuzhouRuleset.importedRulesets).map(\.rawValue),
                                             supportsChanges: true, configuration: target.configuration)
                if sendToHost(join), guest?.wire.id == wire.id { guest?.joinSent = true }
            }
            wire.received = { [weak self] wire, frame in self?.guestReceived(frame, from: wire) }
            wire.ended = { [weak self] wire in self?.guestLost(wire) }
            wire.start { [weak self] wire in
                guard let self, guest?.wire.id == wire.id else { return false }
                guard prepareSeatForJoin(room) else { endJoinAttempt(); return false }
                return true
            }
        } catch {
            automaticallyReturning = false
            notice = .roomUnreachable
            self.target = nil
        }
    }

    private func guestReceived(_ data: Data, from wire: NearbyChannel) {
        guard guest?.wire.id == wire.id, let target else { return }
        do {
            switch try JSONDecoder().decode(HostMessage.self, from: data) {
            case .proposal(let next):
                guard connected, !leaving, table == nil else { return }
                if let next, next.revision != update?.revision { return }
                proposal = next
            case .update(let update):
                guard !leaving else { return }
                if switchingHost, !endHostedTable() {
                    // Transport loss frees a waiting seat and preserves a dealt reservation.
                    cancelHostSwitch()
                    return
                }
                // An accepted update advances the guest's approval. Rediscovery alone never can.
                if let approved = update.approvedConfiguration {
                    self.target?.configuration = approved
                }
                let resuming = !connected && (didConnect || returningToSeat)
                connected = true
                didConnect = true
                if unconfirmedRoomID == target.id { unconfirmedRoomID = nil }
                clearRecovery()
                // Updates from the current host do not verify an invitation to a different table.
                if roomSwitch == nil || notice != .hostUnverified { notice = nil }
                automaticallyReturning = false
                if var accepted = seat(in: target.id), accepted.confirmed != true || seats.last != accepted ||
                    accepted.acceptsHandReview != update.revealsSettledHands ||
                    accepted.approvedConfiguration != self.target?.configuration {
                    accepted.approvedConfiguration = self.target?.configuration
                    accepted.acceptsHandReview = update.revealsSettledHands
                    accepted.confirmed = true
                    seats.removeAll { $0.roomID == target.id }
                    seats.append(accepted)
                    persistSeats()
                }
                wire.accepted()
                publish(update, resuming: resuming)
            case .handReviewConfirmationRequired:
                // A guest awaiting consent has no host reservation and can decide while disconnected.
                guest = nil
                wire.close()
                clearRecovery()
                automaticallyReturning = false
                needsHandReviewConfirmation = true
                notice = nil
            case .rulesChanged:
                // The host explicitly confirmed this key has no reservation under the new rules.
                forgetSeat(in: target.id)
                endJoinAttempt()
                notice = .rulesChanged
            case .incompatibleRules:
                if seat(in: target.id)?.confirmed == false { forgetSeat(in: target.id) }
                endJoinAttempt()
                notice = .incompatibleRules
            case .rejected:
                let returning = didConnect || seat(in: target.id)?.confirmed == true
                forgetSeat(in: target.id)
                endJoinAttempt()
                notice = returning ? .seatReleased : .roomFullOrStarted
            case .closed:
                forgetSeat(in: target.id)
                if leaving {
                    finishLeaving(confirmed: true)
                } else {
                    endJoinAttempt()
                    notice = .hostClosed
                }
            }
        } catch { wire.close() }
    }

    private func guestLost(_ wire: NearbyChannel) {
        guard guest?.wire.id == wire.id else { return }
        if switchingHost {
            cancelHostSwitch()
            notice = .joinFailed
            return
        }
        guest = nil
        proposal = nil
        connected = false
        openingRound = nil
        revision += 1
        if leaving {
            finishLeaving(confirmed: false)
        } else if !didConnect, !suspended {
            automaticallyReturning = false
            target = nil
            notice = .joinFailed
        } else if target != nil {
            beginRecovery()
        }
    }

    private func beginRecovery() {
        guard !suspended, !connected, !leaving, recovery != .unavailable, let roomID = target?.id else { return }
        recovery = .reconnecting
        if recoveryDeadline == nil {
            recoveryDeadline = Task { [weak self] in
                guard let delay = self?.recoveryTimeout else { return }
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self, target?.id == roomID, !connected, !suspended else { return }
                recoveryDeadline = nil
                recovery = .unavailable
                retry?.cancel()
                retry = nil
                guest?.wire.close()
            }
        }
        tryReconnect()
    }

    private func clearRecovery() {
        recoveryDeadline?.cancel()
        recoveryDeadline = nil
        recovery = nil
    }

    private func tryReconnect() {
        guard !suspended, !needsHandReviewConfirmation, recovery != .unavailable,
              guest == nil, retry == nil, let target else { return }
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self else { return }
            retry = nil
            guard self.target?.id == target.id else { return }
            let fresh = rooms.first { $0.id == target.id && $0.publicKey == target.publicKey }
            connect(fresh ?? target)
        }
    }

    private func sendToHost(_ message: GuestMessage) -> Bool {
        guest?.wire.send(message) ?? false
    }

    private func publish(_ update: RoomUpdate, resuming: Bool = false) {
        reconcileSubmission(with: update)
        // Any unrecorded request from the replaced link can no longer reach the host.
        if resuming, submission?.acknowledged == false { clearSubmission() }
        let previous = self.update?.table
        let startsHand = previous?.roundNumber != update.table?.roundNumber ||
            (previous?.result != nil && update.table?.result == nil)
        if startsHand { rackOrder = nil }
        if let table = update.table, table.isOpeningLayout, startsHand {
            // Guests animate the initial deal. Subsequent deals and reconnects present the host's board immediately.
            openingRound = !resuming && (isHost || previous == nil) ? table.roundNumber : nil
        } else if resuming || update.table?.isOpeningLayout != true ||
                    previous?.step != update.table?.step || previous?.lastDraw != update.table?.lastDraw {
            openingRound = nil
        }
        self.update = update
        revision += 1
    }
}
