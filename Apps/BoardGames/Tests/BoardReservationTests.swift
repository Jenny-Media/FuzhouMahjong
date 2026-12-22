import Network
import PlayTogetherKit
import PlayTogetherUI
import XCTest
@testable import BoardGames

final class BoardReservationTests: XCTestCase {
    func testSelectedGameGroupsAllSizesFirstWithoutHidingOtherRooms() throws {
        let service = BoardInvite.service
        let rooms = try ["room.chess", "room.go.19", "room.gomoku", "room.go.9"].map { game in
            let record = service.record(id: UUID(), name: game, publicKey: Data(repeating: 1, count: 32),
                                        metadata: ["game": game, "phase": "lobby", "join": "open"])
            return try XCTUnwrap(service.advertisement(from: record, endpoint: .hostPort(host: "127.0.0.1", port: 1234)))
        }
        let (preferred, others) = BoardJoinRequest.browse(.go).groups(rooms)
        XCTAssertEqual(preferred.map(\.id), [rooms[1].id, rooms[3].id])
        XCTAssertEqual(others.map(\.id), [rooms[0].id, rooms[2].id])
        XCTAssertEqual(BoardJoinRequest.browse(nil).groups(rooms).others.map(\.id), rooms.map(\.id))
        XCTAssertEqual(BoardJoinRequest.browse(.junqi).groups(rooms).others.map(\.id), rooms.map(\.id))
    }

    func testReturningOnlyRequiresLiveConfirmationInAdditionToLocalHistory() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var room = try GameRoom<BoardGroup>.gathering(BoardTitle.chess.newRound(), host: "A")
        let service = BoardInvite.service
        let key = Data(repeating: 1, count: 32)
        let token = try BoardReservation.token(room: room.id, hostKey: key, directory: folder)
        let record = service.record(id: room.id, name: "A", publicKey: key,
                                    metadata: ["game": "room.chess", "phase": "lobby", "join": "returning"])
        let ad = try XCTUnwrap(service.advertisement(from: record, endpoint: .hostPort(host: "127.0.0.1", port: 1234)))
        XCTAssertTrue(NearbySeatHistory.board.canSwitch(to: ad, directory: folder))
        XCTAssertFalse(BoardJoinPreview(ad, seat: nil).permits(ad, directory: folder))
        let connection = UUID()
        try room.join(name: "A", token: token, connection: connection)
        XCTAssertFalse(BoardJoinPreview(ad, seat: room.seats[1]).permits(ad, directory: folder))
        room.disconnect(connection)
        XCTAssertTrue(BoardJoinPreview(ad, seat: room.seats[1]).permits(ad, directory: folder))
    }

    func testInvitationChecksExactRoomAndHostWithoutCreatingOrReorderingSeats() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = NearbySeatHistory.board
        let id = UUID(), key = Data(repeating: 1, count: 32)
        func destination(_ admission: RoomAdmission?) throws -> NearbyService.Advertisement {
            let service = BoardInvite.service
            let record = service.record(id: id, name: "B", publicKey: key,
                                        metadata: admission.map { ["join": $0.rawValue] } ?? [:])
            return try XCTUnwrap(service.advertisement(from: record, endpoint: .hostPort(host: "127.0.0.1", port: 1234)))
        }
        let returning = try destination(.returning)
        for status: RoomAdmission? in [.open, .replacement, nil] {
            XCTAssertTrue(history.canSwitch(to: try destination(status), directory: folder))
        }
        XCTAssertFalse(history.canSwitch(to: returning, directory: folder))
        XCTAssertThrowsError(try history.token(for: returning, directory: folder))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))

        _ = try BoardReservation.token(room: id, hostKey: Data(repeating: 2, count: 32), directory: folder)
        _ = try BoardReservation.token(room: UUID(), hostKey: key, directory: folder)
        XCTAssertFalse(history.canSwitch(to: returning, directory: folder))
        let original = try BoardReservation.token(room: id, hostKey: key, directory: folder)
        _ = try BoardReservation.token(room: UUID(), hostKey: key, directory: folder)
        let file = folder.appending(path: "board-seats-v1.json")
        let saved = try Data(contentsOf: file)
        XCTAssertTrue(history.canSwitch(to: returning, directory: folder))
        XCTAssertFalse(history.canSwitch(to: try destination(.full), directory: folder))
        XCTAssertFalse(NearbySeatHistory.card.canSwitch(to: returning, directory: folder))
        XCTAssertEqual(try history.token(for: returning, directory: folder), original)
        XCTAssertEqual(try Data(contentsOf: file), saved)

        // A second check on tap must fail if the history is no longer readable.
        try Data("[".utf8).write(to: file)
        XCTAssertFalse(history.canSwitch(to: returning, directory: folder))
        XCTAssertEqual(try Data(contentsOf: file), Data("[".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [file.lastPathComponent])
    }

    func testDamagedSeatsPreserveValidReservationsAndBackUpTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "board-seats-v1.json")
        let room = UUID(), original = UUID()
        let mixed = Data("""
        [null, {"room":"\(room)","token":"\(original)","hostKey":"AQ=="}, {"token":"?"}]
        """.utf8)
        let truncated = Data("[{".utf8)
        for damaged in [mixed, truncated] {
            try damaged.write(to: file)
            let token = try BoardReservation.token(room: room, hostKey: Data([1]), directory: folder)
            if damaged == mixed { XCTAssertEqual(token, original) }
            let other = try BoardReservation.token(room: UUID(), hostKey: Data([1]), directory: folder)
            XCTAssertNotEqual(other, token)
            XCTAssertEqual(try BoardReservation.token(room: room, hostKey: Data([1]), directory: folder), token)
        }
        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("board-seats-unreadable-") }
        XCTAssertEqual(backups.count, 2)
        XCTAssertEqual(Set(try backups.map { try Data(contentsOf: $0) }), [mixed, truncated])
    }

    func testReadErrorDoesNotReplaceHistory() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "board-seats-v1.json")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        XCTAssertThrowsError(try BoardReservation.token(room: UUID(), hostKey: Data([1]), directory: folder))
        XCTAssertTrue(try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true)
    }

    func testFailedJoinElsewhereDoesNotReplaceThePreviousSeat() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = UUID()
        let token = try BoardReservation.token(room: first, hostKey: Data([1]), directory: folder)
        XCTAssertNotEqual(token, try BoardReservation.token(room: UUID(), hostKey: Data([1]), directory: folder))
        XCTAssertNotEqual(token, try BoardReservation.token(room: first, hostKey: Data([2]), directory: folder))
        XCTAssertEqual(token, try BoardReservation.token(room: first, hostKey: Data([1]), directory: folder))
    }

    func testNicknameFitsBothTheAdvertisementAndJoin() {
        let family = "👨‍👩‍👧‍👦"
        let trimmed = BoardNickname.clean("   " + String(repeating: family, count: 18))
        XCTAssertEqual(trimmed, String(repeating: family, count: 240 / family.utf8.count))
        XCTAssertEqual(BoardNickname.clean(String(repeating: "棋", count: 25)).count, 18)
        XCTAssertFalse(BoardNickname.clean("   ").isEmpty)
    }
}
