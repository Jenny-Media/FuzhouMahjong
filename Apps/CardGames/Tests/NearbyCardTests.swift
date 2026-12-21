import BigTwoCore
import CardKit
import Foundation
@testable import PlayTogetherKit
import PlayTogetherUI
import XCTest
@testable import CardGames

final class NearbyCardTests: XCTestCase {
    @MainActor
    func testReturningInvitationNeedsAnExistingSeatAndRejoinsTheSameHand() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = CardSession.forCards(), guest = CardSession.forCards(), resumed = CardSession.forCards()
        defer { resumed.leave(); guest.leave(); host.leave() }
        let room = try CardMatch.room(host: "A", humanCount: 2, computerName: "CPU")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let open = try XCTUnwrap(host.localAdvertisement)
        let history = NearbySeatHistory.card
        XCTAssertTrue(history.canSwitch(to: open, directory: directory))
        let token = try history.token(for: open, directory: directory)
        try guest.join(open, name: "Guest", token: token)
        try await until { guest.status == .joined }
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        XCTAssertFalse(history.canSwitch(to: try XCTUnwrap(host.localAdvertisement), directory: directory))
        let before = try XCTUnwrap(guest.snapshot)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        let paused = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(paused.admission, .returning)
        let other = directory.appending(path: "new-device")
        XCTAssertFalse(history.canSwitch(to: paused, directory: other))
        XCTAssertThrowsError(try history.token(for: paused, directory: other))
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.path))

        // A previous attempt while the room was open can leave a token the host never accepted.
        _ = try history.token(for: open, directory: other)
        let stale = CardSession.forCards()
        defer { stale.leave() }
        try stale.join(paused, name: "Old seat", token: history.token(for: paused, directory: other))
        try await until { stale.error == .joinRejected }
        XCTAssertEqual(host.snapshot?.phase, .paused)

        XCTAssertTrue(history.canSwitch(to: paused, directory: directory))
        try resumed.join(paused, name: "Guest", token: history.token(for: paused, directory: directory))
        try await until { resumed.snapshot?.phase == .playing }
        XCTAssertEqual(resumed.snapshot?.viewer, before.viewer)
        XCTAssertEqual(resumed.snapshot?.game, before.game)
    }

    func testCardDropUsesOnlyTheDraggedCardOrItsSelectedGroup() throws {
        let game = BigTwoGame(seed: 6)
        let view = game.view(for: 0)
        let opening = BigTwoRules.openingCard
        let club = PlayingCard(rank: .three, suit: .clubs)
        let target = CGRect(x: 50, y: 30, width: 200, height: 160)
        let inside = CGPoint(x: 150, y: 110)
        var hand = CardHand(view.hand)
        XCTAssertTrue(hand.move(from: 0, to: 12))
        hand.toggle(club)
        let single = try XCTUnwrap(BigTwoDrag(source: opening, hand: hand, view: view, location: .zero))
        XCTAssertEqual(single.drop(at: inside, target: target, view: view, hand: hand, canPlay: true),
                       .play([opening]))
        XCTAssertEqual(hand.selected, [club])

        hand.toggle(opening)
        let order = hand.cards
        XCTAssertNil(single.drop(at: inside, target: target, view: view, hand: hand, canPlay: true))
        for card in [club, opening] {
            let group = try XCTUnwrap(BigTwoDrag(source: card, hand: hand, view: view, location: .zero))
            XCTAssertEqual(group.drop(at: inside, target: target, view: view, hand: hand, canPlay: true),
                           .play([club, opening]))
            XCTAssertNil(group.drop(at: .zero, target: target, view: view, hand: hand, canPlay: true))
            XCTAssertNil(group.drop(at: inside, target: target, view: view, hand: hand, canPlay: false))
        }
        XCTAssertEqual(hand.cards, order)
        XCTAssertEqual(hand.selected, [club, opening])
    }

    func testCardDropRejectsIllegalMovesAndExpiredTurns() throws {
        var game = BigTwoGame(seed: 6)
        let view = game.view(for: 0)
        let hand = CardHand(view.hand)
        let opening = BigTwoRules.openingCard
        let other = PlayingCard(rank: .four, suit: .diamonds)
        let target = CGRect(x: 0, y: 0, width: 80, height: 80)
        let point = CGPoint(x: 30, y: 30)
        let illegal = try XCTUnwrap(BigTwoDrag(source: other, hand: hand, view: view, location: point))
        XCTAssertNil(illegal.drop(at: point, target: target, view: view, hand: hand, canPlay: true))
        let foreign = try XCTUnwrap(game.view(for: 1).hand.first)
        XCTAssertNil(BigTwoDrag(source: foreign, hand: hand, view: view, location: point))
        let original = try XCTUnwrap(BigTwoDrag(source: opening, hand: hand, view: view, location: point))
        let submitted = try XCTUnwrap(original.drop(at: point, target: target, view: view, hand: hand, canPlay: true))
        XCTAssertTrue(game.play(submitted, by: 0))
        XCTAssertNil(BigTwoDrag(source: other, hand: hand, view: game.view(for: 0), location: point))
        for seat in 1...3 { XCTAssertTrue(game.play(.pass, by: seat)) }
        let next = game.view(for: 0)
        XCTAssertTrue(next.canPlay([other]))
        XCTAssertNil(illegal.drop(at: point, target: target, view: next, hand: CardHand(next.hand), canPlay: true))
        XCTAssertNil(original.drop(at: point, target: target, view: next, hand: CardHand(next.hand), canPlay: true))
    }

    func testSeatSetupOwnershipAndPrivateSnapshot() throws {
        for count in [0, 1, 5] {
            XCTAssertThrowsError(try CardMatch.room(host: "A", humanCount: count, computerName: "CPU"))
        }
        let room = try CardMatch.room(host: "A", humanCount: 3, computerName: "CPU")
        XCTAssertEqual(room.seats.map(\.status), [.host, .open, .open, .computer])
        XCTAssertNil(room.hostSnapshot.game)
        var match = room.game
        let seat = try XCTUnwrap(match.board.turn)
        let other = match.view(for: (seat + 1) % 4).visible
        let actor = match.view(for: seat)
        XCTAssertTrue(Set(actor.visible.hand).isDisjoint(with: other.hand))
        XCTAssertTrue(match.view(for: -1).visible.hand.isEmpty)
        XCTAssertThrowsError(try match.apply(.pass, by: seat))
        XCTAssertThrowsError(try match.nextRound())
        XCTAssertEqual(match, room.game)
        let encoded = try JSONEncoder().encode(actor)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("\"hands\""))
        XCTAssertEqual(try JSONDecoder().decode(CardPosition.self, from: encoded), actor)

        // Every remaining card beats 3♦, but the next player cannot play someone else's card.
        try match.apply(.play([BigTwoRules.openingCard]), by: seat)
        let foreign = try XCTUnwrap(match.view(for: seat).visible.hand.first)
        let next = try XCTUnwrap(match.board.turn)
        XCTAssertThrowsError(try match.apply(.play([foreign]), by: next))
        XCTAssertEqual(match.board.moveCount, 1)
    }

    @MainActor
    func testFourPeopleFinishAndRematchAfterGuestDisconnects() async throws {
        try await playHand(humanCount: 4)
    }

    @MainActor
    func testTwoPeopleTwoComputersRejectStaleDecisionAndFinish() async throws {
        try await playHand(humanCount: 2)
    }

    @MainActor
    private func playHand(humanCount: Int) async throws {
        let clients = (0..<humanCount).map { _ in CardSession.forCards() }
        let host = clients[0], guest = clients[1]
        defer { for client in clients.reversed() { client.leave() } }
        let room = try CardMatch.room(host: "A", humanCount: humanCount, computerName: "CPU")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let endpoint = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(endpoint.record["game"], "big-two.\(humanCount)")
        let url = try XCTUnwrap(URL(string: CardInvite.url(for: room.id)))
        let code = NearbyService.shortCode(for: try XCTUnwrap(CardInvite.id(from: url)))
        let invited = try XCTUnwrap(NearbyService.room(for: code, in: [endpoint]))
        for seat in 1..<humanCount {
            try clients[seat].join(invited, name: "Player \(seat)", token: UUID())
            try await until { clients[seat].status == .joined }
            XCTAssertNil(clients[seat].snapshot?.game)
        }
        try host.start()
        try await until { clients.allSatisfy { $0.snapshot?.phase == .playing } }
        var expected = room.game.board
        var interrupted = false
        while let seat = expected.turn {
            let move = try XCTUnwrap(expected.view(for: seat).computerMove())
            let computer = seat >= humanCount
            if !interrupted && expected.moveCount > 0 && (computer || humanCount == 4 && seat == 1) {
                let before = try XCTUnwrap(guest.snapshot)
                let hand = try XCTUnwrap(before.game?.visible.hand)
                var local = CardHand(hand)
                XCTAssertTrue(local.move(from: 0, to: hand.count - 1))
                guest.background()
                try await until { host.snapshot?.phase == .paused }
                guest.foreground()
                try await until {
                    guest.status == .joined && clients.allSatisfy {
                        $0.snapshot?.phase == .playing && $0.snapshot?.revision == host.snapshot?.revision
                    }
                }
                XCTAssertEqual(guest.snapshot?.viewer, before.viewer)
                XCTAssertEqual(guest.snapshot?.game, before.game)
                XCTAssertTrue(local.update(try XCTUnwrap(guest.snapshot?.game?.visible.hand)))
                XCTAssertEqual(local.cards.last, hand.first)
                if computer {
                    XCTAssertThrowsError(try host.submitCardComputer(move, at: seat, revision: before.revision)) {
                        XCTAssertEqual($0 as? RoomError, .staleRevision)
                    }
                }
                interrupted = true
            }

            let revision = try XCTUnwrap(host.snapshot?.revision)
            if computer {
                try host.submitCardComputer(move, at: seat, revision: revision)
            } else {
                XCTAssertEqual(clients[seat].snapshot?.canAct, true)
                try clients[seat].submit(move)
            }
            guard expected.play(move, by: seat) else { return XCTFail("Invalid computer choice") }
            try await until {
                clients.allSatisfy { !$0.pendingAction && $0.snapshot?.revision == revision + 1 }
            }
            for (viewer, client) in clients.enumerated() {
                XCTAssertEqual(client.snapshot?.game?.visible, expected.view(for: viewer))
            }
        }
        XCTAssertTrue(interrupted)
        XCTAssertNotNil(expected.winner)
        XCTAssertEqual(expected.scores.reduce(0, +), 0)
        XCTAssertTrue(expected.scores.contains { $0 > 0 })
        XCTAssertTrue(clients.allSatisfy { $0.snapshot?.phase == .finished })
        let next = try XCTUnwrap(host.hostRoom?.game).nextRound()
        try host.rematch(game: next)
        try await until { clients.allSatisfy { $0.snapshot?.phase == .playing } }
        for (viewer, client) in clients.enumerated() {
            let state = try XCTUnwrap(client.snapshot?.game)
            XCTAssertEqual(state.visible, next.board.view(for: viewer))
            XCTAssertEqual(state.visible.handNumber, 2)
            XCTAssertEqual(state.visible.scores, expected.scores)
            XCTAssertEqual(state.visible.hand.count, 13)
            XCTAssertEqual(state.humanCount, humanCount)
        }
    }

    @MainActor
    func testFreshHostSessionRestoresPrivateHandsAndCurrentTurn() async throws {
        let service = "CardGames.host.tests." + UUID().uuidString
        let recovery = NearbyHostRecovery.keychain(service: service, rulesVersion: "1")
        var original: CardSession? = .forCards(recovery: recovery)
        let restored = CardSession.forCards(recovery: recovery)
        let guest = CardSession.forCards(), returning = CardSession.forCards()
        defer {
            guest.leave()
            returning.leave()
            original?.leave()
            restored.leave()
            try? restored.discardSavedHost()
        }
        let room = try CardMatch.room(host: "A", humanCount: 2, computerName: "CPU")
        let token = UUID()
        try original?.host(room, name: "A", advertise: false)
        try await until { original?.localAdvertisement != nil }
        let endpoint = try XCTUnwrap(original?.localAdvertisement)
        try guest.join(endpoint, name: "B", token: token)
        try await until { guest.status == .joined }
        try original?.start()
        try await until { guest.snapshot?.phase == .playing }
        let first = try XCTUnwrap(room.game.board.turn)
        let move = try XCTUnwrap(room.game.board.computerMove())
        if first == 0 { try original?.submit(move) }
        else if first == 1 { try guest.submit(move) }
        else { try original?.submitComputer(move, at: first) }
        try await until { !guest.pendingAction && guest.snapshot?.game?.visible.moveCount == 1 }
        let before = try XCTUnwrap(guest.snapshot)
        let deal = try XCTUnwrap(original?.hostRoom?.game)
        guest.background()
        original?.background()
        let released = { [weak previous = original] in previous == nil }
        original = nil
        try await until { released() }
        XCTAssertEqual(try restored.savedHost()?.gameID, "big-two.2")
        try restored.restoreHost(advertise: false)
        try await until { restored.localAdvertisement != nil }
        let invitation = try XCTUnwrap(restored.localAdvertisement)
        XCTAssertEqual(endpoint.id, invitation.id)
        XCTAssertEqual(endpoint.publicKey, invitation.publicKey)
        XCTAssertEqual(restored.snapshot?.phase, .paused)
        try returning.join(invitation, name: "B", token: token)
        try await until { returning.snapshot?.phase == .playing }
        XCTAssertEqual(returning.snapshot?.viewer, before.viewer)
        XCTAssertEqual(returning.snapshot?.game, before.game)
        XCTAssertEqual(restored.hostRoom?.game, deal)
        XCTAssertTrue(restored.leave())
        XCTAssertNil(try restored.savedHost())
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line,
                       _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !ready() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Big Two clients did not converge", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(12))
        }
    }
}
