import XCTest
@testable import BoardGames

final class BoardReservationTests: XCTestCase {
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
