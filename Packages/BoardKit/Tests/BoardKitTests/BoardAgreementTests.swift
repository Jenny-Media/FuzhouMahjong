import BoardKit
import Foundation
import XCTest

final class BoardAgreementTests: XCTestCase {
    private var agreement = BoardAgreement()

    @discardableResult
    private func act(_ action: BoardAgreement.Action, by seat: Int, moves: Int = 4,
                     playing: Bool = true, permitted: Set<BoardAgreement.Kind> = [.undo, .draw],
                     players: Int = 2) throws -> BoardAgreement.Effect {
        try agreement.apply(action, by: seat, moveCount: moves, playing: playing,
                            permitted: permitted, seatCount: players)
    }

    func testOnlyAnotherPlayerCanApproveTheCurrentOfferOnce() throws {
        XCTAssertEqual(try act(.request(.undo), by: 0), .none)
        let offer = try XCTUnwrap(agreement.pending)
        XCTAssertEqual(offer.requester, 0)
        XCTAssertEqual(offer.kind, .undo)
        XCTAssertThrowsError(try act(.accept(offer.id), by: 0))
        XCTAssertThrowsError(try act(.accept(offer.id), by: 1, moves: 5))
        XCTAssertThrowsError(try act(.accept(offer.id), by: 1, permitted: [.draw]))
        XCTAssertThrowsError(try act(.request(.draw), by: 1))
        XCTAssertEqual(agreement.pending, offer)
        XCTAssertEqual(try act(.accept(offer.id), by: 1), .undo)
        XCTAssertNil(agreement.pending)
        XCTAssertThrowsError(try act(.accept(offer.id), by: 1))
    }

    func testDecliningReplacingOrMovingInvalidatesStaleReplies() throws {
        try act(.request(.draw), by: 0)
        let old = try XCTUnwrap(agreement.pending)
        XCTAssertEqual(try act(.decline(old.id), by: 1), .none)
        XCTAssertNil(agreement.pending)
        try act(.request(.draw), by: 0)
        let replacement = try XCTUnwrap(agreement.pending)
        XCTAssertNotEqual(replacement.id, old.id)
        XCTAssertThrowsError(try act(.accept(old.id), by: 1))
        XCTAssertThrowsError(try act(.decline(old.id), by: 1))
        XCTAssertEqual(agreement.pending, replacement)
        agreement.positionChanged()
        XCTAssertThrowsError(try act(.accept(replacement.id), by: 1))
        XCTAssertNil(agreement.pending)
    }

    func testUnanimousDrawSurvivesHostRestore() throws {
        try act(.request(.draw), by: 2, players: 3)
        let id = try XCTUnwrap(agreement.pending?.id)
        XCTAssertThrowsError(try act(.accept(id), by: 1, players: 2))
        XCTAssertEqual(try act(.accept(id), by: 1, players: 3), .none)
        XCTAssertThrowsError(try act(.accept(id), by: 1, players: 3))
        let saved = try JSONEncoder().encode(agreement)
        agreement = try JSONDecoder().decode(BoardAgreement.self, from: saved)
        XCTAssertEqual(agreement.pending?.approvals, [1, 2])
        XCTAssertEqual(try act(.accept(id), by: 0, players: 3), .draw)
        XCTAssertNil(agreement.pending)
    }

    func testRulesGateRequestsAndEitherSeatCanResignDuringPlay() throws {
        XCTAssertThrowsError(try act(.request(.undo), by: 0, moves: 0))
        XCTAssertThrowsError(try act(.request(.draw), by: 0, permitted: [.undo]))
        XCTAssertThrowsError(try act(.request(.undo), by: 2))
        XCTAssertThrowsError(try act(.resign, by: -1))
        XCTAssertThrowsError(try act(.resign, by: 0, playing: false))
        XCTAssertNil(agreement.pending)
        for seat in 0...1 {
            try act(.request(.undo), by: seat)
            XCTAssertEqual(try act(.resign, by: seat, permitted: []), .resign(seat))
            XCTAssertNil(agreement.pending)
        }
    }
}
