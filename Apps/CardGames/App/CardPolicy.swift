import Foundation
import PlayTogetherAccess

enum CardPolicy: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.CardGames"
    static let dailyLimit = 2

    static func migrateSaves(_ saves: inout [String: Data], from defaults: UserDefaults) {
        guard saves.isEmpty, let data = defaults.data(forKey: archiveKey),
              (try? JSONDecoder().decode(PracticeArchive<Self>.self, from: data)) == nil else { return }
        // Preserve an unrecognized archive before PlayAccess persists its initial state.
        defaults.set(data, forKey: archiveKey + ".unreadable")
        saves["big-two"] = Data()
    }
}

typealias CardAccess = PlayAccess<CardPolicy>
