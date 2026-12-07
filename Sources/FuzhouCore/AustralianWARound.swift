struct AustralianWARound: Codable, Equatable, Sendable {
    var fishing: Set<Seat> = []
    var usedHands: [Seat: Set<Int>] = [:]

    mutating func startHand() {
        fishing = []
    }

    mutating func recordWin(_ number: Int, for seat: Seat) {
        usedHands[seat, default: []].insert(number)
    }
}
