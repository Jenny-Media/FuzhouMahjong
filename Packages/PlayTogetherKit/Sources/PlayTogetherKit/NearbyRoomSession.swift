import CryptoKit
import Foundation
import Network
import Observation

public enum NearbyRoomStatus: Equatable, Sendable {
    case idle, browsing, hosting, connecting, awaitingApproval, joined, reconnecting, failed, closed
}

/// A discovery hint only. The host still checks the reservation and current seats on join.
public enum RoomAdmission: String, Sendable {
    case open, replacement, returning, full
}

public extension NearbyService.Advertisement {
    /// Older hosts omit this field. They still support the original join flow.
    var admission: RoomAdmission? { record["join"].flatMap(RoomAdmission.init(rawValue:)) }
}

private extension GameRoom {
    var admission: RoomAdmission {
        if unified != nil {
            if seats.contains(where: canAdmit) { return .open }
            return seats.contains(where: { $0.status == .disconnected }) ? .returning : .full
        }
        if phase == .lobby, seats.contains(where: { $0.status == .open }) { return .open }
        if phase == .paused, seats.contains(where: { $0.status == .open && game.requiresPlayer(at: $0.id) }) {
            return .replacement
        }
        return seats.contains(where: { $0.status == .disconnected }) ? .returning : .full
    }
}

public struct NearbyReplacementRequest: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let number: Int
}

public enum NearbyRoomError: Error, Equatable {
    case unavailable, joinRejected, moveRejected, disconnected
    case checkpointExists, incompatibleCheckpoint, invalidCheckpoint, checkpointFailed
}

private enum GuestRequest<Move: Codable & Sendable>: Codable {
    case inspectReservation(UUID)
    case wish(RoomWish, epoch: UUID)
    case join(game: String, name: String, token: UUID, features: Set<String>?, supportedGames: Set<String>?,
              membership: UUID?, reservationOnly: Bool?)
    case move(RoomAction<Move>)
    case leave
}

private enum HostReply<View: Codable & Sendable>: Codable {
    case reservation(RoomSeat?)
    case update(RoomSnapshot<View>)
    case rejectedMove(RoomSnapshot<View>)
    case awaitingApproval(number: Int?)
    case rejectedJoin, busy, closed
}

@MainActor
protocol RoomBrowser: AnyObject {
    func start(stateChanged: @escaping @MainActor (NearbyBrowser.State) -> Void,
               roomsChanged: @escaping @MainActor ([NearbyService.Advertisement]) -> Void)
    func cancel()
}

extension NearbyBrowser: RoomBrowser {}

/// One nearby room per session. Host recovery is opt-in. Guests retain their own per-room tokens.
@MainActor
@Observable
public final class NearbyRoomSession<Game: RoomGame> {
    public private(set) var status = NearbyRoomStatus.idle
    public private(set) var error: NearbyRoomError?
    public private(set) var rooms: [NearbyService.Advertisement] = []
    public private(set) var snapshot: RoomSnapshot<Game.View>?
    public private(set) var hostRoom: GameRoom<Game>?
    public var isHost: Bool { hostRoom != nil }
    public var pendingAction: Bool { pendingID != nil }
    public var canRetry: Bool {
        guard isHost else { return status == .failed && error == .disconnected }
        // A waiting listener can recover on its own. Also let a foreground host
        // restart discovery without giving up the room or its connected peers.
        return !backgrounded && (status == .failed || (status == .hosting && error == .unavailable))
    }
    public var replacementRequests: [NearbyReplacementRequest] {
        waiting.map { NearbyReplacementRequest(id: $0.key, name: $0.value.name, number: $0.value.number) }
            .sorted { $0.number < $1.number }
    }
    public var replacementNumber: Int? { status == .awaitingApproval ? approvalNumber : nil }

    private typealias Request = GuestRequest<Game.Move>
    private typealias Reply = HostReply<Game.View>
    private let service: NearbyService
    private let gameID: String
    private let supportedGameIDs: Set<String>
    private let advertisedGame: (@MainActor (Game) -> String)?
    private let retryLimit: Int
    private let receiptTimeout: Duration
    private let hostRecovery: NearbyHostRecovery?
    let listener = NearbyListener()
    @ObservationIgnored private var browser: (any RoomBrowser)?
    @ObservationIgnored var makeBrowser: @MainActor (NearbyService) -> any RoomBrowser = { NearbyBrowser(service: $0) }

