import ChessCore
import Foundation
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyChessTests: XCTestCase {
    @MainActor
    func testEnPassantAfterReconnectThenMateAndRepetitionWithSwappedColors() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let room = try GameRoom(game: BoardGroup.direct(BoardTitle.chess.newRound()), hostName: "Host")
        try host.host(room, name: "Host", advertise: false)
        try await until { host.localAdvertisement != nil }
        let invitation = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(invitation.record["game"], "chess")
        try guest.join(invitation, name: "Guest", token: UUID())
        try await until { guest.status == .joined }
        try host.start()
        try await until { guest.snapshot?.phase == .playing }

        func move(_ row: Int, _ file: Int, _ toRow: Int, _ toFile: Int) -> ChessMove {
            ChessMove(from: .init(row: row, column: file), to: .init(row: toRow, column: toFile))
        }

        // 1. a4 c5 2. Ra3 c4 3. Ra1 a6 4. b4. The rook has returned but lost its castling right.
        let opening = [move(6, 0, 4, 0), move(1, 2, 3, 2), move(7, 0, 5, 0), move(3, 2, 4, 2),
                       move(5, 0, 7, 0), move(1, 0, 2, 0), move(6, 1, 4, 1)]
        XCTAssertThrowsError(try host.submitBoardMove(.chess(.play(move(7, 4, 7, 6)))))
        XCTAssertEqual(host.snapshot?.game?.position?.moveCount, 0)
        try await play(opening, white: host, black: guest)
        let before = try board(host)
        let capture = move(4, 2, 5, 1)
        XCTAssertThrowsError(try host.submitBoardMove(.chess(.play(capture))))
        try await reconnect(guest, to: host)
        let recovered = try board(guest)
        XCTAssertEqual(recovered, before)
        XCTAssertEqual(recovered.turn, .black)
        XCTAssertEqual(recovered.enPassantTarget, capture.to)
        XCTAssertTrue(recovered.legalMoves.contains(capture))
        XCTAssertFalse(recovered.hasCastlingRight(for: .white, kingSide: false))
        XCTAssertTrue(recovered.hasCastlingRight(for: .white, kingSide: true))
        XCTAssertEqual(recovered.fullmoveNumber, 4)

        // 4... cxb3 e.p. 5. f3 e5 6. g4 Qh4#
        let finish = [capture, move(6, 5, 5, 5), move(1, 4, 3, 4), move(6, 6, 4, 6), move(0, 3, 4, 7)]
        try await play(finish, white: host, black: guest)
        let mate = try board(guest)
        XCTAssertEqual(mate.moves, opening + finish)
        XCTAssertEqual(mate.finish, .checkmate)
        XCTAssertEqual(mate.outcome, .won(.black))
        XCTAssertEqual(mate.replay(through: 7), recovered)
        XCTAssertNil(mate.replay(through: 8).piece(at: .init(row: 4, column: 1)))
        XCTAssertEqual(mate.replay(through: 8).piece(at: capture.to), ChessPiece(side: .black, kind: .pawn))
        XCTAssertEqual(host.snapshot?.phase, .finished)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        XCTAssertThrowsError(try host.submitBoardMove(.chess(.play(opening[0]))))

        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).rematchRound())
        try await until { guest.snapshot?.canAct == true }
        let next = try board(guest)
        XCTAssertEqual(next.whiteSeat, 1)
        XCTAssertTrue(next.moves.isEmpty)
        XCTAssertNil(next.enPassantTarget)
        XCTAssertTrue(next.hasCastlingRight(for: .white, kingSide: false))
        XCTAssertEqual(guest.snapshot?.roomID, room.id)

        // Reconnect at the second occurrence of the opening. One more cycle must draw.
        let cycle = [move(7, 6, 5, 5), move(0, 6, 2, 5), move(5, 5, 7, 6), move(2, 5, 0, 6)]
        try await play(cycle, white: guest, black: host)
        try await reconnect(guest, to: host)
        XCTAssertEqual(try board(guest).halfmoveClock, 4)
        try await play(cycle, white: guest, black: host)
        XCTAssertEqual(try board(guest).finish, .repetition)
        XCTAssertEqual(try board(host).outcome, .draw)
        XCTAssertEqual(guest.snapshot?.phase, .finished)
    }

    @MainActor
    private func play(_ moves: [ChessMove], white: GroupSession, black: GroupSession) async throws {
        var expected = try board(white)
        for move in moves {
            let side = try XCTUnwrap(expected.turn)
            let player = side == .white ? white : black
            XCTAssertEqual(player.snapshot?.canAct, true)
            XCTAssertTrue(expected.play(move, by: side))
            try player.submitBoardMove(.chess(.play(move)))
            try await until {
                !white.pendingAction && !black.pendingAction &&
                    white.snapshot?.game?.position?.moveCount == expected.moves.count &&
                    white.snapshot?.game?.position == black.snapshot?.game?.position
            }
            XCTAssertEqual(try board(player), expected)
        }
    }

    @MainActor
    private func board(_ client: GroupSession) throws -> ChessGame {
        guard case .chess(let match) = client.snapshot?.game?.position else {
            XCTFail("Missing chess position")
            throw NearbyRoomError.unavailable
        }
        return match.board
    }

    @MainActor
    private func reconnect(_ guest: GroupSession, to host: GroupSession) async throws {
        let roomID = try XCTUnwrap(guest.snapshot?.roomID)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        guest.foreground()
        try await until { guest.status == .joined && guest.snapshot?.canAct == true }
        XCTAssertEqual(guest.snapshot?.roomID, roomID)
        XCTAssertEqual(guest.snapshot?.viewer, 1)
        XCTAssertEqual(guest.snapshot?.game?.position, host.snapshot?.game?.position)
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line,
                       _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the chess clients to agree", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
