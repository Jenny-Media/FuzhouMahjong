import Foundation
import PlayTogetherKit
import StarCore
import XCTest
@testable import BoardGames

final class GroupSetupTests: XCTestCase {
    func testOpeningBotsDoNotGiveTheHumanAnUndo() throws {
        var game = BoardTitle.star.newRound(players: 4, computers: 3)
        try game.apply(.star(.agreement(.resign)), by: 0)
        game = try game.nextRound()
        for seat in [1, 2, 3] { try game.apply(XCTUnwrap(game.computerMove()), by: seat) }
        let opening = game.view(for: 0)
        XCTAssertEqual(opening.activeSeat, 0)
        XCTAssertFalse(game.canUndoPractice)
        for seat in 0..<4 { try game.apply(XCTUnwrap(game.computerMove()), by: seat) }
        XCTAssertTrue(game.canUndoPractice)
        try game.undoPracticeTurn()
        XCTAssertEqual(game.view(for: 0), opening)
    }

    func testVacantOpponentIsFilledBeforeWaitingPlaces() throws {
        var room = try GroupSetup(.gomoku, group: true).room(host: "A", computerName: "CPU")
        let peers = [UUID(), UUID(), UUID()]
        for peer in peers { try room.join(name: "Guest", token: UUID(), connection: peer) }
        try room.start()
        try endCurrentRound(&room)
        let fresh = try XCTUnwrap(NextGroupRound(room: room, title: .xiangqi, opponent: 3))
        try room.rematch(game: room.game.switching(to: fresh.game, membersBySeat: fresh.members))
        try room.leave(peers[0])
        try room.leave(peers[1])
        try endCurrentRound(&room)
        try room.leave(peers[2])
        try room.rematch(game: room.game.rematchRound())
        XCTAssertEqual(room.phase, .lobby)
        XCTAssertEqual(room.hostSnapshot.waitingSeats, [1, 2, 4, 5])
        XCTAssertEqual(try room.join(name: "E", token: UUID(), connection: UUID()), 3)
        try room.start()
        XCTAssertEqual(room.phase, .playing)
    }

    func testWaitingLobbyDisplaysTheNextGameBeforeItRevealsAnyMoves() throws {
        var room = try GroupSetup(.gomoku, group: true).room(host: "A", computerName: "CPU")
        let peer = UUID()
        try room.join(name: "B", token: UUID(), connection: peer)
        try room.start()
        try endCurrentRound(&room)
        let fresh = try XCTUnwrap(NextGroupRound(room: room, title: .star, players: 4))
        try room.rematch(game: room.game.switching(to: fresh.game, membersBySeat: fresh.members))
        let guest = try room.snapshot(for: peer)
        XCTAssertEqual(guest.lobbyTitle, "party.star.4.0")
        XCTAssertEqual(guest.phase, .lobby)
        XCTAssertEqual(guest.waitingSeats, [4, 5])
        XCTAssertNil(guest.game)
    }

    private func endCurrentRound(_ room: inout GameRoom<BoardGroup>) throws {
        let host = try XCTUnwrap(room.hostSnapshot.game)
        let position = try XCTUnwrap(host.position)
        try room.submitHost(.init(revision: room.revision, move: host.move(XCTUnwrap(position.offer(.resign)))))
    }
}
