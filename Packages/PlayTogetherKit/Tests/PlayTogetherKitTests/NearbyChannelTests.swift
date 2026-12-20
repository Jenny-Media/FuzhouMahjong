import CryptoKit
import Foundation
import Network
import PlayTogetherKit
import XCTest

final class NearbyChannelTests: XCTestCase {
    @MainActor
    func testRejectedFramesCloseOnceAndFurtherSendsFail() async {
        for invalid in [Data(), Data(repeating: 0, count: 512 * 1024 + 1)] {
            let wire = NearbyWire(NWConnection(host: "127.0.0.1", port: 12345, using: .tcp))
            var closures = 0
            wire.ended = { _ in closures += 1 }
            XCTAssertFalse(wire.send(invalid))
            XCTAssertEqual(closures, 1)
            XCTAssertFalse(wire.send(Data([1])))
            XCTAssertEqual(closures, 1)
        }
    }

    @MainActor
    func testEncryptedFrameLimitAndClosedChannelReturnFalse() async throws {
        let listener = NearbyListener()
        let key = Curve25519.KeyAgreement.PrivateKey()
        let room = UUID()
        var host: NearbyChannel?
        var ready = false
        var received: Data?
        defer { host?.close(); listener.cancel() }
        try listener.start(service: NearbyService(type: "_boards._tcp", inviteScheme: "board-games"),
                           room: room, key: key, advertisement: nil, stateChanged: { state in
            if case .ready = state { ready = true }
        }, accept: { channel in
            host = channel
            channel.received = { channel, data in
                channel.accepted()
                received = data
            }
            channel.start()
        })
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let port = try XCTUnwrap(listener.port)
        let guest = try NearbyChannel(connectingTo: .hostPort(host: "127.0.0.1", port: port),
                                      room: room, hostKey: key.publicKey.rawRepresentation)
        defer { guest.close() }
        var closed = false
        guest.ended = { _ in closed = true }
        guest.opened = { channel in
            XCTAssertTrue(channel.send("hello"))
        }
        guest.start()
        while received == nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(try JSONDecoder().decode(String.self, from: XCTUnwrap(received)), "hello")
        guest.accepted()

        // The JSON string including quotes fits exactly. Its encrypted frame is larger.
        let payload = String(repeating: "a", count: 512 * 1024 - 2)
        XCTAssertFalse(guest.send(payload))
        XCTAssertTrue(closed)
        XCTAssertFalse(guest.send("already closed"))
        host?.finishSending()
        XCTAssertEqual(host?.send("after final frame"), false)
    }
}
