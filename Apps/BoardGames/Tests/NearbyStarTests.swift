import BoardKit
import GomokuCore
@testable import PlayTogetherKit
import StarCore
import XCTest
@testable import BoardGames

final class NearbyStarTests: XCTestCase {
    func testEndpointsUseLegalCompleteRoutesForEveryOrientation() throws {
        var game = try XCTUnwrap(StarGame(seatCount: 4))
        let opener = try [XCTUnwrap(StarPoint(q: -4, r: 6)), XCTUnwrap(StarPoint(q: -4, r: 4))]
        for seat in 0..<4 {
            let route = opener.map { $0.rotated(by: game.homeCamp(for: seat)) }
            let endpoints = StarRoutes(from: route[0], in: game)
            let move = try XCTUnwrap(endpoints.moves[route[1]])
            XCTAssertEqual(move.path, route)
            XCTAssertTrue(game.play(move, by: seat))
        }

        let from = try XCTUnwrap(StarPoint(q: -4, r: 8))
        let end = try XCTUnwrap(StarPoint(q: -2, r: 4))
        let routes = StarRoutes(from: from, in: game)
        XCTAssertNil(routes.moves[from])
        XCTAssertNil(routes.moves[opener[1]]) // Occupied by the opening move.
        XCTAssertTrue(routes.moves.values.allSatisfy(game.isLegal))
        XCTAssertTrue(StarRoutes(from: end, in: game).moves.isEmpty)
        for rotation in 0..<6 {
            let grid = StarBoard(size: CGSize(width: 340, height: 398), clockwiseSteps: rotation)
            let target = try XCTUnwrap(grid.hitTest(grid.center(end)))
            XCTAssertEqual(routes.moves[target]?.path, [from, opener[0], end])
        }
        let move = try XCTUnwrap(routes.moves[end])
        XCTAssertTrue(game.play(move, by: 0))
        XCTAssertEqual(game.moves.count, 5)
        XCTAssertEqual(game.piece(at: end), 0)
        XCTAssertTrue(StarRoutes(from: end, in: game).moves.isEmpty)
    }

