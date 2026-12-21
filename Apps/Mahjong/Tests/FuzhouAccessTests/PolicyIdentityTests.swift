import Foundation
import XCTest
@testable import FuzhouAccess

final class PolicyIdentityTests: XCTestCase {
    func testShippingProductAndStorageIdentifiers() {
        XCTAssertEqual(MahjongPolicy.productNamespace, "media.jenny.FuzhouMahjong")
        XCTAssertEqual(GameAccess.trialID, "media.jenny.FuzhouMahjong.trial14")
        XCTAssertEqual(GameAccess.lifetimeID, "media.jenny.FuzhouMahjong.lifetime")
        XCTAssertEqual(GameAccess.archiveKey, "play-access.archive.v1")
        XCTAssertEqual(MahjongPolicy.clockKey, "play-access.last-seen.v1")
        XCTAssertEqual(PlayArchive.dailyLimit, 2)
        XCTAssertEqual(SoloSaveSlot.allCases.map(\.rawValue), ["solo-match.v2", "solo-match.second.v1"])
    }

    func testMahjongKeychainServicePreservesValidationSuffixesAndIsolatesOtherHosts() {
        let mahjong = "media.jenny.FuzhouMahjong"
        for bundle in [mahjong, mahjong + ".PurchaseQA19", mahjong + ".QA.Phone"] {
            XCTAssertEqual(MahjongPolicy.keychainService(for: bundle), bundle + ".verified-license.v1")
        }
        for bundle in ["media.jenny.BoardGames", "media.jenny.BoardGames.QA", mahjong + "Other"] {
            XCTAssertEqual(MahjongPolicy.keychainService(for: bundle), bundle + "." + mahjong + ".verified-license.v1")
            XCTAssertNotEqual(MahjongPolicy.keychainService(for: bundle), bundle + ".verified-license.v1")
        }
        XCTAssertEqual(MahjongPolicy.keychainService,
                       Bundle.main.bundleIdentifier.map { MahjongPolicy.keychainService(for: $0) })
    }
}
