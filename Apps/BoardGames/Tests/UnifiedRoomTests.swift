import BoardKit
import GoCore
import JunqiCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class UnifiedRoomTests: XCTestCase {
    private typealias Room = GameRoom<BoardGroup>

    func testLateEntryAndWaitingDisconnectDoNotInvalidateAMoveOrExposeJunqi() throws {
        for variant in JunqiVariant.allCases {
            let game = BoardTitle.junqi.newRound(variant: variant)
            var room = try Room.gathering(game, host: "Host")
            let players = (1..<variant.seatCount).map { _ in UUID() }
            for player in players { try room.join(name: "Guest", token: UUID(), connection: player) }
            let lineup = [0] + Array(1..<variant.seatCount)
            let group = try BoardGroup.unified(round: game, humans: lineup)
            try room.startUnifiedRound(group, expectedRevision: room.revision, computers: [])
            let before = room.revision
            let late = UUID(), token = UUID()
            let seat = try room.join(name: "Guest", token: token, connection: late)
            let waiting = try room.snapshot(for: late)
            XCTAssertNil(waiting.game?.position)
            XCTAssertNil(waiting.publicResult)
            XCTAssertFalse(waiting.canAct)
            XCTAssertEqual(waiting.game?.membersBySeat, lineup)
            let epoch = try XCTUnwrap(room.unified?.epoch)
            try room.setWish(.play(true), epoch: epoch, from: late)
            room.disconnect(late)
            XCTAssertEqual(room.phase, .playing)
            XCTAssertEqual(room.unified?.playRevision, before)
            XCTAssertEqual(try room.join(name: "Changed", token: token, connection: late), seat)
            XCTAssertEqual(room.seats[seat].name, "Guest")
            XCTAssertTrue(room.unified?.preferences[seat]?.wantsSeat == true)
            XCTAssertThrowsError(try BoardGroup.unified(round: game, humans: Array(1...variant.seatCount)))
            room.disconnect(players[0])
            XCTAssertEqual(room.phase, .paused)
            XCTAssertThrowsError(try room.openSeat(at: 1))
            try room.stopUnifiedRound(epoch: epoch)
            XCTAssertEqual(room.phase, .lobby)
            XCTAssertNil(room.hostSnapshot.game)
            XCTAssertNil(room.hostSnapshot.resultSeats)
            XCTAssertThrowsError(try room.stopUnifiedRound(epoch: epoch))
            XCTAssertThrowsError(try room.setWish(.rest(true), epoch: epoch, from: late))
            try room.openSeat(at: 1)
            let restored = try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room))
            XCTAssertTrue(restored.validCheckpoint)
            XCTAssertNil(restored.hostSnapshot.game)
            XCTAssertTrue(restored.unified?.stopped == true)
        }
    }

    func testSixMembershipsPlusComputerAndReturnAtCapacity() throws {
        var room = try Room.gathering(BoardTitle.star.newRound(players: 6), host: "A")
        let people = (1...5).map { _ in (token: UUID(), channel: UUID()) }
        for member in people { try room.join(name: "A", token: member.token, connection: member.channel) }
        let epoch = try XCTUnwrap(room.unified?.epoch)
        try room.setWish(.rest(true), epoch: epoch, from: people[4].channel)
        XCTAssertThrowsError(try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: []))
        let game = BoardTitle.star.newRound(players: 6, computers: 1)
        let lineup = try BoardGroup.unified(round: game, humans: [0, 1, 2, 3, 4])
        try room.startUnifiedRound(lineup, expectedRevision: room.revision, computers: ["CPU"])
        let member = people[4]
        let original = room.seats[5].membershipID
        room.disconnect(member.channel)
        XCTAssertThrowsError(try room.join(name: "A", token: UUID(), connection: UUID()))
        XCTAssertEqual(try room.join(name: "A", token: member.token, connection: UUID()), 5)
        XCTAssertEqual(room.seats[5].membershipID, original)
        XCTAssertEqual(room.seats[6].status, .computer)
        XCTAssertEqual(room.game.membersBySeat, [0, 1, 2, 3, 4, 6])
        let frozen = try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room))
        XCTAssertTrue(frozen.validCheckpoint)
        XCTAssertEqual(frozen.phase, .paused)
        XCTAssertEqual(frozen.unified?.members.count, 6)
        XCTAssertEqual(frozen.seats[6].status, .computer)
    }

    func testReusedNumberHasNoPreviousRoleAndCannotSilentlyRematch() throws {
        var room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        let player = UUID(), late = UUID()
        try room.join(name: "Bo", token: UUID(), connection: player)
        try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: [])
        let start = room.hostSnapshot
        let play = try XCTUnwrap(start.game?.move(.gomoku(.place(.init(row: 7, column: 7)))))
        try room.join(name: "Bo", token: UUID(), connection: late)
        try room.submitHost(.init(revision: start.revision, move: play))
        let resign = try XCTUnwrap(room.hostSnapshot.game?.move(.gomoku(.resign)))
        try room.submitHost(.init(revision: room.revision, move: resign))
        XCTAssertEqual(room.phase, .finished)
        XCTAssertEqual(room.returningPlayers, [0, 1])
        let result = room.hostSnapshot.boardPlayerLabel(at: 1)
        let original = room.seats[1].membershipID
        try room.leave(player)
        let replacement = UUID()
        XCTAssertEqual(try room.join(name: "Bo", token: UUID(), connection: replacement), 1)
        XCTAssertNotEqual(room.seats[1].membershipID, original)
        XCTAssertNil(room.returningPlayers)
        let view = try room.snapshot(for: replacement)
        XCTAssertNil(view.game?.position)
        XCTAssertEqual(view.boardPlayerLabel(at: 1), result)
        XCTAssertEqual(view.publicResult?.position?.moveCount, 1)
        XCTAssertEqual(room.unified?.preferences[2]?.waited, 1)
    }

    @MainActor
    func testConnectedRoomSwitchesPlayersAndGamesWhileHostRunsComputers() async throws {
        let host = GroupSession.forGroups(), first = GroupSession.forGroups(), second = GroupSession.forGroups()
        defer { second.leave(); first.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(ad.record["game"], "room.gomoku")
        try first.join(ad, name: "B", token: UUID())
        try await until { first.status == .joined }
        let before = try XCTUnwrap(host.hostRoom)
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: before)
        XCTAssertThrowsError(try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: before))
        try await until { first.snapshot?.phase == .playing }
        try second.join(ad, name: "C", token: UUID())
        try await until { second.status == .joined }
        XCTAssertNil(second.snapshot?.game?.position)
        let epoch = try XCTUnwrap(second.snapshot?.unified?.epoch)
        try second.sendWish(.play(true), epoch: epoch)
        try second.sendWish(.suggest("star"), epoch: epoch)
        try await until { host.snapshot?.unified?.preferences[2]?.suggestion == "star" }
        try host.submitBoardMove(.gomoku(.resign))
        let result = try XCTUnwrap(host.hostRoom)
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: result)
        try await until { first.snapshot?.canAct == true && second.snapshot?.unified?.epoch != epoch }
        XCTAssertTrue(host.snapshot?.unified?.preferences[2]?.wantsSeat == true)
        XCTAssertNil(host.snapshot?.unified?.preferences[2]?.suggestion)
        try first.submitBoardMove(.gomoku(.resign))
        try await until { host.snapshot?.phase == .finished }
        let stale = try XCTUnwrap(host.hostRoom)
        second.background()
        try await until { host.snapshot?.seats[2].status == .disconnected }
        XCTAssertFalse(host.canSwitchGame(to: "room.star.4.2"))
        second.foreground()
        try await until { second.status == .joined && host.snapshot?.seats[2].status == .connected }
        let setup = GroupSetup(.star, players: 4, computers: 2)
        XCTAssertThrowsError(try host.startUnified(setup: setup, members: [1, 2], expected: stale))
        try host.startUnified(setup: setup, members: [1, 2], expected: XCTUnwrap(host.hostRoom))
        try await until { first.snapshot?.game?.position?.title == .star && second.snapshot?.game?.position?.title == .star }
        XCTAssertNil(host.snapshot?.game?.position)
        XCTAssertEqual(host.snapshot?.roomID, ad.id)
        XCTAssertEqual(host.localAdvertisement?.record["game"], setup.unifiedTitle)
        for (index, human) in [first, second].enumerated() {
            try await until { human.snapshot?.canAct == true }
            try human.submitBoardMove(XCTUnwrap(host.hostRoom?.game.round.computerMove()))
            try await until { host.hostRoom?.game.round.view(for: 0).moveCount == index + 1 }
        }
        for seat in 2...3 {
            let revision = try XCTUnwrap(host.snapshot?.unified?.playRevision)
            let move = try XCTUnwrap(host.hostRoom?.game.round.computerMove())
            try host.submitBoardComputer(move, at: seat, revision: revision)
            XCTAssertThrowsError(try host.submitBoardComputer(move, at: seat, revision: revision))
        }
        try await until { first.snapshot?.canAct == true && second.snapshot?.game?.position?.moveCount == 4 }
        try host.stopUnifiedRound(epoch: XCTUnwrap(host.snapshot?.unified?.epoch))
        try await until { first.snapshot?.phase == .lobby && second.snapshot?.phase == .lobby }
        XCTAssertEqual(host.snapshot?.unified?.members.count, 3)
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Missing unified room update", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
