/// Positions compare by piece placement and side to move for repetition.
struct XiangqiPosition: Equatable, Sendable {
    private static let points = (0..<90).map { XiangqiPoint(index: $0) }
    private var cells = [XiangqiPiece?](repeating: nil, count: 90)
    private(set) var side: XiangqiSide

    init() {
        side = .red
        let back: [XiangqiKind] = [
            .chariot, .horse, .elephant, .advisor, .general, .advisor, .elephant, .horse, .chariot,
        ]
        for color in [XiangqiSide.black, .red] {
            let row = color == .black ? 0 : 9
            for (column, kind) in back.enumerated() {
                cells[row * 9 + column] = XiangqiPiece(side: color, kind: kind)
            }
            for column in [1, 7] {
                cells[(row + 2 * color.forward) * 9 + column] = XiangqiPiece(side: color, kind: .cannon)
            }
            for column in [0, 2, 4, 6, 8] {
                cells[(row + 3 * color.forward) * 9 + column] = XiangqiPiece(side: color, kind: .soldier)
            }
        }
    }

    // Hand-built reference positions stay internal. A saved game always starts at the opening.
    init(pieces: [XiangqiPoint: XiangqiPiece], side: XiangqiSide) {
        self.side = side
        for (point, piece) in pieces {
            if let index = point.index { cells[index] = piece }
        }
    }

    func piece(at point: XiangqiPoint) -> XiangqiPiece? {
        guard let index = point.index else { return nil }
        return cells[index]
    }

    var inCheck: Bool { threatened(side) }

    private func threatened(_ defender: XiangqiSide) -> Bool {
        guard let index = cells.firstIndex(of: XiangqiPiece(side: defender, kind: .general)) else {
            return true
        }
        let general = Self.points[index]
        for source in cells.indices {
            if let piece = cells[source], piece.side != defender,
               reaches(piece, from: Self.points[source], to: general) {
                return true
            }
        }
        return false
    }

    /// Both points must be on the board. Check attacks include facing generals.
    private func reaches(_ piece: XiangqiPiece, from: XiangqiPoint, to: XiangqiPoint) -> Bool {
        let dr = to.row - from.row
        let dc = to.column - from.column
        let height = abs(dr)
        let width = abs(dc)
        switch piece.kind {
        case .general:
            if dc == 0, self.piece(at: to)?.kind == .general {
                return screens(from: from, to: to) == 0
            }
            return height + width == 1 && piece.side.palaceContains(to)
        case .advisor:
            return height == 1 && width == 1 && piece.side.palaceContains(to)
        case .elephant:
            guard height == 2, width == 2, !piece.side.hasCrossedRiver(row: to.row) else { return false }
            let eye = XiangqiPoint(row: from.row + dr / 2, column: from.column + dc / 2)
            return self.piece(at: eye) == nil
        case .horse:
            guard height * width == 2 else { return false }
            let leg = XiangqiPoint(row: from.row + dr / 2, column: from.column + dc / 2)
            return self.piece(at: leg) == nil
        case .chariot, .cannon:
            guard dr == 0 || dc == 0 else { return false }
            let capture = piece.kind == .cannon && self.piece(at: to) != nil
            return screens(from: from, to: to) == (capture ? 1 : 0)
        case .soldier:
            if dc == 0 { return dr == piece.side.forward }
            return dr == 0 && width == 1 && piece.side.hasCrossedRiver(row: from.row)
        }
    }

    /// Count pieces strictly between distinct points on a rank or file.
    private func screens(from: XiangqiPoint, to: XiangqiPoint) -> Int {
        let start = from.row * 9 + from.column
        let end = to.row * 9 + to.column
        let step = from.row == to.row ? 1 : 9
        var count = 0
        for i in stride(from: min(start, end) + step, to: max(start, end), by: step) {
            if cells[i] != nil { count += 1 }
        }
        return count
    }

    func after(_ move: XiangqiMove) -> Self? {
        guard let source = move.from.index, let target = move.to.index,
              let piece = cells[source], piece.side == side else { return nil }
        return moving(piece, from: source, to: target)
    }

    /// Check the mover's general *after* lifting the piece and any captured unit.
    private func moving(_ piece: XiangqiPiece, from source: Int, to target: Int) -> Self? {
        guard cells[target]?.side != piece.side, cells[target]?.kind != .general,
              reaches(piece, from: Self.points[source], to: Self.points[target]) else { return nil }
        var next = self
        next.cells[source] = nil
        next.cells[target] = piece
        next.side = piece.side.opponent
        return next.threatened(piece.side) ? nil : next
    }

    func legalMoves(from point: XiangqiPoint) -> [XiangqiMove] {
        guard let source = point.index, let piece = cells[source], piece.side == side else { return [] }
        return cells.indices.compactMap { target in
            guard moving(piece, from: source, to: target) != nil else { return nil }
            return XiangqiMove(from: point, to: Self.points[target])
        }
    }

    var legalMoves: [XiangqiMove] {
        Self.points.flatMap { legalMoves(from: $0) }
    }

    var hasLegalMove: Bool {
        for source in cells.indices {
            guard let piece = cells[source], piece.side == side else { continue }
            if cells.indices.contains(where: { moving(piece, from: source, to: $0) != nil }) {
                return true
            }
        }
        return false
    }

    /// Possible captures by the piece just moved, as if it could move again.
    func chasedIndices(from point: XiangqiPoint) -> [Int] {
        guard let source = point.index, let piece = cells[source], piece.kind.canChase else { return [] }
        return cells.indices.filter { target in
            cells[target]?.kind.canChase == true && moving(piece, from: source, to: target) != nil
        }
    }
}

private extension XiangqiKind {
    var canChase: Bool { self == .chariot || self == .cannon || self == .horse }
}
