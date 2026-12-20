import BoardKit
import Foundation
import PlayTogetherAccess
import PlayTogetherKit
import XCTest
import XiangqiCore
@testable import BoardGames

final class BoardRoundTests: XCTestCase {
    func testOnlyReturningPlayersCanKeepDrawOffers() throws {
        for release in [false, true] {
            var room = try GameRoom(game: BoardTitle.xiangqi.newRound(), hostName: "A")
            let first = UUID(), token = UUID()
            try room.join(name: "B", token: token, connection: first)
            try room.start()
            try room.submit(.init(revision: room.revision, move: .xiangqi(.agreement(.request(.draw)))), from: first)
            let offer = try XCTUnwrap(room.hostSnapshot.game?.proposal)
            room.disconnect(first)
            let second = UUID()
            try room.join(name: "B", token: token, connection: second)
            XCTAssertEqual(room.hostSnapshot.game?.proposal, offer)
            room.disconnect(second)
            if release { try room.openSeat(at: 1) }
            try room.replace(at: 1, name: "C", token: UUID(), connection: UUID())
            XCTAssertNil(room.hostSnapshot.game?.proposal)
            XCTAssertThrowsError(try room.submitHost(.init(revision: room.revision, move: .xiangqi(.agreement(.accept(offer.id))))))
            XCTAssertEqual(room.phase, .playing)
        }
    }

    @MainActor
    func testSeparateSavesShareOneDailyAllowanceAndLoadOriginalGomoku() throws {
        let suite = "SavedPractice." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = BoardAccess(defaults: defaults, keychainService: nil)
        var legacy = GomokuMatch()
        try legacy.apply(.place(.init(row: 7, column: 7)), by: 0)
        XCTAssertTrue(try access.beginPractice(key: "gomoku.v1", save: JSONEncoder().encode(legacy)))
        var xq = BoardTitle.xiangqi.newRound()
        XCTAssertTrue(access.beginRound(xq))
        let first = XiangqiMove(from: .init(row: 6, column: 4), to: .init(row: 5, column: 4))
        try xq.apply(.xiangqi(.play(first)), by: 0)
        try xq.apply(XCTUnwrap(xq.computerMove()), by: 1)
        access.recordRound(xq)
        let restored = BoardAccess(defaults: defaults, keychainService: nil)
        XCTAssertEqual(restored.remainingPractice, 0)
        XCTAssertEqual(restored.practice(.gomoku)?.view(for: 0), .gomoku(legacy.view(for: 0)))
        var saved = try XCTUnwrap(restored.practice(.xiangqi))
        XCTAssertEqual(saved.view(for: 0), xq.view(for: 0))
        try saved.undoPracticeTurn()
        XCTAssertEqual(saved.turn, .player(0))
        XCTAssertEqual(saved.view(for: 0).moveCount, 0)
        XCTAssertFalse(restored.beginRound(BoardTitle.xiangqi.newRound()))
        XCTAssertEqual(restored.practice(.xiangqi)?.view(for: 0), xq.view(for: 0))
    }
}
