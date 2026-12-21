import GoCore
import Foundation
import JunqiCore
import PlayTogetherAccess

extension BoardRound {
    var practiceKey: String {
        if case .go = self { return advertisedTitle + ".v1" }
        if case .junqi = self { return advertisedTitle + ".v1" }
        return title.rawValue + ".v1"
    }
}

extension BoardAccess {
    enum Practice {
        case fresh, saved(BoardRound), unreadable
    }

    func practiceState(_ title: BoardTitle, variant: JunqiVariant = .flip, goSize: GoSize = .nine) -> Practice {
        let key = switch title {
        case .junqi: "junqi." + variant.rawValue
        case .go: "go." + String(goSize.rawValue)
        default: title.rawValue
        }
        guard let data = archive.saves[key + ".v1"] else {
            // Only ask once for a damaged outer archive, before starting the first new game.
            return archive.saves.count == 1 && archive.saves[BoardPolicy.unreadableKey] != nil ? .unreadable : .fresh
        }
        guard let game = try? JSONDecoder().decode(BoardRound.self, from: data),
              game.title == title, game.practiceKey == key + ".v1" else { return .unreadable }
        return game.turn == .finished ? .fresh : .saved(game)
    }

    func practice(_ title: BoardTitle, variant: JunqiVariant = .flip, goSize: GoSize = .nine) -> BoardRound? {
        guard case .saved(let game) = practiceState(title, variant: variant, goSize: goSize) else { return nil }
        return game
    }

    func beginRound(_ game: BoardRound) -> Bool {
        guard let data = try? JSONEncoder().encode(game) else { return false }
        return beginPractice(key: game.practiceKey, save: data)
    }

    func recordRound(_ game: BoardRound) {
        if let data = try? JSONEncoder().encode(game) {
            savePractice(key: game.practiceKey, save: data)
        }
    }

    static func forApp() -> BoardAccess {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--isolated-practice"),
           let defaults = UserDefaults(suiteName: "BoardGames.UITests." + UUID().uuidString) {
            return BoardAccess(defaults: defaults, keychainService: nil)
        }
        #endif
        return BoardAccess()
    }
}
