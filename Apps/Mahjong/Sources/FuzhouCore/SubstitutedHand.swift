/// Enumerates exact assignments for tables whose wildcards can represent different sets of tiles.
enum SubstitutedHand {
    struct Template {
        let kind: RegionalHand.Group.Kind
        let faces: [TileKind]
    }

    private static let faces = RegionalHand.kinds
    private static let pungs = faces.map { Template(kind: .triplet, faces: [$0, $0, $0]) }
    static let pairs = faces.map { Template(kind: .pair, faces: [$0, $0]) }
    static let groups = pungs
        + faces.compactMap { face in
            guard face.suit.isNumbered, face.rank <= 7 else { return nil }
            return Template(kind: .sequence, faces: (0...2).map { TileKind(face.suit, face.rank + $0) })
        }

    /// Returning true from the visitor stops search after a matching interpretation.
    @discardableResult
    static func visit(_ tiles: [TileKind], sets: Int, pairs pairCount: Int = 1, wildcards: Set<TileKind>,
                      allowsSequences: Bool = true, canRepresent: @escaping (TileKind, TileKind) -> Bool,
                      _ visitor: ([RegionalHand.Group]) -> Bool) -> Bool {
        guard sets >= 0, pairCount >= 0, tiles.count == sets * 3 + pairCount * 2 else { return false }
        let distinct = Set(tiles).sorted()
        let fills = Dictionary(uniqueKeysWithValues: distinct.map { physical in
            let represented = wildcards.contains(physical) ? faces.filter { canRepresent(physical, $0) } : [physical]
            return (physical, Set(represented))
        })
        let search = Search(fills: fills, wildcards: wildcards, allowedSets: allowsSequences ? groups : pungs)
        return search.visit(tiles.sorted(), sets: sets, pairs: pairCount, prior: [], visitor)
    }

    /// Matches an actual discard and tiles held by a caller against a particular exposed set.
    static func fit(_ tiles: [TileKind], template: Template, wildcards: Set<TileKind>,
                    canRepresent: (TileKind, TileKind) -> Bool) -> RegionalHand.Group? {
        guard tiles.count == template.faces.count else { return nil }
        var available = Array(tiles.indices)
        var assignments: [Int] = []
        func assign(_ slot: Int) -> Bool {
            if slot == template.faces.count { return true }
            let represented = template.faces[slot]
            var seen: Set<TileKind> = []
            let candidates = available.sorted { (tiles[$0] != represented ? 1 : 0, $0) < (tiles[$1] != represented ? 1 : 0, $1) }
            for index in candidates {
                let actual = tiles[index]
                guard seen.insert(actual).inserted, actual == represented || (wildcards.contains(actual)
                    && canRepresent(actual, represented)) else { continue }
                let old = available
                available.removeAll { $0 == index }
                assignments.append(index)
                if assign(slot + 1) { return true }
                assignments.removeLast()
                available = old
            }
            return false
        }
        guard assign(0) else { return nil }
        return group(template, physical: assignments.map { tiles[$0] })
    }

    private static func group(_ template: Template, physical: [TileKind]) -> RegionalHand.Group {
        let substitutions = Dictionary(uniqueKeysWithValues: physical.indices.compactMap { index in
            physical[index] == template.faces[index] ? nil : (index, template.faces[index])
        })
        return .init(kind: template.kind, tiles: physical, wildcardFaces: substitutions.isEmpty ? nil : substitutions)
    }

    private struct Search {
        let fills: [TileKind: Set<TileKind>]
        let wildcards: Set<TileKind>
        let allowedSets: [Template]

        func visit(_ tiles: [TileKind], sets: Int, pairs pairCount: Int, prior: [RegionalHand.Group],
                   _ visitor: ([RegionalHand.Group]) -> Bool) -> Bool {
            guard let anchor = tiles.first(where: { !wildcards.contains($0) }) ?? tiles.first else {
                return visitor(prior)
            }
            let possible = fills[anchor, default: []]
            let templates = (sets > 0 ? allowedSets : []) + (pairCount > 0 ? pairs : [])
            for template in templates {
                for index in template.faces.indices where possible.contains(template.faces[index])
                    && template.faces.firstIndex(of: template.faces[index]) == index {
                    let matched = match(template, tiles: tiles, anchor: anchor, at: index) { remainder, group in
                        visit(remainder, sets: sets - (group.kind == .pair ? 0 : 1),
                              pairs: pairCount - (group.kind == .pair ? 1 : 0), prior: prior + [group], visitor)
                    }
                    if matched { return true }
                }
            }
            return false
        }

        private func match(_ template: Template, tiles: [TileKind], anchor: TileKind, at anchorSlot: Int,
                           slot: Int = 0, physical: [TileKind] = [],
                           _ visitor: ([TileKind], RegionalHand.Group) -> Bool) -> Bool {
            if slot == template.faces.count { return visitor(tiles, group(template, physical: physical)) }
            let represented = template.faces[slot]
            var seen: Set<TileKind> = []
            for index in tiles.indices {
                let tile = tiles[index]
                guard seen.insert(tile).inserted, fills[tile, default: []].contains(represented),
                      slot != anchorSlot || tile == anchor else { continue }
                var rest = tiles
                rest.remove(at: index)
                if match(template, tiles: rest, anchor: anchor, at: anchorSlot, slot: slot + 1,
                         physical: physical + [tile], visitor) { return true }
            }
            return false
        }
    }
}