    private struct Hosting {
        let key: Curve25519.KeyAgreement.PrivateKey
        let name: String
        let version: String
        var record: NWTXTRecord
        let advertise: Bool
        var closePending = false
    }

    private struct Reservation {
        var room: NearbyService.Advertisement
        let name: String
        let token: UUID
        let expectedMembership: UUID?
        // Discovery can change both the endpoint and the game before our first request.
        // A new member of a unified room must still join the game they reviewed.
        let previewedGame: String?
        var sentJoin = false
    }

    @ObservationIgnored private var hosting: Hosting?
    @ObservationIgnored private var listening = false
    @ObservationIgnored private(set) var peers: [UUID: NearbyChannel] = [:]
    @ObservationIgnored private var reservation: Reservation?
    @ObservationIgnored private(set) var guest: NearbyChannel?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var receiptDeadline: Task<Void, Never>?
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var backgrounded = false
    private var pendingID: UUID?
    private let features: Set<String>
    private struct Capabilities {
        let features: Set<String>
        let games: Set<String>
    }
    private var capabilities: [UUID: Capabilities] = [:]
    private var waiting: [UUID: (name: String, token: UUID, number: Int)] = [:]
    private var approvalNumber: Int?
    @ObservationIgnored private var lastRequestNumber = 0

    /// gameID is the default title and stable host recovery slot. A multi-title app
    /// lists additional IDs and supplies the active title for discovery on each round.
    public init(service: NearbyService, gameID: String, retryLimit: Int = 5,
                receiptTimeout: Duration = .seconds(8), hostRecovery: NearbyHostRecovery? = nil,
                features: Set<String> = [], additionalGameIDs: Set<String> = [],
                advertisedGame: (@MainActor (Game) -> String)? = nil) {
        self.service = service
        self.gameID = gameID
        self.supportedGameIDs = additionalGameIDs.union([gameID])
        self.advertisedGame = advertisedGame
        self.features = features
        self.retryLimit = max(1, retryLimit)
        self.receiptTimeout = receiptTimeout
        self.hostRecovery = hostRecovery
    }

    /// Feature hints only control optional interactions. A reconnecting device
    /// must advertise its own support even if it resumes an existing seat.
    public func allGuestsSupport(_ feature: String) -> Bool {
        guard let room = hostRoom else { return false }
        let connected = capabilities.filter { waiting[$0.key] == nil }
        return !connected.isEmpty && connected.count == room.seats.filter { $0.status == .connected }.count
            && connected.values.allSatisfy { $0.features.contains(feature) }
    }

    /// Check compatibility before offering to end an active round. An offline
    /// reservation must rejoin with a compatible client before changing titles.
    public func canSwitchGame(to id: String) -> Bool {
        guard let room = hostRoom, supportedGameIDs.contains(id) else { return false }
        if hosting?.record["game"] == id { return true }
        guard advertisedGame != nil, !room.seats.contains(where: { $0.status == .disconnected }) else { return false }
        return capabilities.allSatisfy { waiting[$0.key] != nil || $0.value.games.contains(id) }
    }

    private func supports(_ room: NearbyService.Advertisement) -> Bool {
        guard let id = room.record["game"] else { return false }
        return supportedGameIDs.contains(id)
    }

    private func title(for game: Game) throws -> String {
        guard let advertisedGame else { return gameID }
        let id = advertisedGame(game)
        guard supportedGameIDs.contains(id), !id.isEmpty, id.utf8.count <= 250 else {
            throw RoomError.invalidConfiguration
        }
        return id
    }

    public func browse() {
        guard !isHost, reservation == nil else { return }
        stopSearch()
        status = .browsing
        error = nil
        search()
    }

    private func stopSearch() {
        let previous = browser
        browser = nil
        if !rooms.isEmpty { rooms = [] }
        previous?.cancel()
    }

