/// State for opening rewards and the two replacement tiles exposed by a ready kong.
struct ChangshaRound: Codable, Equatable, Sendable {
    struct KongReveal: Codable, Equatable, Sendable {
        struct Response: Codable, Equatable, Sendable {
            let seat: Seat
            let moves: [Move]
            var choice: Move?
        }

        let player: Seat
        let tiles: [Tile]
        var playerWins: [Move]
        var responses: [Response]? = nil

        var respondingSeats: [Seat] {
            responses?.filter { $0.choice == nil }.map(\.seat) ?? [player]
        }

        func moves(for seat: Seat) -> [Move] {
            if let responses {
                return responses.first { $0.seat == seat && $0.choice == nil }?.moves ?? []
            }
            return seat == player && !playerWins.isEmpty ? playerWins + [.pass] : []
        }

        var winners: [(seat: Seat, tileID: Tile.ID)] {
            (responses ?? []).compactMap { response in
                guard case .claimKongReveal(let tileID, .win)? = response.choice else { return nil }
                return (response.seat, tileID)
            }
        }

        /// A lower-priority response only keeps play waiting if it might still outrank the leading response.
        var isResolved: Bool {
            guard let responses else { return false }
            let outstanding = responses.filter { $0.choice == nil }
            if !winners.isEmpty {
                return !outstanding.contains { $0.moves.contains(where: { claimPriority($0) == 3 }) }
            }
            guard let current = leadingResolvedClaim else { return outstanding.isEmpty }
            let leadingRank = claimPriority(current.move)
            return outstanding.allSatisfy { response in
                let maximum = response.moves.map(claimPriority).max() ?? 0
                return (maximum, -relativeOffset(response.seat)) < (leadingRank, -relativeOffset(current.seat))
            }
        }

        var leadingResolvedClaim: (seat: Seat, move: Move)? {
            (responses ?? []).compactMap { response -> (seat: Seat, move: Move)? in
                guard let move = response.choice, move != .pass else { return nil }
                return (response.seat, move)
            }.max { lhs, rhs in
                (claimPriority(lhs.move), -relativeOffset(lhs.seat)) < (claimPriority(rhs.move), -relativeOffset(rhs.seat))
            }
        }

        private func relativeOffset(_ seat: Seat) -> Int {
            (seat.id - player.id + Seat.allCases.count) % Seat.allCases.count
        }

        private func claimPriority(_ move: Move) -> Int {
            switch move {
            case .claimKongReveal(_, .win): 3
            case .claimKongReveal(_, .meld(let kind, _)), .claimKongReveal(_, .sealKong(let kind, _)): kind.priority
            default: 0
            }
        }
    }

    var openingResponses: Set<Seat> = []
    var revealedOpeningTiles: [Seat: [Tile]] = [:]
    var readyKongs: Set<Seat> = []
    var reveal: KongReveal?
    var birds: [Tile] = []
}
