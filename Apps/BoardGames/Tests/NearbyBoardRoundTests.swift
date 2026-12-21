import BoardKit
import GomokuCore
import PlayTogetherUI
@testable import PlayTogetherKit
import XCTest
import XiangqiCore
@testable import BoardGames

final class NearbyBoardRoundTests: XCTestCase {
    @MainActor
    func testQuickUndoIsPrivateAndReconnectInvalidatesAnUnsentMove() async throws {
        let host = BoardSession.forBoards(), guest = BoardSession.forBoards()
        defer { guest.leave(); host.leave() }
        try await start(BoardTitle.gomoku.newRound(), host: host, guest: guest)
        let move = BoardMove.gomoku(.place(.init(row: 7, column: 7)))
        let initial = try XCTUnwrap(host.snapshot?.revision)
        let cancelled = MoveWindow(move, context: initial)
        let replaced = MoveWindow(move, context: initial)
        var slot = Optional(replaced)
        XCTAssertNil(MoveWindow.takeDue(&slot, id: cancelled.id, context: initial, now: cancelled.deadline))
        XCTAssertEqual(host.snapshot?.game?.preview(move)?.moveCount, 1)
        XCTAssertEqual(guest.snapshot?.game?.moveCount, 0)
        XCTAssertEqual(guest.snapshot?.canAct, false)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        guest.foreground()
        try await until { guest.status == .joined && host.snapshot?.phase == .playing }
        let resumed = try XCTUnwrap(host.snapshot?.revision)
        XCTAssertNotEqual(initial, resumed)
        XCTAssertNil(MoveWindow.takeDue(&slot, id: replaced.id, context: resumed, now: replaced.deadline))
        XCTAssertEqual(host.snapshot?.game?.moveCount, 0)
        let fresh = MoveWindow(move, context: resumed)
        slot = fresh
        try host.submit(XCTUnwrap(MoveWindow.takeDue(&slot, id: fresh.id, context: resumed, now: fresh.deadline)))
        try await until { guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.moveCount, 1)
        XCTAssertEqual(guest.snapshot?.game, host.snapshot?.game)
    }

    func testXiangqiTapAndDragValidateTheCurrentTurnBeforeSubmission() throws {
        var game = XiangqiGame()
        var input = XiangqiSelection()
        let from = XiangqiPoint(row: 6, column: 4)
        let to = XiangqiPoint(row: 5, column: 4)
        XCTAssertNil(input.tap(from, in: game))
        let move = try XCTUnwrap(input.tap(to, in: game))
        XCTAssertEqual(move, XiangqiMove(from: from, to: to))
        XCTAssertNil(input.tap(to, in: game))
        XCTAssertNil(input.drop(from: from, to: .init(row: 6, column: 3), in: game))
        XCTAssertNil(input.drop(from: from, to: from, in: game))
        XCTAssertEqual(input.drop(from: from, to: to, in: game), move)
        XCTAssertTrue(game.play(move, by: .red))
        XCTAssertNil(input.drop(from: from, to: to, in: game))
        XCTAssertEqual(game.moves, [move])
    }

