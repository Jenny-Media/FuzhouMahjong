import Foundation
@testable import PlayTogetherKit
import XCTest

/// Two different rulesets in one app's session type. The duel takes turns and
/// the four-player game accepts simultaneous secret choices.
private struct ChoiceGame: RoomGame {
    enum Rules: String, Codable, Sendable { case duel, group }
    enum Move: Codable, Sendable { case choose(String), resign }
    struct View: Codable, Sendable {
        let hand: String
        let choice: String?
        let resigned: Int?
    }

    let rules: Rules
    var choices: [Int: String] = [:]
    var resigned: Int?
    var seatCount: Int { rules == .duel ? 2 : 4 }
    var turn: RoomTurn {
        if resigned != nil || choices.count == seatCount { return .finished }
        return rules == .duel ? .player(choices.count) : .simultaneous(Set(0..<seatCount))
    }

    func view(for seat: Int) -> View {
        View(hand: "private-hand-\(seat)", choice: choices[seat], resigned: resigned)
    }

    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .resign = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        switch move {
        case .choose(let choice):
            guard choices[seat] == nil else { throw RoomError.outOfTurn }
            choices[seat] = choice
        case .resign: resigned = seat
        }
    }
}

private typealias Party = PartyGame<ChoiceGame>
private typealias Session = NearbyRoomSession<Party>

final class PartyGameTests: XCTestCase {
    func testOnlyAssignedMembersSeeHandsOrActEvenWhenHostWaits() throws {
        let duel = ChoiceGame(rules: .duel)
        for invalid in [[0], [0, 1, 2], [1, 1], [-1, 1], [1, 4]] {
            XCTAssertThrowsError(try Party(memberCount: 4, gameID: "duel", game: duel, membersBySeat: invalid))
        }
        let game = try Party(memberCount: 4, gameID: "duel", game: duel, membersBySeat: [3, 1])
        var room = try GameRoom(game: game, hostName: "Host")
        let first = UUID(), waiting = UUID(), third = UUID()
        for connection in [first, waiting, third] {
            try room.join(name: "Member", token: UUID(), connection: connection)
        }
        try room.start()
        XCTAssertEqual(room.game.turn, .player(3))
        XCTAssertFalse(room.hostSnapshot.canAct)
        let player = try XCTUnwrap(room.snapshot(for: third).game)
        XCTAssertEqual(player.playerSeat, 0)
        XCTAssertEqual(player.game?.hand, "private-hand-0")
        XCTAssertEqual(try room.snapshot(for: first).game?.game?.hand, "private-hand-1")

        let revision = room.revision
        XCTAssertThrowsError(try room.submit(.init(revision: revision, move: .abandon(roundID: game.roundID)),
                                             from: third)) {
            XCTAssertEqual($0 as? RoomError, .outOfTurn)
        }
        XCTAssertThrowsError(try room.submitHost(.init(revision: revision, move: player.move(.resign))))
        XCTAssertThrowsError(try room.submit(.init(revision: revision, move: player.move(.resign)), from: waiting))
        try room.submit(.init(revision: revision, move: player.move(.choose("secret"))), from: third)
        XCTAssertEqual(room.game.turn, .player(1))
        XCTAssertEqual(try room.snapshot(for: third).game?.game?.choice, "secret")
        XCTAssertNil(try room.snapshot(for: first).game?.game?.choice)
        for snapshot in [room.hostSnapshot, try room.snapshot(for: waiting)] {
            XCTAssertFalse(snapshot.canAct)
            XCTAssertNil(snapshot.game?.playerSeat)
            XCTAssertNil(snapshot.game?.game)
            XCTAssertEqual(snapshot.game?.membersBySeat, [3, 1])
            let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
            XCTAssertFalse(json.contains("private-hand"))
            XCTAssertFalse(json.contains("secret"))
        }

        let saved = try JSONEncoder().encode(room)
        let restored = try JSONDecoder().decode(GameRoom<Party>.self, from: saved)
        XCTAssertEqual(restored.phase, .paused)
        XCTAssertEqual(restored.game.roundID, game.roundID)
        XCTAssertEqual(restored.game.membersBySeat, [3, 1])
        XCTAssertEqual(restored.game.game.choices, [0: "secret"])
        XCTAssertNil(restored.hostSnapshot.game?.game)
        try room.submit(.init(revision: room.revision, move: player.move(.resign)), from: third)
        XCTAssertEqual(room.phase, .finished)
        XCTAssertEqual(room.game.game.resigned, 0)
    }

