import Foundation
import PlayTogetherAccess

enum BoardPolicy: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.BoardGames"
    static let dailyLimit = 2

    static let unreadableKey = "unreadable-archive"
    static func recoverArchive(_ data: Data, in defaults: UserDefaults) -> PracticeArchive<Self>? {
        recoverGames(data, in: defaults, fallbackKey: unreadableKey)
    }
}

typealias BoardAccess = PlayAccess<BoardPolicy>
