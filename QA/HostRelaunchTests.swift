// Copy into ONE app's Tests in a scratch checkout. See PhysicalAcceptance.md.
// Each method runs in a separate simulator app process. No real network advertisement.
import Foundation
@testable import PlayTogetherKit
import XCTest
#if canImport(BoardGames) && !canImport(CardGames)
@testable import BoardGames
private typealias Session = GroupSession
private typealias Position = BoardPosition
private typealias History = BoardReservation
#elseif canImport(CardGames) && !canImport(BoardGames)
@testable import CardGames
private typealias Session = CardSession
private typealias Position = CardPosition
private typealias History = CardReservation
#else
#error("Build each app in its own DerivedData directory")
#endif

final class HostRelaunchTests: XCTestCase {
    private struct Expected: Codable {
        let process: Int32
        let room: UUID
        let publicKey: Data
        let viewer: Int
        let canAct: Bool
        let position: Position
    }

    private var marker: URL { URL.applicationSupportDirectory.appending(path: "relaunch-test.json") }

    private func logAppBuild() throws {
        let bundle = Bundle.main
        let identity = try XCTUnwrap(bundle.bundleIdentifier)
        let version = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        let build = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        print("Host app \(identity) \(version) (\(build))")
    }

    @MainActor
    private func session(hosting: Bool = false) throws -> Session {
        let bundle = try XCTUnwrap(Bundle.main.bundleIdentifier)
        #if canImport(BoardGames)
        let product = "media.jenny.BoardGames"
        #else
        let product = "media.jenny.CardGames"
        #endif
        guard bundle == product + ".PTProcess61" || bundle == product + ".PTUpgrade61" else {
            throw NearbyRoomError.unavailable
        }
        let storage: NearbyHostRecovery? = hosting ? .keychain(service: bundle + ".host", rulesVersion: "1") : nil
        #if canImport(BoardGames)
        return .forGroups(recovery: storage)
        #else
        return .forCards(recovery: storage)
        #endif
    }

    @MainActor
    private func connect(to host: Session) async throws -> Session {
        let guest = try session()
        try await until { host.localAdvertisement != nil }
        let endpoint = try XCTUnwrap(host.localAdvertisement)
        let token = try History.token(for: endpoint)
        try guest.join(endpoint, name: "B", token: token)
        try await until { guest.status == .joined }
        return guest
    }

    @MainActor
    private func position(_ guest: Session) throws -> Position {
        #if canImport(BoardGames)
        try XCTUnwrap(guest.snapshot?.game?.position)
        #else
        try XCTUnwrap(guest.snapshot?.game)
        #endif
    }

    @MainActor
    func testPrepare() async throws {
        try logAppBuild()
        let host = try session(hosting: true)
        guard try host.savedHost() == nil, !FileManager.default.fileExists(atPath: marker.path) else {
            return XCTFail("Existing QA checkpoint. Resume it first.")
        }
        #if canImport(BoardGames)
        let room = try GroupSetup(.gomoku).room(host: "A", computerName: "CPU")
        #else
        let room = try CardMatch.room(host: "A", humanCount: 2, computerName: "CPU")
        #endif
        try host.host(room, name: "A", advertise: false)
        var prepared = false
        defer {
            if !prepared, host.hostRoom?.id == room.id { host.leave() }
        }
        let guest = try await connect(to: host)
        try host.start()
        try await until { guest.snapshot?.phase == .playing }
        let revision = try XCTUnwrap(host.snapshot?.revision)
        #if canImport(BoardGames)
        try host.submitBoardMove(.gomoku(.place(.init(row: 7, column: 7))))
        #else
        try playCard(host, guest)
        #endif
        try await until { !guest.pendingAction && guest.snapshot?.revision == revision + 1 }
        let before = try XCTUnwrap(guest.snapshot)
        let evidence = Expected(process: getpid(), room: room.id,
                                publicKey: try XCTUnwrap(host.localAdvertisement?.publicKey),
                                viewer: before.viewer, canAct: before.canAct, position: try position(guest))
        try JSONEncoder().encode(evidence).write(to: marker, options: [.atomic, .completeFileProtection])
        prepared = true
        print("Saved after one acknowledged move in process \(getpid())")
        // No leave or host background save. The last accepted move must already be durable.
    }

    @MainActor
    func testResume() async throws {
        try logAppBuild()
        let host = try session(hosting: true)
        let expected = try JSONDecoder().decode(Expected.self, from: Data(contentsOf: marker))
        guard getpid() != expected.process else { return XCTFail("Launch the second test separately") }
        let preview = try XCTUnwrap(host.savedHost())
        guard preview.id == expected.room, preview.phase == .paused else {
            return XCTFail("Unexpected saved room or phase. Kept the QA checkpoint.")
        }
        try host.restoreHost(advertise: false)
        try await until { host.localAdvertisement != nil }
        guard host.localAdvertisement?.publicKey == expected.publicKey else {
            return XCTFail("Host identity changed across processes")
        }
        let guest = try await connect(to: host)
        try await until { guest.snapshot?.phase == .playing }
        guard guest.snapshot?.roomID == expected.room, guest.snapshot?.viewer == expected.viewer,
              guest.snapshot?.canAct == expected.canAct, try position(guest) == expected.position else {
            return XCTFail("Guest did not recover the exact seat, turn and projected game")
        }
        #if canImport(BoardGames)
        XCTAssertEqual(try position(guest).moveCount, 1)
        try guest.submitBoardMove(.gomoku(.resign))
        try await until { guest.snapshot?.phase == .finished && !guest.pendingAction }
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).rematchRound())
        try await until { guest.snapshot?.canAct == true }
        XCTAssertEqual(try position(guest).firstSeat, 1)
        XCTAssertEqual(try position(guest).moveCount, 0)
        #else
        let view = try position(guest).visible
        XCTAssertEqual(view.moveCount, 1)
        let other = try XCTUnwrap(host.snapshot?.game?.visible.hand)
        XCTAssertTrue(Set(view.hand).isDisjoint(with: other))
        while host.snapshot?.phase == .playing {
            let revision = try XCTUnwrap(host.snapshot?.revision)
            try playCard(host, guest)
            try await until { !guest.pendingAction && guest.snapshot?.revision == revision + 1 }
        }
        XCTAssertEqual(guest.snapshot?.phase, .finished)
        let scores = try position(guest).visible.scores
        XCTAssertEqual(host.snapshot?.game?.visible.scores, scores)
        try host.rematch(game: XCTUnwrap(host.hostRoom?.game).nextRound())
        try await until { guest.snapshot?.phase == .playing }
        XCTAssertEqual(try position(guest).visible.scores, scores)
        XCTAssertEqual(try position(guest).visible.hand.count, 13)
        #endif
        guard try XCTUnwrap(testRun).failureCount == 0 else { return }
        guard host.leave(), try host.savedHost() == nil else {
            return XCTFail("Ending the room did not clear the host checkpoint")
        }
        try FileManager.default.removeItem(at: marker)
        print("Restored process \(expected.process) in process \(getpid()), finished and rematched")
    }

    #if canImport(CardGames)
    @MainActor
    private func playCard(_ host: Session, _ guest: Session) throws {
        let board = try XCTUnwrap(host.hostRoom?.game.board)
        let seat = try XCTUnwrap(board.turn)
        let move = try XCTUnwrap(board.view(for: seat).computerMove())
        if seat == 0 { try host.submit(move) }
        else if seat == 1 { try guest.submit(move) }
        else { try host.submitComputer(move, at: seat) }
    }
    #endif

    @MainActor
    private func until(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw NearbyRoomError.unavailable }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
