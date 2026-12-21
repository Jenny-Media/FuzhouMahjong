import Foundation
import XCTest
@testable import FuzhouAccess

final class AccessTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }

    func testTrialWindowIsExactlyFourteenDaysAndLifetimeDoesNotExpire() {
        let trial = LicenseState(trialStart: start)
        XCTAssertEqual(trial.tier(at: start.addingTimeInterval(-1)), .free)
        XCTAssertNotEqual(trial.tier(at: start), .free)
        XCTAssertNotEqual(trial.tier(at: start.addingTimeInterval(14 * 86_400 - 1)), .free)
        XCTAssertEqual(trial.tier(at: start.addingTimeInterval(14 * 86_400)), .free)
        XCTAssertEqual(LicenseState(lifetime: true).tier(at: start.addingTimeInterval(50 * 365 * 86_400)), .lifetime)
    }
    func testTwoHandsShareOneAllowanceAcrossSaveSlotsAndBlockedRestartPreservesSave() throws {
        var archive = PlayArchive()
        let first = SoloSave(match: Data("first".utf8))
        let second = SoloSave(match: Data("second".utf8))
        XCTAssertTrue(archive.beginHand(key: "main", save: first, license: .init(), at: start, calendar: calendar))
        XCTAssertTrue(archive.beginHand(key: "second", save: second, license: .init(), at: start, calendar: calendar))
        XCTAssertFalse(archive.beginHand(key: "main", save: second, license: .init(), at: start, calendar: calendar))
        XCTAssertEqual(archive.saves["main"], first)
        let restored = try JSONDecoder().decode(PlayArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertEqual(restored.remaining, 0)
        XCTAssertEqual(restored.saves["main"]?.handID, first.handID)
    }
    func testLocalMidnightResetsAndClockRollbackCannotAddHands() {
        var archive = PlayArchive()
        let midnight = calendar.startOfDay(for: start)
        let before = midnight.addingTimeInterval(-1)
        for _ in 0..<2 { XCTAssertTrue(archive.beginHand(key: "main", save: .init(match: Data()), license: .init(), at: before, calendar: calendar)) }
        XCTAssertEqual(archive.remaining, 0)
        _ = archive.observe(midnight, calendar: calendar)
        XCTAssertEqual(archive.remaining, 2)
        XCTAssertTrue(archive.beginHand(key: "main", save: .init(match: Data()), license: .init(), at: midnight, calendar: calendar))
        _ = archive.observe(before, calendar: calendar)
        XCTAssertEqual(archive.remaining, 1)
        XCTAssertEqual(archive.lastSeen, midnight)
    }
    func testTrialAndPaidHandsDoNotConsumeFreeAllowance() {
        var archive = PlayArchive()
        for _ in 0..<4 {
            XCTAssertTrue(archive.beginHand(key: "main", save: .init(match: Data()), license: .init(trialStart: start), at: start, calendar: calendar))
        }
        XCTAssertEqual(archive.remaining, 2)
        _ = archive.beginHand(key: "main", save: .init(match: Data()), license: .init(lifetime: true), at: start, calendar: calendar)
        XCTAssertEqual(archive.remaining, 2)
        _ = archive.observe(start.addingTimeInterval(14 * 86_400), calendar: calendar)
        XCTAssertTrue(archive.beginHand(key: "main", save: .init(match: Data()), license: .init(trialStart: start), at: start.addingTimeInterval(14 * 86_400), calendar: calendar))
        XCTAssertEqual(archive.remaining, 1)
    }
    func testTravelWestDoesNotResetTheSameAllowance() {
        var archive = PlayArchive()
        let date = calendar.startOfDay(for: start).addingTimeInterval(3_600)
        _ = archive.beginHand(key: "main", save: .init(match: Data()), license: .init(), at: date, calendar: calendar)
        var west = calendar; west.timeZone = TimeZone(secondsFromGMT: -10 * 3_600)!
        _ = archive.observe(date, calendar: west)
        XCTAssertEqual(archive.remaining, 1)
    }
    func testDaylightSavingResetUsesCalendarMidnight() {
        var c = calendar; c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let date = c.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        var archive = PlayArchive()
        _ = archive.beginHand(key: "main", save: .init(match: Data()), license: .init(), at: date, calendar: c)
        _ = archive.observe(c.date(byAdding: .day, value: 1, to: date)!, calendar: c)
        XCTAssertEqual(archive.remaining, 2)
    }
    func testRestoringTrialCannotStartItAgain() {
        var archive = PlayArchive()
        archive.recordTrialStart(start)
        archive.recordTrialStart(start.addingTimeInterval(86_400))
        XCTAssertEqual(archive.firstTrialStart, start)
    }

    func testRestoringEachOriginalTrialTransactionUsesItsOwnEarliestDate() throws {
        var archive = PlayArchive()
        archive.selectTrial((11, start))
        let later = start.addingTimeInterval(30 * 86_400)
        archive.selectTrial((22, later))
        XCTAssertEqual(archive.firstTrialStart, later)
        archive.selectTrial(nil)
        XCTAssertNil(archive.firstTrialStart)
        var restored = try JSONDecoder().decode(PlayArchive.self, from: JSONEncoder().encode(archive))
        restored.selectTrial((11, later))
        XCTAssertEqual(restored.firstTrialStart, start)
        restored.selectTrial((22, later.addingTimeInterval(86_400)))
        XCTAssertEqual(restored.firstTrialStart, later)
    }

    @MainActor func testIdleClockTicksDoNotRewriteTheSavedHandAndSurviveClockRollback() throws {
        let name = "FuzhouAccessTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let calendar = self.calendar
        var date = calendar.startOfDay(for: start).addingTimeInterval(60)
        let access = GameAccess(defaults: defaults, keychainService: nil, now: { date }, calendar: { calendar })
        XCTAssertTrue(access.beginSoloHand(key: "table", match: Data(repeating: 42, count: 4096)))
        let hand = try XCTUnwrap(access.soloSave(key: "table"))
        var lastData = try XCTUnwrap(defaults.data(forKey: GameAccess.archiveKey))
        var rewrites = 0
        for _ in 0..<120 {
            date.addTimeInterval(30)
            access.refreshClock()
            let saved = try XCTUnwrap(defaults.data(forKey: GameAccess.archiveKey))
            if saved != lastData { rewrites += 1 }
            lastData = saved
        }
        XCTAssertEqual(rewrites, 0, "An idle hour should leave the full game archive unchanged.")
        let checkpoint = date
        date.addTimeInterval(-86_400)
        let reopened = GameAccess(defaults: defaults, keychainService: nil, now: { date }, calendar: { calendar })
        XCTAssertEqual(reopened.clock, checkpoint)
        XCTAssertEqual(reopened.soloSave(key: "table"), hand)
        XCTAssertEqual(reopened.remainingSoloHands, 1)
        date = calendar.startOfDay(for: checkpoint).addingTimeInterval(86_400)
        reopened.refreshClock()
        XCTAssertEqual(reopened.remainingSoloHands, 2)
    }

    @MainActor func testShippingV1ArchiveSurvivesUpgradeAndRelaunch() throws {
        // Keep the 2c20e23 wire format independent of today's Codable implementations.
        // Match payloads are opaque bytes here. FuzhouCore owns their contents.
        let fixture = """
        {
          "saves": {
            "solo-match.v2": {
              "match": "Zmlyc3Q=", "rackOrder": [2, 1],
              "handID": "AAD0F678-A6E0-41D2-A23F-74DD219B0051"
            },
            "solo-match.second.v1": {
              "match": "c2Vjb25k", "rackOrder": [4, 3],
              "handID": "1D1B25D1-1773-4188-95C3-9CEE831F01B4"
            }
          },
          "lastSeen": 800000000, "usageDay": "2026-05-09", "used": 2,
          "firstTrialStart": 794000000,
          "trialStartsByOriginalID": {"11": 793000000, "22": 794000000}
        }
        """
        let name = "FuzhouAccessTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data(fixture.utf8), forKey: "play-access.archive.v1")
        // A stale pre-archive save must never replace the newer hand.
        defaults.set(Data("stale".utf8), forKey: "solo-match.v2")
        let expected = [
            "solo-match.v2": SoloSave(match: Data("first".utf8), rackOrder: [2, 1],
                                       handID: try XCTUnwrap(UUID(uuidString: "AAD0F678-A6E0-41D2-A23F-74DD219B0051"))),
            "solo-match.second.v1": SoloSave(match: Data("second".utf8), rackOrder: [4, 3],
                                              handID: try XCTUnwrap(UUID(uuidString: "1D1B25D1-1773-4188-95C3-9CEE831F01B4")))
        ]
        let lastSeen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let calendar = self.calendar
        // The first launch persists a fresh encoding. Read it back with the clock rolled back.
        for _ in 0..<2 {
            let access = GameAccess(defaults: defaults, keychainService: nil,
                                    now: { lastSeen.addingTimeInterval(-86_400) }, calendar: { calendar })
            XCTAssertEqual(access.archive.saves, expected)
            XCTAssertEqual(access.clock, lastSeen)
            XCTAssertEqual(access.archive.usageDay, "2026-05-09")
            XCTAssertEqual(access.remainingSoloHands, 0)
            XCTAssertFalse(access.canBeginSoloHand)
            XCTAssertFalse(access.canHost)
            var archive = access.archive
            XCTAssertEqual(archive.firstTrialStart, Date(timeIntervalSinceReferenceDate: 794_000_000))
            archive.selectTrial((11, lastSeen))
            XCTAssertEqual(archive.firstTrialStart, Date(timeIntervalSinceReferenceDate: 793_000_000))
            archive.selectTrial((22, lastSeen))
            XCTAssertEqual(archive.firstTrialStart, Date(timeIntervalSinceReferenceDate: 794_000_000))
        }
    }

    @MainActor func testMigrationResumesWithoutChargingAndNewHandPersistsWithAllowance() throws {
        let name = "FuzhouAccessTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("saved".utf8), forKey: "solo-match.v2")
        defaults.set([2, 1], forKey: "solo-match.v2.rack-order")
        let access = GameAccess(defaults: defaults, keychainService: nil, now: { self.start })
        XCTAssertEqual(access.remainingSoloHands, 2)
        XCTAssertEqual(access.soloSave(key: "solo-match.v2")?.rackOrder, [2, 1])
        XCTAssertTrue(access.beginSoloHand(key: "solo-match.second.v1", match: Data("new".utf8)))
        access.saveSolo(key: "solo-match.second.v1", match: Data("move".utf8), rackOrder: [4, 3])
        let reopened = GameAccess(defaults: defaults, keychainService: nil, now: { self.start })
        XCTAssertEqual(reopened.remainingSoloHands, 1)
        XCTAssertEqual(reopened.soloSave(key: "solo-match.second.v1")?.match, Data("move".utf8))
        XCTAssertEqual(reopened.soloSave(key: "solo-match.second.v1")?.rackOrder, [4, 3])
        XCTAssertFalse(reopened.authorizeHosting())
    }

    @MainActor func testRetainingAMigratedSavePreservesItsHandAndAllowance() throws {
        let name = "FuzhouAccessTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let access = GameAccess(defaults: defaults, keychainService: nil, now: { self.start })
        XCTAssertTrue(access.beginSoloHand(key: SoloSaveSlot.first.rawValue, match: Data("first".utf8)))
        XCTAssertTrue(access.beginSoloHand(key: SoloSaveSlot.second.rawValue, match: Data("second".utf8)))
        let selected = try XCTUnwrap(access.soloSave(key: SoloSaveSlot.second.rawValue))
        let remaining = access.remainingSoloHands
        let settled = Data("settled".utf8)
        XCTAssertTrue(access.retainSoloSave(.second, replacingWith: (match: settled, rackOrder: nil)))

        let reopened = GameAccess(defaults: defaults, keychainService: nil, now: { self.start })
        let retained = try XCTUnwrap(reopened.soloSave(key: SoloSaveSlot.first.rawValue))
        XCTAssertEqual(retained.match, settled)
        XCTAssertEqual(retained.handID, selected.handID)
        XCTAssertNil(reopened.soloSave(key: SoloSaveSlot.second.rawValue))
        XCTAssertEqual(reopened.remainingSoloHands, remaining)
    }
}
