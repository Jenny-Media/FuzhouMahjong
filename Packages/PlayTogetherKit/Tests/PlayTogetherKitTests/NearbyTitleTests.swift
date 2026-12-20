import CryptoKit
import Foundation
import Network
@testable import PlayTogetherKit
import XCTest

private struct TitleMatch: RoomGame {
    let title: String
    var finished = false
    var seatCount: Int { 2 }
    var turn: RoomTurn { finished ? .finished : .player(0) }
    func view(for seat: Int) -> String { title }
    mutating func apply(_ move: String, by seat: Int) throws {
        guard move == title else { throw RoomError.outOfTurn }
        finished = true
    }
}

@MainActor
private final class TitleStorage: NearbyHostStorage {
    let namespace = UUID().uuidString
    var saves: [String: Data] = [:]
    var failWrites = false
    func read(gameID: String) throws -> Data? { saves[gameID] }
    func write(_ data: Data, gameID: String, creating: Bool) throws {
        guard !failWrites else { throw NearbyRoomError.checkpointFailed }
        saves[gameID] = data
    }
    func remove(gameID: String) throws { saves[gameID] = nil }
}

final class NearbyTitleTests: XCTestCase {
    private typealias Session = NearbyRoomSession<TitleMatch>
    private let service = NearbyService(type: "_titles._tcp", inviteScheme: "titles")

