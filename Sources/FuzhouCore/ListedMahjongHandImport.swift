/// Expands authored rules when opening a file or a saved table.
struct ListedMahjongHandImport: Decodable {
    private let edition: ListedMahjongHandList.Edition
    private let printing: String
    private let hands: [ListedMahjongHand]?
    private let handTemplates: [Template]?
    private let wrightPattersonPoints: WrightPattersonPointTable?

    func expanded() throws -> ListedMahjongHandList {
        var concrete = hands ?? []
        let templates = handTemplates ?? []
        let authored = templates.isEmpty ? nil : (literalCount: concrete.count, templates: templates)
        let limit = ListedMahjongHandList.maximumHands
        guard concrete.count + templates.count <= limit else { throw ListedMahjongHandList.Invalid.listSize }
        for (index, template) in templates.enumerated() {
            concrete += try template.expand(index: index, limit: limit - concrete.count)
        }
        return ListedMahjongHandList(edition: edition, printing: printing, hands: concrete,
                                     wrightPattersonPoints: wrightPattersonPoints, authored: authored)
    }

    struct Template: Codable {
        struct Group: Codable {
            let faces: [String]
            let canExpose: Bool
            let allowsJokers: Bool
            let replacementKong: Bool?
        }

        let handID: String
        let points: Int
        let requiresConcealed: Bool
        let jokerlessBonus: Bool?
        let declaredLimit: Int?
        let wrightPattersonDoubles: WrightPattersonHandDoubles?
        let groups: [Group]
        let variations: [[[String: String]]]

        func expand(index: Int, limit: Int) throws -> [ListedMahjongHand] {
            let invalid = ListedMahjongHandList.Invalid.template(index)
            guard (1...14).contains(groups.count), groups.allSatisfy({ (1...6).contains($0.faces.count) }),
                  !variations.isEmpty else { throw invalid }
            let patterns = groups.flatMap(\.faces)
            var names: Set<String> = []
            var rows: [[String: String]] = [[:]]
            for dimension in variations {
                guard let first = dimension.first, !first.isEmpty else { throw invalid }
                let keys = Set(first.keys)
                guard names.isDisjoint(with: keys), keys.allSatisfy({ name in
                    !name.isEmpty && !name.contains("{") && !name.contains("}")
                        && patterns.contains { $0.contains("{\(name)}") }
                }), dimension.allSatisfy({ option in
                    Set(option.keys) == keys && option.values.allSatisfy { value in
                        (1...2).contains(value.count) && !value.contains("{") && !value.contains("}")
                    }
                }) else { throw invalid }
                guard rows.count <= limit / dimension.count else { throw ListedMahjongHandList.Invalid.listSize }
                names.formUnion(keys)
                rows = rows.flatMap { row in dimension.map { row.merging($0) { existing, _ in existing } } }
            }

            return try rows.map { row in
                let groups = try groups.map { group in
                    let faces = try group.faces.map { pattern in
                        let code = row.reduce(pattern) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
                        guard let face = ListedMahjongHand.Face(code: code) else { throw invalid }
                        return face
                    }
                    return ListedMahjongHand.Group(faces: faces, canExpose: group.canExpose,
                                                   allowsJokers: group.allowsJokers, replacementKong: group.replacementKong)
                }
                return ListedMahjongHand(handID: handID, points: points, groups: groups, requiresConcealed: requiresConcealed,
                                         jokerlessBonus: jokerlessBonus, declaredLimit: declaredLimit,
                                         wrightPattersonDoubles: wrightPattersonDoubles)
            }
        }
    }
}
