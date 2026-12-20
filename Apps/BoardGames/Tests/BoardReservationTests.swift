import XCTest
@testable import BoardGames

final class BoardReservationTests: XCTestCase {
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
