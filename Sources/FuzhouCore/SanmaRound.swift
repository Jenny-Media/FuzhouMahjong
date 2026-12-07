struct SanmaRound: Codable, Equatable, Sendable {
    let startingDealer: Seat
    var northTiles: [Seat: [Tile]] = [:]
    var pendingKanDora = 0
    var abortiveDraw: RegionalPattern?
    var nagashi: [Seat] = []

    var wasInterrupted: Bool { northTiles.values.contains { !$0.isEmpty } }
}
