import Foundation
import JunqiCore
import PlayTogetherKit
import StarCore
import XCTest
@testable import BoardGames

final class LineupDraftTests: XCTestCase {
    private func roster(_ size: Int) -> [LineupMember] {
        (0..<size).map { LineupMember(id: UUID(), number: $0, label: "Player \($0)") }
    }

    func testDirectStartRequiresAnExactReadyRosterAndTeamReview() throws {
        for title in BoardTitle.allCases {
            let pair = roster(2)
            var draft = LineupDraft(setup: GroupSetup(title), mode: .players, people: pair)
            XCTAssertTrue(draft.canStartDirectly)
            XCTAssertEqual(draft.readyMembers(current: pair, compatible: true), [0, 1])
            draft.moveUp(pair[1].id)
            XCTAssertEqual(draft.readyMembers(current: pair, compatible: true), [1, 0])
            XCTAssertNil(draft.readyMembers(current: roster(2), compatible: true))
            XCTAssertNil(draft.readyMembers(current: pair, compatible: false))
            draft.reconcile(pair + [roster(3)[2]])
            XCTAssertFalse(draft.canStartDirectly)
        }
        let group = roster(4)
        XCTAssertFalse(LineupDraft(setup: GroupSetup(.junqi, variant: .teamHidden),
                                   mode: .players, people: group).canStartDirectly)
        for count in StarGame.supportedSeatCounts {
            XCTAssertTrue(LineupDraft(setup: GroupSetup(.star, players: count),
                                      mode: .players, people: roster(count)).canStartDirectly)
        }
        var people = roster(3)
        people[1].resting = true
        var ready = LineupDraft(setup: GroupSetup(.chess), mode: .players, people: people)
        XCTAssertTrue(ready.canStartDirectly)
        XCTAssertEqual(ready.selected.map(\.number), [0, 2])
        people[2].offline = true
        ready.reconcile(people)
        XCTAssertFalse(ready.canStartDirectly)
        XCTAssertFalse(LineupDraft(setup: GroupSetup(.chess), mode: .players, people: people).canStartDirectly)
    }

    func testEditorStaysPrivateAndCannotApplyAfterTheRoomStartsAndStops() throws {
        var room = try GameRoom<BoardGroup>.gathering(BoardTitle.go.newRound(goSize: .nineteen), host: "Lin")
        try room.join(name: "Lin", token: UUID(), connection: UUID())
        let original = room.revision
        var draft = try XCTUnwrap(LineupDraft(room: room, mode: .game))
        XCTAssertEqual(draft.goSize, .nineteen)
        XCTAssertEqual(Set(draft.people.map(\.label)).count, 2)
        XCTAssertEqual(draft.people.count, 2)
        draft.choose(.star)
        draft.choosePlayers(4)
        draft.setComputers(1)
        draft.setComputers(2)
        XCTAssertTrue(draft.applies(to: room))
        XCTAssertEqual(room.revision, original)
        XCTAssertEqual(room.game.advertisedTitle, "room.go.19")
        let members = try XCTUnwrap(draft.readyMembers(current: LineupMember.roster(room), compatible: true))
        let next = try BoardGroup.unified(round: draft.setup.round, humans: members)
        try room.startUnifiedRound(next, expectedRevision: original, computers: ["CPU 1", "CPU 2"])
        XCTAssertNil(LineupDraft(room: room, mode: .game))
        XCTAssertEqual(LineupMember.roster(room), draft.people)
        try room.stopUnifiedRound(epoch: XCTUnwrap(room.unified?.epoch))
        XCTAssertEqual(room.phase, .lobby)
        XCTAssertFalse(draft.applies(to: room))
        let fresh = try XCTUnwrap(LineupDraft(room: room, mode: .players))
        XCTAssertEqual(fresh.people.count, 2)
        XCTAssertEqual(fresh.setup.computers, 2)
    }

