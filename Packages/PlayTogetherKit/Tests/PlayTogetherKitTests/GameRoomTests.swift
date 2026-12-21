import Foundation
import PlayTogetherKit
import XCTest

private struct OpenBoard: RoomGame {
    enum Move: Codable, Sendable { case play(Int), resign }
    enum Invalid: Error { case occupied }

    let seatCount: Int
    var plays: [Int] = []
    var resigned: Int?
    var turn: RoomTurn {
        if resigned != nil || plays.count == seatCount * 2 { return .finished }
        return .player(plays.count % seatCount)
    }

    func view(for seat: Int) -> [Int] { plays }
    func allowsOutOfTurn(_ move: Move, by seat: Int) -> Bool {
        if case .resign = move { return true }
        return false
    }

    mutating func apply(_ move: Move, by seat: Int) throws {
        switch move {
        case .resign: resigned = seat
        case .play(let position):
            // Deliberately mutate before rejecting to verify the room commits a move atomically.
            plays.append(position)
            if plays.dropLast().contains(position) { throw Invalid.occupied }
        }
    }
}

private struct SecretBallot: RoomGame {
    struct BallotView: Codable, Sendable {
        let hand: String
        let choice: String?
        let results: [[String]]
    }

    let seatCount: Int
    let reportRemaining: Bool
    var choices: [Int: String] = [:]
    var results: [[String]] = []
    var turn: RoomTurn {
        if results.count == 2 { return .finished }
        let all = Set(0..<seatCount)
        return .simultaneous(reportRemaining ? all.subtracting(choices.keys) : all)
    }
    func view(for seat: Int) -> BallotView {
        BallotView(hand: "hand-\(seat)", choice: choices[seat], results: results)
    }
    mutating func apply(_ move: String, by seat: Int) throws {
        choices[seat] = move
        if choices.count == seatCount {
            results.append((0..<seatCount).compactMap { choices[$0] })
            choices.removeAll()
        }
    }
}

final class GameRoomTests: XCTestCase {
    private let counts = [2, 3, 4, 6, 8]

    func testEarlyResolutionClosesTheDecisionEvenWhenParticipantsStayTheSame() throws {
        struct FirstAnswer: RoomGame {
            var answers: [Int] = []
            var seatCount: Int { 2 }
            var turn: RoomTurn { .simultaneous([0, 1]) }
            var decisionID: Int? { answers.count }
            func view(for seat: Int) -> [Int] { answers }
            mutating func apply(_ move: Int, by seat: Int) throws { answers.append(move) }
        }
        let guest = UUID()
        var room = try GameRoom(game: FirstAnswer(), hostName: "Host")
        try room.join(name: "Guest", token: UUID(), connection: guest)
        try room.start()
        let previous = room.revision
        try room.submitHost(.init(revision: previous, move: 1))
        XCTAssertTrue(room.hostSnapshot.canAct)
        XCTAssertThrowsError(try room.submit(.init(revision: previous, move: 2), from: guest)) {
            XCTAssertEqual($0 as? RoomError, .staleRevision)
        }
        try room.submitHost(.init(revision: room.revision, move: 3))
        XCTAssertEqual(room.game.answers, [1, 3])
    }

    func testPublicTurnsAcrossReconnections() throws {
        for count in counts {
            let teams: [Int?] = (0..<count).map { $0 % 2 }
            var room = try GameRoom(game: OpenBoard(seatCount: count), hostName: "Host", teams: teams)
            let tokens = (0..<count).map { _ in UUID() }
            var channels = (0..<count).map { _ in UUID() }
            for index in 1..<count {
                XCTAssertEqual(try room.join(name: "Guest \(index)", token: tokens[index],
                                             connection: channels[index]), index)
            }
            try room.start()
            XCTAssertEqual(room.seats.map(\.team), teams)

            for position in 0..<(count * 2) {
                let seat = position % count
                let action = RoomAction(revision: room.revision, move: OpenBoard.Move.play(position))
                if seat == 0 {
                    try room.submitHost(action)
                } else {
                    let receipt = try room.submit(action, from: channels[seat])
                    let old = channels[seat]
                    room.disconnect(old)
                    if position < count * 2 - 1 {
                        XCTAssertEqual(room.phase, .paused)
                        XCTAssertThrowsError(try room.submitHost(.init(revision: room.revision, move: .play(100)))) {
                            XCTAssertEqual($0 as? RoomError, .notPlaying)
                        }
                    }
                    channels[seat] = UUID()
                    XCTAssertEqual(try room.join(name: "Changed", token: tokens[seat],
                                                 connection: channels[seat]), seat)
                    room.disconnect(old)
                    XCTAssertThrowsError(try room.submit(action, from: old))
                    XCTAssertThrowsError(try room.submit(action, from: channels[seat])) {
                        XCTAssertEqual($0 as? RoomError, .duplicateAction)
                    }
                    let snapshot = try room.snapshot(for: channels[seat])
                    XCTAssertEqual(snapshot.lastReceipt, receipt)
                    XCTAssertEqual(snapshot.seats[seat].name, "Guest \(seat)")
                }
                for guest in 1..<count {
                    let snapshot = try room.snapshot(for: channels[guest])
                    XCTAssertEqual(snapshot.game, Array(0...position))
                    XCTAssertEqual(snapshot.revision, room.revision)
                }
            }
            XCTAssertEqual(room.phase, .finished)
            XCTAssertEqual(room.hostSnapshot.game, Array(0..<(count * 2)))
        }
    }

