import Foundation
import Network
@testable import PlayTogetherKit
import XCTest

private struct SealedChoices: RoomGame {
    struct View: Codable, Sendable {
        let hand: String
        let choice: String?
        let results: [String]?
    }

    let seatCount: Int
    var choices: [Int: String] = [:]
    var turn: RoomTurn { choices.count == seatCount ? .finished : .simultaneous(Set(0..<seatCount)) }
    func view(for seat: Int) -> View {
        View(hand: "hand-\(seat)", choice: choices[seat],
             results: turn == .finished ? (0..<seatCount).compactMap { choices[$0] } : nil)
    }
    mutating func apply(_ move: String, by seat: Int) throws { choices[seat] = move }
}

@MainActor
private final class TestHostStorage: NearbyHostStorage {
    let namespace = UUID().uuidString
    var bytes: Data?
    var failWrites = false

    // Capture only the bytes already durable at the interruption, before any lifecycle callbacks.
    func atInterruption() -> TestHostStorage {
        let copy = TestHostStorage()
        copy.bytes = bytes
        return copy
    }

    func read(gameID: String) throws -> Data? { bytes }
    func write(_ data: Data, gameID: String, creating: Bool) throws {
        guard !failWrites else { throw NearbyRoomError.checkpointFailed }
        if creating, bytes != nil { throw NearbyRoomError.checkpointExists }
        bytes = data
    }
    func remove(gameID: String) throws {
        guard !failWrites else { throw NearbyRoomError.checkpointFailed }
        bytes = nil
    }
}

final class NearbyHostRecoveryTests: XCTestCase {
    private typealias Session = NearbyRoomSession<SealedChoices>
    private enum Request: Codable { case move(RoomAction<String>) }

    @MainActor
    private func session(_ storage: TestHostStorage? = nil, rules: String = "1", wire: String = "1") -> Session {
        let service = NearbyService(type: "_choices._tcp", inviteScheme: "choices", supportedVersions: [wire])
        let recovery = storage.map { NearbyHostRecovery(storage: $0, rulesVersion: rules) }
        return Session(service: service, gameID: "choices", hostRecovery: recovery)
    }

    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line,
                           _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the room", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    private func start(_ host: Session, with guests: [(Session, UUID)]) async throws {
        let count = guests.count + 1
        let room = try GameRoom(game: SealedChoices(seatCount: count), hostName: "Host",
                                teams: (0..<count).map { $0 % 2 }, allowsComputers: true)
        try host.host(room, name: "Choices", advertise: false)
        try await waitUntil { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        for (index, entry) in guests.enumerated() {
            try entry.0.join(ad, name: "Guest \(index + 1)", token: entry.1)
            try await waitUntil { entry.0.status == .joined }
        }
        try host.start()
        try await waitUntil { guests.allSatisfy { $0.0.snapshot?.phase == .playing } }
    }

