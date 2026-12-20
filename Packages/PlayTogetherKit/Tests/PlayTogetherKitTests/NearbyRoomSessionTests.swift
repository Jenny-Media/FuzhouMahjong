import Foundation
import Network
@testable import PlayTogetherKit
import XCTest

private struct Relay: RoomGame {
    struct View: Codable, Sendable {
        let plays: [Int]
        let hand: String
    }

    var seatCount = 3
    var plays: [Int] = []
    var turn: RoomTurn { plays.count == seatCount ? .finished : .player(plays.count) }
    func view(for seat: Int) -> View { View(plays: plays, hand: "hand-\(seat)") }
    mutating func apply(_ move: Int, by seat: Int) throws {
        guard move == seat else { throw NearbyRoomError.moveRejected }
        plays.append(seat)
    }
}

/// Keep callbacks after cancellation so tests can deliver a delayed result from an old search.
@MainActor
private final class TestRoomBrowser: RoomBrowser {
    var state: (@MainActor (NearbyBrowser.State) -> Void)?
    var results: (@MainActor ([NearbyService.Advertisement]) -> Void)?
    var cancelled = false

    func start(stateChanged: @escaping @MainActor (NearbyBrowser.State) -> Void,
               roomsChanged: @escaping @MainActor ([NearbyService.Advertisement]) -> Void) {
        state = stateChanged
        results = roomsChanged
    }

    func cancel() { cancelled = true }
}

final class NearbyRoomSessionTests: XCTestCase {
    private let service = NearbyService(type: "_relay._tcp", inviteScheme: "relay")

    @MainActor
    private func session() -> NearbyRoomSession<Relay> {
        NearbyRoomSession(service: service, gameID: "relay")
    }

    private func advertisement() throws -> NearbyService.Advertisement {
        let record = service.record(id: UUID(), name: "Host", publicKey: Data(repeating: 1, count: 32),
                                    metadata: ["game": "relay"])
        return try XCTUnwrap(service.advertisement(from: record, endpoint: .hostPort(host: "127.0.0.1", port: 9000)))
    }

    @MainActor
    func testInvitationNeedsFreshDiscoveryAfterForeground() throws {
        let preview = session(), room = try advertisement()
        var searches: [TestRoomBrowser] = []
        preview.makeBrowser = { _ in
            let browser = TestRoomBrowser()
            searches.append(browser)
            return browser
        }
        let lookup = InvitationLookup<NearbyService.Advertisement>()
        lookup.begin(roomID: room.id)
        preview.browse()
        let original = try XCTUnwrap(searches.last)
        original.results?([room])
        XCTAssertEqual(lookup.destination(in: preview.rooms)?.id, room.id)
        preview.background()
        XCTAssertTrue(original.cancelled)
        XCTAssertTrue(preview.rooms.isEmpty)
        preview.foreground()
        let resumed = try XCTUnwrap(searches.last)
        XCTAssertFalse(resumed === original)
        original.results?([room])
        original.state?(.failed)
        resumed.state?(.ready)
        XCTAssertEqual(preview.status, .browsing)
        XCTAssertNil(lookup.destination(in: preview.rooms))
        resumed.results?([room])
        XCTAssertEqual(lookup.destination(in: preview.rooms)?.id, room.id)
        preview.leave()
        resumed.results?([room])
        XCTAssertTrue(preview.rooms.isEmpty)
    }

