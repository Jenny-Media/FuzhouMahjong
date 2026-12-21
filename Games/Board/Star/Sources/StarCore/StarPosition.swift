import BoardKit

/// Every arm has ten holes. The center has 61.
struct StarPosition: Equatable, Sendable {
    private(set) var marbles: [StarPoint: Int]

    static let camps = (0..<6).map { camp in
        StarPoint.all.filter { StarGame.camp(at: $0) == camp }
    }

    init(homes: [Int]) {
        marbles = [:]
        for (seat, camp) in homes.enumerated() {
            for point in Self.camps[camp] { marbles[point] = seat }
        }
    }

    init(marbles: [StarPoint: Int]) {
        self.marbles = marbles
    }

    func occupies(_ camp: Int, seat: Int) -> Bool {
        Self.camps[camp].allSatisfy { marbles[$0] == seat }
    }

    private struct Ray: Sendable {
        let neighbor: StarPoint
        let beyond: StarPoint?
    }

    /// Adjacent holes in a fixed order, shared by route validation and computer play.
    private static let rays: [StarPoint: [Ray]] = {
        let directions = [(1, 0), (0, 1), (-1, 1), (-1, 0), (0, -1), (1, -1)]
        var rays = [StarPoint: [Ray]]()
        for point in StarPoint.all {
            rays[point] = directions.compactMap { q, r in
                guard let neighbor = StarPoint(q: point.q + q, r: point.r + r) else { return nil }
                return Ray(neighbor: neighbor, beyond: StarPoint(q: point.q + q * 2, r: point.r + r * 2))
            }
        }
        return rays
    }()

    func steps(from point: StarPoint) -> [StarPoint] {
        Self.rays[point, default: []].compactMap { marbles[$0.neighbor] == nil ? $0.neighbor : nil }
    }

    /// During a route the moving marble vacates its origin. The rest of the
    /// board stays fixed because jumps never capture or displace marbles.
    func jumps(from point: StarPoint, origin: StarPoint) -> [StarPoint] {
        Self.rays[point, default: []].compactMap { ray in
            guard ray.neighbor != origin, marbles[ray.neighbor] != nil,
                  let beyond = ray.beyond, marbles[beyond] == nil else { return nil }
            return beyond
        }
    }

    func canMove(_ seat: Int) -> Bool {
        marbles.contains { point, owner in
            owner == seat && (!steps(from: point).isEmpty || !jumps(from: point, origin: point).isEmpty)
        }
    }

    /// A valid prefix is also a possible stopping point after the first landing.
    private enum Route { case origin, step, jumps }

    private func route(_ path: [StarPoint], for seat: Int) -> Route? {
        guard let origin = path.first, marbles[origin] == seat,
              path.count <= StarPoint.all.count else { return nil }
        if path.count == 1 { return .origin }
        if steps(from: origin).contains(path[1]) { return path.count == 2 ? .step : nil }
        var visited: Set<StarPoint> = [origin]
        var previous = origin
        for landing in path.dropFirst() {
            guard visited.insert(landing).inserted,
                  jumps(from: previous, origin: origin).contains(landing) else { return nil }
            previous = landing
        }
        return .jumps
    }

    func destinations(after path: [StarPoint], for seat: Int) -> [StarPoint] {
        guard let first = path.first, let last = path.last,
              let kind = route(path, for: seat) else { return [] }
        switch kind {
        case .origin: return steps(from: first) + jumps(from: first, origin: first)
        case .step: return []
        case .jumps: return jumps(from: last, origin: first).filter { !path.contains($0) }
        }
    }

    func isLegal(_ move: StarMove, for seat: Int) -> Bool {
        move.path.count > 1 && route(move.path, for: seat) != nil
    }

    mutating func play(_ move: StarMove, by seat: Int) -> Bool {
        guard let from = move.path.first, let to = move.path.last,
              isLegal(move, for: seat) else { return false }
        marbles[from] = nil
        marbles[to] = seat
        return true
    }

    /// A committed move always has an origin and an occupied final landing.
    mutating func reverse(_ move: StarMove) -> Int? {
        guard let from = move.path.first, let to = move.path.last, let seat = marbles[to] else { return nil }
        marbles[to] = nil
        marbles[from] = seat
        return seat
    }
}