    @MainActor
    func testRelaunchBeforeAndAfterReceiptPreservesChoicesWhileAnotherPlayerIsAbsent() async throws {
        for delivered in [false, true] {
            let storage = TestHostStorage()
            let host = session(storage), first = session(), absent = session()
            let token = UUID(), absentToken = UUID()
            defer { host.leave(); first.leave(); absent.leave() }
            try await start(host, with: [(first, token), (absent, absentToken)])
            let original = try XCTUnwrap(host.localAdvertisement)
            let oldRevision = try XCTUnwrap(first.snapshot?.revision)
            try host.submit("hidden-host")
            try await waitUntil { first.snapshot?.revision == oldRevision + 1 }

            var dropped = false
            if !delivered { first.guest?.received = { _, _ in dropped = true } }
            try first.submit("hidden-first")
            try await waitUntil { delivered ? !first.pendingAction : dropped }
            XCTAssertEqual(first.pendingAction, !delivered)
            let priorReceipt = first.snapshot?.lastReceipt

            let resumed = session(storage.atInterruption()), second = session(), stranger = session()
            defer { resumed.leave(); second.leave(); stranger.leave() }
            host.background()
            absent.background()
            try await waitUntil { first.status == .reconnecting }
            let preview = try XCTUnwrap(resumed.savedHost())
            XCTAssertEqual(preview.id, original.id)
            XCTAssertEqual(preview.name, original.name)
            XCTAssertEqual(preview.phase, .paused)
            XCTAssertEqual(preview.revision, oldRevision + 2)
            XCTAssertEqual(resumed.status, .idle)
            XCTAssertNil(resumed.snapshot)
            try resumed.restoreHost(advertise: false)
            try await waitUntil { resumed.localAdvertisement != nil }
            let ad = try XCTUnwrap(resumed.localAdvertisement)
            XCTAssertEqual(ad.id, original.id)
            XCTAssertTrue(ad.publicKey == original.publicKey)
            resumed.listenerChanged(.waiting)
            XCTAssertEqual(resumed.status, .hosting)
            XCTAssertEqual(resumed.error, .unavailable)
            XCTAssertTrue(resumed.canRetry)
            XCTAssertNil(resumed.localAdvertisement)
            XCTAssertEqual(resumed.snapshot?.phase, .paused)
            XCTAssertEqual(resumed.snapshot?.seats.map(\.status), [.host, .disconnected, .disconnected])
            resumed.listenerChanged(.advertised)
            XCTAssertNil(resumed.error)
            XCTAssertFalse(resumed.canRetry)
            XCTAssertEqual(resumed.localAdvertisement?.endpoint, ad.endpoint)
            XCTAssertEqual(resumed.localAdvertisement?.id, ad.id)
            XCTAssertEqual(resumed.snapshot?.seats.map(\.status), [.host, .disconnected, .disconnected])
            XCTAssertEqual(resumed.snapshot?.seats.map(\.team), [0, 1, 0])
            XCTAssertEqual(resumed.hostRoom?.allowsComputers, true)
            XCTAssertEqual(resumed.snapshot?.game?.choice, "hidden-host")
            XCTAssertNil(resumed.snapshot?.game?.results)

            first.discovered([ad])
            try await waitUntil { first.status == .joined }
            XCTAssertFalse(first.pendingAction)
            XCTAssertNil(first.error)
            let receipt = try XCTUnwrap(first.snapshot?.lastReceipt)
            XCTAssertEqual(receipt.revision, oldRevision + 2)
            if delivered { XCTAssertEqual(receipt, priorReceipt) }
            XCTAssertEqual(first.snapshot?.game?.choice, "hidden-first")
            XCTAssertEqual(first.snapshot?.game?.hand, "hand-1")
            XCTAssertEqual(first.snapshot?.phase, .paused)
            XCTAssertThrowsError(try resumed.submit("again"))
            try stranger.join(ad, name: "Guest 2", token: UUID())
            try await waitUntil { stranger.error == .joinRejected }
            XCTAssertNil(stranger.snapshot)

            try second.join(ad, name: "Changed", token: absentToken)
            try await waitUntil { second.status == .joined && first.snapshot?.phase == .playing }
            XCTAssertFalse(try XCTUnwrap(first.snapshot).canAct)
            XCTAssertFalse(try XCTUnwrap(resumed.snapshot).canAct)
            let view = try XCTUnwrap(second.snapshot)
            XCTAssertEqual(view.viewer, 2)
            XCTAssertEqual(view.seats[2].name, "Guest 2")
            XCTAssertTrue(view.canAct)
            XCTAssertEqual(view.game?.hand, "hand-2")
            XCTAssertNil(view.game?.choice)
            XCTAssertNil(view.lastReceipt)
            let json = String(decoding: try JSONEncoder().encode(view), as: UTF8.self)
            for hidden in ["hidden-host", "hidden-first", "hand-0", "hand-1",
                           token.uuidString, absentToken.uuidString, receipt.id.uuidString] {
                XCTAssertFalse(json.contains(hidden))
            }

            // A new channel cannot act against the pre-interruption decision.
            XCTAssertTrue(try XCTUnwrap(second.guest).send(Request.move(.init(revision: oldRevision, move: "stale"))))
            try await waitUntil { second.error == .moveRejected }
            XCTAssertEqual(resumed.snapshot?.revision, view.revision)
            try second.submit("last")
            try await waitUntil { second.snapshot?.phase == .finished }
            XCTAssertEqual(second.snapshot?.game?.results, ["hidden-host", "hidden-first", "last"])

            // Use a current revision and an eligible player so only the old action ID is invalid.
            try resumed.rematch(game: SealedChoices(seatCount: 3))
            try await waitUntil { first.snapshot?.canAct == true }
            let nextRevision = try XCTUnwrap(first.snapshot?.revision)
            let reused = RoomAction(id: receipt.id, revision: nextRevision, move: "new round")
            XCTAssertTrue(try XCTUnwrap(first.guest).send(Request.move(reused)))
            try await waitUntil { first.error == .moveRejected }
            XCTAssertEqual(resumed.snapshot?.revision, nextRevision)
            XCTAssertNil(first.snapshot?.game?.choice)
            try first.submit("new round")
            try await waitUntil { !first.pendingAction }
            XCTAssertEqual(first.snapshot?.game?.choice, "new round")
            XCTAssertEqual(resumed.snapshot?.revision, nextRevision + 1)
        }
    }

