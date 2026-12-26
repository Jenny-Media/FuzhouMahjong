import BoardKit
import Foundation
import GomokuCore
import JunqiCore
import PlayTogetherAccess
import PlayTogetherKit
import PlayTogetherUI
import XCTest
import XiangqiCore
@testable import BoardGames

final class BoardRoundTests: XCTestCase {
    func testDifficultyIsPerGameAndEveryLevelSubmitsLegalMoves() throws {
        XCTAssertEqual(BoardTitle.chess.difficultyKey, "chess.difficulty")
        XCTAssertEqual(Set(BoardTitle.allCases.map(\.difficultyKey)).count, BoardTitle.allCases.count)
        for title in BoardTitle.allCases {
            for level in BoardDifficulty.allCases {
                var game = title.newRound()
                for _ in 0..<2 {
                    let move = try XCTUnwrap(game.computerMove(difficulty: level))
                    let seat = try XCTUnwrap(game.view(for: 0).activeSeat)
                    try game.apply(move, by: seat)
                }
            }
        }
    }

    func testLevelsMakeDifferentDecisionsFromTheSamePositions() throws {
        // Compare each pair on identical positions rather than attributing the
        // effect of different openings to difficulty. Chess and Junqi have
        // separate tactics and hidden-information fixtures in their engines.
        for title in [BoardTitle.gomoku, .xiangqi, .star, .go] {
            var game = title.newRound()
            var easyDiffers = false
            var hardDiffers = false
            for _ in 0..<16 {
                let position = game.view(for: 0)
                guard let seat = position.activeSeat else { break }
                let medium = try XCTUnwrap(game.computerMove())
                var standard = game
                try standard.apply(medium, by: seat)
                for level in [BoardDifficulty.easy, .hard] {
                    var copy = game
                    try copy.apply(XCTUnwrap(game.computerMove(difficulty: level)), by: seat)
                    if copy.view(for: 0) != standard.view(for: 0) {
                        if level == .easy { easyDiffers = true } else { hardDiffers = true }
                    }
                }
                game = standard
                if easyDiffers && hardDiffers { break }
            }
            XCTAssertTrue(easyDiffers, title.rawValue)
            XCTAssertTrue(hardDiffers, title.rawValue)
        }
    }

    func testOnlyCurrentButtonAndTurnCanConfirmExactlyOnce() throws {
        let move = BoardMove.gomoku(.place(.init(row: 7, column: 7)))
        let old = BoardMoveDraft(move: move, turn: "room-1:seat-0:revision-7")
        let next = BoardMoveDraft(move: move, turn: old.turn)
        var slot = Optional(next)
        XCTAssertNil(BoardMoveDraft.take(&slot, id: old.id, turn: old.turn))
        XCTAssertEqual(slot?.id, next.id)
        XCTAssertNil(BoardMoveDraft.take(&slot, id: next.id, turn: old.turn, adjusting: true))
        XCTAssertNotNil(BoardMoveDraft.take(&slot, id: next.id, turn: old.turn))
        XCTAssertNil(BoardMoveDraft.take(&slot, id: next.id, turn: old.turn))
        for changed in ["room-2:seat-0:revision-7", "room-1:seat-1:revision-8"] {
            slot = next
            XCTAssertNil(BoardMoveDraft.take(&slot, id: next.id, turn: changed))
            XCTAssertNil(slot)
        }
    }

    func testHoldRequiresReleaseOnSamePieceAfterThreshold() {
        let press = JunqiPress(point: 30, start: 10)
        XCTAssertFalse(press.canReveal(at: 10.349, point: 30))
        XCTAssertTrue(press.canReveal(at: 10.350, point: 30))
        XCTAssertFalse(press.canReveal(at: 11, point: 31))
    }

    func testMagnifierCentersFlippedTargetsAndStaysInsideBoard() {
        for size in [CGSize(width: 250, height: 242), CGSize(width: 358, height: 358),
                     CGSize(width: 700, height: 810)] {
            for flipped in [false, true] {
                let grid = BoardGrid(rows: 15, columns: 15, style: .intersections, size: size, flipped: flipped)
                for row in [0, 7, 14] {
                    for column in [0, 7, 14] {
                        let target = grid.center(BoardPoint(row: row, column: column))
                        let layout = LoupeLayout(board: size, focus: target,
                                                 cell: CGSize(width: grid.step, height: grid.step))
                        XCTAssertEqual(layout.scale, 2)
                        XCTAssertTrue(CGRect(origin: .zero, size: size).contains(layout.frame))
                        XCTAssertFalse(layout.frame.contains(target))
                        XCTAssertEqual((target.x - size.width / 2) * layout.scale + layout.offset.width, 0)
                        XCTAssertEqual((target.y - size.height / 2) * layout.scale + layout.offset.height, 0)
                        if target.y < 60 { XCTAssertGreaterThan(layout.frame.minY, target.y) }
                        if target.y > size.height - 60 { XCTAssertLessThan(layout.frame.maxY, target.y) }
                    }
                }
            }
        }
    }

