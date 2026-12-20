import Foundation
import PlayTogetherAccess

public typealias AccessTier = PlayTogetherAccess.AccessTier
public typealias LicenseState = PlayTogetherAccess.LicenseState
public typealias PlayArchive = PracticeArchive<MahjongPolicy>

public enum MahjongPolicy: AccessPolicy {
    public typealias Save = SoloSave
    public static let productNamespace = "media.jenny.FuzhouMahjong"
    public static let dailyLimit = 2
    public static let archiveKey = "play-access.archive.v1"
    public static let clockKey = "play-access.last-seen.v1"
    public static var keychainService: String? {
        Bundle.main.bundleIdentifier.map { keychainService(for: $0) }
    }

    static func keychainService(for bundle: String) -> String {
        // Shipping and validation bundles retain their original cache. A different
        // host must never read or write its own license under the Mahjong policy.
        let isMahjong = bundle == productNamespace || bundle.hasPrefix(productNamespace + ".")
        let scope = isMahjong ? bundle : bundle + "." + productNamespace
        return scope + ".verified-license.v1"
    }

    public static func migrateSaves(_ saves: inout [String: SoloSave], from defaults: UserDefaults) {
        for key in SoloSaveSlot.allCases.map(\.rawValue) where saves[key] == nil {
            if let match = defaults.data(forKey: key) {
                saves[key] = SoloSave(match: match, rackOrder: defaults.array(forKey: key + ".rack-order") as? [Int])
            }
        }
    }
}

public enum SoloSaveSlot: String, CaseIterable, Sendable {
    case first = "solo-match.v2"
    case second = "solo-match.second.v1"
}

public struct SoloSave: Codable, Equatable, Sendable {
    public var match: Data
    public var rackOrder: [Int]?
    public var handID: UUID
    public init(match: Data, rackOrder: [Int]? = nil, handID: UUID = UUID()) {
        self.match = match
        self.rackOrder = rackOrder
        self.handID = handID
    }
}

public extension PlayArchive {
    mutating func beginHand(key: String, save: SoloSave, license: LicenseState,
                            at date: Date, calendar: Calendar) -> Bool {
        beginPractice(key: key, save: save, license: license, at: date, calendar: calendar)
    }
}
