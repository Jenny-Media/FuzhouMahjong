import XCTest
import FuzhouCore
@testable import FuzhouNearby

@MainActor
private final class TestHostStorage: MahjongHostStorage {
    var data: Data?
    var writable = true
    func read() throws -> Data? { data }
    func write(_ data: Data, creating: Bool) throws {
        guard writable, creating == (self.data == nil) else { throw HostSaveError.unavailable }
        self.data = data
    }
    func remove() throws {
        guard writable else { throw HostSaveError.unavailable }
        data = nil
    }
}

final class HostedTableTests: XCTestCase {
    @MainActor
    private func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let limit = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < limit else {
                XCTFail("Timed out", file: file, line: line)
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    @MainActor
    func testBothProcessesRelaunchAfterDealingWithGuestReturningFirst() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat")
        let storage = TestHostStorage()
        let original = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        original.create(name: "Owner")
        try await until { original.loopbackRoom != nil }
        let room = try XCTUnwrap(original.loopbackRoom)
        let guest = NearbySession(loopback: true, seatFile: file)
        guest.join(room, name: "Guest")
        try await until { guest.connected }
        original.startMatch()
        try await until { guest.table != nil }
        let hostHand = try XCTUnwrap(original.table)
        let guestHand = try XCTUnwrap(guest.table)
        // Capture the durable bytes before background callbacks or disconnect handling.
        let disk = TestHostStorage()
        disk.data = try XCTUnwrap(storage.data)
        guest.setBackgrounded(true)
        original.setBackgrounded(true)

        let returning = NearbySession(loopback: true, seatFile: file)
        returning.resumeLastRoom()
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: disk), hostingAllowed: { false })
        let preview = try XCTUnwrap(host.savedHost)
        XCTAssertEqual(preview.code, room.code)
        host.resumeHost(preview)
        XCTAssertTrue(host.paused)
        XCTAssertEqual(host.table, hostHand)
        XCTAssertNil(host.openingRound)
        XCTAssertEqual(host.changeRestriction(for: TableRules(.sanma)), .inProgress)
        try await until { host.loopbackRoom != nil }
        let reopened = try XCTUnwrap(host.loopbackRoom)
        XCTAssertEqual(room.id, reopened.id)
        XCTAssertEqual(room.publicKey, reopened.publicKey)
        returning.discoveredRoomsChanged([room.id: reopened])
        try await until { returning.connected && !host.paused }
        XCTAssertEqual(returning.table, guestHand)
        XCTAssertEqual(returning.table?.viewer, .south)
        XCTAssertEqual(host.players.map(\.name), ["Owner", "Guest"])
        host.leave()
        try await until { !returning.isInRoom }
        XCTAssertNil(disk.data)
        XCTAssertNil(returning.lastRoomName)
    }

    @MainActor
    func testLobbyUsesExactPreviewAndNeverDeletesTheOldSaveBeforeReplacement() throws {
        let storage = TestHostStorage()
        let slot = MahjongHostSlot(storage: storage)
        var host: NearbySession? = NearbySession(loopback: true, hostSlot: slot)
        host?.create(name: "First", ruleset: .sanma)
        let saved = try XCTUnwrap(storage.data)
        let other = NearbySession(loopback: true, hostSlot: slot)
        XCTAssertEqual(other.hostSaveError, .busy)
        other.create(name: "Second")
        XCTAssertFalse(other.isHost)
        host?.setBackgrounded(true)
        host = nil
        other.refreshSavedHost()
        let first = try XCTUnwrap(other.savedHost)
        let locked = NearbySession(loopback: true, hostSlot: slot, hostingAllowed: { false })
        locked.resumeHost(first)
        locked.create(name: "Locked", replacing: first)
        XCTAssertFalse(locked.isHost)
        other.create(name: "Accidental")
        XCTAssertFalse(other.isHost)
        storage.writable = false
        other.create(name: "Blocked", replacing: first)
        XCTAssertFalse(other.isHost)
        XCTAssertEqual(storage.data, saved)
        storage.writable = true
        other.create(name: "Second", replacing: first)
        XCTAssertNotEqual(other.roomID, first.id)
        XCTAssertTrue(other.isHost)
        let second = try XCTUnwrap(storage.data)
        storage.writable = false
        other.leave()
        XCTAssertTrue(other.isHost)
        XCTAssertFalse(other.propose(TableRules(.sanma), roomID: try XCTUnwrap(other.roomID),
                                     revision: try XCTUnwrap(other.update?.revision)))
        XCTAssertFalse(other.isHost)
        XCTAssertEqual(other.hostSaveError, .unavailable)
        storage.writable = true
        other.create(name: "Stale", replacing: first)
        XCTAssertFalse(other.isHost)
        XCTAssertEqual(storage.data, second)
        other.resumeHost(try XCTUnwrap(other.savedHost))
        XCTAssertEqual(other.roomName, "Second")
        other.leave()
        XCTAssertNil(storage.data)
    }

    @MainActor
    func testUnknownOrCorruptSavesAreNeverSilentlyOverwritten() {
        for bytes in [Data(), Data(#"{"version":2}"#.utf8)] {
            let storage = TestHostStorage()
            storage.data = bytes
            let session = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
            session.create(name: "Attempt")
            XCTAssertFalse(session.isHost)
            XCTAssertEqual(session.hostSaveError, bytes.isEmpty ? .invalid : .incompatible)
            XCTAssertEqual(storage.data, bytes)
            session.discardUnreadableHost()
            XCTAssertNil(storage.data)
        }
    }

    @MainActor
    func testChangeNeedsUnanimousConsentAndPreservesRoomAndSeats() async throws {
        let storage = TestHostStorage()
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        defer { host.leave() }
        let a = NearbySession(loopback: true), b = NearbySession(loopback: true)
        host.create(name: "Owner")
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        a.join(room, name: "A")
        try await until { a.connected }
        let stale = try XCTUnwrap(host.update?.revision)
        b.join(room, name: "B")
        try await until { b.connected }
        let players = host.players
        let next = TableRules(.sanma, reveal: true)
        let revision = try XCTUnwrap(host.update?.revision)
        let old = storage.data
        XCTAssertFalse(host.propose(next, roomID: room.id, revision: stale))
        XCTAssertTrue(host.propose(TableRules(.pureSuit), roomID: room.id, revision: revision))
        XCTAssertNil(host.proposal)
        XCTAssertEqual(old, storage.data)
        XCTAssertTrue(host.propose(next, roomID: room.id, revision: revision))
        try await until { a.proposal != nil && b.proposal != nil }
        let id = try XCTUnwrap(a.proposal?.id)
        host.startMatch()
        XCTAssertNil(host.table)
        a.respondToProposal(id, accept: true)
        try await until { host.proposal?.waiting == [.west] }
        XCTAssertEqual(old, storage.data)
        b.respondToProposal(id, accept: false)
        try await until { host.changeIssue == .declined && a.proposal == nil }
        XCTAssertEqual(old, storage.data)
        XCTAssertTrue(host.propose(next, roomID: room.id, revision: revision))
        let retry = try XCTUnwrap(host.proposal?.id)
        try await until { a.proposal?.id == retry && b.proposal?.id == retry }
        b.respondToProposal(id, accept: true)
        a.respondToProposal(retry, accept: true)
        try await until { host.proposal?.waiting == [.west] }
        b.respondToProposal(retry, accept: true)
        try await until { a.update?.ruleset == .sanma && b.proposal == nil && host.loopbackRoom != nil }
        XCTAssertEqual(b.update?.revealsSettledHands, true)
        XCTAssertEqual(host.players, players)
        XCTAssertEqual(host.loopbackRoom?.publicKey, room.publicKey)
        XCTAssertEqual(host.roomID, room.id)
        XCTAssertEqual(try HostedTable(checkpoint: XCTUnwrap(storage.data)).preview.ruleset, .sanma)
        host.startMatch()
        try await until { a.table != nil && b.table != nil }
        XCTAssertEqual(a.table?.viewer, .south)
        XCTAssertEqual(b.table?.viewer, .west)
    }

    @MainActor
    func testRejectedInvitationAndDeclinedDisclosureKeepHostedHandAndSave() async throws {
        let storage = TestHostStorage()
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        let guest = NearbySession(loopback: true)
        let destination = NearbySession(loopback: true), other = NearbySession(loopback: true)
        defer { host.leave(); destination.leave() }
        host.create(name: "Our table")
        destination.create(name: "Playing")
        try await until { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let original = try XCTUnwrap(host.loopbackRoom), playing = try XCTUnwrap(destination.loopbackRoom)
        guest.join(original, name: "Our guest")
        other.join(playing, name: "Other guest")
        try await until { host.canStart && destination.canStart }
        host.startMatch()
        destination.startMatch()
        try await until { guest.table != nil && other.table != nil }
        let saved = try XCTUnwrap(storage.data), hand = try XCTUnwrap(guest.table)
        func attempt(_ room: DiscoveredRoom) throws {
            host.discoveredRoomsChanged([room.id: room])
            host.joinInvite(room.id, name: { "Host" }, previewsRules: true)
            host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: room)
        }
        try attempt(playing)
        try await until { host.notice == .roomFullOrStarted }
        XCTAssertEqual(host.roomID, original.id)
        XCTAssertEqual(storage.data, saved)
        XCTAssertTrue(guest.connected)
        destination.leave()
        destination.create(name: "Review", revealsSettledHands: true)
        try await until { destination.loopbackRoom != nil }
        let review = try XCTUnwrap(destination.loopbackRoom)
        try attempt(review)
        try await until { host.needsHandReviewConfirmation }
        host.declineHandReview()
        XCTAssertEqual(storage.data, saved)
        XCTAssertEqual(guest.table, hand)
        XCTAssertTrue(guest.connected)
        try attempt(review)
        try await until { host.needsHandReviewConfirmation }
        host.confirmHandReview()
        try await until { host.connected && guest.notice == .hostClosed }
        XCTAssertNil(storage.data)
        XCTAssertEqual(host.roomID, review.id)
    }

    @MainActor
    func testCapacityWithdrawalAndRosterChanges() async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Owner")
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let guests = (1...3).map { _ in NearbySession(loopback: true) }
        for guest in guests {
            guest.join(room, name: "Guest")
            try await until { guest.connected }
        }
        XCTAssertEqual(host.changeRestriction(for: TableRules(.sanma)), .occupiedSeat)
        let revision = try XCTUnwrap(host.update?.revision)
        XCTAssertTrue(host.propose(TableRules(.oldThree), roomID: room.id, revision: revision))
        host.withdrawProposal(try XCTUnwrap(host.proposal?.id))
        XCTAssertTrue(host.canStart)
        XCTAssertTrue(host.propose(TableRules(.oldThree), roomID: room.id, revision: revision))
        guests[2].leave()
        try await until { host.proposal == nil && guests[0].proposal == nil }
        XCTAssertEqual(host.changeIssue, .rosterChanged)
        XCTAssertEqual(host.selectedHostRules, TableRules(.pureSuit))
        XCTAssertNil(host.changeRestriction(for: TableRules(.sanma)))
    }
}
