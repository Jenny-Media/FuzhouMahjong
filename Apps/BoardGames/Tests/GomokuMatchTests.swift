import GomokuCore
import PlayTogetherKit
import XCTest
@testable import BoardGames

final class GomokuMatchTests: XCTestCase {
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
        XCTAssertEqual(try room.snapshot(for: peer).game?.outcome, .resigned(.white))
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
