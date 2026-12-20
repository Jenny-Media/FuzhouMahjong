import Foundation
import JunqiCore
import PlayTogetherAccess

extension BoardRound {
    var practiceKey: String {
        if case .junqi = self { return advertisedTitle + ".v1" }
        return title.rawValue + ".v1"
    }
}

extension BoardAccess {
    func practice(_ title: BoardTitle, variant: JunqiVariant = .flip) -> BoardRound? {
        let key = title == .junqi ? "junqi." + variant.rawValue : title.rawValue
        guard let data = archive.saves[key + ".v1"],
              let game = try? JSONDecoder().decode(BoardRound.self, from: data),
              game.title == title, game.practiceKey == key + ".v1", game.turn != .finished else { return nil }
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