    func testSimultaneousChoicesFromOneRevisionStayPrivateUntilResolution() throws {
        for count in counts {
            for remaining in [true, false] {
                let game = SecretBallot(seatCount: count, reportRemaining: remaining)
                var room = try GameRoom(game: game, hostName: "Host")
                let tokens = (0..<count).map { _ in UUID() }
                let channels = (0..<count).map { _ in UUID() }
                for seat in 1..<count {
                    try room.join(name: "Guest", token: tokens[seat], connection: channels[seat])
                    XCTAssertNil(try room.snapshot(for: channels[seat]).game)
                }
                try room.start()
                let start = room.revision
                let votes = (0..<count).map { RoomAction(revision: start, move: "vote-\($0)") }
                for seat in (1..<count).reversed() {
                    try room.submit(votes[seat], from: channels[seat])
                    XCTAssertThrowsError(try room.submit(.init(revision: room.revision, move: "twice"),
                                                         from: channels[seat])) {
                        XCTAssertEqual($0 as? RoomError, .outOfTurn)
                    }
                }
                for seat in 0..<count {
                    let view = try seat == 0 ? room.hostSnapshot : room.snapshot(for: channels[seat])
                    let bytes = try JSONEncoder().encode(view)
                    let json = String(decoding: bytes, as: UTF8.self)
                    XCTAssertEqual(view.viewer, seat)
                    XCTAssertEqual(view.canAct, seat == 0)
                    XCTAssertEqual(view.game?.hand, "hand-\(seat)")
                    XCTAssertEqual(view.game?.choice, seat == 0 ? nil : "vote-\(seat)")
                    for other in 0..<count {
                        XCTAssertFalse(json.contains(tokens[other].uuidString))
                        XCTAssertFalse(json.contains(channels[other].uuidString))
                        if other != seat {
                            XCTAssertFalse(json.contains("hand-\(other)"))
                            XCTAssertFalse(json.contains("vote-\(other)"))
                            XCTAssertFalse(json.contains(votes[other].id.uuidString))
                        }
                    }
                }
                try room.submitHost(votes[0])
                XCTAssertEqual(room.hostSnapshot.game?.results, [votes.map(\.move)])
                XCTAssertThrowsError(try room.submit(.init(revision: start, move: "late"), from: channels[1])) {
                    XCTAssertEqual($0 as? RoomError, .staleRevision)
                }
                let second = room.revision
                try room.submitHost(.init(revision: second, move: "again"))
                for channel in channels.dropFirst() {
                    try room.submit(.init(revision: second, move: "again"), from: channel)
                }
                XCTAssertEqual(room.phase, .finished)
            }
        }
    }

    func testHostSaveRestoresReservationsAndDecisionsWithoutTrustingSockets() throws {
        let token = UUID(), old = UUID(), new = UUID()
        var room = try GameRoom(game: SecretBallot(seatCount: 2, reportRemaining: false), hostName: "Host")
        try room.join(name: "Guest", token: token, connection: old)
        try room.start()
        let vote = RoomAction(revision: room.revision, move: "secret")
        let receipt = try room.submit(vote, from: old)
        let save = try JSONEncoder().encode(room)
        XCTAssertFalse(String(decoding: save, as: UTF8.self).contains(old.uuidString))
        var restored = try JSONDecoder().decode(GameRoom<SecretBallot>.self, from: save)
        XCTAssertEqual(restored.phase, .paused)
        XCTAssertThrowsError(try restored.snapshot(for: old))
        XCTAssertThrowsError(try restored.join(name: "Guest", token: UUID(), connection: new))
        try restored.join(name: "Guest", token: token, connection: new)
        XCTAssertEqual(restored.phase, .playing)
        let snapshot = try restored.snapshot(for: new)
        XCTAssertEqual(snapshot.lastReceipt, receipt)
        XCTAssertEqual(snapshot.game?.choice, "secret")
        XCTAssertFalse(snapshot.canAct)
        XCTAssertThrowsError(try restored.submit(vote, from: new))
        XCTAssertThrowsError(try restored.submit(.init(revision: snapshot.revision, move: "second"), from: new))
        try restored.submitHost(.init(revision: snapshot.revision, move: "host"))
        XCTAssertEqual(restored.game.results, [["host", "secret"]])
    }

