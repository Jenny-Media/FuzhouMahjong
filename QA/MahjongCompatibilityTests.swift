import Foundation
import FuzhouCore
@testable import FuzhouNearby
import Network
import XCTest

/// Injected into each temporary package by check_mahjong_compatibility.py.
/// Files stand in for Bonjour discovery and coordinate the disconnect. All
/// player, game and seat recovery messages go over the two real TCP sessions.
final class MahjongCompatibilityTests: XCTestCase {
    private struct Advertisement: Codable {
        let service: String
        let port: UInt16
        let fields: [String: String]
    }

    @MainActor
    func testMixedVersions() async throws {
        let env = ProcessInfo.processInfo.environment
        let exchange = URL(fileURLWithPath: try XCTUnwrap(env["MAHJONG_EXCHANGE"]), isDirectory: true)
        switch env["MAHJONG_ROLE"] {
        case "host": try await runHost(exchange)
        case "guest": try await runGuest(exchange)
        default: XCTFail("Expected a host or guest")
        }
    }

    @MainActor
    private func runHost(_ exchange: URL) async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "Host", ruleset: .pureSuit)
        try await until("host listens") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        guard case .hostPort(_, let port) = room.endpoint else { return XCTFail("Missing loopback port") }
        let record = NearbySession.roomTXTRecord(id: room.id, name: room.name, publicKey: room.publicKey,
                                                 ruleset: room.advertisedRuleset)
        let ad = Advertisement(service: NearbySession.service, port: port.rawValue, fields: record.dictionary)
        try JSONEncoder().encode(ad).write(to: exchange.appending(path: "room"), options: .atomic)

        try await until("guest joins the lobby") { host.canStart }
        let players = host.players
        XCTAssertEqual(players.map(\.name), ["Host", "Guest"])
        XCTAssertEqual(players.map(\.seat), [.east, .south])
        host.startMatch()
        let deal = try XCTUnwrap(host.table)
        try await until("host pauses after the guest disconnects") { host.paused }
        XCTAssertEqual(host.players.filter { !$0.connected }.map(\.seat), [.south])
        try Data().write(to: exchange.appending(path: "paused"))

        try await until("same seat reconnects") { !host.paused }
        XCTAssertEqual(host.players, players)
        XCTAssertEqual(host.table, deal)
        try Data().write(to: exchange.appending(path: "rejoined"))
        // Keep the host process alive until its reply has reached the guest.
        try await until("guest explicitly releases the seat") {
            host.players.count == 1 && FileManager.default.fileExists(atPath: exchange.appending(path: "released").path)
        }
    }

    @MainActor
    private func runGuest(_ exchange: URL) async throws {
        let file = exchange.appending(path: "room")
        try await until("room advertised") { FileManager.default.fileExists(atPath: file.path) }
        let ad = try JSONDecoder().decode(Advertisement.self, from: Data(contentsOf: file))
        XCTAssertEqual(ad.service, NearbySession.service)
        let port = try XCTUnwrap(NWEndpoint.Port(rawValue: ad.port))
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: port)
        let room = try XCTUnwrap(NearbySession.discoveredRoom(from: NWTXTRecord(ad.fields), endpoint: endpoint))
        XCTAssertEqual(room.advertisedRuleset, .pureSuit)

        let seat = exchange.appending(path: "guest/seat.json")
        let original = NearbySession(loopback: true, seatFile: seat)
        original.join(room, name: "Guest")
        try await until("guest receives the deal") { original.connected && original.table != nil }
        let deal = try XCTUnwrap(original.table)
        XCTAssertEqual(deal.viewer, .south)
        XCTAssertEqual(deal.hand.count, FuzhouRuleset.pureSuit.rackSize)
        original.setBackgrounded(true)
        try await until("host observes the disconnect") {
            !original.connected && FileManager.default.fileExists(atPath: exchange.appending(path: "paused").path)
        }

        // A fresh session must recover using only the seat saved by this version.
        let reopened = NearbySession(loopback: true, seatFile: seat)
        defer { reopened.setBackgrounded(true) }
        reopened.discoveredRoomsChanged([room.id: room])
        reopened.resumeLastRoom()
        try await until("guest receives the resumed table") {
            reopened.connected && !reopened.paused && reopened.table != nil &&
                FileManager.default.fileExists(atPath: exchange.appending(path: "rejoined").path)
        }
        XCTAssertEqual(reopened.roomID, room.id)
        XCTAssertEqual(reopened.table, deal)
        reopened.leave()
        try await until("host confirms the release") { !reopened.isInRoom && reopened.lastRoomName == nil }
        try Data().write(to: exchange.appending(path: "released"))
    }

    private enum Failure: Error { case timeout(String) }

    @MainActor
    private func until(_ phase: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw Failure.timeout(phase) }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}