    private func search() {
        guard !backgrounded, browser == nil else { return }
        if status == .browsing { error = nil }
        let current = makeBrowser(service)
        browser = current
        current.start { [weak self, weak current] state in
            guard let self, let current, browser === current else { return }
            if case .failed = state { stopSearch() }
            guard status == .browsing else { return }
            switch state {
            case .ready:
                if error == .unavailable {
                    // A resumed browser may have no change to report for a surviving
                    // room. Start a fresh search before enabling an invitation again.
                    stopSearch()
                    search()
                }
            case .waiting:
                rooms = []
                error = .unavailable
            case .failed: status = .failed; error = .unavailable
            }
        } roomsChanged: { [weak self, weak current] results in
            guard let self, let current, browser === current, error != .unavailable else { return }
            discovered(results)
        }
    }

    func discovered(_ results: [NearbyService.Advertisement]) {
        let matching = results.filter { supports($0) }
        if status == .browsing {
            var seen = Set<UUID>()
            rooms = matching.filter { seen.insert($0.id).inserted }.sorted { $0.name < $1.name }
        } else if status == .reconnecting, let saved = reservation?.room,
                  let current = matching.first(where: {
                      $0.id == saved.id && $0.publicKey == saved.publicKey && $0.version == saved.version
                  }), current.endpoint != saved.endpoint {
            // A room can reappear on a different interface. Never send the token to a different key.
            reservation?.room = current
            closeGuest()
            reconnect()
        }
    }

    /// Setting advertise to false binds only to loopback.
    public func host(_ room: GameRoom<Game>, name: String, advertise: Bool = true) throws {
        guard let version = service.supportedVersions.sorted().first else {
            throw NearbyRoomError.unavailable
        }
        try beginHosting(room, name: name, version: version, key: .init(), advertise: advertise, checkpoint: .create)
    }

    public func savedHost() throws -> NearbySavedHost? {
        guard let saved = try hostRecovery?.load(Game.self, service: service, gameID: gameID) else { return nil }
        return NearbySavedHost(id: saved.room.id, name: saved.name, gameID: try title(for: saved.room.game),
                               phase: saved.room.phase, revision: saved.room.revision)
    }

    /// Only resume at the host's request. No socket or pending admission survives a relaunch.
    public func restoreHost(advertise: Bool = true) throws {
        guard let saved = try hostRecovery?.load(Game.self, service: service, gameID: gameID) else {
            throw NearbyRoomError.unavailable
        }
        try beginHosting(saved.room, name: saved.name, version: saved.version, key: saved.key,
                         advertise: advertise, checkpoint: .restore)
    }

    /// Also works when a newer or damaged checkpoint cannot be read.
    public func discardSavedHost() throws {
        guard !isHost, let hostRecovery else { throw NearbyRoomError.unavailable }
        try hostRecovery.discard(self, gameID: gameID)
    }

    /// Call synchronously after confirming the current save. Keep the previous checkpoint
    /// until the replacement can listen and its complete record can be written atomically.
    public func replaceSavedHost(_ room: GameRoom<Game>, name: String, advertise: Bool = true) throws {
        guard room.unified != nil, hostRecovery != nil, let version = service.supportedVersions.sorted().first else {
            throw NearbyRoomError.unavailable
        }
        try beginHosting(room, name: name, version: version, key: .init(), advertise: advertise, checkpoint: .replace)
    }

    private enum CheckpointAction { case create, restore, replace }