    func testSuggestingAGameDoesNotRequestASeatOrDisplaceThePair() {
        var people = roster(5)
        let previous = [people[0].id, people[1].id]
        var draft = LineupDraft(setup: GroupSetup(.gomoku), mode: .game, people: people, previous: previous)
        people[2].suggestion = .go
        draft.reconcile(people)
        XCTAssertEqual(draft.title, .gomoku)
        XCTAssertFalse(draft.people[2].requested)
        draft.choose(.go)
        draft.goSize = .thirteen
        XCTAssertEqual(draft.selected.map(\.id), previous)
        XCTAssertEqual(draft.waiting.map(\.number), [2, 3, 4])
        draft.choose(.star)
        draft.choosePlayers(4)
        draft.choose(.go)
        XCTAssertEqual(draft.setup.goSize, .thirteen)
        draft.choose(.star)
        XCTAssertEqual(draft.setup.players, 4)
        draft.choosePlayers(5)
        XCTAssertEqual(draft.setup.players, 4)
    }

    func testRequestsThenWaitThenRoomOrderOnlyWhenChoosingPlayers() {
        var people = roster(6)
        people[2].waited = 5
        people[3].waited = 5
        people[4].requested = true
        people[5].resting = true
        people[5].waited = 10
        var draft = LineupDraft(setup: GroupSetup(.star, players: 4), mode: .players, people: people)
        XCTAssertEqual(draft.selected.map(\.number), [0, 4, 2, 3])
        people[1].requested = true
        draft.reconcile(people)
        XCTAssertEqual(draft.selected.map(\.number), [0, 4, 2, 3])
        XCTAssertTrue(draft.notices.isEmpty)
        draft.recommend()
        XCTAssertEqual(draft.selected.map(\.number), [0, 1, 4, 2])
        draft.choosePlayers(2)
        XCTAssertEqual(draft.setup.players, 4)
        draft.moveUp(people[4].id)
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 4, 1, 2])
        XCTAssertNil(draft.readyMembers(current: people, compatible: false))
    }

    func testSimultaneousDepartureAndSameNameRoomNumberReuseLeaveExactTeamHole() {
        var people = roster(4)
        var draft = LineupDraft(setup: GroupSetup(.junqi, variant: .teamOpen), mode: .players, people: people)
        let departed = people[1]
        people[1] = LineupMember(id: UUID(), number: 1, label: departed.label)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.reconcile(people)
        XCTAssertEqual(draft.slots, [people[0].id, nil, people[2].id, people[3].id])
        XCTAssertEqual(draft.waiting, [people[1]])
        XCTAssertEqual(draft.notices.map(\.change), [.left, .joined])
        draft.toggle(departed.id)
        XCTAssertEqual(draft.vacancies, 1)
        draft.toggle(people[1].id)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.confirm()
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 1, 2, 3])
        draft.moveUp(people[2].id)
        XCTAssertTrue(draft.needsReview)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.confirm()
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 2, 1, 3])
        people[2].resting = true
        draft.reconcile(people)
        draft.toggle(people[2].id)
        XCTAssertEqual(draft.vacancies, 1)
        XCTAssertEqual(draft.notices.last?.change, .resting)
    }

    func testBrowsingPreservesVacancyAfterDepartureAndNumberReuse() {
        var people = roster(4)
        var draft = LineupDraft(setup: GroupSetup(.star, players: 4), mode: .game, people: people)
        people[2] = LineupMember(id: UUID(), number: 2, label: "New", requested: true)
        draft.reconcile(people)
        XCTAssertEqual(draft.vacancies, 1)
        let before = draft.slots
        draft.choose(.go)
        draft.choose(.star)
        XCTAssertEqual(draft.slots, before)
        XCTAssertEqual(draft.waiting, [people[2]])
        draft.confirm()
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.toggle(people[2].id)
        XCTAssertTrue(draft.needsReview)
        draft.confirm()
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 1, 2, 3])
    }

    func testHiddenLineupTracksRestAndDepartureWithoutLosingComputersOrSeatOrder() {
        var people = roster(5)
        var draft = LineupDraft(setup: GroupSetup(.star, players: 6), mode: .game, people: people)
        draft.setComputers(1)
        draft.moveUp(people[4].id)
        draft.choosePlayers(3)
        draft.choose(.junqi)
        draft.chooseVariant(.teamOpen)
        people[3].resting = true
        people[1] = LineupMember(id: UUID(), number: 1, label: "New")
        draft.reconcile(people)
        people[3].resting = false
        draft.reconcile(people)
        draft.choose(.star)
        draft.choosePlayers(6)
        XCTAssertEqual(draft.setup.computers, 1)
        XCTAssertEqual(draft.slots, [people[0].id, nil, people[2].id, people[4].id, nil])
        XCTAssertTrue(draft.needsReview)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
    }

    func testNewArrivalFillsOnlyOpenSeatAndAReconnectionNeverDuplicatesTheMember() {
        var people = roster(3)
        var draft = LineupDraft(setup: GroupSetup(.star, players: 4), mode: .players, people: people)
        people.append(LineupMember(id: UUID(), number: 3, label: "New"))
        draft.reconcile(people)
        XCTAssertEqual(draft.notices.last?.change, .added)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.confirm()
        let lineup = draft.slots
        people[1].offline = true
        draft.reconcile(people)
        XCTAssertEqual(draft.slots, lineup)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        people[1].offline = false
        draft.reconcile(people)
        XCTAssertEqual(draft.slots, lineup)
        XCTAssertEqual(draft.notices.map(\.change), [.returned])
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        draft.confirm()
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 1, 2, 3])
    }

    func testTwoHumansMinimumAndHostCanManageComputersWhileWaiting() {
        var people = roster(3)
        var draft = LineupDraft(setup: GroupSetup(.star, players: 4), mode: .players, people: people)
        XCTAssertEqual(draft.setup.computers, 0)
        draft.setComputers(1)
        draft.toggle(people[0].id)
        draft.setComputers(2)
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [1, 2])
        draft.toggle(people[1].id)
        draft.setComputers(3)
        XCTAssertEqual(draft.setup.computers, 2)
        XCTAssertNil(draft.readyMembers(current: people, compatible: true))
        people.append(LineupMember(id: UUID(), number: 3, label: "New"))
        draft.reconcile(people)
        XCTAssertEqual(draft.vacancies, 1)
        draft.toggle(people[3].id)
        draft.confirm()
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [3, 2])
        draft.choose(.chess)
        XCTAssertEqual(draft.setup.computers, 0)
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [3, 2])
    }

    func testAllJunqiVariantsRequireTheHostAndHumansIncludingAfterRandomSelection() {
        var people = roster(6)
        people[3].offline = true
        people[4].resting = true
        var draft = LineupDraft(setup: GroupSetup(.go), mode: .game, people: people,
                                previous: [people[1].id, people[2].id])
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [1, 2])
        draft.choose(.junqi)
        for variant in JunqiVariant.allCases {
            draft.chooseVariant(variant)
            draft.toggle(people[0].id)
            draft.setComputers(1)
            XCTAssertEqual(draft.setup.computers, 0)
            XCTAssertTrue(draft.selected.contains(people[0]))
            draft.recommend(random: true)
            let members = draft.readyMembers(current: people, compatible: true)
            XCTAssertEqual(members?.count, variant.seatCount)
            XCTAssertTrue(members?.contains(0) == true)
            XCTAssertTrue(draft.selected.allSatisfy(\.eligible))
        }
    }

    func testSixMembersAndOneComputerDoesNotConsumeAWaitingMembership() {
        var people = roster(6)
        people[4].resting = true
        var draft = LineupDraft(setup: GroupSetup(.star, players: 6), mode: .game, people: people)
        draft.setComputers(1)
        XCTAssertEqual(draft.readyMembers(current: people, compatible: true), [0, 1, 2, 3, 5])
        XCTAssertEqual(draft.waiting, [people[4]])
        XCTAssertEqual(draft.setup.computers, 1)
        draft.choose(.go)
        draft.choose(.star)
        XCTAssertEqual(draft.setup.computers, 1)
        XCTAssertEqual(draft.setup.players, 6)
    }
}
