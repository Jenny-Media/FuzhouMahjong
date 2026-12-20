import Foundation
import JunqiCore
import PlayTogetherKit
import StarCore
import XCTest
@testable import BoardGames

final class GroupSetupTests: XCTestCase {
    func testJunqiVacanciesDistinguishRoomMembersFromGameSeatsAndWaitingGuests() throws {
        var room = try GroupSetup(.gomoku, group: true).room(host: "Host", computerName: "CPU")
        let guests = (1...5).map { _ in UUID() }
        for guest in guests { try room.join(name: "Guest", token: UUID(), connection: guest) }
        try room.start()
        try endCurrentRound(&room)
        let junqi = BoardTitle.junqi.newRound(variant: .teamHidden)
        try room.rematch(game: room.game.switching(to: junqi, membersBySeat: [0, 4, 2, 5]))
        room.disconnect(guests[0]) // Waiting member still has a reservation.
        try room.leave(guests[2]) // Unused waiting place needs no replacement.
        try room.leave(guests[1])
        room.disconnect(guests[3])
        try room.openSeat(at: 4)

        let vacancies = room.hostSnapshot.boardVacancies
        XCTAssertEqual(vacancies.map(\.id), [1, 2, 4])
        XCTAssertEqual(vacancies.map(\.playerSeat), [nil, 2, 1])
        XCTAssertEqual(vacancies.map(\.name), ["Guest", nil, nil])
        XCTAssertEqual(Set(vacancies.map(\.label)).count, 3)
        XCTAssertTrue(try room.snapshot(for: guests[4]).boardVacancies.isEmpty)

        let chosen = try XCTUnwrap(vacancies.first { $0.playerSeat == 1 })
        let replacement = UUID()
        try room.replace(at: chosen.id, name: "New", token: UUID(), connection: replacement)
        guard case .junqi(let view) = try room.snapshot(for: replacement).game?.position else {
            return XCTFail("Missing replacement view")
        }
        XCTAssertEqual(view.viewer, 1)
        XCTAssertEqual(room.hostSnapshot.boardVacancies.map(\.id), [1, 2])
    }

    func testOpponentLabelsUseStableRoomNumbersForDuplicateNicknames() throws {
        var room = try GroupSetup(.gomoku, group: true).room(host: "Host", computerName: "CPU")
        let shared = BoardNickname.clean("")
        for name in [shared, "Alice", shared] {
            try room.join(name: name, token: UUID(), connection: UUID())
        }
        let guests = room.seats.filter { $0.status == .connected }
        let labels = guests.map { BoardNickname.label(for: $0, among: room.seats) }
        XCTAssertEqual(Set(labels).count, 3)
        XCTAssertEqual(labels[1], "Alice")
        XCTAssertTrue(labels[0].contains(shared))
        XCTAssertTrue(labels[2].contains(shared))
        XCTAssertEqual(labels.reversed().map { $0 },
                       guests.reversed().map { BoardNickname.label(for: $0, among: Array(guests.reversed())) })
    }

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
