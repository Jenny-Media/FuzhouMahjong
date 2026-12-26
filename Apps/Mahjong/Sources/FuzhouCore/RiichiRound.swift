/// The private part of a riichi hand, including the unrevealed dead wall and each player's furiten state.
struct RiichiRound: Codable, Equatable, Sendable {
    struct Declaration: Codable, Equatable, Sendable {
        let seat: Seat
        var sidewaysDiscard: Tile.ID?
        let han: Int
        var ippatsu = true
    }

    var replacementTiles: [Tile]
    let doraIndicators: [Tile]
    let uraIndicators: [Tile]
    var completedQuads = 0
    var replacementDraws: Int?
    var visibleQuads: Int?
    var declarations: [Seat: Declaration] = [:]
    var pendingDeclaration: Declaration?
    var temporaryFuriten: Set<Seat> = []
    var persistentFuriten: Set<Seat> = []
    var responsibilities: [Seat: [RegionalPattern: Seat]] = [:]
    var firstMeldClaim: Seat?
    var tenpaiDecisions: [Seat: Bool]?
    var deposits: Int

    init(deadWall: [Tile], deposits: Int) {
        replacementTiles = Array(deadWall.prefix(4))
        doraIndicators = stride(from: 4, to: 14, by: 2).map { deadWall[$0] }
        uraIndicators = stride(from: 5, to: 14, by: 2).map { deadWall[$0] }
        self.deposits = deposits
    }

    func validHostedState(sanma: SanmaRound?) -> Bool {
        guard (0...4).contains(completedQuads), doraIndicators.count == 5, uraIndicators.count == 5 else {
            return false
        }
        guard let sanma else {
            return visibleQuads == nil && replacementDraws == nil && replacementTiles.count == 4
        }
        // Sanma can delay indicators and replenishes the dead wall after each replacement draw.
        guard let visibleQuads, (0...completedQuads).contains(visibleQuads),
              sanma.pendingKanDora == completedQuads - visibleQuads,
              let replacementDraws, replacementDraws == replacementTiles.count - 4 else { return false }
        return replacementDraws == completedQuads + sanma.northTiles.values.reduce(0) { $0 + $1.count }
    }

    var activeDora: [Tile] { Array(doraIndicators.prefix((visibleQuads ?? completedQuads) + 1)) }
    var activeUra: [Tile] { Array(uraIndicators.prefix((visibleQuads ?? completedQuads) + 1)) }

    mutating func setMissedWin(for seat: Seat) {
        if declarations[seat] == nil { temporaryFuriten.insert(seat) }
        else { persistentFuriten.insert(seat) }
    }

    mutating func cancelIppatsu() {
        for seat in declarations.keys { declarations[seat]?.ippatsu = false }
    }
}
