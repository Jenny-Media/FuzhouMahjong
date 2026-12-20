import Foundation
import PlayTogetherAccess

extension BoardAccess {
    private static let practiceKey = "gomoku.v1"

    var unfinishedPractice: GomokuMatch? {
        guard let data = archive.saves[Self.practiceKey],
              let game = try? JSONDecoder().decode(GomokuMatch.self, from: data),
              game.board.outcome == .playing else { return nil }
        return game
    }

    func beginRound(_ game: GomokuMatch) -> Bool {
        guard let data = try? JSONEncoder().encode(game) else { return false }
        return beginPractice(key: Self.practiceKey, save: data)
    }

    func recordRound(_ game: GomokuMatch) {
        if let data = try? JSONEncoder().encode(game) {
            savePractice(key: Self.practiceKey, save: data)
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