    private func beginHosting(_ room: GameRoom<Game>, name: String, version: String,
                              key: Curve25519.KeyAgreement.PrivateKey, advertise: Bool, checkpoint: CheckpointAction) throws {
        guard !isHost, reservation == nil, !backgrounded else { throw NearbyRoomError.unavailable }
        let title = try title(for: room.game)
        try hostRecovery?.claim(self, gameID: gameID)
        let record = service.record(id: room.id, name: name, publicKey: key.publicKey.rawRepresentation,
                                    version: version, metadata: ["game": title])
        hosting = Hosting(key: key, name: record["name"] ?? name, version: version,
                          record: record, advertise: advertise)
        var createdCheckpoint = false
        do {
            if checkpoint == .create, hostRecovery != nil {
                try saveHost(room, creating: true)
                createdCheckpoint = true
            }
            hostRoom = room
            try restartListener()
            if checkpoint == .replace, let hostRecovery, let hosting {
                // Listener callbacks run on the main actor after this synchronous commit.
                try hostRecovery.save(room, name: hosting.name, key: key, service: service,
                                      gameID: gameID, version: version, creating: false)
            }
        } catch {
            if checkpoint == .replace { listener.cancel(); listening = false }
            defer {
                hostRecovery?.release(self, gameID: gameID)
                hosting = nil
                hostRoom = nil
            }
            // Roll back only this attempt's new slot. A failed restore must remain retryable.
            if createdCheckpoint { try hostRecovery?.discard(self, gameID: gameID) }
            throw error
        }
        stopSearch()
        lastRequestNumber = 0
        snapshot = room.hostSnapshot
        error = nil
        status = .hosting
    }

    var localAdvertisement: NearbyService.Advertisement? {
        guard listening, let hosting, !hosting.advertise, let port = listener.port else { return nil }
        return service.advertisement(from: hosting.record, endpoint: .hostPort(host: "127.0.0.1", port: port))
    }

    private func restartListener() throws {
        guard !backgrounded, var hosting, let hostRoom else { throw NearbyRoomError.unavailable }
        hosting.record["join"] = hostRoom.admission.rawValue
        if hostRoom.unified != nil { hosting.record["phase"] = hostRoom.phase.rawValue }
        self.hosting = hosting
        listener.cancel()
        listening = false
        try listener.start(service: service, room: hostRoom.id, key: hosting.key,
                           advertisement: hosting.advertise ? hosting.record : nil) { [weak self] state in
            self?.listenerChanged(state)
        } accept: { [weak self] channel in
            guard let self else { channel.close(); return }
            peers[channel.id] = channel
            channel.received = { [weak self] peer, bytes in self?.receiveRequest(bytes, from: peer) }
            channel.ended = { [weak self] peer in self?.disconnected(peer) }
            channel.start()
        }
    }

    func listenerChanged(_ state: NearbyListener.State) {
        guard isHost, !backgrounded, hosting?.closePending != true else { return }
        switch state {
        case .ready, .advertised: listening = true; status = .hosting; error = nil
        case .waiting: listening = false; error = .unavailable
        case .failed: listening = false; status = .failed; error = .unavailable
        }
    }

    private func resumeHost() {
        do {
            if let hostRoom, error == .checkpointFailed { try saveHost(hostRoom) }
            hosting?.closePending = false
            try restartListener()
            status = .hosting
            error = nil
        } catch NearbyRoomError.checkpointFailed {
            return
        } catch {
            listenerChanged(.failed)
        }
    }

    private func disconnected(_ peer: NearbyChannel) {
        guard peers.removeValue(forKey: peer.id) != nil else { return }
        capabilities[peer.id] = nil
        waiting[peer.id] = nil
        guard var room = hostRoom else { return }
        room.disconnect(peer.id)
        guard room.revision != hostRoom?.revision else { return }
        // A closed socket cannot be rolled back, even if we must pause for a storage failure.
        hostRoom = room
        do { try saveHost(room); publish() } catch { return }
    }