    @MainActor
    func testFinishedRoomRestoresResultsAndFinalReceiptUntilExplicitRematch() async throws {
        let storage = TestHostStorage()
        let host = session(storage), player = session()
        defer { host.leave(); player.leave() }
        try await start(host, with: [(player, UUID())])
        try host.submit("first")
        try await waitUntil { player.snapshot?.revision == host.snapshot?.revision }
        player.guest?.received = { _, _ in }
        try player.submit("last")
        try await waitUntil { host.snapshot?.phase == .finished }
        let resumed = session(storage.atInterruption())
        defer { resumed.leave() }
        host.background()
        try await waitUntil { player.status == .reconnecting }
        XCTAssertTrue(player.pendingAction)
        XCTAssertEqual(try resumed.savedHost()?.phase, .finished)
        try resumed.restoreHost(advertise: false)
        try await waitUntil { resumed.localAdvertisement != nil }
        XCTAssertEqual(resumed.snapshot?.game?.results, ["first", "last"])
        XCTAssertThrowsError(try resumed.submit("extra"))
        player.discovered([try XCTUnwrap(resumed.localAdvertisement)])
        try await waitUntil { player.status == .joined }
        XCTAssertFalse(player.pendingAction)
        XCTAssertNil(player.error)
        XCTAssertNotNil(player.snapshot?.lastReceipt)
        XCTAssertEqual(player.snapshot?.phase, .finished)
        try resumed.rematch(game: SealedChoices(seatCount: 2))
        try await waitUntil { player.snapshot?.phase == .playing }
        XCTAssertNil(player.snapshot?.game?.choice)
        XCTAssertNil(resumed.snapshot?.game?.results)
        XCTAssertEqual(try resumed.savedHost()?.revision, resumed.snapshot?.revision)
        XCTAssertTrue(resumed.leave())
        XCTAssertNil(try resumed.savedHost())
    }

    @MainActor
    func testStorageFailurePausesWithoutAcknowledgingOrReplayingAnUncommittedMove() async throws {
        let storage = TestHostStorage()
        let host = session(storage), player = session()
        defer { storage.failWrites = false; host.leave(); player.leave() }
        try await start(host, with: [(player, UUID())])
        let revision = try XCTUnwrap(host.snapshot?.revision)
        storage.failWrites = true
        try player.submit("lost")
        try await waitUntil { host.error == .checkpointFailed && player.status == .reconnecting }
        XCTAssertTrue(host.canRetry)
        XCTAssertNil(host.localAdvertisement)
        XCTAssertTrue(player.pendingAction)
        XCTAssertNil(player.snapshot?.lastReceipt)
        XCTAssertEqual(host.hostRoom?.game.choices, [:])
        XCTAssertEqual(try host.savedHost()?.revision, revision)
        host.retryConnection()
        XCTAssertEqual(host.error, .checkpointFailed)
        storage.failWrites = false
        host.retryConnection()
        try await waitUntil { host.localAdvertisement != nil }
        player.discovered([try XCTUnwrap(host.localAdvertisement)])
        try await waitUntil { player.status == .joined }
        XCTAssertEqual(player.error, .moveRejected)
        XCTAssertFalse(player.pendingAction)
        XCTAssertNil(player.snapshot?.lastReceipt)
        XCTAssertEqual(host.hostRoom?.game.choices, [:])
        try player.submit("explicit")
        try await waitUntil { !player.pendingAction }
        XCTAssertEqual(host.hostRoom?.game.choices, [1: "explicit"])
        XCTAssertEqual(try host.savedHost()?.revision, player.snapshot?.lastReceipt?.revision)
        storage.failWrites = true
        XCTAssertThrowsError(try host.submit("lost"))
        XCTAssertEqual(host.hostRoom?.game.choices, [1: "explicit"])
        XCTAssertFalse(host.leave())
        XCTAssertTrue(host.isHost)
        XCTAssertNotNil(try host.savedHost())
        storage.failWrites = false
        XCTAssertTrue(host.leave())
        XCTAssertNil(try host.savedHost())
    }

