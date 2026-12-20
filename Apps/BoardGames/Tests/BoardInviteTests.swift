import XCTest
import PlayTogetherUI
@testable import BoardGames

final class BoardInviteTests: XCTestCase {
    func testWebsiteUsesTheChosenGameLanguage() {
        let paths: [GameLanguage: String] = [.simplified: "", .traditional: "zh-hant/",
                                             .english: "en/", .spanish: "es/"]
        for language in GameLanguage.allCases {
            for page in BoardWebsite.allCases {
                XCTAssertEqual(page.url(for: language).absoluteString,
                               "https://board.jenny.media/\(page.rawValue)/\(paths[language]!)")
            }
        }
    }

    func testPublicInvitationRoundTrips() throws {
        let id = UUID()
        let address = BoardInvite.url(for: id)
        XCTAssertEqual(address, "board-games://join/\(id.uuidString)")
        XCTAssertEqual(BoardInvite.id(from: try XCTUnwrap(URL(string: address))), id)
        XCTAssertEqual(BoardInvite.id(from: try XCTUnwrap(URL(string: address.lowercased()))), id)
    }

    func testInstalledAppRegistersOnlyItsOwnSchemeAndService() throws {
        let appID = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let base = "media.jenny.BoardGames"
        XCTAssertTrue(appID == base || appID.hasPrefix(base + "."))
        let scheme = "board-games\(appID.dropFirst(base.count))"
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        XCTAssertEqual(types.count, 1)
        XCTAssertEqual(types.first?["CFBundleURLSchemes"] as? [String], [scheme])
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String], ["_boards._tcp"])

        let id = UUID()
        let url = try XCTUnwrap(URL(string: "\(scheme)://join/\(id.uuidString)"))
        XCTAssertEqual(BoardInvite.id(from: url), id)
    }

    func testRejectsMahjongAndMalformedInvitations() throws {
        let id = UUID().uuidString
        for address in [
            "fuzhou-mahjong://join/\(id)",
            "fuzhou-mahjong://join-regional/\(id)",
            "fuzhou-mahjong.PurchaseQA19://join/\(id)",
            "board-games://join-regional/\(id)",
            "board-games://join/",
            "board-games://join/invalid",
            "board-games://join/extra/\(id)",
            "board-games://join/\(id)/",
            "board-games://join/\(id)?other",
            "board-games://join/\(id)#fragment",
            "board-games://user@join/\(id)",
            "board-games://join:123/\(id)",
        ] {
            XCTAssertNil(BoardInvite.id(from: try XCTUnwrap(URL(string: address))), address)
        }
    }
}
