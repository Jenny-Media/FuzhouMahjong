import Foundation
import GoCore
import PlayTogetherAccess
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyGoTests: XCTestCase {
    func testDirectAndPartyAdvertisementsMatchRoomAndRematch() throws {
        for size in GoSize.allCases {
            for party in [false, true] {
                let setup = GroupSetup(.go, group: party, goSize: size)
                let room = try setup.room(host: "Host", computerName: "CPU")
                let advertised = (party ? "party.go." : "go.") + String(size.rawValue)
                XCTAssertEqual(room.game.advertisedTitle, advertised)
                let received = try XCTUnwrap(GroupSetup(advertisement: advertised))
                XCTAssertEqual(received.goSize, size)
                XCTAssertEqual(received.group, party)
                XCTAssertEqual(received.players, 2)
                let saved = try JSONEncoder().encode(room)
                let restored = try JSONDecoder().decode(GameRoom<BoardGroup>.self, from: saved)
                XCTAssertEqual(restored.game.advertisedTitle, advertised)
            }
        }
        for invalid in ["go", "go.09", "go.11", "party.go.-1", "party.go.9.0", "go..19"] {
            XCTAssertNil(GroupSetup(advertisement: invalid))
        }
    }

    func testReplacementMustReviewGoScoreEvenAfterHostRecovery() throws {
        for size in GoSize.allCases {
            for party in [false, true] {
                let setup = GroupSetup(.go, group: party, goSize: size)
                var room = try setup.room(host: "Black", computerName: "CPU")
                let token = UUID(), first = UUID()
                try room.join(name: "White", token: token, connection: first)
                try room.start()
                func action(_ move: GoMove) throws -> RoomAction<GroupMove> {
                    let view = try XCTUnwrap(room.hostSnapshot.game)
                    return RoomAction(revision: room.revision, move: view.move(.go(.play(move))))
                }
                try room.submitHost(action(.place(0)))
                try room.submit(action(.pass), from: first)
                try room.submitHost(action(.pass))
                try room.submit(action(.accept), from: first)
                room.disconnect(first)
                let returning = UUID()
                try room.join(name: "White", token: token, connection: returning)
                XCTAssertTrue(room.hostSnapshot.canAct)
                room.disconnect(returning)

                // Exercise both direct takeover and explicit release first.
                if party { try room.openSeat(at: 1) }
                let replacement = UUID()
                try room.replace(at: 1, name: "New", token: replacement, connection: UUID())
                let data = try JSONEncoder().encode(room)
                room = try JSONDecoder().decode(GameRoom<BoardGroup>.self, from: data)
                let joined = UUID()
                try room.join(name: "New", token: replacement, connection: joined)
                XCTAssertTrue(try room.snapshot(for: joined).canAct)
                XCTAssertThrowsError(try room.submitHost(action(.accept)))
                try room.submit(action(.accept), from: joined)
                XCTAssertEqual(room.phase, .playing)
                try room.submitHost(action(.accept))
                XCTAssertEqual(room.phase, .finished)
                XCTAssertEqual(room.hostSnapshot.resultSeats?[1].name, "New")
            }
        }
    }

    @MainActor
    func testPerSizePracticeResumeDoesNotChargeOrOverwrite() throws {
        let suite = "PracticeGo." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = BoardAccess(defaults: defaults, keychainService: nil)
        var game = BoardTitle.go.newRound(goSize: .nineteen)
        XCTAssertTrue(access.beginRound(game))
        try game.apply(.go(.play(.place(360))), by: 0)
        try game.apply(.go(.play(.place(100))), by: 1)
        access.recordRound(game)
        XCTAssertNil(access.practice(.go))
        for title in [BoardTitle.gomoku, .chess, .star, .go] {
            XCTAssertTrue(access.beginRound(title.newRound()))
        }
        let reopened = BoardAccess(defaults: defaults, keychainService: nil)
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertEqual(reopened.practice(.go, goSize: .nineteen)?.view(for: 0), game.view(for: 0))
        XCTAssertNotNil(reopened.practice(.go))
        XCTAssertNil(reopened.practice(.go, goSize: .thirteen))
        XCTAssertFalse(reopened.beginRound(BoardTitle.go.newRound(goSize: .thirteen)))
        try game.undoPracticeTurn()
        XCTAssertEqual(game.view(for: 0).moveCount, 0)
    }

    @MainActor
    func testEarlierGuestCanRematchButCannotSwitchToGo() async throws {
        let host = GroupSession.forGroups()
        let guest = GroupSession(service: BoardInvite.service, gameID: "gomoku",
                                 additionalGameIDs: ["chess", "xiangqi"], advertisedGame: { $0.advertisedTitle })
        defer { guest.leave(); host.leave() }
        let room = try GroupSetup(.gomoku).room(host: "Host", computerName: "CPU")
        try host.host(room, name: "Host", advertise: false)
        try await until { host.localAdvertisement != nil }
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "Guest", token: UUID())
        try await until { guest.status == .joined }
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        try host.submitBoardMove(.gomoku(.resign))
        try await until { guest.snapshot?.phase == .finished }
        XCTAssertTrue(host.canSwitchGame(to: "chess"))
        for size in GoSize.allCases {
            let next = BoardGroup.direct(BoardTitle.go.newRound(goSize: size))
            XCTAssertFalse(host.canSwitchGame(to: next.advertisedTitle))
            XCTAssertThrowsError(try host.rematch(game: next))
        }
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).rematchRound())
        try await until { guest.snapshot?.phase == .playing }
        XCTAssertEqual(guest.snapshot?.game?.position?.title, .gomoku)
    }

    @MainActor
    func testScoringReconnectAgreementAndRematch() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let room = try GroupSetup(.go, goSize: .thirteen).room(host: "Host", computerName: "CPU")
        try host.host(room, name: "Host", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(ad.record["game"], "go.13")
        try guest.join(ad, name: "Guest", token: UUID())
        try await until { guest.status == .joined }
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        var expected = GoGame(size: .thirteen)
        func submit(_ move: GoMove) async throws {
            let side = try XCTUnwrap(expected.turn)
            XCTAssertTrue(expected.play(move, by: side))
            let client = side == .black ? host : guest
            try client.submitBoardMove(.go(.play(move)))
            try await until {
                guard case .go(let match) = host.snapshot?.game?.position else { return false }
                return !guest.pendingAction && match.board == expected &&
                    host.snapshot?.game?.position == guest.snapshot?.game?.position
            }
        }

        let preview = host.snapshot?.game?.position?.preview(.go(.play(.place(13))))
        XCTAssertEqual(preview?.moveCount, 1)
        XCTAssertEqual(guest.snapshot?.game?.position?.moveCount, 0)
        try await submit(.place(13))
        try await submit(.place(0))
        try await submit(.place(1))
        try await submit(.pass)
        try await submit(.pass)
        XCTAssertThrowsError(try host.submitBoardMove(.go(.agreement(.request(.undo)))))
        try await submit(.mark(1))
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        guest.foreground()
        try await until { guest.status == .joined && guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.position, host.snapshot?.game?.position)
        try await submit(.accept)
        try await submit(.mark(1))
        try await submit(.accept)
        XCTAssertEqual(host.snapshot?.phase, .playing)
        try await submit(.accept)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).rematchRound())
        try await until { guest.snapshot?.canAct == true }
        guard case .go(let next) = guest.snapshot?.game?.position else { return XCTFail("Missing rematch") }
        XCTAssertEqual(next.board.size, .thirteen)
        XCTAssertEqual(next.board.blackSeat, 1)
        XCTAssertTrue(next.board.moves.isEmpty)
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for both Go clients", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
