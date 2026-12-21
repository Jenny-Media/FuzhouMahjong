/// Local policy for computer players. It never changes a game's rules or save format.
public enum BoardDifficulty: String, Codable, Sendable, CaseIterable {
    case easy, medium, hard
}
