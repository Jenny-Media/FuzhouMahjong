import Foundation
import GoCore
import JunqiCore
import PlayTogetherAccess
import XCTest
@testable import BoardGames

private final class HomePracticeDefaults: UserDefaults {
    var rejectWrites = false
    override func set(_ value: Any?, forKey name: String) {
        if !rejectWrites { super.set(value, forKey: name) }
    }
}

@MainActor
final class HomePracticeTests: XCTestCase {
    private func withDefaults(_ test: (HomePracticeDefaults, BoardAccess) throws -> Void) throws {
        let suite = "HomePracticeTests." + UUID().uuidString
        let defaults = try XCTUnwrap(HomePracticeDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(defaults, BoardAccess(defaults: defaults, keychainService: nil))
    }

    func testSwitchingGamesDerivesPlayersAndOpponentsFromNewRules() throws {
        for count in [2, 3, 4, 6] {
            let rules = HomeRules(.star, players: count)
            guard case .star(let practice) = try rules.round(mode: .computer),
                  case .star(let local) = try rules.round(mode: .local) else { return XCTFail() }
            XCTAssertEqual(practice.computers, count - 1)
            XCTAssertEqual(local.humanCount, count)
            for title in [BoardTitle.go, .gomoku, .chess, .xiangqi] {
                let duel = HomeRules(title, players: count, variant: .teamOpen)
                XCTAssertEqual(duel.players, 2)
                XCTAssertEqual(try duel.round(mode: .computer, after: .star(practice)).seatCount, 2)
            }
        }
        XCTAssertEqual(HomeRules(.star, players: 5).players, 2)
    }

    func testSameDeviceJunqiNeverUsesPrivateDeployment() throws {
        for variant in JunqiVariant.allCases {
            let local = HomeRules(.junqi, variant: variant, mode: .local)
            XCTAssertEqual(local.variant, .flip)
            XCTAssertEqual(try local.round(mode: .local).advertisedTitle, "junqi.flip")
            XCTAssertEqual(HomeRules(.junqi, variant: variant, mode: .nearby).variant, variant)
            XCTAssertEqual(HomeRules(.junqi, variant: variant).players, variant.seatCount)
        }
    }

    func testReopenedLegacyPracticeGetsNoInventedTimestampAndResumeIsFree() throws {
        try withDefaults { defaults, access in
            var go = BoardTitle.go.newRound(goSize: .thirteen)
            try go.apply(.go(.play(.place(12))), by: 0)
            XCTAssertTrue(access.beginPractice(key: go.practiceKey, save: try JSONEncoder().encode(go)))
            let old = try XCTUnwrap(access.practiceLibrary.first)
            XCTAssertNil(old.playedAt)
            XCTAssertEqual(old.moves, 1)
            XCTAssertEqual(old.rules.goSize, .thirteen)
            for _ in 0..<4 {
                XCTAssertTrue(access.beginRound(BoardTitle.go.newRound(goSize: .nineteen)))
            }
            XCTAssertEqual(access.remainingPractice, 0)
            XCTAssertEqual(access.practiceLibrary.first?.rules.goSize, .nineteen)
            XCTAssertEqual(access.resumePractice(old)?.view(for: 0), go.view(for: 0))
            let reopened = BoardAccess(defaults: defaults, keychainService: nil)
            XCTAssertEqual(reopened.practiceLibrary.map(\.rules.goSize), [.thirteen, .nineteen])
            XCTAssertNotNil(reopened.practiceLibrary.first?.playedAt)
            XCTAssertEqual(reopened.remainingPractice, 0)
            let data = try XCTUnwrap(reopened.archive.saves[go.practiceKey])
            XCTAssertEqual(try JSONDecoder().decode(BoardRound.self, from: data).view(for: 0), go.view(for: 0))
        }
    }

    func testStaleUnreadableAndFinishedEntriesCannotBeResumed() throws {
        try withDefaults { _, access in
            var round = BoardTitle.gomoku.newRound()
            XCTAssertTrue(access.beginRound(round))
            let entry = try XCTUnwrap(access.practiceLibrary.first)
            try round.apply(.gomoku(.place(.init(row: 7, column: 7))), by: 0)
            XCTAssertTrue(access.recordRound(round))
            XCTAssertNil(access.resumePractice(entry))
            let updated = try XCTUnwrap(access.practiceLibrary.first)
            XCTAssertEqual(updated.moves, 1)
            try round.apply(.gomoku(.resign), by: 1)
            XCTAssertTrue(access.recordRound(round))
            XCTAssertNil(access.resumePractice(updated))
            XCTAssertTrue(access.practiceLibrary.isEmpty)
            access.savePractice(key: entry.id, save: Data([1]))
            XCTAssertNil(access.resumePractice(updated))
            XCTAssertTrue(access.practiceLibrary.isEmpty)
            XCTAssertEqual(access.remainingPractice, 4)
        }
    }

    func testFailedReplacementPreservesOldCountAndAllowance() throws {
        try withDefaults { defaults, access in
            let four = try HomeRules(.star, players: 4).round(mode: .computer)
            let two = try HomeRules(.star, players: 2).round(mode: .computer)
            XCTAssertTrue(access.beginRound(four))
            let entry = try XCTUnwrap(access.practiceEntry(HomeRules(two)))
            XCTAssertEqual(entry.rules.players, 4)
            XCTAssertFalse(access.startPractice(two, replacing: nil))
            defaults.rejectWrites = true
            XCTAssertFalse(access.startPractice(two, replacing: entry))
            XCTAssertEqual(access.remainingPractice, 4)
            XCTAssertEqual(access.practiceLibrary.first?.data, entry.data)
            defaults.rejectWrites = false
            let reopened = BoardAccess(defaults: defaults, keychainService: nil)
            XCTAssertEqual(reopened.remainingPractice, 4)
            XCTAssertEqual(reopened.resumePractice(entry)?.seatCount, 4)
            XCTAssertFalse(reopened.startPractice(two, replacing: entry))
            let latest = try XCTUnwrap(reopened.practiceLibrary.first)
            XCTAssertTrue(reopened.startPractice(two, replacing: latest))
            XCTAssertEqual(reopened.practiceLibrary.map(\.rules.players), [2])
            XCTAssertNil(reopened.resumePractice(entry))
            XCTAssertEqual(reopened.remainingPractice, 3)
        }
    }

    func testDamagedSaveRequiresExplicitReplacementAndSurvivesWriteFailure() throws {
        try withDefaults { defaults, access in
            let game = BoardTitle.chess.newRound()
            XCTAssertTrue(access.beginRound(game))
            access.savePractice(key: game.practiceKey, save: Data([1]))
            let damaged = try XCTUnwrap(access.practiceEntry(HomeRules(game)))
            XCTAssertNil(damaged.game)
            XCTAssertFalse(access.startPractice(game, replacing: nil))
            defaults.rejectWrites = true
            XCTAssertFalse(access.startPractice(game, replacing: damaged))
            XCTAssertEqual(access.archive.saves[game.practiceKey], damaged.data)
            XCTAssertEqual(access.remainingPractice, 4)
            defaults.rejectWrites = false
            XCTAssertTrue(access.startPractice(game, replacing: damaged))
            XCTAssertEqual(access.remainingPractice, 3)
            XCTAssertNotNil(access.practice(.chess))
        }
    }

    func testMissingUnderlyingArchiveDoesNotReopenStaleCard() throws {
        try withDefaults { defaults, access in
            XCTAssertTrue(access.beginRound(BoardTitle.chess.newRound()))
            let entry = try XCTUnwrap(access.practiceLibrary.first)
            defaults.removeObject(forKey: BoardAccess.archiveKey)
            XCTAssertNil(access.resumePractice(entry))
            XCTAssertNil(defaults.data(forKey: BoardAccess.archiveKey))
            XCTAssertEqual(access.remainingPractice, 4)
        }
    }
}
