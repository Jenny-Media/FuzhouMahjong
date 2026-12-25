import Foundation
import GoCore
import JunqiCore
#if DEBUG && targetEnvironment(simulator)
@_spi(Testing) import PlayTogetherAccess
#else
import PlayTogetherAccess
#endif
import StarCore

/// Normalize the draft without discarding choices for games or modes the
/// player may return to. Only Chinese Checkers uses the draft player count.
struct HomeRules: Equatable {
    let title: BoardTitle
    let players: Int
    let variant: JunqiVariant
    let goSize: GoSize

    init(_ title: BoardTitle, players: Int = 2, variant: JunqiVariant = .flip,
         goSize: GoSize = .nine, mode: MatchMode = .computer) {
        self.title = title
        self.goSize = title == .go ? goSize : .nine
        self.variant = title == .junqi && mode != .local ? variant : .flip
        self.players = switch title {
        case .star: StarGame.supportedSeatCounts.contains(players) ? players : 2
        case .junqi: self.variant.seatCount
        default: 2
        }
    }

    init(_ game: BoardRound) {
        switch game {
        case .junqi(let junqi): self.init(.junqi, variant: junqi.variant)
        case .go(let go): self.init(.go, goSize: go.board.size)
        default: self.init(game.title, players: game.seatCount)
        }
    }

    var key: String {
        switch title {
        case .go: "go.\(goSize.rawValue).v1"
        case .junqi: "junqi.\(variant.rawValue).v1"
        default: title.rawValue + ".v1"
        }
    }

    func round(mode: MatchMode, after previous: BoardRound? = nil) throws -> BoardRound {
        if let previous, self == HomeRules(previous) { return try previous.nextRound() }
        return title.newRound(players: players, computers: mode == .computer ? players - 1 : 0,
                              variant: mode == .local ? .flip : variant, goSize: goSize)
    }
}

extension BoardRound {
    var practiceKey: String { HomeRules(self).key }
}

/// Keep the legacy game JSON at the root. Earlier versions ignore the extra
/// date and older games remain readable with no inferred order.
private struct PracticeRecord: Encodable {
    struct Stamp: Codable { let playedAt: Date }
    let game: BoardRound
    let stamp: Stamp

    func encode(to encoder: Encoder) throws {
        try game.encode(to: encoder)
        try stamp.encode(to: encoder)
    }

    static func date(in data: Data) -> Date? {
        try? JSONDecoder().decode(Stamp.self, from: data).playedAt
    }
}

/// A card (including an unreadable one) identifies the exact bytes shown when
/// the player made their choice. Never use a refreshed slot for that action.
struct HomePractice: Identifiable {
    let rules: HomeRules
    let data: Data
    let game: BoardRound?
    var id: String { rules.key }
    let playedAt: Date?
    var moves: Int? { game?.view(for: 0).moveCount }
}

extension BoardAccess {
    enum Practice {
        case fresh, saved(BoardRound), unreadable
    }

    func practiceEntry(_ rules: HomeRules) -> HomePractice? {
        let saves = archive.saves
        let fallback = saves.count == 1 ? saves[BoardPolicy.unreadableKey] : nil
        guard let data = saves[rules.key] ?? fallback else { return nil }
        guard let game = try? JSONDecoder().decode(BoardRound.self, from: data),
              game.practiceKey == rules.key else {
            return HomePractice(rules: rules, data: data, game: nil, playedAt: nil)
        }
        guard game.turn != .finished else { return nil }
        return HomePractice(rules: HomeRules(game), data: data, game: game, playedAt: PracticeRecord.date(in: data))
    }

    func practiceState(_ title: BoardTitle, variant: JunqiVariant = .flip, goSize: GoSize = .nine) -> Practice {
        guard let entry = practiceEntry(HomeRules(title, variant: variant, goSize: goSize)) else { return .fresh }
        guard let game = entry.game else { return .unreadable }
        return .saved(game)
    }

    func practice(_ title: BoardTitle, variant: JunqiVariant = .flip, goSize: GoSize = .nine) -> BoardRound? {
        practiceEntry(HomeRules(title, variant: variant, goSize: goSize))?.game
    }

    var practiceLibrary: [HomePractice] {
        var entries: [HomePractice] = []
        for title in BoardTitle.allCases {
            let slots = switch title {
            case .go: GoSize.allCases.map { HomeRules(.go, goSize: $0) }
            case .junqi: JunqiVariant.allCases.map { HomeRules(.junqi, variant: $0) }
            default: [HomeRules(title)]
            }
            for rules in slots {
                if let entry = practiceEntry(rules), entry.game != nil { entries.append(entry) }
            }
        }
        return entries.sorted { ($0.playedAt ?? .distantPast) > ($1.playedAt ?? .distantPast) }
    }

    func resumePractice(_ entry: HomePractice) -> BoardRound? {
        guard let current = practiceEntry(entry.rules), current.data == entry.data,
              let game = current.game, recordRound(game) else { return nil }
        return game
    }

    /// A new game from setup must match what was shown before confirmation.
    /// An absent entry authorizes only a fresh slot, including a finished round.
    func startPractice(_ game: BoardRound, replacing entry: HomePractice?) -> Bool {
        let current = practiceEntry(HomeRules(game))
        guard current?.id == entry?.id, current?.data == entry?.data else { return false }
        return beginRound(game)
    }

    func beginRound(_ game: BoardRound) -> Bool {
        writeRound(game, starting: true)
    }

    @discardableResult
    func recordRound(_ game: BoardRound) -> Bool {
        writeRound(game, starting: false)
    }

    private func writeRound(_ game: BoardRound, starting: Bool) -> Bool {
        // A clock change or two rapid taps must not invert the order of play.
        let last = archive.saves.values.compactMap(PracticeRecord.date).max() ?? .distantPast
        let record = PracticeRecord(game: game, stamp: .init(playedAt: max(Date(), last.addingTimeInterval(0.001))))
        guard let data = try? JSONEncoder().encode(record) else { return false }
        return commitPractice(key: game.practiceKey, save: data, starting: starting)
    }

    static var isolatedHostFixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let process = ProcessInfo.processInfo
        return process.arguments.contains("--isolated-practice") && process.arguments.contains("--ui-test-host")
            && UUID(uuidString: process.environment["BOARD_HOST_TEST"] ?? "") != nil
        #else
        return false
        #endif
    }

    static func forApp() -> BoardAccess {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--isolated-practice"),
           let defaults = UserDefaults(suiteName: "BoardGames.UITests." + UUID().uuidString) {
            let access = BoardAccess(defaults: defaults, keychainService: nil)
            #if targetEnvironment(simulator)
            if isolatedHostFixture {
                access.simulateEntitlements(.init(lifetime: true), trialHistory: nil)
            }
            #endif
            return access
        }
        #endif
        return BoardAccess()
    }
}
