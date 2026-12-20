import BigTwoCore
import PlayTogetherKit
import XCTest
@testable import CardGames

final class CardPersistenceTests: XCTestCase {
    @MainActor
    func testRelaunchKeepsPracticeAndProtectsUnreadableData() throws {
        let suite = "cards.test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func load() -> CardAccess { CardAccess(defaults: defaults, keychainService: nil) }
        let access = load()
        let match = CardMatch(humanCount: 1)
        XCTAssertTrue(access.beginPractice(key: "big-two", save: try JSONEncoder().encode(match)))
        let resumed = load()
        guard case .saved(let restored) = resumed.practice else { return XCTFail("Lost deal") }
        XCTAssertEqual(restored, match)
        XCTAssertEqual(resumed.remainingPractice, access.remainingPractice)
        let invalid = Data([0, 4, 1])
        resumed.savePractice(key: "big-two", save: invalid)
        guard case .unreadable = load().practice else { return XCTFail("Replaced unknown save") }
        defaults.set(invalid, forKey: CardAccess.archiveKey)
        guard case .unreadable = load().practice else { return XCTFail("Replaced unknown archive") }
        XCTAssertEqual(defaults.data(forKey: CardAccess.archiveKey + ".unreadable"), invalid)
    }

    func testKeepValidGuestSeatAndBackupDamagedEntries() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let room = UUID()
        func token(_ key: UInt8) throws -> UUID {
            try CardReservation.token(room: room, hostKey: Data([key]), directory: directory)
        }
        let original = try token(1)
        let url = directory.appending(path: "card-seats-v1.json")
        let data = try Data(contentsOf: url)
        let broken = Data(data.dropLast()) + Data(",{}]".utf8)
        try broken.write(to: url)
        XCTAssertEqual(try token(1), original)
        let backup = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("card-seats-unreadable-") })
        XCTAssertEqual(try Data(contentsOf: backup), broken)
        XCTAssertNotEqual(try token(2), original)
        XCTAssertEqual(try token(1), original)
    }

    func testOnlyCardLinksAndRecognizedSeatCountsAreAccepted() throws {
        let id = UUID()
        XCTAssertEqual(CardInvite.id(from: try XCTUnwrap(URL(string: CardInvite.url(for: id)))), id)
        for scheme in ["board-games", "fuzhou-mahjong", "https"] {
            XCTAssertNil(CardInvite.id(from: try XCTUnwrap(URL(string: "\(scheme)://join/\(id)"))))
        }
        for count in 2...4 { XCTAssertEqual(TableSetup(advertisement: "big-two.\(count)")?.people, count) }
        XCTAssertNil(TableSetup(advertisement: "big-two.1"))
        XCTAssertNil(TableSetup(advertisement: "big-two.5"))
    }

    func testPermanentReplacementResetsScoresAndRejoinKeepsThem() throws {
        var room = try CardMatch.room(host: "A", humanCount: 2, computerName: "CPU")
        let token = UUID(), guest = UUID()
        try room.join(name: "A", token: token, connection: guest)
        let labels = room.seats.map { CardNickname.label(for: $0, among: room.seats) }
        XCTAssertEqual(Set(labels).count, 4)
        try room.start()
        while let seat = room.game.board.turn {
            let action = RoomAction(revision: room.revision, move: try XCTUnwrap(room.game.board.computerMove()))
            if seat == 0 { try room.submitHost(action) }
            else if seat == 1 { try room.submit(action, from: guest) }
            else { try room.submitComputer(action, at: seat) }
        }
        let next = try room.game.nextRound()
        var left = room
        try left.leave(guest)
        let data = try JSONEncoder().encode(left)
        left = try JSONDecoder().decode(GameRoom<CardMatch>.self, from: data)
        let result = try XCTUnwrap(left.hostSnapshot.resultSeats)
        XCTAssertEqual(result.map { CardNickname.label(for: $0, among: result) }, labels)
        XCTAssertEqual(left.game.board.winner, room.game.board.winner)
        XCTAssertEqual(left.game.board.scores, room.game.board.scores)
        XCTAssertEqual(left.hostSnapshot.seats[1].status, .open)
        try left.rematch(game: next)
        XCTAssertNil(left.hostSnapshot.resultSeats)
        try left.join(name: "B", token: UUID(), connection: UUID())
        XCTAssertEqual(left.game.board.handNumber, 1)
        XCTAssertEqual(left.game.board.scores, [0, 0, 0, 0])
        try room.rematch(game: next)
        room.disconnect(guest)
        try room.join(name: "A", token: token, connection: guest)
        XCTAssertEqual(room.game, next)
        XCTAssertNotEqual(room.game.board.scores, [0, 0, 0, 0])
        room.disconnect(guest)
        try room.replace(at: 1, name: "B", token: UUID(), connection: UUID())
        XCTAssertEqual(room.game.board.scores, [0, 0, 0, 0])
        XCTAssertEqual(room.game.board.turn, next.board.turn)
        for seat in 0..<4 {
            XCTAssertEqual(room.game.view(for: seat).visible.hand, next.view(for: seat).visible.hand)
        }
    }
}