    func testOnlyHostCanReplaceVacantAndReservedSeats() throws {
        let token = UUID(), first = UUID(), replacement = UUID(), secondToken = UUID()
        let game = OpenBoard(seatCount: 2)
        var room = try GameRoom(game: game, hostName: "Host", allowsComputers: true)
        XCTAssertThrowsError(try room.start())
        try room.join(name: "A", token: token, connection: first)
        XCTAssertThrowsError(try room.join(name: "B", token: token, connection: replacement))
        XCTAssertThrowsError(try room.join(name: "B", token: secondToken, connection: first))
        XCTAssertThrowsError(try room.addComputer(at: 0, name: "Computer"))
        XCTAssertThrowsError(try room.addComputer(at: 1, name: "Computer"))
        try room.start()
        try room.submitHost(.init(revision: room.revision, move: .play(1)))
        try room.leave(first)
        XCTAssertEqual(room.phase, .paused)
        XCTAssertEqual(room.seats[1].status, .open)
        XCTAssertThrowsError(try room.join(name: "A", token: token, connection: first))
        try room.replace(at: 1, name: "B", token: secondToken, connection: replacement)
        XCTAssertEqual(room.phase, .playing)
        XCTAssertThrowsError(try room.submitComputer(.init(revision: room.revision, move: .play(2)), at: 1))
        room.disconnect(replacement)
        XCTAssertEqual(room.seats[1].status, .disconnected)
        try room.addComputer(at: 1, name: "Computer")
        XCTAssertThrowsError(try room.join(name: "B", token: secondToken, connection: UUID()))
        try room.submitComputer(.init(revision: room.revision, move: .play(2)), at: 1)
        XCTAssertEqual(room.game.plays, [1, 2])
    }

    func testValidationResignationAndRematch() throws {
        let guest = UUID()
        let game = OpenBoard(seatCount: 2)
        XCTAssertThrowsError(try GameRoom(game: game, hostName: "Host", teams: [1]))
        var room = try GameRoom(game: game, hostName: "Host")
        XCTAssertThrowsError(try room.addComputer(at: 1, name: "Computer"))
        try room.join(name: "Guest", token: UUID(), connection: guest)
        try room.start()
        XCTAssertThrowsError(try room.rematch(game: game))
        let first = RoomAction(revision: room.revision, move: OpenBoard.Move.play(5))
        XCTAssertThrowsError(try room.submit(first, from: guest)) {
            XCTAssertEqual($0 as? RoomError, .outOfTurn)
        }
        try room.submitHost(first)
        let before = room.revision
        XCTAssertThrowsError(try room.submit(.init(revision: before + 1, move: .play(6)), from: guest))
        XCTAssertThrowsError(try room.submit(.init(revision: before, move: .play(5)), from: guest)) {
            XCTAssertTrue($0 is OpenBoard.Invalid)
        }
        XCTAssertEqual(room.game.plays, [5])
        XCTAssertEqual(room.revision, before)
        try room.submitHost(.init(revision: before, move: .resign))
        XCTAssertEqual(room.phase, .finished)
        XCTAssertEqual(room.game.resigned, 0)
        XCTAssertThrowsError(try room.submit(.init(revision: room.revision, move: .play(6)), from: guest))
        try room.rematch(game: game)
        XCTAssertNil(room.hostSnapshot.lastReceipt)
        XCTAssertTrue(room.hostSnapshot.canAct)
        XCTAssertThrowsError(try room.submitHost(.init(revision: before, move: .play(7))))
        let finalReceipt = try room.submit(.init(revision: room.revision, move: .resign), from: guest)
        XCTAssertEqual(room.game.resigned, 1)
        try room.rematch(game: game)
        XCTAssertEqual(try room.snapshot(for: guest).lastReceipt, finalReceipt)
        try room.submit(.init(revision: room.revision, move: .resign), from: guest)
        try room.leave(guest)
        try room.rematch(game: game)
        XCTAssertEqual(room.phase, .lobby)
        XCTAssertNil(room.hostSnapshot.game)
    }
}