    private func receiveRequest(_ bytes: Data, from peer: NearbyChannel) {
        guard peers[peer.id] === peer, let request = try? JSONDecoder().decode(Request.self, from: bytes) else {
            peer.close()
            return
        }
        switch request {
        case .inspectReservation(let token):
            guard let room = hostRoom, room.unified != nil, capabilities[peer.id] == nil else {
                peer.close()
                return
            }
            // This lookup cannot claim a seat or subscribe to future game updates.
            peer.send(Reply.reservation(room.reservation(for: token).map { room.seats[$0] }))
            peer.finishSending()
        case .join(let game, let name, let token, let features, let supportedGames, let membership, let reservationOnly):
            let current = hosting?.record["game"]
            do {
                let games = supportedGameIDs.intersection((supportedGames ?? []).union([game]))
                guard let current, games.contains(current), games.contains(game),
                      name.utf8.count <= 240, waiting[peer.id] == nil,
                      !waiting.values.contains(where: { $0.token == token }) else {
                    throw NearbyRoomError.joinRejected
                }
                capabilities[peer.id] = Capabilities(features: features ?? [], games: games)
                try commitHost { room in
                    // A compatible returning player can still have the previous
                    // round's advertisement. New players must preview the current one.
                    let previous = room.seats
                    if membership != nil || reservationOnly == true {
                        // A retry may have missed the very first snapshot. It must never create a new person.
                        guard let seat = room.reservation(for: token), let currentID = room.unified?.members[seat],
                              membership == nil || membership == currentID
                        else { throw NearbyRoomError.joinRejected }
                    }
                    let seat = try room.join(name: name, token: token, connection: peer.id)
                    guard game == current || previous[seat].status == .disconnected else {
                        throw NearbyRoomError.joinRejected
                    }
                }
                peer.accepted()
                publish()
            } catch NearbyRoomError.checkpointFailed {
                return
            } catch RoomError.unavailableSeat where hostRoom?.admission == .replacement && game == current {
                // Give people with the same nickname a shared reference for this
                // request. Never display the reservation token or reuse it as a label.
                lastRequestNumber += 1
                waiting[peer.id] = (name, token, lastRequestNumber)
                peer.accepted()
                peer.send(Reply.awaitingApproval(number: lastRequestNumber))
            } catch {
                disconnected(peer)
                peer.send((error as? RoomError) == .alreadyConnected ? Reply.busy : Reply.rejectedJoin)
                peer.finishSending()
            }
        case .wish(let wish, let epoch):
            do {
                try updateHost { try $0.setWish(wish, epoch: epoch, from: peer.id) }
            } catch {
                if self.error != .checkpointFailed, let fresh = try? hostRoom?.snapshot(for: peer.id) {
                    peer.send(Reply.update(fresh))
                }
            }
        case .move(let action):
            do {
                try updateHost { try $0.submit(action, from: peer.id) }
            } catch NearbyRoomError.checkpointFailed {
                return
            } catch {
                guard let view = try? hostRoom?.snapshot(for: peer.id) else { peer.close(); return }
                peer.send(Reply.rejectedMove(view))
            }
        case .leave:
            do {
                try updateHost { try $0.leave(peer.id) }
            } catch { /* An unseated channel has no reservation to release. */ }
            peer.close()
        }
    }

    private func publish(announcing title: String? = nil) {
        guard let room = hostRoom else { return }
        // Publish title and seat availability together, only after the checkpoint succeeds.
        if var host = hosting {
            let admission = room.admission.rawValue
            let phaseChanged = room.unified != nil && host.record["phase"] != room.phase.rawValue
            if phaseChanged || host.record["join"] != admission || (title != nil && host.record["game"] != title) {
                if phaseChanged { host.record["phase"] = room.phase.rawValue }
                host.record["join"] = admission
                if let title { host.record["game"] = title }
                hosting = host
                if host.advertise { listener.updateAdvertisement(host.record) }
            }
        }
        snapshot = room.hostSnapshot
        if room.admission != .replacement {
            for id in waiting.keys { rejectReplacement(id) }
        }
        for peer in peers.values {
            // A synchronous send failure can disconnect a peer and publish a newer revision.
            guard room.revision == hostRoom?.revision else { return }
            if let view = try? room.snapshot(for: peer.id) { peer.send(Reply.update(view)) }
        }
    }

    private func saveHost(_ room: GameRoom<Game>, creating: Bool = false) throws {
        guard let hostRecovery, let hosting else { return }
        do {
            try hostRecovery.save(room, name: hosting.name, key: hosting.key, service: service,
                                  gameID: gameID, version: hosting.version, creating: creating)
        } catch {
            if !creating { checkpointFailed() }
            throw error
        }
    }

    private func checkpointFailed() {
        // Preserve the last committed game. No peer may receive an uncommitted update or receipt.
        suspendHost()
        status = .failed
        error = .checkpointFailed
    }

    private func commitHost(_ change: (inout GameRoom<Game>) throws -> Void) throws {
        guard var room = hostRoom else { throw NearbyRoomError.unavailable }
        guard error != .checkpointFailed else { throw NearbyRoomError.checkpointFailed }
        try change(&room)
        try saveHost(room)
        hostRoom = room
    }

