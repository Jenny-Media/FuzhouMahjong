import CryptoKit
import Foundation
import FuzhouCore
@testable import FuzhouNearby
import Network
import Observation
import XCTest

final class LegacyNearbyTests: XCTestCase {
    /// Speak v1 directly, without using the new channel or the current guest's Codable messages.
    @MainActor
    private final class LegacyGuest {
        enum Reply: Decodable { case update(RoomUpdate), rejected, closed }
        let wire: NearbyWire
        private(set) var update: RoomUpdate?
        private(set) var rejected = false

        init(room: DiscoveredRoom, seatKey: UUID) throws {
            let key = Curve25519.KeyAgreement.PrivateKey()
            var cipher = try NearbyCipher(own: key, peer: room.publicKey, room: room.id, host: false)
            let join = Data(#"{"join":{"_0":"\#(seatKey.uuidString)","_1":"Legacy"}}"#.utf8)
            let message = try cipher.seal(join)
            wire = NearbyWire(NWConnection(to: room.endpoint, using: .tcp))
            wire.opened = { socket in
                XCTAssertTrue(socket.send(key.publicKey.rawRepresentation))
                XCTAssertTrue(socket.send(message))
            }
            wire.received = { [weak self] socket, data in
                do {
                    let response = try JSONDecoder().decode(Reply.self, from: cipher.open(data))
                    socket.accepted()
                    switch response {
                    case .update(let update): self?.update = update
                    case .rejected: self?.rejected = true
                    case .closed: socket.close()
                    }
                } catch {
                    XCTFail("Unexpected v1 reply \(error)")
                    socket.close()
                }
            }
            wire.start()
        }
    }

    @MainActor
    private func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor
    func testObservingSessionInviteSearchReportsTheLookupTimeout() async throws {
        let session = NearbySession(loopback: true, inviteTimeout: .zero)
        defer { session.stopBrowsing() }
        session.joinInvite(UUID(), name: "Guest")
        let changed = XCTestExpectation(description: "Session invite search invalidated")
        let initial = withObservationTracking {
            session.inviteSearch
        } onChange: {
            changed.fulfill()
        }
        XCTAssertEqual(initial, .searching)
        let result = await XCTWaiter.fulfillment(of: [changed], timeout: 2)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(session.inviteSearch, .unavailable)
        XCTAssertEqual(session.notice, .invitedRoomUnavailable)
    }

    @MainActor
    func testV1GuestCanJoinAndResumeTheSameHand() async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Host", ruleset: .pureSuit)
        try await until { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let seatKey = UUID()
        let guest = try LegacyGuest(room: room, seatKey: seatKey)
        defer { guest.wire.close() }
        try await until { guest.update?.viewer == .south }
        XCTAssertEqual(host.changeRestriction(for: TableRules(.oldThree)), .incompatiblePlayer)
        XCTAssertFalse(host.propose(TableRules(.pureSuit, reveal: true), roomID: room.id,
                                    revision: try XCTUnwrap(host.update?.revision)))
        XCTAssertNil(host.proposal)
        XCTAssertTrue(host.canStart)
        host.startMatch()
        try await until { guest.update?.table != nil }
        let initial = try XCTUnwrap(guest.update?.table)
        guest.wire.close()
        try await until { host.paused }

        let returning = try LegacyGuest(room: room, seatKey: seatKey)
        defer { returning.wire.close() }
        try await until { !host.paused && returning.update?.table != nil }
        XCTAssertEqual(returning.update?.viewer, .south)
        XCTAssertEqual(returning.update?.table, initial)
        XCTAssertEqual(host.players.map(\.name), ["Host", "Legacy"])
    }

    @MainActor
    func testV1GuestGetsLegacyRejectionAtRegionalTable() async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Host", ruleset: .taiwanese16)
        try await until { host.loopbackRoom != nil }
        let guest = try LegacyGuest(room: XCTUnwrap(host.loopbackRoom), seatKey: UUID())
        defer { guest.wire.close() }
        try await until { guest.rejected }
        XCTAssertEqual(host.players.count, 1)
    }
}
