import GomokuCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyGomokuTests: XCTestCase {
    @MainActor
    func testShortCodeJoinInterruptedHandAndAlternatingRematch() async throws {
        let host = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
        let guest = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku",
                                                    features: [GomokuMatch.undoFeature])
        defer { guest.leave(); host.leave() }
        let room = try GameRoom(game: GomokuMatch(), hostName: "A")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let endpoint = try XCTUnwrap(host.localAdvertisement)
        let address = try XCTUnwrap(URL(string: BoardInvite.url(for: room.id)))
        let invited = try XCTUnwrap(BoardInvite.id(from: address))
        let code = NearbyService.shortCode(for: invited)
        let selected = try XCTUnwrap(NearbyService.room(for: code, in: [endpoint]))
        XCTAssertEqual(selected.id, room.id)
        try guest.join(selected, name: "B", token: UUID())
        try await until { host.snapshot?.seats.last?.status == .connected && guest.status == .joined }
        XCTAssertTrue(host.allGuestsSupport(GomokuMatch.undoFeature))
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        for i in 0..<9 {
            let acting = i.isMultiple(of: 2) ? host : guest
            XCTAssertEqual(acting.snapshot?.canAct, true)
            try acting.submit(.place(.init(row: 7 + i % 2, column: i / 2)))
            try await until {
                !guest.pendingAction && host.snapshot?.game?.board.moves.count == i + 1 &&
                    guest.snapshot?.game == host.snapshot?.game
            }
            if i == 4 {
                let before = try XCTUnwrap(guest.snapshot?.game)
                XCTAssertEqual(before.board.turn, .white)
                guest.background()
                try await until { host.snapshot?.phase == .paused }
                guest.foreground()
                try await until { guest.status == .joined && guest.snapshot?.canAct == true }
                XCTAssertTrue(host.allGuestsSupport(GomokuMatch.undoFeature))
                XCTAssertEqual(guest.snapshot?.game, before)
                XCTAssertEqual(host.snapshot?.game, before)
            }
        }
        XCTAssertEqual(host.snapshot?.game?.board.winner, .black)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        let next = try XCTUnwrap(host.hostRoom?.game.nextRound())
        try host.rematch(game: next)
        try await until { guest.snapshot?.phase == .playing && guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.board.blackSeat, 1)
        try guest.submit(.resign)
        try await until { !guest.pendingAction && host.snapshot?.phase == .finished }
        XCTAssertEqual(guest.snapshot?.game, host.snapshot?.game)
        XCTAssertEqual(host.snapshot?.game?.board.winner, .white)
    }

    @MainActor
    func testKeychainRestoresOriginalHostAndGuestThenForgetsClosedRoom() async throws {
        typealias Session = NearbyRoomSession<GomokuMatch>
        let service = "BoardGames.host.tests." + UUID().uuidString
        let recovery = NearbyHostRecovery.keychain(service: service, rulesVersion: "1")
        func hostSession() -> Session {
            Session(service: BoardInvite.service, gameID: "gomoku", hostRecovery: recovery)
        }
        var original: Session? = hostSession()
        let restored = hostSession()
        let guest = Session(service: BoardInvite.service, gameID: "gomoku")
        defer {
            guest.leave()
            original?.leave()
            restored.leave()
            try? restored.discardSavedHost()
        }
        let room = try GameRoom(game: GomokuMatch(), hostName: "A")
        let token = UUID()
        try original?.host(room, name: "A", advertise: false)
        try await until { original?.localAdvertisement != nil }
        let endpoint = try XCTUnwrap(original?.localAdvertisement)
        try guest.join(endpoint, name: "B", token: token)
        try await until { guest.status == .joined }
        try original?.start()
        try original?.submit(.place(.init(row: 7, column: 7)))
        try await until { guest.snapshot?.game?.board.moves.count == 1 }
        let before = try XCTUnwrap(guest.snapshot)
        guest.background()
        original?.background()
        let isReleased = { [weak previous = original] in previous == nil }
        original = nil
        try await until { isReleased() }
        let preview = try XCTUnwrap(restored.savedHost())
        XCTAssertEqual(preview.id, room.id)
        XCTAssertEqual(preview.phase, .paused)
        try restored.restoreHost(advertise: false)
        try await until { restored.localAdvertisement != nil }
        let reopened = try XCTUnwrap(restored.localAdvertisement)
        XCTAssertEqual(reopened.publicKey, endpoint.publicKey)
        let returning = Session(service: BoardInvite.service, gameID: "gomoku")
        defer { returning.leave() }
        try returning.join(reopened, name: "B", token: token)
        try await until { returning.snapshot?.canAct == true }
        XCTAssertFalse(restored.allGuestsSupport(GomokuMatch.undoFeature))
        XCTAssertEqual(returning.snapshot?.viewer, before.viewer)
        XCTAssertEqual(returning.snapshot?.game, before.game)
        try returning.submit(.place(.init(row: 7, column: 8)))
        try await until { restored.snapshot?.game?.board.moves.count == 2 && !returning.pendingAction }
        XCTAssertTrue(restored.leave())
        XCTAssertNil(try hostSession().savedHost())
    }

    private enum Failure: Error { case timedOut }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line,
                       _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Nearby Gomoku did not reach the expected state", file: file, line: line)
                throw Failure.timedOut
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
