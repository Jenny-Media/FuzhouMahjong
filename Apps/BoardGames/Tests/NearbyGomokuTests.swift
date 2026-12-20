import GomokuCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyGomokuTests: XCTestCase {
    @MainActor
    func testShortCodeJoinInterruptedHandAndAlternatingRematch() async throws {
        let host = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
        let guest = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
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
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        for i in 0..<9 {
            let acting = i.isMultiple(of: 2) ? host : guest
            XCTAssertEqual(acting.snapshot?.canAct, true)
            try acting.submit(.place(.init(row: 7 + i % 2, column: i / 2)))
            try await until {
                !guest.pendingAction && host.snapshot?.game?.moves.count == i + 1 &&
                    guest.snapshot?.game == host.snapshot?.game
            }
            if i == 4 {
                let before = try XCTUnwrap(guest.snapshot?.game)
                XCTAssertEqual(before.turn, .white)
                guest.background()
                try await until { host.snapshot?.phase == .paused }
                guest.foreground()
                try await until { guest.status == .joined && guest.snapshot?.canAct == true }
                XCTAssertEqual(guest.snapshot?.game, before)
                XCTAssertEqual(host.snapshot?.game, before)
            }
        }
        XCTAssertEqual(host.snapshot?.game?.winner, .black)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        let next = try XCTUnwrap(host.hostRoom?.game.nextRound())
        try host.rematch(game: next)
        try await until { guest.snapshot?.phase == .playing && guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.blackSeat, 1)
        try guest.submit(.resign)
        try await until { !guest.pendingAction && host.snapshot?.phase == .finished }
        XCTAssertEqual(guest.snapshot?.game, host.snapshot?.game)
        XCTAssertEqual(host.snapshot?.game?.winner, .white)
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