    @MainActor
    func testFailedCloseRemainsSuspendedUntilExplicitResumeOrClose() async throws {
        let storage = TestHostStorage()
        let host = session(storage), player = session()
        defer { storage.failWrites = false; host.leave(); player.leave() }
        try await start(host, with: [(player, UUID())])
        let original = try XCTUnwrap(host.localAdvertisement)
        for retryClose in [false, true] {
            let savedRevision = try XCTUnwrap(host.savedHost()?.revision)
            storage.failWrites = true
            XCTAssertFalse(host.leave())
            try await waitUntil { player.status == .reconnecting }
            host.background()
            storage.failWrites = false
            host.foreground()
            host.foreground()
            XCTAssertEqual(host.status, .failed)
            XCTAssertEqual(host.error, .checkpointFailed)
            XCTAssertTrue(host.canRetry)
            XCTAssertNil(host.localAdvertisement)
            XCTAssertEqual(try host.savedHost()?.revision, savedRevision)
            if retryClose {
                XCTAssertTrue(host.leave())
                XCTAssertNil(try host.savedHost())
                XCTAssertEqual(host.status, .idle)
            } else {
                host.retryConnection()
                try await waitUntil { host.localAdvertisement != nil }
                let restored = try XCTUnwrap(host.localAdvertisement)
                XCTAssertEqual(original.id, restored.id)
                XCTAssertTrue(original.publicKey == restored.publicKey)
                player.discovered([restored])
                try await waitUntil { player.status == .joined && host.snapshot?.phase == .playing }
            }
        }
    }

    @MainActor
    func testListenerCreationFailureRollsBackOnlyANewCheckpoint() async throws {
        let storage = TestHostStorage()
        let host = session(storage)
        defer { host.leave() }
        let room = try GameRoom(game: SealedChoices(seatCount: 2), hostName: "Host")
        let makeListener = host.listener.makeListener
        host.listener.makeListener = { _ in throw NearbyRoomError.unavailable }
        XCTAssertThrowsError(try host.host(room, name: "Choices", advertise: false))
        XCTAssertFalse(host.isHost)
        XCTAssertNil(try host.savedHost())
        host.listener.makeListener = makeListener
        try host.host(room, name: "Choices", advertise: false)
        try await waitUntil { host.localAdvertisement != nil }

        let resumed = session(storage.atInterruption())
        defer { resumed.leave() }
        host.background()
        resumed.listener.makeListener = { _ in throw NearbyRoomError.unavailable }
        XCTAssertThrowsError(try resumed.restoreHost(advertise: false))
        XCTAssertFalse(resumed.isHost)
        XCTAssertEqual(try resumed.savedHost()?.id, room.id)
        resumed.listener.makeListener = makeListener
        try resumed.restoreHost(advertise: false)
        try await waitUntil { resumed.localAdvertisement != nil }
        XCTAssertEqual(resumed.localAdvertisement?.id, room.id)
    }

    @MainActor
    func testIncompatibleAndDamagedSavesRequireExplicitDiscardAndActiveHostsAreExclusive() async throws {
        let storage = TestHostStorage()
        let host = session(storage), other = session(storage)
        defer { host.leave(); other.leave() }
        let room = try GameRoom(game: SealedChoices(seatCount: 2), hostName: "Host")
        try host.host(room, name: "Choices", advertise: false)
        XCTAssertThrowsError(try other.restoreHost(advertise: false))
        XCTAssertThrowsError(try other.discardSavedHost())
        XCTAssertThrowsError(try host.discardSavedHost())
        let saved = storage.atInterruption()
        host.background()
        let compatible = session(saved)
        XCTAssertEqual(try compatible.savedHost()?.phase, .lobby)
        XCTAssertThrowsError(try compatible.host(room, name: "Other", advertise: false)) {
            XCTAssertEqual($0 as? NearbyRoomError, .checkpointExists)
        }
        for mismatch in [session(saved, rules: "2"), session(saved, wire: "2")] {
            XCTAssertThrowsError(try mismatch.savedHost()) {
                XCTAssertEqual($0 as? NearbyRoomError, .incompatibleCheckpoint)
            }
            XCTAssertThrowsError(try mismatch.restoreHost(advertise: false)) {
                XCTAssertEqual($0 as? NearbyRoomError, .incompatibleCheckpoint)
            }
            XCTAssertFalse(mismatch.isHost)
            XCTAssertNil(mismatch.snapshot)
            mismatch.leave()
            XCTAssertEqual(try compatible.savedHost()?.id, room.id)
        }
        try session(saved, rules: "2").discardSavedHost()
        XCTAssertNil(try compatible.savedHost())
        saved.bytes = Data("damaged".utf8)
        XCTAssertThrowsError(try compatible.savedHost()) {
            XCTAssertEqual($0 as? NearbyRoomError, .invalidCheckpoint)
        }
        try compatible.discardSavedHost()
        XCTAssertNil(try compatible.savedHost())
        XCTAssertThrowsError(try compatible.restoreHost(advertise: false))
    }
}
