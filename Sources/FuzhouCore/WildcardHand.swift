/// Finds a legal concealed grouping while retaining the physical faces for the result screen.
enum WildcardHand {
    private struct Template {
        let kind: RegionalHand.Group.Kind
        let indices: [Int]
    }

    private static let kinds = RegionalHand.kinds
    private static let pairs = kinds.indices.map { Template(kind: .pair, indices: [$0, $0]) }
    private static let sets = kinds.indices.map { Template(kind: .triplet, indices: [$0, $0, $0]) }
        + kinds.indices.compactMap { index in
            let tile = kinds[index]
            guard tile.suit.isNumbered, tile.rank <= 7 else { return nil }
            return Template(kind: .sequence, indices: [index, index + 1, index + 2])
        }
    private static let setsByTile = kinds.indices.map { index in sets.filter { $0.indices.contains(index) } }

    static func groups(_ tiles: [TileKind], wildcards: Set<TileKind>, sets setCount: Int,
                       needsPair: Bool = true) -> [RegionalHand.Group]? {
        guard setCount >= 0, tiles.count == 3 * setCount + (needsPair ? 2 : 0) else { return nil }
        if needsPair, !tiles.contains(where: wildcards.contains) {
            return RegionalHand.shapes(tiles, sets: setCount, exposed: 0).first?.groups
        }
        return search(tiles, wildcards: wildcards, sets: setCount, needsPair: needsPair)
    }

    private static func search(_ tiles: [TileKind], wildcards: Set<TileKind>, sets setCount: Int,
                               needsPair: Bool) -> [RegionalHand.Group]? {
        var counts = Array(repeating: UInt8(0), count: kinds.count)
        var wild: [TileKind] = []
        for tile in tiles {
            if wildcards.contains(tile) {
                wild.append(tile)
            } else {
                guard let index = RegionalHand.index(of: tile), counts[index] < 4 else { return nil }
                counts[index] += 1
            }
        }
        var solver = Search(counts: counts, wild: wild.sorted())
        if !needsPair { return solver.findSets(setCount) }
        for pair in pairs where counts[pair.indices[0]] > 0 {
            if let groups = solver.match(pair, requiringNaturalAt: 0, thenSets: setCount) { return groups }
        }
        // A pair made entirely of wildcards is available regardless of the represented face.
        return solver.match(pairs[0], requiringNaturalAt: nil, thenSets: setCount, wildOnly: true)
    }

    private struct Search {
        struct State: Hashable {
            let counts: [UInt8]
            let wildCount: Int
        }

        var counts: [UInt8]
        var wild: [TileKind]
        var failed: Set<State> = []

        mutating func findSets(_ remaining: Int) -> [RegionalHand.Group]? {
            if remaining == 0 { return [] }
            guard let first = counts.firstIndex(where: { $0 != 0 }) else {
                guard wild.count == 3 * remaining else { return nil }
                return (0..<remaining).map { index in
                    .init(kind: .triplet, tiles: Array(wild[(3 * index)..<(3 * index + 3)]))
                }
            }
            let state = State(counts: counts, wildCount: wild.count)
            guard !failed.contains(state) else { return nil }
            for template in setsByTile[first] {
                let anchor = template.indices.firstIndex(of: first)
                if let groups = match(template, requiringNaturalAt: anchor, thenSets: remaining - 1) { return groups }
            }
            failed.insert(state)
            return nil
        }

        mutating func match(_ template: Template, requiringNaturalAt anchor: Int?, thenSets remaining: Int,
                            wildOnly: Bool = false, slot: Int = 0,
                            faces: [TileKind] = []) -> [RegionalHand.Group]? {
            if slot == template.indices.count {
                guard let rest = findSets(remaining) else { return nil }
                return [.init(kind: template.kind, tiles: faces)] + rest
            }
            let index = template.indices[slot]
            if !wildOnly, counts[index] > 0 {
                counts[index] -= 1
                let match = match(template, requiringNaturalAt: anchor, thenSets: remaining,
                                  slot: slot + 1, faces: faces + [kinds[index]])
                counts[index] += 1
                if let match { return match }
            }
            if slot != anchor, let tile = wild.popLast() {
                let match = match(template, requiringNaturalAt: anchor, thenSets: remaining,
                                  wildOnly: wildOnly, slot: slot + 1, faces: faces + [tile])
                wild.append(tile)
                return match
            }
            return nil
        }
    }
}
