import Foundation
import PlayTogetherAccess
import XCTest
@testable import BoardGames

final class BoardPracticeTests: XCTestCase {
    @MainActor
    func testFiveFreeStartsResetOnTheNextLocalDayWithoutLosingSaves() throws {
        let suite = "BoardPracticeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = Calendar.current.startOfDay(for: Date())
        let access = BoardAccess(defaults: defaults, keychainService: nil, now: { now })
        for title in BoardTitle.allCases.prefix(5) { XCTAssertTrue(access.beginRound(title.newRound())) }
        let saved = try XCTUnwrap(access.practiceLibrary.first)
        XCTAssertFalse(access.beginRound(BoardTitle.go.newRound()))
        XCTAssertNotNil(access.resumePractice(saved))
        XCTAssertEqual(access.remainingPractice, 0)
        now = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: now))
        access.refreshClock()
        XCTAssertEqual(access.remainingPractice, 5)
        XCTAssertTrue(access.beginRound(BoardTitle.go.newRound()))
        XCTAssertEqual(access.remainingPractice, 4)
        XCTAssertNotNil(access.practice(.gomoku))
    }

    @MainActor
    func testMalformedEntryKeepsOtherPracticeGamesAndCurrentAllowance() throws {
        let suite = "BoardPracticeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func load() -> BoardAccess { BoardAccess(defaults: defaults, keychainService: nil) }
        let access = load()
        let game = BoardTitle.gomoku.newRound()
        XCTAssertTrue(access.beginRound(game))
        let raw = try XCTUnwrap(defaults.data(forKey: BoardAccess.archiveKey))
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var saves = try XCTUnwrap(archive["saves"] as? [String: Any])
        saves["chess.v1"] = "***"
        saves["star.v1"] = NSNull()
        archive["saves"] = saves
        let damaged = try JSONSerialization.data(withJSONObject: archive)
        defaults.set(damaged, forKey: BoardAccess.archiveKey)
        for _ in 0..<2 {
            let reopened = load()
            XCTAssertEqual(reopened.remainingPractice, 4)
            XCTAssertEqual(reopened.practice(.gomoku)?.view(for: 0), game.view(for: 0))
            for title in [BoardTitle.chess, .star] {
                guard case .unreadable = reopened.practiceState(title) else { return XCTFail("Lost damaged entry") }
            }
            XCTAssertEqual(defaults.data(forKey: BoardAccess.archiveKey + ".unreadable"), damaged)
        }
    }

    @MainActor
    func testDamagedPracticeRequiresAnExplicitNewGameBeforeSpendingAllowance() throws {
        let suite = "BoardPracticeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func load() -> BoardAccess { BoardAccess(defaults: defaults, keychainService: nil) }
        let access = load()
        let broken = Data([1, 2])
        XCTAssertTrue(access.beginRound(BoardTitle.gomoku.newRound()))
        access.savePractice(key: "gomoku.v1", save: broken)
        let reopened = load()
        guard case .unreadable = reopened.practiceState(.gomoku) else { return XCTFail("Lost damaged save") }
        guard case .fresh = reopened.practiceState(.star) else { return XCTFail("Blocked unrelated game") }
        XCTAssertEqual(load().archive.saves["gomoku.v1"], broken)
        XCTAssertEqual(load().remainingPractice, 4)

        defaults.set(broken, forKey: BoardAccess.archiveKey)
        for _ in 0..<2 {
            guard case .unreadable = load().practiceState(.chess) else { return XCTFail("Lost damaged archive") }
        }
        XCTAssertTrue(load().beginRound(BoardTitle.chess.newRound()))
        XCTAssertNotNil(load().practice(.chess))
        guard case .fresh = load().practiceState(.star) else { return XCTFail("Already confirmed replacement") }
        XCTAssertEqual(defaults.data(forKey: BoardAccess.archiveKey + ".unreadable"), broken)
    }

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
        XCTAssertEqual(reopened.remainingPractice, 4)
        try game.apply(.gomoku(.resign), by: 1)
        reopened.recordRound(game)
        XCTAssertNil(reopened.practice(.gomoku))
        for title in [BoardTitle.star, .chess, .go] {
            XCTAssertTrue(reopened.beginRound(title.newRound()))
        }
        let rematch = try game.nextRound()
        XCTAssertTrue(reopened.beginRound(rematch))
        XCTAssertFalse(reopened.beginRound(BoardTitle.gomoku.newRound()))
        XCTAssertEqual(reopened.practice(.gomoku)?.view(for: 0).firstSeat, 1)
        XCTAssertEqual(reopened.remainingPractice, 0)
        XCTAssertTrue(reopened.canJoin)
        XCTAssertFalse(reopened.authorizeHosting())
    }
}
