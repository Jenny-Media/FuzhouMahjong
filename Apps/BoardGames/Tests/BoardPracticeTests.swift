import Foundation
import PlayTogetherAccess
import XCTest
@testable import BoardGames

final class BoardPracticeTests: XCTestCase {
    @MainActor
    func testComputerGameSurvivesLaunchAndDoesNotChargeForReopening() throws {
        let suite = "BoardPracticeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = BoardAccess(defaults: defaults, keychainService: nil)
        var game = BoardTitle.gomoku.newRound()
        XCTAssertTrue(access.beginRound(game))
        try game.apply(.gomoku(.place(.init(row: 7, column: 7))), by: 0)
        access.recordRound(game)
        let reopened = BoardAccess(defaults: defaults, keychainService: nil)
        XCTAssertEqual(reopened.practice(.gomoku)?.view(for: 0), game.view(for: 0))
        XCTAssertEqual(reopened.remainingPractice, 1)
        try game.apply(.gomoku(.resign), by: 1)
        reopened.recordRound(game)
        XCTAssertNil(reopened.practice(.gomoku))
        let rematch = try game.nextRound()
        XCTAssertTrue(reopened.beginRound(rematch))
        XCTAssertFalse(reopened.beginRound(BoardTitle.gomoku.newRound()))
        XCTAssertEqual(reopened.practice(.gomoku)?.view(for: 0).firstSeat, 1)
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertTrue(reopened.canJoin)
        XCTAssertFalse(reopened.authorizeHosting())
    }
}
