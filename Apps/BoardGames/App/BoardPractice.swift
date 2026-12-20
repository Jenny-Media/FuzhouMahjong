import Foundation
import PlayTogetherAccess

extension BoardAccess {
    func practice(_ title: BoardTitle) -> BoardRound? {
        guard let data = archive.saves[title.rawValue + ".v1"],
              let game = try? JSONDecoder().decode(BoardRound.self, from: data),
              game.title == title, game.turn != .finished else { return nil }
        return game
    }

    func beginRound(_ game: BoardRound) -> Bool {
        guard let data = try? JSONEncoder().encode(game) else { return false }
        return beginPractice(key: game.title.rawValue + ".v1", save: data)
    }

    func recordRound(_ game: BoardRound) {
        if let data = try? JSONEncoder().encode(game) {
            savePractice(key: game.title.rawValue + ".v1", save: data)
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