    @MainActor
    func testWaitingAndFailedDiscoveryInvalidateRoomCodesUntilFreshResults() throws {
        let preview = session(), room = try advertisement()
        defer { preview.leave() }
        var searches: [TestRoomBrowser] = []
        preview.makeBrowser = { _ in
            let browser = TestRoomBrowser()
            searches.append(browser)
            return browser
        }
        let code = NearbyService.shortCode(for: room.id)
        preview.browse()
        let initial = try XCTUnwrap(searches.last)
        initial.results?([room])
        XCTAssertEqual(NearbyService.room(for: code, in: preview.rooms)?.id, room.id)
        initial.state?(.waiting)
        initial.results?([room])
        XCTAssertEqual(preview.error, .unavailable)
        XCTAssertNil(NearbyService.room(for: code, in: preview.rooms))
        initial.state?(.ready)
        XCTAssertTrue(initial.cancelled)
        XCTAssertNil(preview.error)
        let recovered = try XCTUnwrap(searches.last)
        initial.results?([room])
        XCTAssertTrue(preview.rooms.isEmpty)
        recovered.results?([room])
        XCTAssertEqual(preview.rooms.first?.id, room.id)
        recovered.state?(.failed)
        XCTAssertTrue(recovered.cancelled)
        XCTAssertEqual(preview.status, .failed)
        XCTAssertTrue(preview.rooms.isEmpty)
        preview.browse()
        recovered.results?([room])
        XCTAssertTrue(preview.rooms.isEmpty)
        XCTAssertNil(preview.error)
        let retried = try XCTUnwrap(searches.last)
        retried.results?([room])
        XCTAssertEqual(NearbyService.room(for: code, in: preview.rooms)?.id, room.id)
    }

