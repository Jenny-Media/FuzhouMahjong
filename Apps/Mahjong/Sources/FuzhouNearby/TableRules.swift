import Foundation
import FuzhouCore

/// A proposal contains only the public rules. The current rules remain in force until
/// every seated peer explicitly accepts this particular proposal.
public struct TableRules: Codable, Equatable, Sendable {
    public let selection: FuzhouRuleset
    public let houseRules: FuzhouHouseRules?
    public let reveal: Bool

    public init(_ selection: FuzhouRuleset, houseRules: FuzhouHouseRules? = nil, reveal: Bool = false) {
        self.selection = selection
        self.houseRules = selection.isFuzhou ? houseRules : nil
        self.reveal = reveal
    }
}

public struct TableProposal: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let rules: TableRules
    public let revision: Int
    public var waiting: Set<Seat>
}

public enum TableChangeIssue: Equatable, Sendable {
    case inProgress, incompatiblePlayer, occupiedSeat, declined, rosterChanged
}