    private func updateHost(_ change: (inout GameRoom<Game>) throws -> Void) throws {
        try commitHost(change)
        publish()
    }

    public func start() throws { try updateHost { try $0.start() } }
    public func sendWish(_ wish: RoomWish, epoch: UUID) throws {
        guard status == .joined, snapshot?.unified?.epoch == epoch, let guest,
              guest.send(Request.wish(wish, epoch: epoch)) else { throw NearbyRoomError.unavailable }
    }

    public func configureUnifiedLobby(_ next: Game, expected: GameRoom<Game>) throws {
        let title = try title(for: next)
        guard status == .hosting, hostRoom?.id == expected.id, canSwitchGame(to: title) else {
            throw NearbyRoomError.unavailable
        }
        try commitHost { try $0.configureUnifiedLobby(next, expectedRevision: expected.revision) }
        publish(announcing: title)
    }

    public func startUnifiedRound(_ next: Game, expected: GameRoom<Game>, computers: [String]) throws {
        let title = try title(for: next)
        guard status == .hosting, hostRoom?.id == expected.id, canSwitchGame(to: title) else {
            throw NearbyRoomError.unavailable
        }
        try commitHost { try $0.startUnifiedRound(next, expectedRevision: expected.revision, computers: computers) }
        publish(announcing: title)
    }

    public func stopUnifiedRound(epoch: UUID) throws {
        guard status == .hosting else { throw NearbyRoomError.unavailable }
        try updateHost { try $0.stopUnifiedRound(epoch: epoch) }
    }
    public func rematch(game: Game) throws {
        try rematch(game: game, endingWith: nil)
    }

    /// Commit abandonment and the next round together, including the host checkpoint.
    func rematch(game: Game, endingWith last: Game.Move?) throws {
        let next = try title(for: game)
        guard canSwitchGame(to: next) else { throw NearbyRoomError.unavailable }
        try commitHost { room in
            if let last {
                try room.submitHost(RoomAction(revision: room.revision, move: last))
            }
            try room.rematch(game: game)
        }
        publish(announcing: next)
    }
    public func openSeat(at seat: Int) throws { try updateHost { try $0.openSeat(at: seat) } }

    public func admitReplacement(_ id: UUID, at seat: Int) throws {
        guard let request = waiting[id], peers[id] != nil, let room = hostRoom,
              room.phase == .paused, room.seats.indices.contains(seat), room.seats[seat].status == .open,
              room.game.requiresPlayer(at: seat) else {
            throw RoomError.unavailableSeat
        }
        try commitHost { try $0.replace(at: seat, name: request.name, token: request.token, connection: id) }
        waiting[id] = nil
        publish()
    }

    public func rejectReplacement(_ id: UUID) {
        guard waiting[id] != nil, let peer = peers[id] else { return }
        disconnected(peer)
        peer.send(Reply.rejectedJoin)
        peer.finishSending()
    }

    public func addComputer(at seat: Int, name: String) throws {
        try updateHost { try $0.addComputer(at: seat, name: name) }
    }
    public func submitComputer(_ move: Game.Move, at seat: Int) throws {
        try updateHost { room in try room.submitComputer(.init(revision: room.revision, move: move), at: seat) }
    }

    public func submit(_ move: Game.Move) throws {
        guard let snapshot, !pendingAction else { throw NearbyRoomError.unavailable }
        let action = RoomAction(revision: snapshot.revision, move: move)
        if isHost {
            try updateHost { try $0.submitHost(action) }
        } else {
            guard status == .joined, let guest else { throw NearbyRoomError.disconnected }
            error = nil
            pendingID = action.id
            guard guest.send(Request.move(action)) else {
                pendingID = nil
                throw NearbyRoomError.disconnected
            }
            expectReceipt(action.id, from: guest)
        }
    }

    private func expectReceipt(_ id: UUID, from channel: NearbyChannel) {
        cancelReceiptDeadline()
        let timeout = receiptTimeout
        receiptDeadline = Task { [weak self, weak channel] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, let channel, guest === channel, pendingID == id else { return }
            // Rejoin and read the last receipt. Never replay a move whose outcome is unknown.
            channel.close()
        }
    }

