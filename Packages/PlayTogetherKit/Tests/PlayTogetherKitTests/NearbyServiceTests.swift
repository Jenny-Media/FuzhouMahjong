import Foundation
import Network
import PlayTogetherKit
import XCTest

final class NearbyServiceTests: XCTestCase {
    private let mahjong = NearbyService(type: "_fuzhou._tcp", inviteScheme: "fuzhou-mahjong",
                                        inviteHosts: ["join", "join-regional"], supportedVersions: ["1", "2"])
    private let boards = NearbyService(type: "_boards._tcp", inviteScheme: "board-games")

    func testDifferentAppsAndVersionsDoNotShareBonjourRooms() throws {
        let id = UUID()
        let key = Data(repeating: 1, count: 32)
        let endpoint = NWEndpoint.service(name: id.uuidString, type: "_boards._tcp.", domain: "local.", interface: nil)
        let record = boards.record(id: id, name: "Family", publicKey: key, metadata: ["game": "gomoku"])
        let ad = try XCTUnwrap(boards.advertisement(from: record, endpoint: endpoint))
        XCTAssertEqual(ad.id, id)
        XCTAssertEqual(ad.record["game"], "gomoku")
        XCTAssertEqual(ad.publicKey, key)
        XCTAssertNil(mahjong.advertisement(from: record, endpoint: endpoint))

        let other = NWEndpoint.service(name: id.uuidString, type: "_fuzhou._tcp", domain: "local.", interface: nil)
        let regional = mahjong.record(id: id, name: "Family", publicKey: key, version: "2")
        XCTAssertNotNil(mahjong.advertisement(from: regional, endpoint: other))
        XCTAssertNil(boards.advertisement(from: regional, endpoint: other))
        let future = mahjong.record(id: id, name: "Family", publicKey: key, version: "3")
        XCTAssertNil(mahjong.advertisement(from: future, endpoint: other))
    }

    func testInvitesStayInsideTheirAppAndRegisteredQAScheme() throws {
        let id = UUID()
        let address = try XCTUnwrap(boards.invitation(for: id))
        XCTAssertEqual(address.absoluteString, "board-games://join/\(id.uuidString)")
        XCTAssertEqual(boards.roomID(from: address), id)
        XCTAssertNil(mahjong.roomID(from: address))
        for host in ["join", "join-regional"] {
            let invite = try XCTUnwrap(mahjong.invitation(for: id, host: host))
            XCTAssertEqual(mahjong.roomID(from: invite), id)
            XCTAssertNil(boards.roomID(from: invite))
        }
        let qa = try XCTUnwrap(URL(string: "board-games.QA://join/\(id.uuidString)"))
        XCTAssertNil(boards.roomID(from: qa))
        XCTAssertEqual(boards.roomID(from: qa, registeredScheme: "board-games.QA"), id)
        for bad in ["join/\(id)?guest", "join/\(id)/", "join/\(id)#fragment", "join:42/\(id)", "user@join/\(id)",
                    "join-regional/\(id)", "join/invalid"] {
            XCTAssertNil(boards.roomID(from: try XCTUnwrap(URL(string: "board-games://" + bad))))
        }
    }

    func testShortCodesRequireAUniqueMatch() throws {
        struct Room: Identifiable { let id: UUID }
        let first = Room(id: try XCTUnwrap(UUID(uuidString: "ABCD1234-0000-0000-0000-000000000001")))
        let second = Room(id: try XCTUnwrap(UUID(uuidString: "ABCD9876-0000-0000-0000-000000000002")))
        XCTAssertEqual(NearbyService.shortCode(for: first.id), "ABCD")
        XCTAssertEqual(NearbyService.room(for: " abcd ", in: [first])?.id, first.id)
        XCTAssertNil(NearbyService.room(for: "ABCD", in: [first, second]))
        XCTAssertNil(NearbyService.room(for: "ABC", in: [first]))
    }
}
