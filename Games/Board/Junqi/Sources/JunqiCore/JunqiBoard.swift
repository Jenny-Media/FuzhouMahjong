public struct JunqiLink: Equatable, Sendable {
    public let from: Int
    public let to: Int
    public let rail: Bool
}

/// Row-major point indices. Off-board indices and holes in the team board are never playable.
public struct JunqiBoard: Sendable {
    public let columns: Int
    public let rows: Int
    public let points: [Int]
    public let camps: Set<Int>
    public let headquarters: Set<Int>
    public let links: [JunqiLink]
    private let homes: [[Int]]
    private let roads: [[Int]]
    private let rails: [[Int]]

    private static let duel = JunqiBoard(seats: 2)
    private static let team = JunqiBoard(seats: 4)

    public init(variant: JunqiVariant) {
        self = variant.seatCount == 2 ? Self.duel : Self.team
    }

    public func home(for seat: Int) -> [Int] {
        homes.indices.contains(seat) ? homes[seat] : []
    }

    /// Clockwise quarter turns to put this player's rear line at the bottom.
    public func rotation(for seat: Int) -> Int {
        guard homes.indices.contains(seat) else { return 0 }
        return homes.count == 2 ? seat * 2 : (4 - seat) % 4
    }

    private init(seats: Int) {
        let width = seats == 2 ? 5 : 17
        let height = seats == 2 ? 12 : 17
        columns = width
        rows = height
        var camps = Set<Int>()
        var headquarters = Set<Int>()
        var links = [JunqiLink]()
        var homes = [[Int]]()
        var points = [Int]()

        func connect(_ a: Int, _ b: Int, rail: Bool) {
            links.append(JunqiLink(from: a, to: b, rail: rail))
        }

        for seat in 0..<seats {
            // Depth zero is the player's back rank. Generate one arm and rotate it.
            func point(_ depth: Int, _ column: Int) -> Int {
                if seats == 2 {
                    return seat == 0 ? (11 - depth) * 5 + column : depth * 5 + 4 - column
                }
                var (row, file) = (16 - depth, 6 + column)
                for _ in 0..<seat { (row, file) = (file, 16 - row) }
                return row * width + file
            }

            var home = [Int]()
            for depth in 0...5 {
                for file in 0...4 {
                    let p = point(depth, file)
                    points.append(p)
                    if depth == 3 && file == 2 {
                        // All its diagonals already connect through the four surrounding camps.
                        camps.insert(p)
                    } else if (depth == 2 || depth == 4) && (file == 1 || file == 3) {
                        camps.insert(p)
                        for dd in [-1, 1] {
                            for df in [-1, 1] {
                                connect(p, point(depth + dd, file + df), rail: false)
                            }
                        }
                    } else {
                        home.append(p)
                    }
                    if depth == 0 && (file == 1 || file == 3) { headquarters.insert(p) }
                    if file < 4 {
                        connect(p, point(depth, file + 1), rail: depth == 1 || depth == 5)
                    }
                    if depth < 5 {
                        connect(p, point(depth + 1, file), rail: depth > 0 && (file == 0 || file == 4))
                    }
                }
            }
            homes.append(home)
            if seat == 0 || seats == 4 {
                for file in [0, 2, 4] {
                    connect(point(5, file), point(6, file), rail: true)
                }
            }
        }
        if seats == 4 {
            // The center is a three-by-three grid at double spacing.
            for row in [6, 8, 10] {
                for file in [6, 8, 10] {
                    let p = row * width + file
                    points.append(p)
                    if row < 10 { connect(p, p + 2 * width, rail: true) }
                    if file < 10 { connect(p, p + 2, rail: true) }
                }
            }
        }
        var roads = Array(repeating: [Int](), count: width * height)
        var rails = roads
        for link in links {
            roads[link.from].append(link.to)
            roads[link.to].append(link.from)
            if link.rail {
                rails[link.from].append(link.to)
                rails[link.to].append(link.from)
            }
        }
        self.camps = camps
        self.headquarters = headquarters
        self.points = points.sorted()
        self.links = links
        self.homes = homes
        self.roads = roads
        self.rails = rails
    }

    public func deployment(for seat: Int) -> [JunqiRank] {
        var rng = SystemRandomNumberGenerator()
        return deployment(for: seat, using: &rng)
    }

    func deployment<R: RandomNumberGenerator>(for seat: Int, using rng: inout R) -> [JunqiRank] {
        guard homes.indices.contains(seat) else { return [] }
        var ranks = Array<JunqiRank?>(repeating: nil, count: 25)
        ranks[Bool.random(using: &rng) ? 1 : 3] = .flag
        let available = (0..<10).filter { ranks[$0] == nil }.shuffled(using: &rng)
        for index in available.prefix(3) { ranks[index] = .mine }
        let bombSites = (0..<20).filter { ranks[$0] == nil }.shuffled(using: &rng)
        for index in bombSites.prefix(2) { ranks[index] = .bomb }
        var mobile = JunqiRank.armySet.filter { $0.strength > 0 }.shuffled(using: &rng)
        return ranks.map { $0 ?? mobile.removeLast() }
    }

    public func valid(_ ranks: [JunqiRank], for seat: Int) -> Bool {
        guard homes.indices.contains(seat), ranks.count == 25,
              ranks[1] == .flag || ranks[3] == .flag,
              !ranks.dropFirst(10).contains(.mine), !ranks.suffix(5).contains(.bomb) else { return false }
        return Dictionary(grouping: ranks, by: { $0 }).mapValues(\.count) == Self.armyCounts
    }

    private static let armyCounts = Dictionary(grouping: JunqiRank.armySet, by: { $0 }).mapValues(\.count)

    func targets(from start: Int, for seat: Int, pieces: [JunqiPiece?]) -> [Int] {
        guard roads.indices.contains(start), pieces.count == roads.count,
              pieces[start]?.owner == seat, let rank = pieces[start]?.rank, rank.mobile,
              !headquarters.contains(start) else { return [] }

        func enter(_ destination: Int) -> Bool {
            guard let piece = pieces[destination] else { return true }
            guard let owner = piece.owner, !camps.contains(destination) else { return false }
            return owner % 2 != seat % 2
        }

        var result = Set(roads[start].filter(enter))
        if !rails[start].isEmpty {
            var visited: Set<Int> = [start]
            var stack = [start]
            while let p = stack.popLast() {
                for next in rails[p] {
                    if rank != .engineer && next / columns != start / columns && next % columns != start % columns {
                        continue
                    }
                    guard visited.insert(next).inserted, enter(next) else { continue }
                    result.insert(next)
                    if pieces[next] == nil { stack.append(next) }
                }
            }
        }
        return result.sorted()
    }
}