    @MainActor
    func testFourMembersSwitchRotateAndRematchOnOriginalChannels() async throws {
        let service = NearbyService(type: "_party._tcp", inviteScheme: "party")
        let sessions = (0..<4).map { _ in Session(service: service, gameID: "board-party") }
        let host = sessions[0], first = sessions[1], guests = sessions.dropFirst()
        defer { for session in sessions.reversed() { session.leave() } }
        let duel = ChoiceGame(rules: .duel), group = ChoiceGame(rules: .group)
        let party = try Party(memberCount: 4, gameID: "duel", game: duel, membersBySeat: [1, 0])
        try host.host(GameRoom(game: party, hostName: "Host"), name: "Party", advertise: false)
        try await waitUntil { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        for (index, guest) in guests.enumerated() {
            try guest.join(ad, name: "Member \(index + 1)", token: UUID())
            try await waitUntil { guest.status == .joined }
        }
        try host.start()
        try await waitUntil { guests.allSatisfy { $0.snapshot?.phase == .playing } }
        let peers = Set(host.peers.keys)
        let sockets = guests.map { $0.guest?.id }
        XCTAssertEqual(peers.count, 3)
        XCTAssertTrue(first.snapshot?.canAct == true)
        for waiting in sessions.suffix(2) {
            XCTAssertNil(waiting.snapshot?.game?.game)
            XCTAssertFalse(try XCTUnwrap(waiting.snapshot).canAct)
        }
        XCTAssertThrowsError(try first.startNextRound(gameID: "group", game: group, membersBySeat: [0, 1, 2, 3]))

        // Hold a legal request until the same member can act in the next game.
        let peer = try XCTUnwrap(host.peers.values.first {
            (try? host.hostRoom?.snapshot(for: $0.id).viewer) == 1
        })
        let receive = try XCTUnwrap(peer.received)
        var delayed: Data?
        peer.received = { _, bytes in delayed = bytes }
        let input = try XCTUnwrap(first.snapshot?.game).move(.choose("old"))
        try first.submit(input)
        try await waitUntil { delayed != nil }
        peer.received = receive
        try host.submit(XCTUnwrap(host.snapshot?.game).move(.resign))
        XCTAssertEqual(host.snapshot?.phase, .finished)
        let order = [1, 2, 0, 3]
        try host.startNextRound(gameID: "group", game: group, membersBySeat: order)
        try await waitUntil { guests.allSatisfy { $0.snapshot?.game?.gameID == "group" } }
        let revision = host.snapshot?.revision
        receive(peer, try XCTUnwrap(delayed))
        try await waitUntil { first.error == .moveRejected && !first.pendingAction }
        // A delayed UI event submitted against a fresh revision must also fail.
        try first.submit(input)
        try await waitUntil { first.error == .moveRejected && !first.pendingAction }
        XCTAssertEqual(host.snapshot?.revision, revision)
        XCTAssertEqual(host.hostRoom?.game.game.choices, [:])

        for (seat, member) in order.enumerated() {
            let snapshot = try XCTUnwrap(sessions[member].snapshot)
            let view = try XCTUnwrap(snapshot.game)
            XCTAssertTrue(snapshot.canAct)
            XCTAssertEqual(view.playerSeat, seat)
            XCTAssertEqual(view.game?.hand, "private-hand-\(seat)")
            try sessions[member].submit(view.move(.choose("member-\(member)")))
        }
        try await waitUntil { sessions.allSatisfy { $0.snapshot?.phase == .finished && !$0.pendingAction } }
        XCTAssertEqual(host.hostRoom?.game.game.choices, [0: "member-1", 1: "member-2", 2: "member-0", 3: "member-3"])

        try host.startNextRound(gameID: "group", game: group)
        let rematch = try XCTUnwrap(host.snapshot?.game)
        XCTAssertEqual(rematch.membersBySeat, order)
        XCTAssertThrowsError(try host.startNextRound(gameID: "duel", game: duel, membersBySeat: [2, 3])) {
            XCTAssertEqual($0 as? PartyGameError, .abandonmentRequired)
        }
        XCTAssertThrowsError(try host.startNextRound(gameID: "duel", game: duel, membersBySeat: [2, 3],
                                                     abandoning: party.roundID)) {
            XCTAssertEqual($0 as? PartyGameError, .staleRound)
        }
        XCTAssertThrowsError(try host.startNextRound(gameID: "duel", game: duel, membersBySeat: [2, 2],
                                                     abandoning: rematch.roundID))
        XCTAssertEqual(host.snapshot?.phase, .playing)
        XCTAssertEqual(host.snapshot?.game?.roundID, rematch.roundID)
        try host.startNextRound(gameID: "duel", game: duel, membersBySeat: [2, 3], abandoning: rematch.roundID)
        try await waitUntil { guests.allSatisfy { $0.snapshot?.game?.membersBySeat == [2, 3] } }
        XCTAssertNil(host.snapshot?.game?.game)
        XCTAssertNil(first.snapshot?.game?.game)
        XCTAssertEqual(sessions[2].snapshot?.canAct, true)
        XCTAssertEqual(Set(host.peers.keys), peers)
        XCTAssertEqual(guests.map { $0.guest?.id }, sockets)
        for (member, session) in sessions.enumerated() {
            XCTAssertEqual(session.snapshot?.roomID, ad.id)
            XCTAssertEqual(session.snapshot?.viewer, member)
        }
    }

    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the party", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
