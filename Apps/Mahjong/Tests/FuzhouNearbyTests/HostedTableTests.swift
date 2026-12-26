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
    func testHostFileKeepsAcknowledgedGuestExchangeAcrossAColdRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "host.json"), seat = directory.appending(path: "guest.json")
        let original = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: HostTableFile(file: file)))
        let guest = NearbySession(loopback: true, seatFile: seat)
        original.create(name: "Host", ruleset: .sichuanBloodFlow)
        try await until { original.loopbackRoom != nil }
        guest.join(try XCTUnwrap(original.loopbackRoom), name: "Guest")
        try await until { guest.connected }
        original.startMatch()
        try await until { guest.table != nil }
        let exchange = try XCTUnwrap(guest.table?.moves.first)
        XCTAssertTrue(guest.submit(exchange))
        try await until { guest.table?.moves.isEmpty == true }
        let before = try XCTUnwrap(guest.table)
        // Snapshot both files before shutdown, without relying on a background save.
        let copy = directory.appending(path: "reopen.json")
        try FileManager.default.copyItem(at: file, to: copy)
        original.setBackgrounded(true)
        guest.setBackgrounded(true)

        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: HostTableFile(file: copy)))
        let returning = NearbySession(loopback: true, seatFile: seat)
        defer { host.leave() }
        host.resumeHost(try XCTUnwrap(host.savedHost))
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        returning.discoveredRoomsChanged([room.id: room])
        returning.resumeLastRoom()
        try await until { returning.connected && !host.paused }
        XCTAssertEqual(returning.table, before)
        XCTAssertFalse(returning.submit(exchange))
        XCTAssertTrue(host.submit(try XCTUnwrap(host.table?.moves.first)))
        try await until { returning.table?.step == .chooseMissingSuit }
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
        XCTAssertNil(host.unconfirmedDeparture)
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
        XCTAssertNil(host.unconfirmedDeparture)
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

    @MainActor
    func testDestinationChangesDuringDisclosureChoice() async throws {
        let storage = TestHostStorage()
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        let guest = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        defer { host.leave(); destination.leave() }
        host.create(name: "Home")
        destination.create(name: "Invitation", revealsSettledHands: true)
        try await until { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(host.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        guest.join(a, name: "South")
        try await until { guest.connected }
        host.startMatch()
        try await until { guest.table != nil }
        let prior = try XCTUnwrap(storage.data)
        host.discoveredRoomsChanged([b.id: b])
        host.joinInvite(b.id, name: { "East" }, previewsRules: true)
        host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: b)
        try await until { host.needsHandReviewConfirmation }
        XCTAssertTrue(destination.propose(TableRules(.sanma, reveal: true), roomID: b.id,
                                          revision: try XCTUnwrap(destination.update?.revision)))
        try await until { destination.loopbackRoom != nil }
        host.discoveredRoomsChanged([b.id: try XCTUnwrap(destination.loopbackRoom)])
        host.confirmHandReview()
        try await until { !host.switchingHost }
        XCTAssertTrue(host.isHost)
        XCTAssertEqual(host.notice, .rulesChanged)
        XCTAssertEqual(host.roomID, a.id)
        XCTAssertEqual(storage.data, prior)
        XCTAssertTrue(guest.connected)
        XCTAssertFalse(destination.canStart)
    }

    @MainActor
    func testFailureToEndHostedTableKeepsGuestReservationAtDestination() async throws {
        let storage = TestHostStorage()
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        let destination = NearbySession(loopback: true)
        defer { storage.writable = true; host.leave(); destination.leave() }
        destination.create(name: "Original")
        try await until { destination.loopbackRoom != nil }
        let b = try XCTUnwrap(destination.loopbackRoom)
        host.join(b, name: "South")
        try await until { host.connected }
        destination.startMatch()
        try await until { host.table != nil }
        let hand = try XCTUnwrap(host.table)
        host.setBackgrounded(true)
        try await until { destination.paused && !host.connected }
        host.returnToLobby()
        host.setBackgrounded(false)
        host.create(name: "Home")
        XCTAssertTrue(host.isHost)
        host.discoveredRoomsChanged([b.id: b])
        host.joinInvite(b.id, name: { "East" }, previewsRules: true)
        storage.writable = false
        host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: b)
        try await until { host.hostSaveError != nil }
        try await until { destination.paused || destination.players.count == 1 }
        XCTAssertTrue(destination.paused)
        XCTAssertEqual(destination.players.count, 2)
        XCTAssertEqual(host.unconfirmedDeparture, "\(b.name) · \(b.code)")
        storage.writable = true
        host.joinInvite(b.id, name: { "East" }, previewsRules: true)
        host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: b)
        try await until { !host.switchingHost }
        XCTAssertEqual(host.roomID, b.id)
        XCTAssertEqual(host.table, hand)
        XCTAssertNil(host.unconfirmedDeparture)
    }

    @MainActor
    func testBackgroundDismissesDisclosureWithoutRecordingAnUnclaimedSeat() async throws {
        let host = NearbySession(loopback: true)
        let destination = NearbySession(loopback: true)
        defer { host.leave(); destination.leave() }
        host.create(name: "Home")
        destination.create(name: "Unclaimed", revealsSettledHands: true)
        try await until { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let b = try XCTUnwrap(destination.loopbackRoom)
        host.discoveredRoomsChanged([b.id: b])
        host.joinInvite(b.id, name: { "East" }, previewsRules: true)
        host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: b)
        try await until { host.needsHandReviewConfirmation }
        host.setBackgrounded(true)
        host.setBackgrounded(false)
        XCTAssertTrue(host.isHost)
        XCTAssertFalse(host.switchingHost)
        XCTAssertNil(host.lastRoomName)
        XCTAssertFalse(destination.canStart)
        XCTAssertNil(host.unconfirmedDeparture)
    }

    @MainActor
    func testSavedFileSurvivesRelaunchAndCanBeDeletedAfterTrialExpiry() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "host.json")
        let storage = HostTableFile(file: file)
        let host = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        let preset = FuzhouHouseRules(name: "Family", flush: .wildcard)
        host.create(name: "Owner", ruleset: .oldThree, houseRules: preset)
        host.setBackgrounded(true)
        let data = try XCTUnwrap(storage.read())
        XCTAssertThrowsError(try storage.write(data, creating: true))
        let reopened = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: HostTableFile(file: file)),
                                     hostingAllowed: { false })
        let saved = try XCTUnwrap(reopened.savedHost)
        XCTAssertEqual(saved.houseRules, preset)
        reopened.resumeHost(saved)
        XCTAssertFalse(reopened.isHost)
        let stale = SavedMahjongTable(id: UUID(), name: saved.name, ruleset: saved.ruleset,
                                      houseRules: preset, round: nil, revision: 0)
        reopened.discardSavedHost(stale)
        XCTAssertEqual(try storage.read(), data)
        reopened.discardSavedHost(saved)
        XCTAssertNil(try storage.read())
        XCTAssertNil(reopened.savedHost)
    }

    @MainActor
    func testValidateDealtCheckpointsForAllPublicVariantsBeforeProjectingHands() throws {
        for rules in [.pureSuit, .oldThree] + FuzhouRuleset.regionalRulesets {
            var match = NearbyMatch(hostName: "East", ruleset: rules)
            XCTAssertEqual(match.join(key: UUID(), name: "South"), .south)
            XCTAssertTrue(match.start())
            let table = HostedTable(name: "East", selectedRuleset: rules, match: match)
            let bytes = try table.encoded()
            let recovered = try HostedTable(checkpoint: bytes)
            XCTAssertEqual(recovered.match.update(for: .south), match.update(for: .south), rules.rawValue)
            var record = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            var nearby = try XCTUnwrap(record["match"] as? [String: Any])
            var hand = try XCTUnwrap(nearby["match"] as? [String: Any])
            hand["scores"] = []
            nearby["match"] = hand
            record["match"] = nearby
            let broken = try JSONSerialization.data(withJSONObject: record)
            XCTAssertThrowsError(try HostedTable(checkpoint: broken)) { error in
                XCTAssertEqual(error as? HostSaveError, .invalid)
            }
        }
    }

    private typealias Record = [String: Any]

    @MainActor
    private func checkDamagedHostSave(_ rules: FuzhouRuleset, preset: FuzhouHouseRules? = nil,
                                      file: StaticString = #filePath, line: UInt = #line,
                                      damage: (inout Record) throws -> Void) throws {
        var match = NearbyMatch(hostName: "East", ruleset: rules, houseRules: preset)
        XCTAssertEqual(match.join(key: UUID(), name: "South"), .south)
        XCTAssertTrue(match.start())
        let table = HostedTable(name: "East", selectedRuleset: rules, match: match)
        let bytes = try table.encoded()
        let valid = try HostedTable(checkpoint: bytes)
        XCTAssertEqual(valid.match.update(for: .east), match.update(for: .east), file: file, line: line)
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? Record)
        var nearby = try XCTUnwrap(record["match"] as? Record)
        var hand = try XCTUnwrap(nearby["match"] as? Record)
        if rules.isFuzhou {
            try damage(&hand)
        } else {
            var engine = try XCTUnwrap(hand["regionalMatch"] as? Record)
            try damage(&engine)
            hand["regionalMatch"] = engine
        }
        nearby["match"] = hand
        record["match"] = nearby
        let broken = try JSONSerialization.data(withJSONObject: record)
        let storage = TestHostStorage()
        storage.data = broken
        let session = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
        XCTAssertNil(session.savedHost, file: file, line: line)
        XCTAssertEqual(session.hostSaveError, .invalid, file: file, line: line)
        session.create(name: "Replacement")
        XCTAssertFalse(session.isHost, file: file, line: line)
        XCTAssertEqual(storage.data, broken, file: file, line: line)
        session.discardUnreadableHost()
        XCTAssertNil(storage.data, file: file, line: line)
        XCTAssertNil(session.hostSaveError, file: file, line: line)
    }

    @MainActor
    func testEmptyPungOffersInvalidSaveRecoveryBeforeProjectingEitherGameEngine() throws {
        for rules in [FuzhouRuleset.pureSuit, .sanma] {
            try checkDamagedHostSave(rules) { engine in
                var melds = try XCTUnwrap(engine["melds"] as? [[Any]])
                melds[0] = [["kind": "pung", "tiles": []] as Record]
                engine["melds"] = melds
            }
        }
    }

    @MainActor
    func testRecoveryRejectsDuplicateTileIDsInBothEngines() throws {
        for rules in [FuzhouRuleset.pureSuit, .riichi] {
            try checkDamagedHostSave(rules) { engine in
                var hands = try XCTUnwrap(engine["hands"] as? [[Record]])
                hands[1][1]["id"] = hands[1][0]["id"]
                engine["hands"] = hands
            }
        }
        try checkDamagedHostSave(.riichi) { engine in
            let hands = try XCTUnwrap(engine["hands"] as? [[Record]])
            var drawn = try XCTUnwrap(engine["drawn"] as? Record)
            drawn["id"] = hands[0][0]["id"]
            engine["drawn"] = drawn
        }
    }

    @MainActor
    func testRecoveryRequiresTheSameCustomScoringRulesInTheLobbyAndHand() throws {
        let rules = FuzhouHouseRules(name: "Family", discardPayment: .allOpponents)
        try checkDamagedHostSave(.pureSuit, preset: rules) { $0.removeValue(forKey: "houseRules") }
        try checkDamagedHostSave(.pureSuit, preset: rules) { hand in
            var preset = try XCTUnwrap(hand["houseRules"] as? Record)
            preset["discardPayment"] = FuzhouHouseRules.DiscardPayment.discarder.rawValue
            hand["houseRules"] = preset
        }
    }

    @MainActor
    func testRecoveryRejectsInvalidRiichiIndicatorAndReplacementCounts() throws {
        let edits: [(String, Any)] = [
            ("completedQuads", -2), ("completedQuads", 5), ("visibleQuads", -2),
            ("visibleQuads", 1), ("replacementDraws", -1), ("replacementTiles", []),
            ("doraIndicators", []), ("uraIndicators", [])
        ]
        for rules in [FuzhouRuleset.riichi, .sanma] {
            for (field, value) in edits {
                try checkDamagedHostSave(rules) { engine in
                    var round = try XCTUnwrap(engine["riichi"] as? Record)
                    round[field] = value
                    engine["riichi"] = round
                }
            }
            try checkDamagedHostSave(rules) { $0.removeValue(forKey: "riichi") }
        }
    }

    @MainActor
    func testDamagedRegionalSettlementIsRejectedBeforeDisplayingSeatScores() throws {
        struct Deal: RandomNumberGenerator {
            var seed: UInt64 = 5
            mutating func next() -> UInt64 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return seed
            }
        }
        let rules = FuzhouRuleset.sichuanBloodBattle
        var match = NearbyMatch(hostName: "East", ruleset: rules)
        for seat in rules.seats.dropFirst() {
            XCTAssertEqual(match.join(key: UUID(), name: "Player"), seat)
        }
        var random = Deal()
        XCTAssertTrue(match.start(using: &random))
        for _ in 0..<600 {
            if match.update(for: .east).table?.result != nil { break }
            let choice = try XCTUnwrap(rules.seats.compactMap { seat in
                match.update(for: seat).table?.moves.first.map { (seat, $0) }
            }.first)
            XCTAssertTrue(match.submit(choice.1, seat: choice.0, basedOn: match.revision))
        }
        let table = HostedTable(name: "East", selectedRuleset: rules, match: match)
        let bytes = try table.encoded()
        let valid = try HostedTable(checkpoint: bytes)
        let result = try XCTUnwrap(valid.match.update(for: .east).table?.result)
        XCTAssertNotNil(result.regional)
        XCTAssertEqual(rules.seats.map { result.delta(for: $0) }.reduce(0, +), 0)

        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? Record)
        var nearby = try XCTUnwrap(record["match"] as? Record)
        var hand = try XCTUnwrap(nearby["match"] as? Record)
        var engine = try XCTUnwrap(hand["regionalMatch"] as? Record)
        var saved = try XCTUnwrap(engine["result"] as? Record)
        var settlement = try XCTUnwrap(saved["regional"] as? Record)
        settlement["transfers"] = [Int]()
        saved["regional"] = settlement
        engine["result"] = saved
        hand["regionalMatch"] = engine
        // Cover both a damaged engine result and matching but incomplete copies.
        for corruptBoth in [false, true] {
            if corruptBoth { hand["result"] = saved }
            nearby["match"] = hand
            record["match"] = nearby
            let storage = TestHostStorage()
            storage.data = try JSONSerialization.data(withJSONObject: record)
            let session = NearbySession(loopback: true, hostSlot: MahjongHostSlot(storage: storage))
            XCTAssertNil(session.savedHost)
            XCTAssertEqual(session.hostSaveError, .invalid)
            XCTAssertNotNil(storage.data)
            session.discardUnreadableHost()
            XCTAssertNil(storage.data)
        }
    }

    @MainActor
    func testReconnectionRequiresTheRulesTheGuestApproved() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Host")
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        guest.join(room, name: "Guest")
        try await until { guest.connected }
        XCTAssertTrue(host.propose(TableRules(.sanma), roomID: room.id,
                                   revision: try XCTUnwrap(host.update?.revision)))
        try await until { guest.proposal != nil }
        guest.respondToProposal(try XCTUnwrap(guest.proposal?.id), accept: true)
        try await until { guest.update?.ruleset == .sanma && host.loopbackRoom != nil }

        // An approved edit must survive an ordinary reconnection.
        guest.setBackgrounded(true)
        try await until { !guest.connected && !host.canStart }
        guest.discoveredRoomsChanged([room.id: try XCTUnwrap(host.loopbackRoom)])
        guest.setBackgrounded(false)
        try await until { guest.connected && host.canStart }
        XCTAssertEqual(guest.update?.ruleset, .sanma)

        // The waiting seat is now released. Rediscovery cannot authorize a new ruleset.
        guest.setBackgrounded(true)
        try await until { !guest.connected && !host.canStart }
        XCTAssertTrue(host.propose(TableRules(.oldThree), roomID: room.id,
                                   revision: try XCTUnwrap(host.update?.revision)))
        try await until { host.loopbackRoom != nil }
        guest.discoveredRoomsChanged([room.id: try XCTUnwrap(host.loopbackRoom)])
        guest.setBackgrounded(false)
        try await until { guest.connected || !guest.isInRoom }
        XCTAssertFalse(guest.connected)
        XCTAssertEqual(guest.notice, .rulesChanged)
        XCTAssertFalse(host.canStart)
    }

    @MainActor
    func testSavedGuestReturnPreviewsOnlyChangedRulesAfterRelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "guest.json")
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Host")
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let guest = NearbySession(loopback: true, seatFile: file)
        guest.join(room, name: "Guest")
        try await until { guest.connected }
        XCTAssertTrue(host.propose(TableRules(.sanma, reveal: true), roomID: room.id,
                                   revision: try XCTUnwrap(host.update?.revision)))
        try await until { guest.proposal != nil }
        guest.respondToProposal(try XCTUnwrap(guest.proposal?.id), accept: true)
        try await until { guest.update?.ruleset == .sanma && host.loopbackRoom != nil }
        guest.setBackgrounded(true)
        try await until { !host.canStart }

        let same = NearbySession(loopback: true, seatFile: file)
        same.resumeLastRoom()
        same.discoveredRoomsChanged([room.id: try XCTUnwrap(host.loopbackRoom)])
        try await until { same.connected && host.canStart }
        same.setBackgrounded(true)
        try await until { !host.canStart }
        let returning = NearbySession(loopback: true, seatFile: file)
        returning.resumeLastRoom()
        XCTAssertTrue(host.propose(TableRules(.oldThree, reveal: true), roomID: room.id,
                                   revision: try XCTUnwrap(host.update?.revision)))
        try await until { host.loopbackRoom != nil }
        let changed = try XCTUnwrap(host.loopbackRoom)
        returning.discoveredRoomsChanged([room.id: changed])
        try await until { returning.connected || returning.inviteSearch == .confirmJoin }
        XCTAssertFalse(host.canStart)
        XCTAssertFalse(returning.connected)
        let id = try XCTUnwrap(returning.latestInvitationID)
        returning.confirmInvite(id, previewedRoom: changed)
        try await until { returning.needsHandReviewConfirmation || returning.connected }
        XCTAssertFalse(host.canStart)
        returning.confirmHandReview()
        try await until { returning.connected && host.canStart }
        XCTAssertEqual(returning.update?.ruleset, .oldThree)
    }
}