    func testMagnifierTracksGapsAndDismissesOutsideIrregularBoards() {
        let board = CGSize(width: 310, height: 350)
        let gap = CGPoint(x: 100, y: 100)
        let hole = CGPoint(x: 105, y: 103)
        XCTAssertEqual(LoupeLayout.dragFocus(gap, snapped: nil, in: board), gap)
        XCTAssertEqual(LoupeLayout.dragFocus(gap, snapped: hole, in: board), hole)
        XCTAssertNil(LoupeLayout.dragFocus(CGPoint(x: -10, y: 12), snapped: nil, in: board))
    }

    func testLargerMagnifierShowsNeighborsAtDoubleScale() {
        let board = CGSize(width: 408, height: 408)
        let grid = BoardGrid(rows: 15, columns: 15, style: .intersections, size: board, flipped: false)
        let lens = LoupeLayout(board: board, focus: CGPoint(x: 204, y: 204),
                               cell: CGSize(width: grid.step, height: grid.step))
        XCTAssertEqual(lens.frame, CGRect(x: 104, y: 16, width: 200, height: 156))
        XCTAssertEqual(lens.scale, 2)
        XCTAssertEqual(lens.marker.width, grid.step * 2)
        XCTAssertEqual(lens.marker.height, grid.step * 2)
    }

    func testMagnifierKeepsFingerClearWhenChangingSides() {
        for side: CGFloat in [180, 250, 320, 358, 408, 700] {
            let size = CGSize(width: side, height: side)
            for count: CGFloat in [8, 9.6, 13, 15.6] {
                let step = side / count
                for y in stride(from: CGFloat.zero, through: side, by: 1) {
                    let point = CGPoint(x: side / 2, y: y)
                    let lens = LoupeLayout(board: size, focus: point, cell: CGSize(width: step, height: step))
                    XCTAssertEqual(lens.scale, 2)
                    XCTAssertLessThan(lens.marker.width, lens.frame.width)
                    XCTAssertLessThan(lens.marker.height, lens.frame.height)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(lens.frame))
                    let gap = max(lens.frame.minY - y, y - lens.frame.maxY)
                    XCTAssertGreaterThanOrEqual(gap + 0.001, min(side * 0.12, 32))
                }
            }
        }
    }

    func testEveryBoardLeavesRoomForStatusAndActionsOnCompactAndLargeScreens() {
        for size in [CGSize(width: 288, height: 470), CGSize(width: 358, height: 680),
                     CGSize(width: 700, height: 1160)] {
            for aspect: CGFloat in [0.76, 0.875, 9.6 / 10.6, 1] {
                for online in [false, true] {
                    let slots = BoardTableLayout(size: size, aspect: aspect, online: online)
                    XCTAssertGreaterThan(slots.header, 80)
                    XCTAssertLessThanOrEqual(slots.board * aspect, size.width + 0.01)
                    XCTAssertGreaterThanOrEqual(size.height - slots.board - slots.header - 16, 110)
                }
            }
        }
    }

    func testOnlyPublicValidMovesPreviewWithoutChangingAuthoritativeBoard() throws {
        let view = BoardTitle.gomoku.newRound().view(for: 0)
        let move = BoardMove.gomoku(.place(.init(row: 7, column: 7)))
        let preview = try XCTUnwrap(view.preview(move))
        XCTAssertEqual(view.moveCount, 0)
        XCTAssertEqual(preview.moveCount, 1)
        XCTAssertNil(preview.preview(move))
        let hidden = BoardTitle.junqi.newRound().view(for: 0)
        XCTAssertNil(hidden.preview(.junqi(.flip(0))))
    }

    func testMoveCueOnlySoundsForOneNewLiveMove() throws {
        var game = BoardTitle.gomoku.newRound()
        func cue(live: Bool = true) -> BoardMoveCue {
            BoardMoveCue(game.view(for: 0), live: live)
        }
        let start = cue()
        let muted = cue(live: false)
        XCTAssertFalse(cue().follows(start))
        try game.apply(.gomoku(.place(.init(row: 7, column: 7))), by: 0)
        let first = cue()
        XCTAssertTrue(first.follows(start))
        XCTAssertFalse(first.follows(muted))
        XCTAssertFalse(cue(live: false).follows(start))
        try game.apply(.gomoku(.place(.init(row: 6, column: 7))), by: 1)
        let second = cue()
        XCTAssertTrue(second.follows(first))
        XCTAssertFalse(second.follows(start))
        try game.undoPracticeTurn()
        XCTAssertFalse(cue().follows(second))
        game = BoardTitle.junqi.newRound()
        let opening = cue()
        try game.apply(.junqi(.resign), by: 0)
        XCTAssertFalse(cue().follows(opening))
    }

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
        let upgraded = BoardAccess(defaults: defaults, keychainService: nil)
        XCTAssertEqual(upgraded.remainingPractice, 4)
        var xq = BoardTitle.xiangqi.newRound()
        XCTAssertTrue(access.beginRound(xq))
        XCTAssertEqual(access.remainingPractice, 3)
        for title in [BoardTitle.chess, .go, .star] {
            XCTAssertTrue(access.beginRound(title.newRound()))
        }
        XCTAssertFalse(access.beginRound(BoardTitle.junqi.newRound()))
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