    @MainActor
    func testOneInvitationAcrossGomokuXiangqiTakebackReconnectAndRematch() async throws {
        let host = BoardSession.forBoards(), guest = BoardSession.forBoards()
        defer { guest.leave(); host.leave() }
        try await start(BoardTitle.gomoku.newRound(), host: host, guest: guest)
        let roomID = try XCTUnwrap(guest.snapshot?.roomID)
        let originalChannel = try XCTUnwrap(guest.guest?.id)
        try host.submit(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { guest.snapshot?.canAct == true }
        try guest.submit(.gomoku(.resign))
        try await until { guest.snapshot?.phase == .finished && !guest.pendingAction }

        XCTAssertTrue(host.canSwitchGame(to: "xiangqi"))
        try host.rematch(game: BoardTitle.xiangqi.newRound())
        try await until { guest.snapshot?.game?.title == .xiangqi }
        XCTAssertEqual(guest.guest?.id, originalChannel)
        XCTAssertEqual(host.localAdvertisement?.record["game"], "xiangqi")
        XCTAssertThrowsError(try host.submit(.gomoku(.place(.init(row: 0, column: 0)))))
        XCTAssertEqual(host.snapshot?.game?.moveCount, 0)

        // Both horses advance and return. Two cycles reach the opening for a third time.
        let red = XiangqiMove(from: .init(row: 9, column: 1), to: .init(row: 7, column: 2))
        let black = XiangqiMove(from: .init(row: 0, column: 1), to: .init(row: 2, column: 2))
        let cycle = [red, black, XiangqiMove(from: red.to, to: red.from), XiangqiMove(from: black.to, to: black.from)]
        try host.submit(.xiangqi(.play(red)))
        try host.submit(.xiangqi(.agreement(.request(.undo))))
        try await until { guest.snapshot?.game?.proposal != nil }
        let pending = try XCTUnwrap(guest.snapshot?.game)
        let proposal = try XCTUnwrap(pending.proposal)
        XCTAssertEqual(proposal.kind, .undo)
        XCTAssertEqual(proposal.requester, 0)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        guest.foreground()
        try await until { guest.status == .joined && guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.viewer, 1)
        XCTAssertEqual(guest.snapshot?.game, pending)
        XCTAssertEqual(host.snapshot?.game, pending)
        try guest.submit(.xiangqi(.agreement(.accept(proposal.id))))
        try await until { !guest.pendingAction && guest.snapshot?.game?.moveCount == 0 }
        XCTAssertNil(host.snapshot?.game?.proposal)
        XCTAssertEqual(host.snapshot?.game, guest.snapshot?.game)
        let restoredChannel = try XCTUnwrap(guest.guest?.id)

        let moves = cycle + cycle
        for (index, move) in moves.enumerated() {
            let player = index.isMultiple(of: 2) ? host : guest
            XCTAssertEqual(player.snapshot?.canAct, true)
            try player.submit(.xiangqi(.play(move)))
            try await until {
                !guest.pendingAction && guest.snapshot?.game?.moveCount == index + 1 &&
                    guest.snapshot?.game == host.snapshot?.game
            }
        }
        guard case .xiangqi(let result) = try XCTUnwrap(guest.snapshot?.game) else {
            return XCTFail("The guest lost the Xiangqi result")
        }
        XCTAssertEqual(host.snapshot?.phase, .finished)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        XCTAssertEqual(result.board.moves, moves)
        XCTAssertEqual(result.board.finish, .repetition)
        XCTAssertEqual(result.board.outcome, .draw)
        XCTAssertEqual(result.board.replay(through: moves.count), result.board)

        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).nextRound())
        try await until { guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.firstSeat, 1)
        XCTAssertEqual(guest.snapshot?.game?.moveCount, 0)
        try guest.submit(.xiangqi(.play(red)))
        try await until { host.snapshot?.canAct == true && !guest.pendingAction }
        try host.submit(.xiangqi(.agreement(.resign)))
        try await until { guest.snapshot?.phase == .finished }
        try host.rematch(game: BoardTitle.gomoku.newRound())
        try await until { guest.snapshot?.game?.title == .gomoku }
        XCTAssertEqual(guest.snapshot?.roomID, roomID)
        XCTAssertEqual(guest.guest?.id, restoredChannel)
        XCTAssertEqual(host.localAdvertisement?.record["game"], "gomoku")
        XCTAssertEqual(guest.snapshot?.game, host.snapshot?.game)
    }

    @MainActor
    func testGomokuOnlyGuestCanFinishAndRematchButCannotBeSwitchedToXiangqi() async throws {
        let host = BoardSession.forBoards()
        let guest = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
        defer { guest.leave(); host.leave() }
        try await start(BoardTitle.gomoku.newRound(), host: host, guest: guest)
        try host.submit(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { guest.snapshot?.canAct == true }
        try guest.submit(.resign)
        try await until { guest.snapshot?.phase == .finished && !guest.pendingAction }
        XCTAssertEqual(guest.snapshot?.game?.board.winner, .black)
        let final = try XCTUnwrap(host.snapshot?.game)
        XCTAssertEqual(final, .gomoku(try XCTUnwrap(guest.snapshot?.game)))
        XCTAssertFalse(host.canSwitchGame(to: "xiangqi"))
        XCTAssertThrowsError(try host.rematch(game: BoardTitle.xiangqi.newRound()))
        XCTAssertEqual(host.snapshot?.game, final)
        XCTAssertEqual(host.localAdvertisement?.record["game"], "gomoku")
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).nextRound())
        try await until { guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.game?.board.blackSeat, 1)
    }

    @MainActor
    func testBoardGuestCanMoveAtGomokuOnlyHost() async throws {
        let host = NearbyRoomSession<GomokuMatch>(service: BoardInvite.service, gameID: "gomoku")
        let guest = BoardSession.forBoards()
        defer { guest.leave(); host.leave() }
        try await start(GomokuMatch(), host: host, guest: guest)
        try host.submit(.place(.init(row: 7, column: 7)))
        try await until { guest.snapshot?.canAct == true }
        try guest.submit(.gomoku(.place(.init(row: 7, column: 8))))
        try await until { host.snapshot?.game?.board.moves.count == 2 && !guest.pendingAction }
        XCTAssertEqual(guest.snapshot?.game, .gomoku(try XCTUnwrap(host.snapshot?.game)))
        try host.submit(.resign)
        try await until { guest.snapshot?.phase == .finished }
        XCTAssertEqual(host.snapshot?.game?.board.winner, .white)
        XCTAssertEqual(guest.snapshot?.game, .gomoku(try XCTUnwrap(host.snapshot?.game)))
    }

    @MainActor
    private func start<H: RoomGame, G: RoomGame>(_ game: H, host: NearbyRoomSession<H>,
                                                 guest: NearbyRoomSession<G>) async throws {
        let room = try GameRoom(game: game, hostName: "Host")
        try host.host(room, name: "Host", advertise: false)
        try await until { host.localAdvertisement != nil }
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "Guest", token: UUID())
        try await until { guest.status == .joined }
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line,
                       _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for a board update", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
