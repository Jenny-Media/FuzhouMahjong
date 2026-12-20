import Foundation
import PlayTogetherAccess

enum BoardPolicy: AccessPolicy {
    typealias Save = Data
    static let productNamespace = "media.jenny.BoardGames"
    static let dailyLimit = 2
}

typealias BoardAccess = PlayAccess<BoardPolicy>
