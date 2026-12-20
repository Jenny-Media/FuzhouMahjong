/// An internal snapshot is cheap to copy. All live and restored games start at the opening.
struct ChessPosition: Equatable, Sendable {
    private(set) var cells = [ChessPiece?](repeating: nil, count: 64)
    private(set) var side = ChessSide.white
    private(set) var halfmoveClock = 0
    private(set) var enPassant: Int?
    /// Initial rook squares whose castling rights survive.
    private var rights: Set<Int> = [0, 7, 56, 63]
    private var whiteKing = 60
    private var blackKing = 4
    private var king: Int { side == .white ? whiteKing : blackKing }

    init() {
        let back: [ChessKind] = [.rook, .knight, .bishop, .queen, .king, .bishop, .knight, .rook]
        for color in [ChessSide.white, .black] {
            for (file, kind) in back.enumerated() {
                cells[color.homeRow * 8 + file] = ChessPiece(side: color, kind: kind)
                cells[(color.homeRow + color.forward) * 8 + file] = ChessPiece(side: color, kind: .pawn)
            }
        }
    }

    /// Hand-built positions for module tests only.
    init(pieces: [ChessPoint: ChessPiece], side: ChessSide, rights: Set<Int> = [],
         enPassant: ChessPoint? = nil, halfmoveClock: Int = 0) {
        self.side = side
        self.rights = rights
        self.enPassant = enPassant?.index
        self.halfmoveClock = halfmoveClock
        for (point, piece) in pieces {
            guard let index = point.index else { continue }
            if piece.kind == .king {
                if piece.side == .white { whiteKing = index } else { blackKing = index }
            }
            cells[index] = piece
        }
    }

    func piece(at point: ChessPoint) -> ChessPiece? {
        guard let index = point.index else { return nil }
        return cells[index]
    }

    func hasCastlingRight(for color: ChessSide, kingSide: Bool) -> Bool {
        rights.contains(color.homeRow * 8 + (kingSide ? 7 : 0))
    }

    var inCheck: Bool { attacked(king, by: side.opponent) }

    /// Attacks include pinned attackers. Never recurse into the attacker's legal moves.
    private func attacked(_ target: Int, by enemy: ChessSide) -> Bool {
        let knight = ChessPiece(side: enemy, kind: .knight)
        if Self.paths[target].knights.contains(where: { cells[$0] == knight }) { return true }
        for ray in Self.paths[target].rays {
            for index in ray.squares {
                guard let piece = cells[index] else { continue }
                guard piece.side == enemy else { break }
                switch piece.kind {
                case .queen: return true
                case .rook: if !ray.diagonal { return true }
                case .bishop: if ray.diagonal { return true }
                case .king: if index == ray.squares.first { return true }
                case .pawn:
                    if ray.diagonal && index == ray.squares.first && target / 8 - index / 8 == enemy.forward {
                        return true
                    }
                case .knight: break
                }
                break
            }
        }
        return false
    }

    var hasLegalMove: Bool {
        for source in cells.indices where cells[source]?.side == side {
            if !legalMoves(from: ChessPoint(index: source)).isEmpty { return true }
        }
        return false
    }

    var legalMoves: [ChessMove] {
        var moves = [ChessMove]()
        for source in cells.indices where cells[source]?.side == side {
            moves.append(contentsOf: legalMoves(from: ChessPoint(index: source)))
        }
        return moves
    }

