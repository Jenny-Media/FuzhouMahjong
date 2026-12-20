import XCTest
@testable import ChessCore

func square(_ name: String) -> ChessPoint {
    let bytes = Array(name.utf8)
    precondition(bytes.count == 2 && (97...104).contains(bytes[0]) && (49...56).contains(bytes[1]))
    return ChessPoint(row: 56 - Int(bytes[1]), column: Int(bytes[0]) - 97)
}

func move(_ name: String, promotion: ChessKind? = nil) -> ChessMove {
    ChessMove(from: square(String(name.prefix(2))), to: square(String(name.suffix(2))), promotion: promotion)
}

extension ChessGame {
    mutating func play(_ sequence: String, file: StaticString = #filePath, line: UInt = #line) {
        for token in sequence.split(separator: " ") {
            guard let side = turn, play(move(String(token)), by: side) else {
                XCTFail("Rejected \(token) on ply \(moves.count + 1)", file: file, line: line)
                return
            }
        }
    }

    func restored() throws -> Self {
        try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(self))
    }
}

/// Parse the fields used in the test positions. The production decoder accepts only regular games.
func position(_ fen: String) -> ChessPosition {
    let fields = fen.split(separator: " ")
    let ranks = fields[0].split(separator: "/")
    precondition(ranks.count == 8)
    let symbols: [String: ChessKind] = ["k": .king, "q": .queen, "r": .rook, "b": .bishop, "n": .knight, "p": .pawn]
    var pieces = [ChessPoint: ChessPiece]()
    for (row, rank) in ranks.enumerated() {
        var file = 0
        for character in rank {
            if let skip = character.wholeNumberValue {
                file += skip
            } else {
                let kind = symbols[character.lowercased()]!
                let color: ChessSide = character.isUppercase ? .white : .black
                pieces[ChessPoint(row: row, column: file)] = ChessPiece(side: color, kind: kind)
                file += 1
            }
        }
        precondition(file == 8)
    }
    let rooks: [Character: Int] = ["K": 63, "Q": 56, "k": 7, "q": 0]
    let rights = Set(fields[2].compactMap { rooks[$0] })
    return ChessPosition(pieces: pieces, side: fields[1] == "w" ? .white : .black, rights: rights,
                         enPassant: fields[3] == "-" ? nil : square(String(fields[3])),
                         halfmoveClock: fields.count < 5 ? 0 : Int(fields[4])!)
}

final class ChessPerftTests: XCTestCase {
    private func perft(_ board: ChessPosition, _ depth: Int) -> Int {
        if depth == 1 { return board.legalMoves.count }
        return board.legalMoves.reduce(0) { $0 + perft(board.advancing($1), depth - 1) }
    }

    func testOpening() {
        let opening = ChessPosition()
        XCTAssertEqual(perft(opening, 1), 20)
        XCTAssertEqual(perft(opening, 2), 400)
        XCTAssertEqual(perft(opening, 3), 8_902)
    }

    func testKiwipete() {
        let board = position("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -")
        XCTAssertEqual(perft(board, 1), 48)
        XCTAssertEqual(perft(board, 2), 2_039)
        XCTAssertEqual(perft(board, 3), 97_862)
    }

    func testRookEndgameAndPromotions() {
        let end = position("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -")
        XCTAssertEqual(perft(end, 3), 2_812)
        let promotions = position("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq -")
        XCTAssertEqual(perft(promotions, 3), 9_467)
    }
}
