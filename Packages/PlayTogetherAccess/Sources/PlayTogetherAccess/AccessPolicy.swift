import Foundation

/// One app owns a product family, a practice allowance and a save format.
/// The storage hooks allow an existing app to keep its shipping keys.
public protocol AccessPolicy {
    associatedtype Save: Codable & Equatable & Sendable
    static var productNamespace: String { get }
    static var dailyLimit: Int { get }
    static var archiveKey: String { get }
    static var clockKey: String { get }
    static var keychainService: String? { get }
    static func recoverArchive(_ data: Data, in defaults: UserDefaults) -> PracticeArchive<Self>?
    static func migrateSaves(_ saves: inout [String: Save], from defaults: UserDefaults)
}

public extension AccessPolicy {
    static var archiveKey: String { productNamespace + ".play-access.archive.v1" }
    static var clockKey: String { productNamespace + ".play-access.last-seen.v1" }
    static var keychainService: String? {
        // A QA bundle must also have its own cache, even with the same StoreKit products.
        let bundle = Bundle.main.bundleIdentifier ?? productNamespace
        let scope = bundle == productNamespace ? bundle : bundle + "." + productNamespace
        return scope + ".verified-license.v1"
    }
    static func migrateSaves(_ saves: inout [String: Save], from defaults: UserDefaults) {}
    static func recoverArchive(_ data: Data, in defaults: UserDefaults) -> PracticeArchive<Self>? { nil }
}

public extension AccessPolicy where Save == Data {
    /// Recover independently encoded games without resetting usage or trial history.
    /// Empty data is an unreadable game. Each app asks before replacing one.
    static func recoverGames(_ data: Data, in defaults: UserDefaults, fallbackKey: String) -> PracticeArchive<Self> {
        defaults.set(data, forKey: archiveKey + ".unreadable")
        if var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let saves = object["saves"] as? [String: Any] {
            object["saves"] = saves.mapValues { value -> String in
                guard let text = value as? String, Data(base64Encoded: text) != nil else { return "" }
                return text
            }
            if let repaired = try? JSONSerialization.data(withJSONObject: object),
               let archive = try? JSONDecoder().decode(PracticeArchive<Self>.self, from: repaired) {
                return archive
            }
        }
        var unreadable = PracticeArchive<Self>()
        unreadable.saves[fallbackKey] = Data()
        return unreadable
    }
}

public enum AccessTier: Equatable, Sendable {
    case free, trial(ends: Date), lifetime
}

public struct LicenseState: Codable, Equatable, Sendable {
    public var lifetime = false
    public var trialStart: Date?
    public init(lifetime: Bool = false, trialStart: Date? = nil) {
        self.lifetime = lifetime
        self.trialStart = trialStart
    }
    public var trialEnd: Date? { trialStart?.addingTimeInterval(14 * 86_400) }

    public func tier(at date: Date) -> AccessTier {
        if lifetime { return .lifetime }
        if let start = trialStart, let trialEnd, date >= start, date < trialEnd {
            return .trial(ends: trialEnd)
        }
        return .free
    }
}

public struct PracticeArchive<Policy: AccessPolicy>: Codable, Equatable, Sendable {
    public static var dailyLimit: Int { Policy.dailyLimit }
    public var saves: [String: Policy.Save] = [:]
    public private(set) var lastSeen: Date?
    public private(set) var usageDay = ""
    public private(set) var used = 0
    public private(set) var firstTrialStart: Date?
    private var trialStartsByOriginalID: [String: Date]?
    public init() {}

    public mutating func observe(_ date: Date, calendar: Calendar) -> Date {
        let effective = max(date, lastSeen ?? date)
        lastSeen = effective
        let parts = calendar.dateComponents([.year, .month, .day], from: effective)
        let day = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        // A backwards clock or westward time-zone change cannot replenish today's allowance.
        if day > usageDay { usageDay = day; used = 0 }
        return effective
    }
    public mutating func recordTrialStart(_ date: Date) {
        firstTrialStart = min(firstTrialStart ?? date, date)
    }

    @discardableResult
    public mutating func selectTrial(_ trial: (originalID: UInt64, start: Date)?) -> Bool {
        guard let trial else {
            let previouslyUsed = firstTrialStart != nil
            firstTrialStart = nil
            return previouslyUsed
        }
        let key = String(trial.originalID)
        // A legacy date without an original transaction ID may belong to another Apple Account.
        let saved = trialStartsByOriginalID?[key]
        let start = min(saved ?? trial.start, trial.start)
        guard saved != start || firstTrialStart != start else { return false }
        if trialStartsByOriginalID == nil { trialStartsByOriginalID = [:] }
        trialStartsByOriginalID?[key] = start
        firstTrialStart = start
        return true
    }
    public var remaining: Int { max(0, Self.dailyLimit - used) }

    public mutating func beginPractice(key: String, save: Policy.Save, license: LicenseState,
                                       at date: Date, calendar: Calendar) -> Bool {
        let effective = observe(date, calendar: calendar)
        if license.tier(at: effective) == .free {
            guard remaining > 0 else { return false }
            used += 1
        }
        // Record the initial position and its charge together. Resumes are free.
        saves[key] = save
        return true
    }
}