    private func cancelReceiptDeadline() {
        receiptDeadline?.cancel()
        receiptDeadline = nil
    }

    /// Reuse a saved token only for the original room and trusted host key.
    public func join(_ room: NearbyService.Advertisement, name: String, token: UUID,
                     expectedMembership: UUID? = nil) throws {
        guard !isHost, reservation == nil, supports(room),
              service.advertisement(from: room.record, endpoint: room.endpoint) != nil else {
            throw NearbyRoomError.unavailable
        }
        let preview = expectedMembership == nil && room.record["phase"] != nil ? room.record["game"] : nil
        let saved = Reservation(room: room, name: name, token: token, expectedMembership: expectedMembership,
                                previewedGame: preview)
        let channel = try makeChannel(saved)
        stopSearch()
        reservation = saved
        status = .connecting
        error = nil
        attempts = 0
        guest = channel
        channel.start()
    }

    /// Use only an existing reservation bound to this advertisement's host key.
    public static func inspectReservation(in room: NearbyService.Advertisement, token: UUID,
                                          receive: @escaping @MainActor (RoomSeat?) -> Void) throws -> NearbyChannel {
        let channel = try NearbyChannel(connectingTo: room.endpoint, room: room.id, hostKey: room.publicKey)
        channel.opened = { $0.send(Request.inspectReservation(token)) }
        channel.received = { peer, bytes in
            defer { peer.close() }
            guard case .reservation(let seat) = try? JSONDecoder().decode(Reply.self, from: bytes) else { return }
            receive(seat)
        }
        channel.start()
        return channel
    }

    private func makeChannel(_ saved: Reservation) throws -> NearbyChannel {
        let room = saved.room
        let preview = saved.sentJoin ? nil : saved.previewedGame
        guard let game = preview ?? room.record["game"] else { throw NearbyRoomError.unavailable }
        let channel = try NearbyChannel(connectingTo: room.endpoint, room: room.id, hostKey: room.publicKey)
        channel.opened = { [weak self] peer in
            guard let self, guest === peer else { peer.close(); return }
            let member = snapshot.flatMap { $0.unified?.members[$0.viewer] } ?? saved.expectedMembership
            // Only unified rooms advertise a phase. Keep legacy admission and replacement requests unchanged.
            let retry = saved.sentJoin && room.record["phase"] != nil && member == nil
            if peer.send(Request.join(game: game, name: saved.name, token: saved.token,
                                      features: features.isEmpty ? nil : features,
                                      supportedGames: supportedGameIDs.count > 1 ? supportedGameIDs : nil,
                                      membership: member, reservationOnly: retry ? true : nil)) {
                reservation?.sentJoin = true
            }
        }
        channel.received = { [weak self] peer, bytes in self?.receiveReply(bytes, from: peer) }
        channel.ended = { [weak self] peer in
            guard let self, guest === peer else { return }
            cancelReceiptDeadline()
            guest = nil
            scheduleReconnect()
        }
        return channel
    }

    private func receiveReply(_ bytes: Data, from peer: NearbyChannel) {
        guard peer === guest, let reply = try? JSONDecoder().decode(Reply.self, from: bytes) else {
            peer.close()
            return
        }
        switch reply {
        case .reservation: peer.close()
        case .closed: endGuest(.closed, reason: nil)
        case .awaitingApproval(let number):
            peer.accepted()
            stopSearch()
            approvalNumber = number
            status = .awaitingApproval
            attempts = 0
            snapshot = nil
            pendingID = nil
            error = nil
        case .busy where status == .connecting || status == .reconnecting:
            // Even a fresh session can reclaim a saved seat before the host detects the old socket closing.
            peer.close()
        case .busy, .rejectedJoin: endGuest(.failed, reason: .joinRejected)
        case .rejectedMove(let view), .update(let view):
            guard view.roomID == reservation?.room.id, view.revision >= (snapshot?.revision ?? 0),
                  view.seats.indices.contains(view.viewer), view.viewer != 0 else { return }
            peer.accepted()
            stopSearch()
            attempts = 0
            if case .rejectedMove = reply {
                pendingID = nil
                error = .moveRejected
            } else if let pendingID, view.lastReceipt?.id == pendingID {
                self.pendingID = nil
                error = nil
            } else if status != .joined {
                // An interrupted move may have reached the host even if its acknowledgement was lost.
                error = pendingAction ? .moveRejected : nil
                pendingID = nil
            }
            if !pendingAction { cancelReceiptDeadline() }
            snapshot = view
            status = .joined
        }
    }

