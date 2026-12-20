import Foundation
import PlayTogetherKit
import XCTest

final class InvitationLookupTests: XCTestCase {
    private struct Room: Identifiable, Equatable { let id = UUID() }

    @MainActor
    func testTimeoutRequiresRetryAndReplacementCancelsPreviousDeadline() async throws {
        let lookup = InvitationLookup<Room>(timeout: .zero)
        let first = Room(), second = Room()
        lookup.begin(roomID: first.id)
        XCTAssertNil(lookup.resolve(in: []))
        let deadline = ContinuousClock.now + .seconds(2)
        while lookup.state == .searching && ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertEqual(lookup.state, .unavailable)
        XCTAssertNil(lookup.resolve(in: [first]))
        lookup.retry()
        XCTAssertEqual(lookup.resolve(in: [first]), first)
        XCTAssertNil(lookup.resolve(in: [], timedOut: { XCTFail("Replaced invitation expired") }))
        lookup.begin(roomID: second.id)
        XCTAssertEqual(lookup.resolve(in: [first, second]), second)
        XCTAssertNil(lookup.resolve(in: [], timedOut: { XCTFail("Canceled invitation expired") }))
        lookup.cancel()
        await Task.yield()
        XCTAssertNil(lookup.state)
        XCTAssertNil(lookup.destination(in: [first, second]))
    }

    @MainActor
    func testDiscoveryRequiresApprovalAndCannotAutoSwitch() async throws {
        let lookup = InvitationLookup<Room>()
        let room = Room()
        lookup.begin(roomID: room.id)
        XCTAssertNil(lookup.resolve(in: [room], needsPreview: true, deferred: true))
        XCTAssertEqual(lookup.state, .searching)
        XCTAssertNil(lookup.resolve(in: [room], needsPreview: true))
        XCTAssertEqual(lookup.state, .confirmJoin)
        XCTAssertNil(lookup.resolve(in: [], needsPreview: true))
        XCTAssertEqual(lookup.state, .searching)
        XCTAssertEqual(lookup.resolve(in: [room], needsPreview: true, isApproved: { $0 == room }), room)
        lookup.begin(roomID: room.id, switching: true)
        XCTAssertNil(lookup.resolve(in: [room], needsPreview: true, isApproved: { _ in true }))
        XCTAssertEqual(lookup.state, .confirmSwitch)
    }
}