    @MainActor
    private func session(_ storage: TitleStorage? = nil) -> Session {
        let recovery = storage.map { NearbyHostRecovery(storage: $0, rulesVersion: "1") }
        return Session(service: service, gameID: "gomoku", hostRecovery: recovery,
                       additionalGameIDs: ["xiangqi"], advertisedGame: { $0.title })
    }

    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line,
                           _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the title change", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    private func open(_ host: Session, title: String = "gomoku") async throws -> NearbyService.Advertisement {
        let room = try GameRoom(game: TitleMatch(title: title), hostName: "Host")
        try host.host(room, name: "Family", advertise: false)
        try await waitUntil { host.localAdvertisement != nil }
        return try XCTUnwrap(host.localAdvertisement)
    }

    @MainActor
    func testSwitchKeepsChannelAndAllowsOldAdvertisementOnlyForCompatibleReturningSeat() async throws {
        let host = session(), guest = session(), token = UUID()
        let legacy = Session(service: service, gameID: "gomoku")
        defer { legacy.leave(); guest.leave(); host.leave() }
        let original = try await open(host)
        XCTAssertEqual(original.record["game"], "gomoku")
        try guest.join(original, name: "A", token: token)
        try await waitUntil { guest.status == .joined }
        let channel = try XCTUnwrap(guest.guest?.id)
        try host.start()
        try host.submit("gomoku")
        XCTAssertTrue(host.canSwitchGame(to: "xiangqi"))
        try host.rematch(game: TitleMatch(title: "xiangqi"))
        try await waitUntil { guest.snapshot?.game == "xiangqi" }
        XCTAssertEqual(guest.guest?.id, channel)
        let current = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(current.record["game"], "xiangqi")
        XCTAssertEqual(current.endpoint, original.endpoint)
        XCTAssertEqual(current.publicKey, original.publicKey)
        XCTAssertEqual(current.id, original.id)

        guest.background()
        try await waitUntil { host.snapshot?.phase == .paused }
        try legacy.join(original, name: "A", token: token)
        try await waitUntil { legacy.error == .joinRejected }
        XCTAssertNil(legacy.snapshot)
        XCTAssertEqual(host.snapshot?.seats[1].status, .disconnected)
        // The guest still has the original advertisement in its reservation.
        guest.foreground()
        try await waitUntil { guest.status == .joined && host.snapshot?.phase == .playing }
        XCTAssertEqual(guest.snapshot?.viewer, 1)
        XCTAssertEqual(guest.snapshot?.game, "xiangqi")
        guest.leave()
        try await waitUntil { host.snapshot?.seats[1].status == .open }
        try guest.join(original, name: "New", token: UUID())
        try await waitUntil { guest.error == .joinRejected }
        XCTAssertTrue(host.replacementRequests.isEmpty)
        try guest.join(current, name: "New", token: UUID())
        try await waitUntil { guest.status == .awaitingApproval }
    }

    @MainActor
    func testDiscoveryAndNewJoinUseAdvertisedTitle() async throws {
        let host = session(), browser = session(), guest = session()
        let legacy = Session(service: service, gameID: "gomoku")
        defer { legacy.leave(); browser.leave(); guest.leave(); host.leave() }
        let current = try await open(host, title: "xiangqi")
        XCTAssertEqual(current.record["game"], "xiangqi")
        let other = service.record(id: UUID(), name: "Other", publicKey: current.publicKey,
                                   metadata: ["game": "other"])
        let unknown = try XCTUnwrap(service.advertisement(from: other, endpoint: current.endpoint))
        // Prevent a real Bonjour search while simulating discovery.
        for viewer in [browser, legacy] {
            viewer.background()
            viewer.browse()
            viewer.discovered([current, unknown])
        }
        XCTAssertEqual(browser.rooms.map(\.id), [current.id])
        XCTAssertTrue(legacy.rooms.isEmpty)
        XCTAssertThrowsError(try legacy.join(current, name: "A", token: UUID()))
        XCTAssertThrowsError(try guest.join(unknown, name: "A", token: UUID()))
        try guest.join(current, name: "A", token: UUID())
        try await waitUntil { guest.status == .joined }
        try host.start()
        try await waitUntil { guest.snapshot?.game == "xiangqi" }
    }

    @MainActor
    func testUnsupportedSwitchPreservesResultAndSingleTitleRematch() async throws {
        let host = session(), legacy = Session(service: service, gameID: "gomoku")
        defer { legacy.leave(); host.leave() }
        let invalid = try GameRoom(game: TitleMatch(title: "other"), hostName: "Host")
        XCTAssertThrowsError(try host.host(invalid, name: "Family", advertise: false))
        let original = try await open(host)
        try legacy.join(original, name: "A", token: UUID())
        try await waitUntil { legacy.status == .joined }
        try host.start()
        try host.submit("gomoku")
        try await waitUntil { legacy.snapshot?.phase == .finished }
        let revision = host.snapshot?.revision
        for title in ["xiangqi", "other"] {
            XCTAssertFalse(host.canSwitchGame(to: title))
            XCTAssertThrowsError(try host.rematch(game: TitleMatch(title: title)))
            XCTAssertEqual(host.snapshot?.revision, revision)
            XCTAssertEqual(host.localAdvertisement?.record["game"], "gomoku")
        }
        try host.rematch(game: TitleMatch(title: "gomoku"))
        try await waitUntil { legacy.snapshot?.phase == .playing }
    }

    @MainActor
    func testOnlyCommittedTitleIsAdvertisedAndRestoredFromOriginalSaveSlot() async throws {
        let store = TitleStorage()
        let host = session(store), guest = session()
        defer { guest.leave(); host.leave() }
        let original = try await open(host)
        try guest.join(original, name: "A", token: UUID())
        try await waitUntil { guest.status == .joined }
        try host.start()
        try host.submit("gomoku")
        let next = TitleMatch(title: "xiangqi")
        store.failWrites = true
        XCTAssertThrowsError(try host.rematch(game: next))
        XCTAssertEqual(host.snapshot?.game, "gomoku")
        XCTAssertNil(host.localAdvertisement)
        store.failWrites = false
        host.retryConnection()
        try await waitUntil { host.localAdvertisement != nil && guest.status == .reconnecting }
        let retried = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(retried.record["game"], "gomoku")
        guest.discovered([retried])
        try await waitUntil { guest.status == .joined }
        try host.rematch(game: next)
        try await waitUntil { guest.snapshot?.game == "xiangqi" }
        let snapshot = TitleStorage()
        snapshot.saves = store.saves
        XCTAssertEqual(Array(snapshot.saves.keys), ["gomoku"])
        host.background()
        let restored = session(snapshot)
        defer { restored.leave() }
        XCTAssertEqual(try restored.savedHost()?.gameID, "xiangqi")
        try restored.restoreHost(advertise: false)
        try await waitUntil { restored.localAdvertisement != nil }
        XCTAssertEqual(restored.localAdvertisement?.record["game"], "xiangqi")
        XCTAssertEqual(restored.localAdvertisement?.id, original.id)
        XCTAssertEqual(restored.localAdvertisement?.publicKey, original.publicKey)
    }

    @MainActor
    func testSingleTitleGuestKeepsOriginalJoinFields() async throws {
        let guest = Session(service: service, gameID: "gomoku")
        let listener = NearbyListener()
        let key = Curve25519.KeyAgreement.PrivateKey()
        let id = UUID()
        var channel: NearbyChannel?
        var bytes: Data?
        var ready = false
        defer { guest.leave(); channel?.close(); listener.cancel() }
        try listener.start(service: service, room: id, key: key, advertisement: nil, stateChanged: { state in
            if case .ready = state { ready = true }
        }) { peer in
            channel = peer
            peer.received = { _, payload in bytes = payload }
            peer.start()
        }
        try await waitUntil { ready }
        let record = service.record(id: id, name: "Host", publicKey: key.publicKey.rawRepresentation,
                                    metadata: ["game": "gomoku"])
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: try XCTUnwrap(listener.port))
        let ad = try XCTUnwrap(service.advertisement(from: record, endpoint: endpoint))
        let token = UUID()
        try guest.join(ad, name: "A", token: token)
        try await waitUntil { bytes != nil }
        let message = try JSONDecoder().decode([String: [String: String]].self, from: XCTUnwrap(bytes))
        XCTAssertEqual(message, ["join": ["name": "A", "game": "gomoku", "token": token.uuidString]])
    }
}
