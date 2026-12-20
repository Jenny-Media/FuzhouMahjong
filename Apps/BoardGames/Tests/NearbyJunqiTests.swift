import Foundation
import JunqiCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyJunqiTests: XCTestCase {
    func testOneTapFlipAndInvalidDropsDoNotRevealOtherPieces() {
        let game = JunqiGame(variant: .flip)
        let view = game.view(for: 0)
        let display = JunqiDisplay(view: view, canAct: true)
        XCTAssertEqual(display.action(at: 30), .play(.flip(30)))
        XCTAssertNil(display.action(at: 30, dragging: 31))
        XCTAssertNil(display.action(at: -1, dragging: 30))
        XCTAssertNil(JunqiDisplay(view: view).action(at: 30))
        XCTAssertNil(JunqiDisplay(view: game.view(for: 1), canAct: true).action(at: 30))
    }

    func testPrivateSetupAndDirectPlayShareTapAndDragValidation() throws {
        for variant in [JunqiVariant.hidden, .teamHidden] {
            var game = JunqiGame(variant: variant)
            let board = JunqiBoard(variant: variant)
            let home = board.home(for: 0)
            let draft = JunqiDraft(seat: 0, ranks: board.deployment(for: 0))
            let view = game.view(for: 0)
            let setup = JunqiDisplay(view: view, draft: draft, canAct: true)
            let source = try XCTUnwrap(home.last)
            let target = try XCTUnwrap(home.suffix(5).first { setup.pieces[$0]?.rank != setup.pieces[source]?.rank })
            let swapped = try XCTUnwrap(draft.exchanging(source, target, on: board))
            XCTAssertEqual(setup.action(at: source), .select(source))
            XCTAssertEqual(setup.action(at: target, dragging: source), .swap(swapped))
            let selected = JunqiDisplay(view: view, draft: draft, pick: .init(origin: source), canAct: true)
            XCTAssertEqual(selected.action(at: target), .swap(swapped))
            XCTAssertNil(setup.action(at: source, dragging: source))
            let flag = try XCTUnwrap(home.first { setup.pieces[$0]?.rank == .flag })
            XCTAssertNil(setup.action(at: target, dragging: flag))
            XCTAssertTrue(game.view(for: 1).pieces.compactMap { $0?.rank }.isEmpty)

            for seat in 0..<game.seatCount {
                let ranks = seat == 0 ? swapped.ranks : board.deployment(for: seat)
                XCTAssertTrue(game.play(.deploy(ranks), by: seat))
            }
            let live = game.view(for: 0)
            let from = try XCTUnwrap(home.first { !live.targets(from: $0).isEmpty })
            let to = try XCTUnwrap(live.targets(from: from).first)
            let drag = JunqiDisplay(view: live, canAct: true)
            let tap = JunqiDisplay(view: live, pick: .init(origin: from), canAct: true)
            let move = JunqiMove.move(from: from, to: to)
            XCTAssertEqual(drag.action(at: to, dragging: from), .play(move))
            XCTAssertEqual(tap.action(at: to), .play(move))
            XCTAssertNil(drag.action(at: -1, dragging: from))
            XCTAssertNil(JunqiDisplay(view: live).action(at: to, dragging: from))
            for seat in 0..<game.seatCount {
                for flip in [0, 2] {
                    let grid = JunqiGrid(board: board, size: CGSize(width: 354, height: 492),
                                         rotation: board.rotation(for: seat) + flip)
                    XCTAssertEqual(grid.hitTest(grid.center(from)), from)
                    XCTAssertEqual(grid.hitTest(grid.center(to)), to)
                    XCTAssertNil(grid.hitTest(.zero))
                }
            }
            XCTAssertTrue(game.play(move, by: 0))
            XCTAssertEqual(game.moveCount, 1)
        }
    }

    func testPreviewsAndSavedPracticesIdentifyTheVariant() throws {
        for variant in JunqiVariant.allCases {
            let setup = GroupSetup(.junqi, variant: variant)
            let room = try setup.room(host: "A", computerName: "CPU")
            let advertised = room.game.advertisedTitle
            XCTAssertEqual(advertised, "party.junqi." + variant.rawValue)
            let preview = try XCTUnwrap(GroupSetup(advertisement: advertised))
            XCTAssertEqual(preview.variant, variant)
            XCTAssertEqual(preview.players, variant.seatCount)
            XCTAssertEqual(preview.computers, 0)
            XCTAssertEqual(room.game.round.practiceKey, "junqi." + variant.rawValue + ".v1")
            XCTAssertFalse(room.game.round.canUndoPractice)
            XCTAssertNil(room.game.round.view(for: 0).offer(.request(.undo)))
        }
        XCTAssertNil(GroupSetup(advertisement: "party.junqi.unknown"))
        XCTAssertNil(GroupSetup(advertisement: "junqi.hidden"))
    }

    @MainActor
    func testPrivateDeploymentReconnectAndTeamReplay() async throws {
        for variant in [JunqiVariant.hidden, .open, .teamHidden, .teamOpen] {
            let setup = GroupSetup(.junqi, variant: variant)
            let room = try setup.room(host: "A", computerName: "CPU")
            let host = GroupSession.forGroups()
            let clients = [host] + (0..<variant.seatCount).map { _ in GroupSession.forGroups() }
            defer { for client in clients.reversed() { client.leave() } }
            try host.host(room, name: "A", advertise: false)
            try await until { host.localAdvertisement != nil }
            let invite = try XCTUnwrap(host.localAdvertisement)
            for (index, guest) in clients.dropFirst().enumerated() {
                try guest.join(invite, name: "G\(index)", token: UUID())
                try await until { guest.status == .joined }
            }
            try host.start()
            try await until { clients.allSatisfy { $0.snapshot?.phase == .playing } }
            let waiting = try XCTUnwrap(clients.last)
            let map = JunqiBoard(variant: variant)
            let ranks = (0..<variant.seatCount).map { map.deployment(for: $0) }
            for seat in 0..<variant.seatCount {
                let revision = try XCTUnwrap(host.snapshot?.revision)
                XCTAssertNil(waiting.snapshot?.game?.position)
                try clients[seat].submitBoardMove(.junqi(.deploy(ranks[seat])))
                try await until { clients.allSatisfy { !$0.pendingAction && $0.snapshot?.revision == revision + 1 } }
                if seat == 0 {
                    let guest = clients[1]
                    guest.background()
                    try await until { host.snapshot?.phase == .paused }
                    guest.foreground()
                    try await until { clients.allSatisfy { $0.snapshot?.phase == .playing } }
                }
                for viewer in 0..<variant.seatCount {
                    guard case .junqi(let view) = clients[viewer].snapshot?.game?.position else {
                        return XCTFail("Missing player view")
                    }
                    XCTAssertEqual(view.viewer, viewer)
                    for owner in 0...seat {
                        let visible = owner == viewer || (!view.deploying &&
                            (variant == .open || (variant == .teamOpen && viewer % 2 == owner % 2)))
                        let shown = map.home(for: owner).compactMap { view.pieces[$0]?.rank }
                        XCTAssertEqual(shown, visible ? ranks[owner] : [])
                    }
                }
            }
            guard case .junqi(let game) = host.hostRoom?.game.round else { return XCTFail("Missing host state") }
            let checkpoint = try JSONEncoder().encode(XCTUnwrap(host.hostRoom?.game))
            let saved = try JSONDecoder().decode(BoardGroup.self, from: checkpoint)
            let move = try XCTUnwrap(game.computerMove())
            try host.submitBoardMove(.junqi(move))
            try await until { clients[1].snapshot?.canAct == true }
            try clients[1].submitBoardMove(.junqi(.resign))
            try await until { clients.allSatisfy { $0.snapshot?.phase == .finished } }
            for viewer in 0..<variant.seatCount {
                guard case .junqi(let view) = clients[viewer].snapshot?.game?.position else {
                    return XCTFail("Missing final view")
                }
                XCTAssertEqual(view.result, .win(2 % variant.seatCount))
                XCTAssertEqual(view.replay(at: 0), game.view(for: viewer))
                XCTAssertEqual(saved.view(for: viewer).position, .junqi(game.view(for: viewer)))
            }
            XCTAssertNil(waiting.snapshot?.game?.position)
            XCTAssertNil(saved.view(for: variant.seatCount).position)
            let next = try XCTUnwrap(host.hostRoom?.game).rematchRound()
            try host.rematch(game: next)
            try await until { clients[1].snapshot?.canAct == true }
            XCTAssertNil(waiting.snapshot?.game?.position)
        }
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line, _ test: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !test() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for Junqi clients", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
