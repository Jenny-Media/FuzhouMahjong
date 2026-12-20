import Foundation
import JunqiCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class NearbyJunqiTests: XCTestCase {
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
