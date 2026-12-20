import BoardKit
import GomokuCore
import PlayTogetherKit
import XCTest
@testable import BoardGames

final class GomokuMatchTests: XCTestCase {
    func testOriginalSaveAndPublicBoardStillRoundTrip() throws {
        let bytes = Data(#"{"board":{"blackSeat":1,"moves":[{"row":1,"column":4}]}}"#.utf8)
        let decoder = JSONDecoder()
        let game = try decoder.decode(GomokuMatch.self, from: bytes)
        XCTAssertEqual(game.turn, .player(0))
        XCTAssertNil(game.proposal)
        let encoder = JSONEncoder()
        let roundTrip = try JSONSerialization.jsonObject(with: encoder.encode(game)) as? NSDictionary
        XCTAssertEqual(roundTrip, try JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
        let legacy = try encoder.encode(game.board)
        let view = try decoder.decode(GomokuMatch.VisibleState.self, from: legacy)
        XCTAssertEqual(view.board, game.board)
        XCTAssertFalse(view.supportsUndo)
        let updated = try encoder.encode(game.view(for: 0))
        XCTAssertTrue(try decoder.decode(GomokuMatch.VisibleState.self, from: updated).supportsUndo)
        XCTAssertEqual(try decoder.decode(GomokuGame.self, from: updated), game.board)
    }

    func testTakebackNeedsOpponentAndRejectsDelayedApprovalAfterReconnect() throws {
        var room = try GameRoom(game: GomokuMatch(), hostName: "A")
        let token = UUID(), prior = UUID(), current = UUID()
        try room.join(name: "B", token: token, connection: prior)
        try room.start()
        try room.submitHost(.init(revision: room.revision, move: .place(.init(row: 4, column: 8))))
        XCTAssertThrowsError(try room.submit(.init(revision: room.revision, move: .agreement(.request(.undo))), from: prior))
        try room.submitHost(.init(revision: room.revision, move: .agreement(.request(.undo))))
        let request = try XCTUnwrap(room.game.proposal)
        XCTAssertThrowsError(try room.submitHost(.init(revision: room.revision, move: .agreement(.accept(request.id)))))
        room.disconnect(prior)
        room = try JSONDecoder().decode(GameRoom<GomokuMatch>.self, from: JSONEncoder().encode(room))
        try room.join(name: "B", token: token, connection: current)
        XCTAssertEqual(try room.snapshot(for: current).game?.proposal, request)
        try room.submit(.init(revision: room.revision, move: .agreement(.accept(request.id))), from: current)
        XCTAssertTrue(room.game.board.moves.isEmpty)
        XCTAssertTrue(room.hostSnapshot.canAct)
        try room.submitHost(.init(revision: room.revision, move: .place(.init(row: 2, column: 6))))
        try room.submitHost(.init(revision: room.revision, move: .agreement(.request(.undo))))
        XCTAssertThrowsError(try room.submit(.init(revision: room.revision, move: .agreement(.accept(request.id))), from: current))
        try room.submit(.init(revision: room.revision, move: .place(.init(row: 3, column: 7))), from: current)
        XCTAssertNil(room.game.proposal)
        XCTAssertEqual(room.game.board.moves.count, 2)
    }

    func testPracticeUndoReturnsToLastHumanDecision() throws {
        var game = GomokuMatch()
        try game.apply(.resign, by: 0)
        game = try game.nextRound()
        try game.apply(.place(.init(row: 7, column: 7)), by: 1)
        XCTAssertThrowsError(try game.undoPracticeTurn())
        let before = game.board
        try game.apply(.place(.init(row: 4, column: 5)), by: 0)
        try game.apply(.place(.init(row: 4, column: 6)), by: 1)
        try game.undoPracticeTurn()
        XCTAssertEqual(game.board, before)
        XCTAssertEqual(game.turn, .player(0))
    }

    func testPlayingBothSidesAcrossLostReplyWinningMoveAndRematch() throws {
        var room = try GameRoom(game: GomokuMatch(), hostName: "A")
        let token = UUID()
        var peer = UUID()
        try room.join(name: "B", token: token, connection: peer)
        try room.start()
        for i in 0..<9 {
            let move = GomokuMatch.Move.place(.init(row: 7 + i % 2, column: i / 2))
            let action = RoomAction(revision: room.revision, move: move)
            if i.isMultiple(of: 2) {
                XCTAssertThrowsError(try room.submit(action, from: peer))
                try room.submitHost(action)
            } else {
                let receipt = try room.submit(action, from: peer)
                if i == 3 {
                    let before = try room.snapshot(for: peer)
                    room.disconnect(peer)
                    XCTAssertEqual(room.phase, .paused)
                    peer = UUID()
                    try room.join(name: "B", token: token, connection: peer)
                    let restored = try room.snapshot(for: peer)
                    XCTAssertEqual(restored.game, before.game)
                    XCTAssertEqual(restored.lastReceipt, receipt)
                    XCTAssertThrowsError(try room.submit(action, from: peer))
                }
            }
            XCTAssertEqual(try room.snapshot(for: peer).game, room.hostSnapshot.game)
        }
        XCTAssertEqual(room.phase, .finished)
        XCTAssertEqual(room.game.board.winner, .black)
        let next = try room.game.nextRound()
        try room.rematch(game: next)
        XCTAssertTrue(try room.snapshot(for: peer).canAct)
        XCTAssertFalse(room.hostSnapshot.canAct)
        try room.submitHost(.init(revision: room.revision, move: .resign))
        XCTAssertEqual(try room.snapshot(for: peer).game?.board.outcome, .resigned(.white))
        XCTAssertEqual(room.game.board.winner, .black)
    }

    func testComputerUnderstandsAlternatingFirstPlayer() throws {
        var match = GomokuMatch()
        try match.apply(.resign, by: 0)
        match = try match.nextRound()
        XCTAssertEqual(match.turn, .player(1))
        let first = try XCTUnwrap(match.board.computerMove())
        try match.apply(.place(first), by: 1)
        XCTAssertEqual(match.board.stone(at: first), .black)
        XCTAssertThrowsError(try match.apply(.place(first), by: 0))
        XCTAssertEqual(match.turn, .player(0))
    }
}
