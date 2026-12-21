import PlayTogetherUI
import XCTest
@testable import BoardGames

final class BoardNicknameTests: XCTestCase {
    func testFirstNameUsesAppLanguageOnceAndPreservesOtherGames() throws {
        let domain = "BoardNicknameTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("麻将", forKey: "nearby.nickname")
        defaults.set("纸牌", forKey: "card.nickname")

        for language in GameLanguage.allCases {
            let pool = BoardNickname.Suggestions(language: language)
            for empty in [nil, "", " \n\t ", "\u{2060}\u{FE0F}"] as [String?] {
                defaults.set(empty, forKey: "board.nickname")
                BoardNickname.prepareStoredName(in: defaults, language: language)
                let name = try XCTUnwrap(defaults.string(forKey: "board.nickname"))
                XCTAssertTrue((pool.names + pool.familyTitles).contains(name))
                BoardNickname.prepareStoredName(in: defaults, language: language == .english ? .traditional : .english)
                XCTAssertEqual(defaults.string(forKey: "board.nickname"), name)
            }
        }

        for stored in ["  棋友  ", "ABCDEFGHIJKLM", "ABCDEFGHIJKLMNOPQR"] {
            defaults.set(stored, forKey: "board.nickname")
            BoardNickname.prepareStoredName(in: defaults, language: .spanish)
            XCTAssertEqual(defaults.string(forKey: "board.nickname"), stored)
        }
        XCTAssertEqual(defaults.string(forKey: "nearby.nickname"), "麻将")
        XCTAssertEqual(defaults.string(forKey: "card.nickname"), "纸牌")
    }

    func testSuggestionPoolsFamilyPagingAndRefreshExclusions() {
        let expected: [(GameLanguage, Int, [Int], String, Int)] = [
            (.simplified, 152, [12, 12, 8], "妈妈", 8),
            (.traditional, 34, [12, 12, 4], "媽媽", 8),
            (.english, 25, [11], "Mom", 6),
            (.spanish, 25, [11], "Mamá", 6),
        ]
        for (language, count, sizes, title, batchSize) in expected {
            let pool = BoardNickname.Suggestions(language: language)
            XCTAssertEqual(pool.names.count, count)
            XCTAssertEqual(Set(pool.names).count, count)
            XCTAssertEqual(pool.pageCount, sizes.count)
            let pages = (0..<pool.pageCount).map(pool.familyPage)
            XCTAssertEqual(pages.map(\.count), sizes)
            XCTAssertEqual(pages.flatMap { $0 }, pool.familyTitles)
            XCTAssertTrue(pages.first?.contains(title) == true)
            for name in pool.names + pool.familyTitles {
                XCTAssertEqual(BoardNickname.Draft(name, stored: "").valueToSave, name)
            }

            let saved = pool.names[0], draft = pool.names[1]
            var previous: [String] = []
            for _ in 0..<10 {
                let batch = pool.batch(stored: " \(saved) ", draft: "\n\(draft)", previous: previous)
                XCTAssertEqual(batch.count, batchSize)
                XCTAssertEqual(Set(batch).count, batchSize)
                XCTAssertTrue(Set(batch).isSubset(of: pool.names))
                XCTAssertTrue(Set(batch).isDisjoint(with: previous + [saved, draft]))
                previous = batch
            }
        }
    }

    func testOnlyUnchangedLegacyNameCanExceedTwelveCharacters() {
        for length in 13...18 {
            let old = String(repeating: "棋", count: length)
            let kept = BoardNickname.Draft(" \(old) ", stored: old)
            XCTAssertTrue(kept.isLegacy)
            XCTAssertEqual(kept.valueToSave, old)
            XCTAssertEqual(BoardNickname.clean(old), old)
            let edited = BoardNickname.Draft("小" + old.dropFirst(), stored: old)
            XCTAssertEqual(edited.problem, .tooManyCharacters)
            XCTAssertNil(edited.valueToSave)
            XCTAssertEqual(BoardNickname.Draft("  新\n名  ", stored: old).valueToSave, "新名")
        }
        let invalid = String(repeating: "棋", count: 19)
        XCTAssertNil(BoardNickname.Draft(invalid, stored: invalid).valueToSave)
    }

    func testInvisibleAndExcessiveInputCannotBeSavedAsFallbackOrSilentlyTruncated() {
        for raw in ["", " \t ", "\u{200B}\u{2060}", "\u{FE0F}\u{200D}", "\u{2800}", "\u{0000}\u{2028}\u{2029}"] {
            let candidate = BoardNickname.Draft(raw, stored: "Alex")
            XCTAssertEqual(candidate.problem, .empty)
            XCTAssertNil(candidate.valueToSave)
            XCTAssertEqual(BoardNickname.clean(raw), BoardNickname.clean(""))
        }
        let family = "👨‍👩‍👧‍👦"
        let twelve = String(repeating: "棋", count: 11) + family
        let cleaned = BoardNickname.Draft("\n\t\(twelve)\u{0000}\u{2028} ", stored: "Alex")
        XCTAssertEqual(cleaned.valueToSave, twelve)
        XCTAssertEqual(BoardNickname.clean(cleaned.name), twelve)
        XCTAssertFalse(cleaned.isLegacy)
        XCTAssertEqual(BoardNickname.Draft(twelve + "友", stored: "Alex").problem, .tooManyCharacters)

        let boundary = String(repeating: family, count: 9) + "棋" + String(repeating: "\u{0301}", count: 6)
        XCTAssertEqual(boundary.utf8.count, 240)
        XCTAssertEqual(BoardNickname.Draft(boundary, stored: "").valueToSave, boundary)
        let over = BoardNickname.Draft(boundary + "a", stored: "")
        XCTAssertEqual(over.problem, .tooManyBytes)
        XCTAssertNil(over.valueToSave)
        XCTAssertEqual(BoardNickname.clean(over.name), boundary)
    }
}
