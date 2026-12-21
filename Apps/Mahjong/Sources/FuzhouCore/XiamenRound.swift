struct XiamenRound: Codable, Equatable, Sendable {
    let indicator: Tile
    var youjin: [Seat: Int] = [:]
    var protectedSeat: Seat?
    var goldDiscarded: Set<Seat> = []
    var heavenlyReady: Set<Seat> = []
    var openingThreeGold: Seat?
}