    func legalMoves(from point: ChessPoint) -> [ChessMove] {
        guard let source = point.index, let piece = cells[source], piece.side == side else { return [] }
        var moves = [ChessMove]()
        func consider(_ target: Int) {
            guard cells[target]?.side != side, cells[target]?.kind != .king else { return }
            let destination = ChessPoint(index: target)
            let move = ChessMove(from: point, to: destination)
            // Occupancy is identical for all promotion choices, so test king safety once.
            let next = advancing(move)
            guard !next.attacked(piece.kind == .king ? target : king, by: side.opponent) else { return }
            if piece.kind == .pawn && destination.row == side.opponent.homeRow {
                for promotion in ChessKind.promotions {
                    moves.append(ChessMove(from: point, to: destination, promotion: promotion))
                }
            } else {
                moves.append(move)
            }
        }

        switch piece.kind {
        case .knight:
            for target in Self.paths[source].knights { consider(target) }
        case .bishop, .rook, .queen:
            for ray in Self.paths[source].rays {
                if piece.kind == .rook && ray.diagonal || piece.kind == .bishop && !ray.diagonal { continue }
                for target in ray.squares {
                    consider(target)
                    if cells[target] != nil { break }
                }
            }
        case .king:
            for ray in Self.paths[source].rays {
                if let target = ray.squares.first { consider(target) }
            }
            if source == side.homeRow * 8 + 4 && !inCheck {
                for step in [-1, 1] {
                    let rook = source + (step < 0 ? -4 : 3)
                    guard rights.contains(rook), cells[rook] == ChessPiece(side: side, kind: .rook),
                          cells[source + step] == nil, cells[source + 2 * step] == nil,
                          step > 0 || cells[source - 3] == nil,
                          !attacked(source + step, by: side.opponent) else { continue }
                    consider(source + 2 * step)
                }
            }
        case .pawn:
            let forward = side.forward * 8
            let one = source + forward
            guard cells.indices.contains(one) else { return [] }
            if cells[one] == nil {
                consider(one)
                if point.row == side.homeRow + side.forward && cells[one + forward] == nil {
                    consider(one + forward)
                }
            }
            for step in [-1, 1] where (0..<8).contains(point.column + step) {
                let target = one + step
                if cells[target] != nil ||
                    (target == enPassant && cells[target - forward] == ChessPiece(side: side.opponent, kind: .pawn)) {
                    consider(target)
                }
            }
        }
        return moves
    }

    /// Call only with a generated move. Apply every part of a special move before checking king safety.
    func advancing(_ move: ChessMove) -> Self {
        let source = move.from.index!, target = move.to.index!
        let piece = cells[source]!
        var next = self
        next.side = side.opponent
        next.halfmoveClock = piece.kind == .pawn || cells[target] != nil ? 0 : halfmoveClock + 1
        next.enPassant = nil
        if rights.contains(target) { next.rights.remove(target) }
        if rights.contains(source) { next.rights.remove(source) }
        switch piece.kind {
        case .king:
            if side == .white { next.whiteKing = target } else { next.blackKing = target }
            next.rights.remove(side.homeRow * 8)
            next.rights.remove(side.homeRow * 8 + 7)
            if abs(target - source) == 2 {
                let rook = target > source ? source + 3 : source - 4
                next.cells[(source + target) / 2] = cells[rook]
                next.cells[rook] = nil
            }
        case .pawn:
            if abs(target - source) == 16 {
                next.enPassant = (source + target) / 2
            } else if target == enPassant && cells[target] == nil {
                next.cells[target - side.forward * 8] = nil
            }
        default: break
        }
        next.cells[source] = nil
        next.cells[target] = ChessPiece(side: side, kind: move.promotion ?? piece.kind)
        return next
    }

    /// Only an actually legal en passant capture distinguishes otherwise identical positions.
    private var effectiveEnPassant: Int? {
        guard let target = enPassant else { return nil }
        for offset in [-1, 1] where (0..<8).contains(target % 8 + offset) {
            let point = ChessPoint(index: target - side.forward * 8 + offset)
            if piece(at: point)?.kind == .pawn, legalMoves(from: point).contains(where: { $0.to.index == target }) {
                return target
            }
        }
        return nil
    }

    func repeats(_ other: Self) -> Bool {
        side == other.side && rights == other.rights && cells == other.cells &&
            (enPassant == other.enPassant || effectiveEnPassant == other.effectiveEnPassant)
    }

    var insufficientMaterial: Bool {
        var loneKnight = false
        var bishopColor: Int?
        for index in cells.indices {
            guard let piece = cells[index] else { continue }
            switch piece.kind {
            case .king: continue
            case .knight:
                if bishopColor != nil || loneKnight { return false }
                loneKnight = true
            case .bishop:
                let color = (index / 8 + index % 8) % 2
                if loneKnight || (bishopColor != nil && bishopColor != color) { return false }
                bishopColor = color
            default: return false
            }
        }
        return true
    }
}

private extension ChessPosition {
    /// Reuse the same edge-safe paths for move generation and attack detection.
    struct Paths {
        let knights: [Int]
        let rays: [(diagonal: Bool, squares: [Int])]

        init(_ source: Int) {
            let row = source / 8, file = source % 8
            let jumps = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
            knights = jumps.compactMap { ChessPoint(row: row + $0.0, column: file + $0.1).index }
            let steps = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]
            rays = steps.compactMap { dr, dc in
                var squares: [Int] = []
                for distance in 1...7 {
                    let point = ChessPoint(row: row + dr * distance, column: file + dc * distance)
                    guard let index = point.index else { break }
                    squares.append(index)
                }
                return squares.isEmpty ? nil : (dr != 0 && dc != 0, squares)
            }
        }
    }

    static let paths = (0..<64).map(Paths.init)
}
