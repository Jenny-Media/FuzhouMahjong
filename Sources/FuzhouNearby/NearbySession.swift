import CryptoKit
import Foundation
import FuzhouCore
import Network
import Observation

public struct DiscoveredRoom: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    let endpoint: NWEndpoint
    let publicKey: Data
    public var advertisedRuleset: FuzhouRuleset? = nil
    public var advertisesCustomRules = false

    public var code: String { String(id.uuidString.prefix(4)) }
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
    public enum InviteSearch: Equatable, Sendable {
        case searching, unavailable, confirmJoin, confirmSwitch, switchUnavailable
    }

    public struct RoomSwitch: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let from: UUID
        public let to: UUID
    }

    public enum Notice: Equatable, Sendable {
        case discoveryWaiting, discoveryFailed, hostingLocked, hostUnverified, joining
        case searchingForInvite, invitedRoomUnavailable, startLocked, leaveUnconfirmed
        case hostingWaiting, hostingFailed, roomUnreachable, seatReleased, roomFullOrStarted, hostClosed, joinFailed
        case incompatibleRules
    }

    public enum SeatStorageIssue: Equatable, Sendable {
        case readFailed, clearFailed, saveFailed
    }

    static let service = "_fuzhou._tcp"
    private let advertises: Bool
    private let recoveryTimeout: Duration
    private let inviteTimeout: Duration
    private let moveReplyTimeout: Duration

    private struct GuestSeat: Codable, Equatable {
        let roomID: UUID
        let hostKey: Data
        let hostName: String
        let seatKey: UUID
        let guestName: String
        var confirmed: Bool? = false // Absent in the two legacy file layouts.
        var acceptsHandReview: Bool? = nil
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
        self.init(loopback: false, seatFile: file, hostingAllowed: hostingAllowed)
    }

    init(loopback: Bool, recoveryTimeout: Duration = .seconds(15), inviteTimeout: Duration = .seconds(15),
         moveReplyTimeout: Duration = .seconds(4), seatFile: URL? = nil,
         hostingAllowed: @escaping @MainActor () -> Bool = { true }) {
        self.hostingAllowed = hostingAllowed
        self.seatFile = seatFile
        advertises = !loopback
        self.recoveryTimeout = recoveryTimeout
        self.inviteTimeout = inviteTimeout
        self.moveReplyTimeout = moveReplyTimeout
        readSeats()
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
                              advertisedRuleset: host.match.ruleset, advertisesCustomRules: host.match.usesCustomRules)
    }

    private enum GuestMessage: Codable {
        case join(UUID, String, supportsHandReview: Bool?, acceptsHandReview: Bool?, supportedRegionalRules: [String]?)
        case move(Move, Int, id: UUID?)
        case leave
    }

    private enum HostMessage: Codable {
        case update(RoomUpdate)
        case handReviewConfirmationRequired
        case incompatibleRules
        case rejected
        case closed
    }

    private struct Link {
        let wire: NearbyWire
        var cipher: NearbyCipher?
        var seat: Seat?
    }

    private struct HostedRoom {
        let id = UUID()
        let agreementKey = Curve25519.KeyAgreement.PrivateKey()
        let name: String
        let selectedRuleset: FuzhouRuleset
        var match: NearbyMatch
        var becameReady = false
    }

    private struct Submission {
        let id = UUID()
        let move: Move
        let revision: Int
        let window: TableResponseWindow?
        var acknowledged = false
    }

    private var browser: NWBrowser?
    private var listener: NWListener?
    private var host: HostedRoom?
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
    private var inviteDeadline: Task<Void, Never>?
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
    public private(set) var inviteSearch: InviteSearch?
    public private(set) var latestInvitationID: UUID?
    public var roomSwitch: RoomSwitch? {
        guard inviteSearch == .confirmSwitch || inviteSearch == .switchUnavailable,
              let pendingInvite, let from = pendingInvite.previousRoomID else { return nil }
        return RoomSwitch(id: pendingInvite.id, from: from, to: pendingInvite.roomID)
    }
    public var inviteDestination: DiscoveredRoom? {
        guard let pendingInvite else { return nil }
        return rooms.first { $0.id == pendingInvite.roomID }
    }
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
    public var roomName: String? { host?.name ?? target?.name }
    public var roomID: UUID? { host?.id ?? target?.id }
    /// The current hosted room once it has become available to other players.
    public var readyHostedRoomID: UUID? { host?.becameReady == true ? host?.id : nil }
    /// The host's selection before a custom Fuzhou preset is applied to the match.
    public var hostedRulesetSelection: FuzhouRuleset? { host?.selectedRuleset }
    public var canStart: Bool { !suspended && host?.match.canStart == true }

    public func browse() {
        wantsDiscovery = true
        guard advertises, !suspended, browser == nil else { return }
        let search = NWBrowser(for: .bonjourWithTXTRecord(type: Self.service, domain: nil),
                               using: Self.parameters())
        browser = search
        search.stateUpdateHandler = { [weak self, weak search] state in
            Task { @MainActor [weak self] in
                guard let self, let search, browser === search else { return }
                switch state {
                case .ready:
                    if !isInRoom, inviteSearch == nil { notice = nil }
                case .waiting:
                    if !isInRoom { notice = .discoveryWaiting }
                case .failed:
                    notice = .discoveryFailed
                    closeBrowser()
                default: break
                }
            }
        }
        search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
            Task { @MainActor [weak self] in
                guard let self, let search, browser === search else { return }
                readRooms(results)
            }
        }
        search.start(queue: .main)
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

    public func create(name: String, ruleset: FuzhouRuleset = .pureSuit, houseRules: FuzhouHouseRules? = nil,
                       revealsSettledHands: Bool = false, handList: ListedMahjongHandList? = nil) {
        beginLobbyChoice()
        guard !isInRoom else { return }
        guard ruleset.handListEdition == nil || handList?.edition == ruleset.handListEdition else { return }
        guard hostingAllowed() else { notice = .hostingLocked; return }
        cancelInviteSearch()
        let name = NearbyMatch.normalizedName(name)
        let match = NearbyMatch(hostName: name, ruleset: ruleset, houseRules: houseRules,
                                revealsSettledHands: revealsSettledHands, handList: handList)
        host = HostedRoom(name: name, selectedRuleset: ruleset, match: match)
        notice = nil
        broadcast()
        openListener()
    }

    public func join(_ room: DiscoveredRoom, name: String) {
        beginLobbyChoice()
        startJoin(room, name: { name })
    }

    private func startJoin(_ room: DiscoveredRoom, name: @MainActor () -> String) {
        guard !isInRoom, !needsSeatRead || readSeats() else { return }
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
        seats[index].acceptsHandReview = true
        guard persistSeats() else { return }
        needsHandReviewConfirmation = false
        notice = .joining
        let room = rooms.first { $0.id == target.id && $0.publicKey == target.publicKey } ?? target
        connect(room)
    }

    public func declineHandReview() {
        guard needsHandReviewConfirmation, let target else { return }
        forgetSeat(in: target.id)
        resetRoom()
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
            try writeSeatData(Data(count: 4096), to: probe)
            try FileManager.default.removeItem(at: probe)
            seatStorageIssue = nil
            return true
        } catch {
            seatStorageIssue = .saveFailed
            return false
        }
    }

    private func writeSeatData(_ data: Data, to file: URL) throws {
        var directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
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
                try writeSeatData(JSONEncoder().encode(SeatArchive(seats)), to: seatFile)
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
            inviteSearch = .confirmSwitch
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
        if isInRoom {
            inviteAfterLeaving = invite
            leave()
        } else {
            findRoom(invite)
        }
    }

    private func findRoom(_ invite: PendingInvite) {
        guard !isInRoom, !needsSeatRead || readSeats() else { return }
        pendingInvite = invite
        inviteSearch = .searching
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
            inviteSearch = .confirmSwitch
            advanceInviteSearch()
            browse()
        } else {
            beginLobbyChoice()
            findRoom(pendingInvite)
        }
    }

    public func cancelInviteSearch() {
        cancelInviteDeadline()
        if notice == .searchingForInvite || notice == .invitedRoomUnavailable ||
            (roomSwitch != nil && notice == .hostUnverified) {
            notice = nil
        }
        pendingInvite = nil
        inviteSearch = nil
    }

    private func cancelInviteDeadline() {
        inviteDeadline?.cancel()
        inviteDeadline = nil
    }

    private func advanceInviteSearch() {
        guard let pendingInvite, !suspended else { return }
        if roomSwitch != nil {
            guard pendingInvite.previewsRules else { return }
            if inviteDestination != nil {
                cancelInviteDeadline()
                inviteSearch = .confirmSwitch
            } else if inviteSearch == .confirmSwitch, inviteDeadline == nil {
                startInviteDeadline(for: pendingInvite.id)
            }
            return
        }
        guard inviteSearch == .searching || inviteSearch == .confirmJoin, !isInRoom else { return }
        guard let room = inviteDestination else {
            if inviteSearch == .confirmJoin {
                inviteSearch = .searching
                notice = .searchingForInvite
            }
            if inviteDeadline == nil { startInviteDeadline(for: pendingInvite.id) }
            return
        }
        if inviteJoiningDeferred || (pendingInvite.previewsRules
            && !isSameInvitationRoom(pendingInvite.approvedRoom, as: room)) {
            cancelInviteDeadline()
            if !inviteJoiningDeferred {
                inviteSearch = .confirmJoin
                notice = nil
            }
            return
        }
        startJoin(room, name: pendingInvite.name)
    }

    private func isSameInvitationRoom(_ preview: DiscoveredRoom?, as room: DiscoveredRoom) -> Bool {
        guard let preview else { return false }
        return preview.id == room.id && preview.publicKey == room.publicKey
            && preview.advertisedRuleset == room.advertisedRuleset
            && preview.advertisesCustomRules == room.advertisesCustomRules
    }

    private func startInviteDeadline(for invitationID: UUID) {
        let delay = inviteTimeout
        inviteDeadline = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, pendingInvite?.id == invitationID, !suspended else { return }
            inviteDeadline = nil
            switch inviteSearch {
            case .searching:
                inviteSearch = .unavailable
                notice = .invitedRoomUnavailable
            case .confirmSwitch:
                inviteSearch = .switchUnavailable
            default:
                break
            }
        }
    }

    public func startMatch() {
        var random = SystemRandomNumberGenerator()
        startMatch(using: &random)
    }

    func startMatch(using random: inout some RandomNumberGenerator) {
        guard hostingAllowed() else { notice = .startLocked; return }
        guard listener != nil, host?.match.start(using: &random) == true else { return }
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
            broadcast()
            return true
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
            openingRound = nil
            closeBrowser()
            cancelInviteDeadline()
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

    public func leave() {
        guard !leaving else { return }
        if host != nil {
            let closing = Array(links.values)
            for link in closing where link.seat != nil { sendToGuest(.closed, wire: link.wire) }
            links = [:]
            finishLeaving(confirmed: true)
            closing.forEach { $0.wire.finishSending() }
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
        host = nil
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

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    private func readRooms(_ results: Set<NWBrowser.Result>) {
        var available: [UUID: DiscoveredRoom] = [:]
        for result in results {
            guard case .bonjour(let txt) = result.metadata,
                  let room = Self.discoveredRoom(from: txt, endpoint: result.endpoint),
                  room.id != host?.id else { continue }
            available[room.id] = room
        }
        discoveredRoomsChanged(available)
    }

    static func discoveredRoom(from txt: NWTXTRecord, endpoint: NWEndpoint) -> DiscoveredRoom? {
        let rawRules = txt["rules"]
        let ruleset = rawRules.flatMap(FuzhouRuleset.init(rawValue:))
        guard txt["v"] == "1" || (txt["v"] == "2" && ruleset != nil),
              rawRules == nil || ruleset != nil,
              let rawID = txt["id"], let id = UUID(uuidString: rawID),
              let name = txt["name"], let rawKey = txt["key"], let key = Data(base64Encoded: rawKey),
              key.count == 32 else { return nil }
        return DiscoveredRoom(id: id, name: NearbyMatch.normalizedName(name),
                              endpoint: endpoint, publicKey: key, advertisedRuleset: ruleset,
                              advertisesCustomRules: ruleset?.isFuzhou == true && txt["custom"] == "1")
    }

    func discoveredRoomsChanged(_ available: [UUID: DiscoveredRoom]) {
        rooms = available.values.sorted { ($0.name, $0.code) < ($1.name, $1.code) }
        advanceInviteSearch()
        if let target, let discovered = available[target.id], discovered.publicKey == target.publicKey, guest == nil {
            tryReconnect()
        }
    }

    static func roomTXTRecord(id: UUID, name: String, publicKey: Data, ruleset: FuzhouRuleset? = nil,
                              usesCustomRules: Bool = false) -> NWTXTRecord {
        // A single TXT entry must fit its key, separator, and value in 255 bytes.
        var remainingBytes = 240
        var label = ""
        for character in name {
            let bytes = String(character).utf8.count
            guard bytes <= remainingBytes else { break }
            label.append(character)
            remainingBytes -= bytes
        }
        // Original clients accept v1 even when they cannot decode the advertised rules.
        // Have them skip rooms that would reject their join after they give up an existing seat.
        let version = switch ruleset {
        case nil, .legacy, .pureSuit, .oldThree, .hongKongClassical, .sichuanBloodBattle, .taiwanese16: "1"
        default: "2"
        }
        var fields = ["v": version, "id": id.uuidString, "name": NearbyMatch.normalizedName(label),
                      "key": publicKey.base64EncodedString()]
        if let ruleset { fields["rules"] = ruleset.rawValue }
        if usesCustomRules, ruleset?.isFuzhou == true { fields["custom"] = "1" }
        return NWTXTRecord(fields)
    }

    private func openListener() {
        guard let host, !suspended, listener == nil else { return }
        do {
            let parameters = Self.parameters()
            if !advertises {
                parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            }
            let open = try NWListener(using: parameters)
            if advertises {
                let txt = Self.roomTXTRecord(id: host.id, name: host.name,
                                             publicKey: host.agreementKey.publicKey.rawRepresentation,
                                             ruleset: host.match.ruleset, usesCustomRules: host.match.usesCustomRules)
                open.service = NWListener.Service(name: host.id.uuidString, type: Self.service, txtRecord: txt)
                open.serviceRegistrationUpdateHandler = { [weak self, weak open] change in
                    guard case .add = change else { return }
                    Task { @MainActor [weak self] in
                        guard let self, let open, listener === open else { return }
                        // A bound socket alone does not make a Bonjour room discoverable.
                        self.host?.becameReady = true
                    }
                }
            }
            listener = open
            open.newConnectionHandler = { [weak self, weak open] connection in
                Task { @MainActor [weak self] in
                    guard let self, let open, listener === open else { connection.cancel(); return }
                    accept(connection)
                }
            }
            open.stateUpdateHandler = { [weak self, weak open] state in
                Task { @MainActor [weak self] in
                    guard let self, let open, listener === open else { return }
                    switch state {
                    case .ready:
                        notice = nil
                        if !advertises { self.host?.becameReady = true }
                    case .waiting:
                        notice = .hostingWaiting
                    case .failed:
                        notice = .hostingFailed
                        stopListener()
                    default: break
                    }
                }
            }
            open.start(queue: .main)
        } catch {
            notice = .hostingFailed
        }
    }

    private func stopListener() {
        let open = listener
        listener = nil
        open?.cancel()
    }

    private func accept(_ connection: NWConnection) {
        guard links.count < 8 else { connection.cancel(); return }
        let wire = NearbyWire(connection)
        links[wire.id] = Link(wire: wire)
        wire.received = { [weak self] wire, data in self?.hostReceived(data, from: wire) }
        wire.ended = { [weak self] wire in self?.hostLost(wire) }
        wire.start()
    }

    private func hostReceived(_ data: Data, from wire: NearbyWire) {
        guard let host, var link = links[wire.id] else { wire.close(); return }
        do {
            if link.cipher == nil {
                link.cipher = try NearbyCipher(own: host.agreementKey, peer: data, room: host.id, host: true)
                links[wire.id] = link
                return
            }
            guard let clear = try link.cipher?.open(data) else { wire.close(); return }
            links[wire.id] = link
            switch try JSONDecoder().decode(GuestMessage.self, from: clear) {
            case let .join(key, name, supportsHandReview, acceptsHandReview, supportedRegionalRules):
                guard link.seat == nil else { wire.close(); return }
                if !host.match.ruleset.isFuzhou, supportedRegionalRules?.contains(host.match.ruleset.rawValue) != true {
                    sendToGuest(supportedRegionalRules == nil ? .rejected : .incompatibleRules, wire: wire)
                    return
                }
                if host.match.revealsSettledHands, supportsHandReview == true, acceptsHandReview != true {
                    sendToGuest(.handReviewConfirmationRequired, wire: wire)
                    return
                }
                guard let seat = self.host?.match.join(key: key, name: name,
                                                       acceptsHandReview: supportsHandReview == true && acceptsHandReview == true) else {
                    sendToGuest(.rejected, wire: wire)
                    return
                }
                for previous in Array(links.values) where previous.seat == seat && previous.wire.id != wire.id {
                    links.removeValue(forKey: previous.wire.id)
                    previous.wire.close()
                }
                links[wire.id]?.seat = seat
                wire.accepted()
                broadcast()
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
                sendToGuest(.closed, wire: wire)
                broadcast()
            }
        } catch {
            wire.close()
        }
    }

    private func hostLost(_ wire: NearbyWire) {
        if let link = links.removeValue(forKey: wire.id), let seat = link.seat {
            host?.match.disconnect(seat)
            broadcast()
        }
    }

    private func broadcast(receipt: RoomUpdate.MoveReceipt? = nil, to recipient: Seat? = nil) {
        guard let host else { return }
        publish(host.match.update(for: .east))
        for link in Array(links.values) {
            if let seat = link.seat {
                var update = host.match.update(for: seat)
                if seat == recipient { update.moveReceipt = receipt }
                sendToGuest(.update(update), wire: link.wire)
            }
        }
        scheduleComputerTurn()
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

    private func sendToGuest(_ message: HostMessage, wire: NearbyWire) {
        guard var link = links[wire.id] else { return }
        do {
            guard let data = try link.cipher?.seal(JSONEncoder().encode(message)) else { wire.close(); return }
            links[wire.id] = link
            wire.send(data)
        } catch { wire.close() }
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
        guard guest == nil, !suspended else { return }
        let own = Curve25519.KeyAgreement.PrivateKey()
        do {
            let cipher = try NearbyCipher(own: own, peer: room.publicKey, room: room.id, host: false)
            let wire = NearbyWire(NWConnection(to: room.endpoint, using: Self.parameters()))
            guest = Link(wire: wire, cipher: cipher)
            let guestKey = own.publicKey.rawRepresentation
            wire.opened = { [weak self] wire in
                guard let self, guest?.wire.id == wire.id else { return }
                guard prepareSeatForJoin(room) else { resetRoom(); return }
                wire.send(guestKey)
                _ = sendToHost(.join(seatKey, guestName, supportsHandReview: true,
                                     acceptsHandReview: seat(in: room.id)?.acceptsHandReview,
                                     supportedRegionalRules: (FuzhouRuleset.regionalRulesets + FuzhouRuleset.importedRulesets).map(\.rawValue)))
            }
            wire.received = { [weak self] wire, frame in self?.guestReceived(frame, from: wire) }
            wire.ended = { [weak self] wire in self?.guestLost(wire) }
            wire.start()
        } catch {
            automaticallyReturning = false
            notice = .roomUnreachable
            target = nil
        }
    }

    private func guestReceived(_ data: Data, from wire: NearbyWire) {
        guard var link = guest, link.wire.id == wire.id, let target else { return }
        do {
            guard let clear = try link.cipher?.open(data) else { wire.close(); return }
            guest = link
            switch try JSONDecoder().decode(HostMessage.self, from: clear) {
            case .update(let update):
                guard !leaving else { return }
                let resuming = !connected && (didConnect || returningToSeat)
                connected = true
                didConnect = true
                if unconfirmedRoomID == target.id { unconfirmedRoomID = nil }
                clearRecovery()
                // Updates from the current host do not verify an invitation to a different table.
                if roomSwitch == nil || notice != .hostUnverified { notice = nil }
                automaticallyReturning = false
                if var accepted = seat(in: target.id), accepted.confirmed != true || seats.last != accepted {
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
            case .incompatibleRules:
                resetRoom()
                notice = .incompatibleRules
            case .rejected:
                let returning = didConnect || seat(in: target.id)?.confirmed == true
                forgetSeat(in: target.id)
                resetRoom()
                notice = returning ? .seatReleased : .roomFullOrStarted
            case .closed:
                forgetSeat(in: target.id)
                if leaving {
                    finishLeaving(confirmed: true)
                } else {
                    resetRoom()
                    notice = .hostClosed
                }
            }
        } catch { wire.close() }
    }

    private func guestLost(_ wire: NearbyWire) {
        guard guest?.wire.id == wire.id else { return }
        guest = nil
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
        guard var link = guest else { return false }
        do {
            guard let data = try link.cipher?.seal(JSONEncoder().encode(message)) else { return false }
            guest = link
            link.wire.send(data)
            return true
        } catch {
            link.wire.close()
            return false
        }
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
