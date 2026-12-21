import Foundation
import PlayTogetherAccess

enum CardPolicy: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.CardGames"
    static let dailyLimit = 2

    static func recoverArchive(_ data: Data, in defaults: UserDefaults) -> PracticeArchive<Self>? {
        recoverGames(data, in: defaults, fallbackKey: "big-two")
    }
}

typealias CardAccess = PlayAccess<CardPolicy>