    @MainActor
    func testOptionalSeatsDoNotExposeAReservedPlayersPlace() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups(), candidate = GroupSession.forGroups()
        defer { candidate.leave(); guest.leave(); host.leave() }
        let table = try GroupSetup(.gomoku, group: true).room(host: "A", computerName: "CPU")
        try await start(table, host: host, guests: [guest])
        let invitation = try XCTUnwrap(host.localAdvertisement)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        try candidate.join(invitation, name: "C", token: UUID())
        try await until { candidate.error == .joinRejected }
        XCTAssertTrue(host.replacementRequests.isEmpty)
        try host.openSeat(at: 1)
        try candidate.join(invitation, name: "C", token: UUID())
        try await until { candidate.status == .awaitingApproval }
        let request = try XCTUnwrap(host.replacementRequests.first)
        XCTAssertThrowsError(try host.admitReplacement(request.id, at: 2))
        try host.admitReplacement(request.id, at: 1)
        try await until { candidate.snapshot?.phase == .playing }
        XCTAssertEqual(candidate.snapshot?.viewer, 1)
    }

    @MainActor
    func testWaitingPlayersJoinStarThenReconnectDuringAChainedJump() async throws {
        let host = GroupSession.forGroups()
        let guests = (1...3).map { _ in GroupSession.forGroups() }
        let members = [host] + guests
        defer { guests.forEach { $0.leave() }; host.leave() }
        let duel = try BoardGroup.party(round: BoardTitle.gomoku.newRound(), membersBySeat: [0, 1])
        let room = try GameRoom(game: duel, hostName: "Host")
        XCTAssertEqual(room.seats.count, 6)
        try await start(room, host: host, guests: guests)
        let channels = try guests.map { try XCTUnwrap($0.guest?.id) }
        for waiting in guests.dropFirst() {
            let view = try XCTUnwrap(waiting.snapshot?.game)
            XCTAssertNil(view.position)
            XCTAssertEqual(waiting.snapshot?.canAct, false)
            XCTAssertThrowsError(try waiting.submitBoardMove(.gomoku(.resign)))
        }
        try host.submitBoardMove(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { guests[0].snapshot?.canAct == true }
        try guests[0].submitBoardMove(.gomoku(.resign))
        try await until { members.allSatisfy { $0.snapshot?.phase == .finished && !$0.pendingAction } }

        // The first waiting guest now moves first. Member IDs and transport channels stay put.
        let order = [2, 0, 3, 1]
        let next = try duel.switching(to: BoardTitle.star.newRound(players: 4), membersBySeat: order)
        try host.rematch(game: next)
        var expected = try XCTUnwrap(StarGame(seatCount: 4))
        try await agree(members, on: expected)
        XCTAssertEqual(host.localAdvertisement?.record["game"], "party.star.4.0")
        XCTAssertEqual(guests.compactMap { $0.guest?.id }, channels)
        for (seat, member) in order.enumerated() {
            let snapshot = try XCTUnwrap(members[member].snapshot)
            XCTAssertEqual(snapshot.roomID, room.id)
            XCTAssertEqual(snapshot.viewer, member)
            XCTAssertEqual(snapshot.game?.playerSeat(for: member), seat)
        }

        // Each arm opens the same way, expressed in canonical board coordinates.
        let opening = try [XCTUnwrap(StarPoint(q: -4, r: 6)), XCTUnwrap(StarPoint(q: -4, r: 4))]
        for (seat, member) in order.enumerated() {
            let route = StarMove(path: opening.map { $0.rotated(by: expected.homeCamp(for: seat)) })
            XCTAssertTrue(expected.play(route, by: seat))
            XCTAssertEqual(members[member].snapshot?.canAct, true)
            try members[member].submitBoardMove(.star(.play(route)))
            try await agree(members, on: expected)
        }

        let player = members[order[0]]
        var preview = StarSelection()
        let origin = try XCTUnwrap(StarPoint(q: -4, r: 8))
        let middle = opening[0]
        let end = try XCTUnwrap(StarPoint(q: -2, r: 4))
        preview.tap(origin, in: expected)
        XCTAssertEqual(StarRoutes(from: preview.path.first, in: expected).moves[end]?.path, [origin, middle, end])
        player.background()
        try await until { host.snapshot?.phase == .paused }
        preview.cancel()
        player.foreground()
        try await until { player.status == .joined && player.snapshot?.canAct == true }
        try await agree(members, on: expected)
        XCTAssertEqual(player.snapshot?.viewer, order[0])
        XCTAssertEqual(player.snapshot?.roomID, room.id)
        XCTAssertNil(preview.move)

        // No move was sent for a selection. Choosing the endpoint plays two jumps in one turn.
        let revision = try XCTUnwrap(host.snapshot?.revision)
        let path = [origin, middle, end]
        preview.tap(origin, in: expected)
        let route = try XCTUnwrap(StarRoutes(from: preview.path.first, in: expected).moves[end])
        XCTAssertEqual(route.path, path)
        XCTAssertTrue(expected.play(route, by: 0))
        try player.submitBoardMove(.star(.play(route)))
        try await agree(members, on: expected)
        XCTAssertEqual(host.snapshot?.revision, revision + 1)
        XCTAssertEqual(expected.moves.count, 5)
        XCTAssertEqual(expected.turn, 1)

        let stale = try XCTUnwrap(host.snapshot?.game).move(.star(.agreement(.resign)))
        try host.submit(stale)
        try await until { members.allSatisfy { $0.snapshot?.phase == .finished } }
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).rematchRound())
        try await until { members.allSatisfy { $0.snapshot?.game?.position?.activeSeat == 1 } }
        XCTAssertEqual(host.snapshot?.canAct, true)
        XCTAssertThrowsError(try host.submit(stale)) { error in
            XCTAssertEqual(error as? PartyGameError, .staleRound)
        }
        XCTAssertEqual(host.snapshot?.phase, .playing)
        XCTAssertEqual(host.snapshot?.game?.position?.moveCount, 0)
    }

    @MainActor
    func testTwoHumansAndTwoComputersRejectAStaleDecisionAfterReconnection() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let game = BoardTitle.star.newRound(players: 4, computers: 2)
        let group = try BoardGroup.party(round: game, membersBySeat: [0, 1, 5, 4])
        var room = try GameRoom(game: group, hostName: "Host", allowsComputers: true)
        try room.addComputer(at: 5, name: "A")
        try room.addComputer(at: 4, name: "B")
        try await start(room, host: host, guests: [guest])
        XCTAssertEqual(host.localAdvertisement?.record["game"], "party.star.4.2")
        var expected = try XCTUnwrap(StarGame(seatCount: 4))
        for (seat, player) in [host, guest].enumerated() {
            let move = try XCTUnwrap(expected.computerMove())
            XCTAssertTrue(expected.play(move, by: seat))
            try player.submitBoardMove(.star(.play(move)))
            try await agree([host, guest], on: expected)
        }
        let oldRevision = try XCTUnwrap(host.snapshot?.revision)
        let decision = try XCTUnwrap(host.hostRoom?.game.round.computerMove())
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        guest.foreground()
        try await until { guest.status == .joined && host.snapshot?.phase == .playing }
        XCTAssertThrowsError(try host.submitBoardComputer(decision, at: 2, revision: oldRevision)) { error in
            XCTAssertEqual(error as? RoomError, .staleRevision)
        }
        try await agree([host, guest], on: expected)
        for seat in 2...3 {
            let move = try XCTUnwrap(expected.computerMove())
            XCTAssertTrue(expected.play(move, by: seat))
            let revision = try XCTUnwrap(host.snapshot?.revision)
            try host.submitBoardComputer(.star(.play(move)), at: seat, revision: revision)
            try await agree([host, guest], on: expected)
        }
        XCTAssertEqual(host.snapshot?.canAct, true)
        XCTAssertEqual(expected.moves.count, 4)
    }

    @MainActor
    func testDirectRoomStillPlaysWithADuelOnlyGuest() async throws {
        let host = GroupSession.forGroups(), guest = BoardSession.forBoards()
        defer { guest.leave(); host.leave() }
        let room = try GameRoom(game: BoardGroup.direct(BoardTitle.gomoku.newRound()), hostName: "Host")
        try await start(room, host: host, guests: [guest])
        XCTAssertFalse(host.canSwitchGame(to: "party.star.4.0"))
        try host.submitBoardMove(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { guest.snapshot?.canAct == true }
        try guest.submit(.gomoku(.resign))
        try await until { guest.snapshot?.phase == .finished && !guest.pendingAction }
        XCTAssertEqual(host.snapshot?.game?.position, guest.snapshot?.game)
        XCTAssertEqual(host.snapshot?.phase, .finished)
    }

    @MainActor
    private func start<G: RoomGame>(_ room: GameRoom<BoardGroup>, host: GroupSession,
                                     guests: [NearbyRoomSession<G>]) async throws {
        try host.host(room, name: "Host", advertise: false)
        try await until { host.localAdvertisement != nil }
        let invitation = try XCTUnwrap(host.localAdvertisement)
        for (index, guest) in guests.enumerated() {
            try guest.join(invitation, name: "Guest \(index + 1)", token: UUID())
            try await until { guest.status == .joined }
        }
        try host.start()
        try await until { guests.allSatisfy { $0.snapshot?.phase == .playing } }
    }

    @MainActor
    private func agree(_ sessions: [GroupSession], on board: StarGame,
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        try await until(file: file, line: line) {
            sessions.allSatisfy { session in
                guard !session.pendingAction, session.snapshot?.phase == .playing,
                      case .star(let match) = session.snapshot?.game?.position else { return false }
                return match.board == board
            }
        }
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line,
                       _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the group to agree", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
