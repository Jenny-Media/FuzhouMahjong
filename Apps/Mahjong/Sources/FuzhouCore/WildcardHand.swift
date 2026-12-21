/// Finds a legal concealed grouping while retaining the physical faces for the result screen.
enum WildcardHand {
    enum Sets {
        case standard, nanchang, pungs
    }

    private struct Template {
        let kind: RegionalHand.Group.Kind
        let indices: [Int]
    }

    private static let kinds = RegionalHand.kinds
    private static let pairs = kinds.indices.map { Template(kind: .pair, indices: [$0, $0]) }
    private static let pungs = kinds.indices.map { Template(kind: .triplet, indices: [$0, $0, $0]) }
    private static let sets = pungs + kinds.indices.compactMap { index in
            let tile = kinds[index]
            guard tile.suit.isNumbered, tile.rank <= 7 else { return nil }
            return Template(kind: .sequence, indices: [index, index + 1, index + 2])
        }
    private static let setsByTile = kinds.indices.map { index in sets.filter { $0.indices.contains(index) } }

    private static let nanchangSetsByTile = kinds.indices.map { index in
        setsByTile[index] + NanchangScoring.honorChows.compactMap { chow in
            let indices = chow.compactMap(RegionalHand.index)
            return indices.contains(index) ? Template(kind: .sequence, indices: indices) : nil
        }
    }
    private static let pungsByTile = pungs.map { [$0] }

    static func groups(_ tiles: [TileKind], wildcards: Set<TileKind>, sets setCount: Int,
                       needsPair: Bool = true, using sets: Sets = .standard,
                       showsSubstitutions: Bool = false, allowedFaces: Set<TileKind>? = nil,
                       allowedPairFaces: Set<TileKind>? = nil) -> [RegionalHand.Group]? {
        guard setCount >= 0, tiles.count == 3 * setCount + (needsPair ? 2 : 0) else { return nil }
        if sets == .standard, needsPair, allowedFaces == nil, allowedPairFaces == nil, !tiles.contains(where: wildcards.contains) {
            return RegionalHand.shapes(tiles, sets: setCount, exposed: 0).first?.groups
        }
        let templates = switch sets {
        case .standard: setsByTile
        case .nanchang: nanchangSetsByTile
        case .pungs: pungsByTile
        }
        return search(tiles, wildcards: wildcards, sets: setCount, needsPair: needsPair,
                      templates: templates, showsSubstitutions: showsSubstitutions,
                      allowedFaces: allowedFaces, allowedPairFaces: allowedPairFaces)
    }

    private static func search(_ tiles: [TileKind], wildcards: Set<TileKind>, sets setCount: Int,
                               needsPair: Bool, templates: [[Template]], showsSubstitutions: Bool,
                               allowedFaces: Set<TileKind>?, allowedPairFaces: Set<TileKind>?) -> [RegionalHand.Group]? {
        var counts = Array(repeating: UInt8(0), count: kinds.count)
        var wild: [TileKind] = []
        for tile in tiles {
            if wildcards.contains(tile) {
                wild.append(tile)
            } else {
                guard allowedFaces?.contains(tile) != false,
                      let index = RegionalHand.index(of: tile), counts[index] < 4 else { return nil }
                counts[index] += 1
            }
        }
        var solver = Search(counts: counts, wild: wild.sorted(), templates: templates,
                            showsSubstitutions: showsSubstitutions, allowedFaces: allowedFaces)
        if !needsPair { return solver.findSets(setCount) }
        let candidates = (allowedFaces == nil && allowedPairFaces == nil) ? pairs : pairs.filter { pair in
            let tile = kinds[pair.indices[0]]
            return allowedFaces?.contains(tile) != false && allowedPairFaces?.contains(tile) != false
        }
        for pair in candidates where counts[pair.indices[0]] > 0 {
            if let groups = solver.match(pair, requiringNaturalAt: 0, thenSets: setCount) { return groups }
        }
        // A pair made entirely of wildcards is available regardless of the represented face.
        guard let first = wild.first else { return nil }
        let natural = candidates.first { kinds[$0.indices[0]] == first }
        guard let pair = (allowedFaces != nil || allowedPairFaces != nil ? natural : nil) ?? candidates.first else { return nil }
        return solver.match(pair, requiringNaturalAt: nil, thenSets: setCount, wildOnly: true)
    }

    private struct Search {
        struct State: Hashable {
            let counts: [UInt8]
            let wildCount: Int
        }

        var counts: [UInt8]
        var wild: [TileKind]
        let templates: [[Template]]
        let showsSubstitutions: Bool
        let allowedFaces: Set<TileKind>?
        var failed: Set<State> = []

        mutating func findSets(_ remaining: Int) -> [RegionalHand.Group]? {
            if remaining == 0 { return [] }
            guard let first = counts.firstIndex(where: { $0 != 0 }) else {
                guard wild.count == 3 * remaining else { return nil }
                return (0..<remaining).map { index in
                    let faces = Array(wild[(3 * index)..<(3 * index + 3)])
                    let first = faces[0]
                    let representedFace = allowedFaces?.contains(first) == false ? allowedFaces?.min() ?? first : first
                    let represented = Array(repeating: representedFace, count: 3)
                    return group(.triplet, faces: faces, represented: represented)
                }
            }
            let state = State(counts: counts, wildCount: wild.count)
            guard !failed.contains(state) else { return nil }
            for template in templates[first] where template.indices.allSatisfy({ allowedFaces?.contains(kinds[$0]) != false }) {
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
                return [group(template.kind, faces: faces, represented: template.indices.map { kinds[$0] })] + rest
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

        private func group(_ kind: RegionalHand.Group.Kind, faces: [TileKind],
                           represented: [TileKind]) -> RegionalHand.Group {
            let substitutions = showsSubstitutions ? Dictionary(uniqueKeysWithValues: faces.indices.compactMap {
                faces[$0] == represented[$0] ? nil : ($0, represented[$0])
            }) : [:]
            return .init(kind: kind, tiles: faces, wildcardFaces: substitutions.isEmpty ? nil : substitutions)
        }
    }
}