    @MainActor
    private func waitUntil(_ sessions: [NearbyRoomSession<Relay>] = [],
                           file: StaticString = #filePath, line: UInt = #line,
                           _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard ContinuousClock.now < deadline else {
                let states = sessions.map { session in
                    "state \(session.status), error \(String(describing: session.error)), peers \(session.peers.count), " +
                    "revision \(session.snapshot?.revision ?? -1), viewer \(session.snapshot?.viewer ?? -1), " +
                    "phase \(String(describing: session.snapshot?.phase)), pending \(session.pendingAction)"
                }
                XCTFail("Timed out waiting for room state. \(states)", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    func testFullRoomsRecoverLostMovesAndReceiptsOnEncryptedLoopback() async throws {
        for count in [2, 3, 4, 6, 8] {
            let clients = (0..<count).map { _ in session() }
            let host = clients[0]
            defer { for client in clients.reversed() { client.leave() } }
            let room = try GameRoom(game: Relay(seatCount: count), hostName: "Host")
            try host.host(room, name: "Relay", advertise: false)
            try await waitUntil([host]) { host.localAdvertisement != nil }
            let ad = try XCTUnwrap(host.localAdvertisement)
            for seat in 1..<count {
                try clients[seat].join(ad, name: "Guest \(seat)", token: UUID())
                try await waitUntil(clients) { clients[seat].status == .joined }
            }
            try host.start()
            try await checkRelay(clients, played: 0)

            for (seat, player) in clients.enumerated() {
                if seat == count / 2 {
                    // Cut the host end before it handles this guest's request.
                    let original = try XCTUnwrap(player.guest)
                    let peer = try XCTUnwrap(host.peers.values.first {
                        (try? host.hostRoom?.snapshot(for: $0.id).viewer) == seat
                    })
                    peer.received = { channel, _ in channel.close() }
                    try player.submit(seat)
                    try await checkRelay(clients, played: seat)
                    XCTAssertEqual(player.error, .moveRejected)
                    XCTAssertNil(player.snapshot?.lastReceipt)
                    let recovered = try XCTUnwrap(player.guest)
                    XCTAssertNotEqual(recovered.id, original.id)

                    // Retry explicitly, then lose the acknowledgement after the host commits.
                    let revision = try XCTUnwrap(host.snapshot?.revision)
                    recovered.received = { channel, _ in channel.close() }
                    try player.submit(seat)
                    try await checkRelay(clients, played: seat + 1)
                    XCTAssertNotEqual(player.guest?.id, recovered.id)
                    XCTAssertEqual(player.snapshot?.lastReceipt?.revision, revision + 1)
                    XCTAssertNil(player.error)
                } else {
                    try player.submit(seat)
                    try await checkRelay(clients, played: seat + 1)
                }
            }
        }
    }

    @MainActor
    private func checkRelay(_ clients: [NearbyRoomSession<Relay>], played: Int,
                            file: StaticString = #filePath, line: UInt = #line) async throws {
        let host = clients[0]
        try await waitUntil(clients, file: file, line: line) {
            clients.allSatisfy {
                !$0.pendingAction && $0.snapshot?.revision == host.snapshot?.revision
            }
        }
        let count = clients.count
        XCTAssertEqual(host.peers.count, count - 1, file: file, line: line)
        XCTAssertEqual(Set(clients.dropFirst().compactMap { $0.guest?.id }).count, count - 1, file: file, line: line)
        for (seat, client) in clients.enumerated() {
            let view = try XCTUnwrap(client.snapshot, file: file, line: line)
            XCTAssertEqual(view.viewer, seat, file: file, line: line)
            XCTAssertEqual(view.game?.hand, "hand-\(seat)", file: file, line: line)
            XCTAssertEqual(view.game?.plays, Array(0..<played), file: file, line: line)
            XCTAssertEqual(view.canAct, seat == played, file: file, line: line)
            XCTAssertEqual(view.phase, played == count ? .finished : .playing, file: file, line: line)
        }
    }

    @MainActor
    func testTwoGuestsOnEncryptedLoopbackPlayRecoverAndRematch() async throws {
        let host = session(), first = session(), second = session()
        defer { first.leave(); second.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(ad.admission, .open)
        try first.join(ad, name: "A", token: UUID())
        try await waitUntil([host, first]) { first.status == .joined }
        try second.join(ad, name: "B", token: UUID())
        try await waitUntil([host, first, second]) { second.status == .joined }
        XCTAssertEqual(host.localAdvertisement?.admission, .full)
        try host.start()
        try await waitUntil { first.snapshot?.phase == .playing && second.snapshot?.phase == .playing }
        XCTAssertEqual(host.snapshot?.game?.hand, "hand-0")
        XCTAssertEqual(first.snapshot?.game?.hand, "hand-1")
        XCTAssertEqual(second.snapshot?.game?.hand, "hand-2")
        XCTAssertNil(first.hostRoom)
        XCTAssertThrowsError(try first.start())

        try second.submit(2)
        try await waitUntil { second.error == .moveRejected && !second.pendingAction }
        XCTAssertEqual(host.snapshot?.game?.plays, [])
        try host.submit(0)
        try await waitUntil { first.snapshot?.canAct == true }
        try first.submit(9)
        try await waitUntil { first.error == .moveRejected }
        try first.submit(1)
        XCTAssertTrue(first.pendingAction)
        XCTAssertThrowsError(try first.submit(1))
        try await waitUntil { !first.pendingAction && second.snapshot?.canAct == true }
        let receipt = try XCTUnwrap(first.snapshot?.lastReceipt)
        XCTAssertNil(second.snapshot?.lastReceipt)

        first.background()
        try await waitUntil { host.snapshot?.phase == .paused && second.snapshot?.phase == .paused }
        XCTAssertEqual(host.localAdvertisement?.admission, .returning)
        XCTAssertEqual(first.status, .reconnecting)
        XCTAssertThrowsError(try first.submit(1))
        first.foreground()
        try await waitUntil { first.status == .joined && second.snapshot?.phase == .playing }
        XCTAssertEqual(host.localAdvertisement?.admission, .full)
        XCTAssertEqual(first.snapshot?.lastReceipt, receipt)
        XCTAssertEqual(first.snapshot?.viewer, 1)

        // Drop a live socket with both apps foregrounded. No user retry or foreground event.
        let peer = try XCTUnwrap(host.peers.values.first {
            (try? host.hostRoom?.snapshot(for: $0.id).viewer) == 2
        })
        peer.close()
        XCTAssertEqual(host.snapshot?.phase, .paused)
        try await waitUntil { second.status == .joined && host.snapshot?.phase == .playing }
        XCTAssertEqual(second.snapshot?.viewer, 2)
        XCTAssertEqual(second.snapshot?.game?.plays, [0, 1])
        try second.submit(2)
        try await waitUntil { first.snapshot?.phase == .finished && second.snapshot?.phase == .finished }
        XCTAssertEqual(host.snapshot?.game?.plays, [0, 1, 2])
        try host.rematch(game: Relay())
        try await waitUntil { first.snapshot?.phase == .playing && second.snapshot?.phase == .playing }
        XCTAssertEqual(second.snapshot?.game?.plays, [])
        second.leave()
        try await waitUntil { first.snapshot?.seats[2].status == .open }
        XCTAssertEqual(host.localAdvertisement?.admission, .replacement)
        XCTAssertEqual(host.snapshot?.phase, .paused)
        host.leave()
        try await waitUntil { first.status == .closed }
        XCTAssertNil(first.snapshot)
    }

    @MainActor
    func testHostAdmitsOnlyTheChosenReplacementAfterAGuestLeaves() async throws {
        let host = session(), first = session(), second = session(), candidate = session(), extra = session()
        defer { first.leave(); second.leave(); candidate.leave(); extra.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        try first.join(ad, name: "A", token: UUID())
        try await waitUntil([host, first]) { first.status == .joined }
        try second.join(ad, name: "B", token: UUID())
        try await waitUntil([host, second]) { second.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, first]) { first.snapshot?.canAct == true }
        first.leave()
        second.background()
        try await waitUntil([host]) {
            host.snapshot?.seats[1].status == .open && host.snapshot?.seats[2].status == .disconnected
        }
        try candidate.join(ad, name: "C", token: UUID())
        try extra.join(ad, name: "C", token: UUID())
        try await waitUntil([host, candidate, extra]) {
            candidate.status == .awaitingApproval && extra.status == .awaitingApproval
        }
        XCTAssertNil(candidate.snapshot)
        XCTAssertNil(extra.snapshot)
        let number = try XCTUnwrap(candidate.replacementNumber)
        let otherNumber = try XCTUnwrap(extra.replacementNumber)
        XCTAssertNotEqual(number, otherNumber)
        XCTAssertEqual(host.replacementRequests.map(\.name), ["C", "C"])
        XCTAssertEqual(host.replacementRequests.map(\.number), [1, 2])
        XCTAssertEqual([number, otherNumber].sorted(), [1, 2])
        let request = try XCTUnwrap(host.replacementRequests.first { $0.number == number })
        host.listenerChanged(.waiting)
        XCTAssertTrue(host.canRetry)
        XCTAssertEqual(host.replacementRequests.count, 2)
        XCTAssertThrowsError(try host.admitReplacement(request.id, at: 2))
        XCTAssertThrowsError(try candidate.admitReplacement(request.id, at: 1))
        try host.admitReplacement(request.id, at: 1)
        try await waitUntil([host, candidate, extra]) { candidate.status == .joined && extra.status == .failed }
        XCTAssertEqual(candidate.snapshot?.game?.hand, "hand-1")
        XCTAssertNil(candidate.replacementNumber)
        XCTAssertNil(extra.replacementNumber)
        XCTAssertNil(candidate.snapshot?.lastReceipt)
        XCTAssertNil(extra.snapshot)
        XCTAssertEqual(extra.error, .joinRejected)
        XCTAssertTrue(host.replacementRequests.isEmpty)
        host.listenerChanged(.advertised)
        XCTAssertFalse(host.canRetry)
        XCTAssertThrowsError(try host.openSeat(at: 1))
        try host.openSeat(at: 2)
        try extra.join(ad, name: "D", token: UUID())
        try await waitUntil([host, extra]) { extra.status == .awaitingApproval }
        XCTAssertGreaterThan(try XCTUnwrap(extra.replacementNumber), max(number, otherNumber))
        XCTAssertThrowsError(try host.admitReplacement(request.id, at: 2))
        host.rejectReplacement(try XCTUnwrap(host.replacementRequests.first).id)
        try await waitUntil([host, extra]) { extra.error == .joinRejected }
        XCTAssertNil(extra.snapshot)
        try first.join(ad, name: "E", token: UUID())
        // An older guest ignores the number. An older host sends an empty payload.
        enum OldReply: Codable { case awaitingApproval }
        let connection = try XCTUnwrap(first.guest)
        let receive = try XCTUnwrap(connection.received)
        connection.received = { channel, data in
            channel.received = receive
            do {
                _ = try JSONDecoder().decode(OldReply.self, from: data)
                receive(channel, try JSONEncoder().encode(OldReply.awaitingApproval))
            } catch { XCTFail("Unable to exchange an old seat request: \(error)") }
        }
        try await waitUntil([host, first]) { first.status == .awaitingApproval }
        XCTAssertNil(first.replacementNumber)
        try host.admitReplacement(XCTUnwrap(host.replacementRequests.first).id, at: 2)
        try await waitUntil([host, first, candidate]) {
            first.status == .joined && candidate.snapshot?.canAct == true
        }
        try candidate.submit(1)
        try await waitUntil([host, first]) { first.snapshot?.canAct == true }
        try first.submit(2)
        try await waitUntil([host]) { host.snapshot?.phase == .finished }
        XCTAssertEqual(host.snapshot?.game?.plays, [0, 1, 2])
    }

    @MainActor
    func testWinningMoveAcknowledgedAfterImmediateRematchAndReconnect() async throws {
        let host = session(), guest = session()
        defer { guest.leave(); host.leave() }
        let game = Relay(seatCount: 2)
        try host.host(GameRoom(game: game, hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "A", token: UUID())
        try await waitUntil([host, guest]) { guest.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, guest]) { guest.snapshot?.canAct == true }
        let server = try XCTUnwrap(host.peers.values.first)
        let receive = try XCTUnwrap(server.received)
        server.received = { [weak host, weak guest] channel, bytes in
            receive(channel, bytes)
            // Interrupt delivery after the host applied the final action and before the guest reads the reply.
            guest?.background()
            do { try host?.rematch(game: game) } catch { XCTFail("Could not start rematch: \(error)") }
        }
        try guest.submit(1)
        try await waitUntil([host, guest]) { guest.status == .reconnecting && host.snapshot?.phase == .paused }
        XCTAssertTrue(guest.pendingAction)
        guest.foreground()
        try await waitUntil([host, guest]) { guest.status == .joined }
        XCTAssertFalse(guest.pendingAction)
        XCTAssertNil(guest.error)
        XCTAssertNotNil(guest.snapshot?.lastReceipt)
        XCTAssertEqual(guest.snapshot?.game?.plays, [])
    }

    @MainActor
    func testAutomaticRetriesStopAndUserCanRetryOrReturnToBrowsing() async throws {
        let host = session(), other = session()
        let guest = NearbyRoomSession<Relay>(service: service, gameID: "relay", retryLimit: 1)
        defer { guest.leave(); other.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(seatCount: 2), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = UUID()
        try guest.join(ad, name: "A", token: token)
        try await waitUntil([host, guest]) { guest.status == .joined }
        guest.background()
        try await waitUntil([host]) { host.snapshot?.seats[1].status == .disconnected }
        try other.join(ad, name: "A", token: token)
        try await waitUntil([host, other]) { other.status == .joined }
        guest.foreground()
        try await waitUntil([host, guest]) { guest.canRetry }
        XCTAssertEqual(guest.error, .disconnected)
        guest.background()
        guest.foreground()
        XCTAssertTrue(guest.canRetry)
        other.background()
        try await waitUntil([host]) { host.snapshot?.seats[1].status == .disconnected }
        guest.retryConnection()
        try await waitUntil([host, guest]) { guest.status == .joined }
        XCTAssertFalse(guest.canRetry)
        XCTAssertEqual(guest.snapshot?.viewer, 1)
        guest.background()
        guest.cancelAndBrowse()
        XCTAssertEqual(guest.status, .browsing)
        XCTAssertNil(guest.snapshot)
        try await waitUntil([host]) { host.snapshot?.seats[1].status == .disconnected }
        try host.openSeat(at: 1)
        XCTAssertEqual(host.snapshot?.seats[1].status, .open)
    }

    @MainActor
    func testHostForegroundRebindsWithTheSameIdentityAndReservations() async throws {
        let host = session(), guest = session()
        defer { guest.leave(); host.leave() }
        let room = try GameRoom(game: Relay(seatCount: 2), hostName: "Host")
        try host.host(room, name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let original = try XCTUnwrap(host.localAdvertisement)
        try guest.join(original, name: "A", token: UUID())
        try await waitUntil([host, guest]) { guest.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, guest]) { guest.snapshot?.canAct == true }
        host.background()
        XCTAssertNil(host.localAdvertisement)
        XCTAssertTrue(host.peers.isEmpty)
        XCTAssertEqual(host.snapshot?.seats[1].status, .disconnected)
        XCTAssertEqual(host.snapshot?.phase, .paused)
        XCTAssertEqual(host.snapshot?.game?.plays, [0])
        try await waitUntil([host, guest]) { guest.status == .reconnecting }
        host.foreground()
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let refreshed = try XCTUnwrap(host.localAdvertisement)
        XCTAssertNotEqual(original.endpoint, refreshed.endpoint)
        XCTAssertEqual(original.id, refreshed.id)
        XCTAssertEqual(original.publicKey, refreshed.publicKey)

        // Inject discovery results so CI only needs loopback sockets.
        let otherKey = service.record(id: room.id, name: "Relay", publicKey: Data(repeating: 1, count: 32),
                                      metadata: ["game": "relay"])
        let unrelated = try XCTUnwrap(service.advertisement(from: otherKey, endpoint: refreshed.endpoint))
        guest.discovered([unrelated])
        guest.discovered([refreshed])
        try await waitUntil([host, guest]) { guest.status == .joined && host.snapshot?.phase == .playing }
        XCTAssertEqual(guest.snapshot?.viewer, 1)
        XCTAssertEqual(guest.snapshot?.game?.plays, [0])
        XCTAssertTrue(guest.snapshot?.canAct == true)

        // Retrying either listener state must preserve both ends of the live connection.
        let peer = try XCTUnwrap(host.peers.values.first)
        let channel = try XCTUnwrap(guest.guest)
        for state in [NearbyListener.State.waiting, .failed] {
            host.listenerChanged(state)
            XCTAssertNil(host.localAdvertisement)
            XCTAssertTrue(host.canRetry)
            host.retryConnection()
            try await waitUntil([host, guest]) { host.localAdvertisement != nil }
            XCTAssertEqual(host.localAdvertisement?.publicKey, original.publicKey)
            XCTAssertFalse(host.canRetry)
            XCTAssertNil(host.error)
            XCTAssertTrue(host.peers[peer.id] === peer)
            XCTAssertTrue(guest.guest === channel)
            XCTAssertEqual(host.snapshot?.game?.plays, [0])
            XCTAssertEqual(guest.snapshot?.canAct, true)
        }
        try guest.submit(1)
        try await waitUntil([host, guest]) { host.snapshot?.phase == .finished }
    }

    @MainActor
    func testReceiptDeadlineReconcilesAcceptedMoveWithoutReplayingIt() async throws {
        let host = session()
        let player = NearbyRoomSession<Relay>(service: service, gameID: "relay", receiptTimeout: .milliseconds(200))
        defer { player.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(seatCount: 2), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        try player.join(XCTUnwrap(host.localAdvertisement), name: "A", token: UUID())
        try await waitUntil([host, player]) { player.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, player]) { player.snapshot?.canAct == true }

        let first = try XCTUnwrap(player.guest)
        let before = try XCTUnwrap(host.snapshot?.revision)
        var dropped = 0
        first.received = { _, _ in dropped += 1 }
        try player.submit(1)
        try await waitUntil([host, player]) { player.status == .joined && !player.pendingAction }
        XCTAssertEqual(dropped, 1)
        XCTAssertNotEqual(player.guest?.id, first.id)
        XCTAssertEqual(player.snapshot?.lastReceipt?.revision, before + 1)
        XCTAssertEqual(host.snapshot?.revision, before + 3) // One action, disconnect and reclaim.
        XCTAssertEqual(player.snapshot?.game?.plays, [0, 1])
        XCTAssertEqual(player.snapshot?.phase, .finished)
        XCTAssertNil(player.error)
    }

    @MainActor
    func testMissingMoveRequiresExplicitResubmissionAfterReceiptDeadline() async throws {
        let host = session()
        let player = NearbyRoomSession<Relay>(service: service, gameID: "relay", receiptTimeout: .milliseconds(200))
        defer { player.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(seatCount: 2), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        try player.join(XCTUnwrap(host.localAdvertisement), name: "A", token: UUID())
        try await waitUntil([host, player]) { player.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, player]) { player.snapshot?.canAct == true }
        let first = try XCTUnwrap(host.peers.values.first)
        first.received = { _, _ in }
        try player.submit(1)
        try await waitUntil([host, player]) { player.status == .joined && !player.pendingAction }
        XCTAssertEqual(player.error, .moveRejected)
        XCTAssertEqual(host.snapshot?.game?.plays, [0])
        XCTAssertTrue(player.snapshot?.canAct == true)
        let recovered = try XCTUnwrap(player.guest)
        try player.submit(1)
        try await waitUntil([host, player]) { !player.pendingAction && player.snapshot?.phase == .finished }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(host.snapshot?.game?.plays, [0, 1])
        XCTAssertTrue(player.guest === recovered)
        XCTAssertEqual(player.status, .joined)
        XCTAssertNil(player.error)
    }

    @MainActor
    func testRelaunchedGuestRetriesWhileTheOldSocketStillHoldsItsSeat() async throws {
        let host = session(), original = session(), relaunched = session()
        defer { original.leave(); relaunched.leave(); host.leave() }
        try host.host(GameRoom(game: Relay(seatCount: 2), hostName: "Host"), name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = UUID()
        try original.join(ad, name: "A", token: token)
        try await waitUntil([host, original]) { original.status == .joined }
        try host.start()
        try host.submit(0)
        try await waitUntil([host, original]) { original.snapshot?.canAct == true }

        try relaunched.join(ad, name: "Changed", token: token)
        try await waitUntil([host, relaunched]) { relaunched.status == .reconnecting }
        XCTAssertNil(relaunched.snapshot)
        XCTAssertEqual(original.status, .joined)
        XCTAssertEqual(host.snapshot?.phase, .playing)
        original.background()
        try await waitUntil([host, relaunched]) { relaunched.status == .joined }
        XCTAssertNil(relaunched.error)
        XCTAssertEqual(relaunched.snapshot?.viewer, 1)
        XCTAssertEqual(relaunched.snapshot?.seats[1].name, "A")
        XCTAssertEqual(relaunched.snapshot?.game?.plays, [0])
        try relaunched.submit(1)
        try await waitUntil([host, relaunched]) { relaunched.snapshot?.phase == .finished }
        XCTAssertEqual(host.snapshot?.game?.plays, [0, 1])
    }

    @MainActor
    func testOnlyThePersistedTokenCanRecoverAfterAnAppRestart() async throws {
        let host = session(), original = session(), wrong = session(), recovered = session()
        defer { original.leave(); recovered.leave(); wrong.leave(); host.leave() }
        let room = try GameRoom(game: Relay(), hostName: "Host", allowsComputers: true)
        try host.host(room, name: "Relay", advertise: false)
        try await waitUntil([host]) { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = UUID()
        try original.join(ad, name: "A", token: token)
        try await waitUntil([host, original]) { original.status == .joined }
        try host.addComputer(at: 2, name: "Computer")
        try host.start()
        try host.submit(0)
        try await waitUntil { original.snapshot?.canAct == true }
        original.background()
        try await waitUntil { host.snapshot?.phase == .paused }

        try wrong.join(ad, name: "A", token: UUID())
        try await waitUntil { wrong.status == .failed }
        XCTAssertEqual(wrong.error, .joinRejected)
        XCTAssertNil(wrong.snapshot)
        wrong.foreground()
        XCTAssertEqual(wrong.status, .failed)
        try recovered.join(ad, name: "A", token: token)
        try await waitUntil { recovered.status == .joined }
        XCTAssertEqual(recovered.snapshot?.game?.hand, "hand-1")
        XCTAssertTrue(recovered.snapshot?.canAct == true)
        try recovered.submit(1)
        try await waitUntil { host.snapshot?.game?.plays == [0, 1] }
        try host.submitComputer(2, at: 2)
        try await waitUntil { recovered.snapshot?.phase == .finished }
        XCTAssertEqual(recovered.snapshot?.game?.plays, [0, 1, 2])
        XCTAssertEqual(wrong.status, .failed)
    }
}