    private func scheduleReconnect() {
        guard reservation != nil else { return }
        guard attempts < retryLimit else { stopRetries(); return }
        status = .reconnecting
        error = .disconnected
        guard !backgrounded else { return }
        if case .service = reservation?.room.endpoint { search() }
        retry?.cancel()
        let delay = 250 << min(attempts, 5)
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            self?.reconnect()
        }
    }

    private func reconnect() {
        guard !backgrounded, status == .reconnecting, let reservation, guest == nil else { return }
        guard attempts < retryLimit else { stopRetries(); return }
        retry?.cancel()
        attempts += 1
        do {
            guest = try makeChannel(reservation)
            guest?.start()
        } catch {
            endGuest(.failed, reason: .unavailable)
        }
    }

    private func stopRetries() {
        closeGuest()
        stopSearch()
        status = .failed
        error = .disconnected
    }

    public func retryConnection() {
        guard canRetry else { return }
        if isHost { resumeHost(); return }
        attempts = 0
        status = .reconnecting
        if case .service = reservation?.room.endpoint { search() }
        reconnect()
    }

    public func cancelAndBrowse() {
        guard !isHost else { return }
        leave()
        browse()
    }

    public func background() {
        backgrounded = true
        stopSearch()
        if isHost {
            suspendHost()
            if let hostRoom, error != .checkpointFailed { try? saveHost(hostRoom) }
        } else if reservation != nil, !canRetry {
            closeGuest()
            status = .reconnecting
        }
    }

    private func suspendHost() {
        listener.cancel()
        listening = false
        let closing = peers
        peers.removeAll()
        capabilities.removeAll()
        waiting.removeAll()
        for (id, peer) in closing {
            hostRoom?.disconnect(id)
            peer.close()
        }
        snapshot = hostRoom?.hostSnapshot
    }

    public func foreground() {
        let wasBackgrounded = backgrounded
        backgrounded = false
        // Returning to the app is not consent to reopen a room the host tried to close.
        guard hosting?.closePending != true else { return }
        if isHost, wasBackgrounded || status == .failed {
            resumeHost()
        } else if status == .browsing {
            search()
        } else if status == .reconnecting {
            if case .service = reservation?.room.endpoint { search() }
            reconnect()
        }
    }

    private func closeGuest() {
        cancelReceiptDeadline()
        retry?.cancel()
        retry = nil
        let old = guest
        guest = nil
        old?.close()
    }

    private func endGuest(_ state: NearbyRoomStatus, reason: NearbyRoomError?) {
        closeGuest()
        stopSearch()
        reservation = nil
        snapshot = nil
        pendingID = nil
        status = state
        error = reason
    }

    /// Explicitly ending a hosted room also deletes its checkpoint. A failed deletion leaves
    /// the room suspended so the host can retry without resurrecting a supposedly closed game.
    @discardableResult
    public func leave() -> Bool {
        if isHost {
            do { try hostRecovery?.discard(self, gameID: gameID) }
            catch {
                hosting?.closePending = true
                checkpointFailed()
                return false
            }
        }
        listener.cancel()
        listening = false
        let closing = peers
        peers.removeAll()
        capabilities.removeAll()
        waiting.removeAll()
        for peer in closing.values {
            peer.send(Reply.closed)
            peer.finishSending()
        }
        // Both automatic reconnects and manual returns can send a join before
        // the first reply. Cancel that socket without surrendering the reserved seat.
        let returning = snapshot?.unified != nil || reservation?.expectedMembership != nil
        if let channel = guest, !returning || status == .joined {
            guest = nil
            channel.send(Request.leave)
            channel.finishSending()
        }
        hosting = nil
        hostRoom = nil
        endGuest(.idle, reason: nil)
        return true
    }
}
