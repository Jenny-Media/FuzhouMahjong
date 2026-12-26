import BoardKit
import ChessCore
import StarCore
import PlayTogetherAccess
import SwiftUI
import GoCore
import JunqiCore
@testable import PlayTogetherKit
import XCTest
@testable import BoardGames

final class UnifiedRoomTests: XCTestCase {
    private typealias Room = GameRoom<BoardGroup>

    func testTabletopFollowsRoleAndPreservesExplicitSide() {
        XCTAssertFalse(TabletopPlacement.automatic.boardFirst(watching: false))
        XCTAssertTrue(TabletopPlacement.automatic.boardFirst(watching: true))
        for watching in [true, false] {
            XCTAssertTrue(TabletopPlacement.above.boardFirst(watching: watching))
            XCTAssertFalse(TabletopPlacement.below.boardFirst(watching: watching))
        }
        let size = CGSize(width: 660, height: 900)
        XCTAssertEqual(BoardFold(division: CGRect(x: 310, y: 0, width: 40, height: 900), size: size), .book)
        XCTAssertEqual(BoardFold(division: CGRect(x: 0, y: 430, width: 660, height: 40), size: size), .tabletop)
        XCTAssertNil(BoardFold(division: CGRect(x: 650, y: 0, width: 40, height: 900), size: size))
    }

    func testPublicBoardsAreReadOnlyAndCompatibleWithOlderHostsAndGuests() throws {
        typealias Original = BoardEnvelope<BoardPosition, PartyGame<BoardRound>.View>
        for title in BoardTitle.allCases {
            let round = title.newRound()
            let group = try BoardGroup.unified(round: round, humans: [0, 1])
            let spectator = group.view(for: 2)
            XCTAssertEqual(spectator.spectator?.title, title)
            XCTAssertNil(spectator.position)
            XCTAssertNil(group.view(for: 0).spectator)
            XCTAssertNil(group.unseatedView?.spectator)
            XCTAssertNil(try BoardGroup.party(round: round, membersBySeat: [0, 1]).view(for: 2).spectator)
            let data = try JSONEncoder().encode(spectator)
            let old = try JSONDecoder().decode(Original.self, from: data)
            guard case .party(let decoded) = old else { return XCTFail("Missing party") }
            XCTAssertNil(decoded.game)
            XCTAssertNil(decoded.playerSeat)
            let newer = try JSONDecoder().decode(GroupPosition.self, from: JSONEncoder().encode(old))
            XCTAssertNil(newer.spectator)
            XCTAssertNil(newer.position)
            XCTAssertEqual(newer.roundID, spectator.roundID)
            let current = try PropertyListDecoder().decode(GroupPosition.self, from: PropertyListEncoder().encode(spectator))
            XCTAssertNil(current.position)
            XCTAssertEqual(current.spectator?.title, title)
        }
    }

    func testSpectatorJunqiProjectionNeverIncludesPrivateRanksOrDrafts() throws {
        for variant in JunqiVariant.allCases {
            var match = JunqiGame(variant: variant)
            let seats = Array(0..<variant.seatCount)
            let viewer = seats.count
            while match.deploying {
                let group = try BoardGroup.unified(round: .junqi(match), humans: seats)
                XCTAssertNil(group.view(for: viewer).spectator)
                let seat = try XCTUnwrap(match.turn)
                let ranks = match.view(for: seat).board.deployment(for: seat)
                guard match.play(.deploy(ranks), by: seat) else { return XCTFail("Invalid draft") }
            }
            let group = try BoardGroup.unified(round: .junqi(match), humans: seats)
            let data = try JSONEncoder().encode(group.view(for: viewer))
            let decoded = try JSONDecoder().decode(GroupPosition.self, from: data)
            guard case .junqi(let board) = decoded.spectator else { return XCTFail("Missing board") }
            XCTAssertNil(board.viewer)
            XCTAssertEqual(board, match.view(for: nil))
            if variant != .open {
                XCTAssertTrue(board.pieces.allSatisfy { $0?.rank == nil })
                XCTAssertTrue(try XCTUnwrap(board.replay(at: 0)).pieces.allSatisfy { $0?.rank == nil })
            }
        }
    }

    func testWatcherSeesMateButLateAndReplacementMembersCannotReplayChess() throws {
        var room = try Room.gathering(BoardTitle.chess.newRound(), host: "Lin")
        let black = UUID(), observer = UUID(), late = UUID()
        try room.join(name: "Kai", token: UUID(), connection: black)
        try room.join(name: "Mina", token: UUID(), connection: observer)
        try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: [])
        let identity = try XCTUnwrap(room.snapshot(for: observer).watchIdentity)
        let id = try XCTUnwrap(room.snapshot(for: observer).watchableRound)
        for (ply, pair) in [(53, 45), (12, 28), (54, 38), (3, 39)].enumerated() {
            let (from, to) = pair
            let move = BoardMove.chess(.play(.init(from: .init(row: from / 8, column: from % 8),
                                                   to: .init(row: to / 8, column: to % 8))))
            let action = RoomAction(revision: room.revision, move: try XCTUnwrap(room.hostSnapshot.game).move(move))
            if ply.isMultiple(of: 2) { try room.submitHost(action) }
            else { try room.submit(action, from: black) }
            let view = try room.snapshot(for: observer)
            XCTAssertEqual(view.watchedPosition(for: id)?.moveCount, ply + 1)
            XCTAssertNil(view.game?.position)
            XCTAssertNil(view.publicResult)
            XCTAssertFalse(view.canAct)
        }
        let data = try JSONEncoder().encode(room.snapshot(for: observer))
        let end = try JSONDecoder().decode(RoomSnapshot<GroupPosition>.self, from: data)
        XCTAssertEqual(end.phase, .finished)
        XCTAssertNil(end.watchableRound)
        XCTAssertEqual(end.watchIdentity, identity)
        XCTAssertNil(end.watchedPosition(for: UUID()))
        guard case .chess(let match) = end.watchedPosition(for: id) else { return XCTFail("Missing mate") }
        XCTAssertEqual(match.board.finish, .checkmate)
        XCTAssertEqual(match.board.moves.last?.to.notation, "h4")
        try room.join(name: "Late", token: UUID(), connection: late)
        XCTAssertNil(try room.snapshot(for: late).watchedPosition(for: id))
        try room.leave(observer)
        let replacement = UUID()
        XCTAssertEqual(try room.join(name: "Mina", token: UUID(), connection: replacement), 2)
        XCTAssertNil(try room.snapshot(for: replacement).watchedPosition(for: id))
        XCTAssertNotEqual(try room.snapshot(for: replacement).watchIdentity, identity)
        let next = try BoardGroup.unified(round: BoardTitle.chess.newRound(), humans: [0, 1])
        try room.startUnifiedRound(next, expectedRevision: room.revision, computers: [])
        XCTAssertNotNil(try room.snapshot(for: late).watchableRound)
        XCTAssertNotEqual(try room.snapshot(for: replacement).watchIdentity?.round, identity.round)
        XCTAssertNil(try room.snapshot(for: late).watchedPosition(for: id))
    }

    func testHiddenJunqiFinishAndRewindStayPublic() throws {
        for variant in [JunqiVariant.hidden, .teamHidden, .teamOpen] {
            var match = JunqiGame(variant: variant)
            while match.deploying {
                let seat = try XCTUnwrap(match.turn)
                XCTAssertTrue(match.play(.deploy(match.view(for: seat).board.deployment(for: seat)), by: seat))
            }
            let players = Array(0..<variant.seatCount)
            var group = try BoardGroup.unified(round: .junqi(match), humans: players)
            let move = try XCTUnwrap(match.computerMove())
            try group.apply(group.view(for: 0).move(.junqi(move)), by: 0)
            try group.apply(group.view(for: 1).move(.junqi(.resign)), by: 1)
            let end = group.view(for: players.count)
            guard case .junqi(let view) = end.spectator else { return XCTFail("Missing result") }
            XCTAssertNil(view.viewer)
            XCTAssertNotNil(view.result)
            XCTAssertNil(group.publicResult)
            XCTAssertNil(group.unseatedView?.spectator)
            for count in 0...view.moveCount {
                let frame = try XCTUnwrap(view.replay(at: count))
                XCTAssertTrue(frame.pieces.allSatisfy { $0?.rank == nil || $0?.rank == .flag })
            }
        }
    }

    func testRecentMoveLabelsUseTheVisibleBoardCoordinates() throws {
        let from = try XCTUnwrap(StarPoint(q: -4, r: 6))
        let to = try XCTUnwrap(StarPoint(q: -4, r: 4))
        XCTAssertEqual(from.coordinate(orientation: 0), .init(row: 15, column: 1))
        XCTAssertEqual(to.coordinate(orientation: 0), .init(row: 13, column: 5))
        for rotation in 0..<6 {
            XCTAssertEqual(from.rotated(by: -rotation).coordinate(orientation: rotation), from.coordinate(orientation: 0))
        }
        let board = JunqiBoard(variant: .flip)
        XCTAssertEqual(board.coordinate(at: 30, rotation: 0), .init(row: 7, column: 1))
        XCTAssertEqual(board.coordinate(at: 30, rotation: board.displayRotation(viewer: nil, flipped: true)),
                       .init(row: 6, column: 5))
        let team = JunqiBoard(variant: .teamHidden)
        XCTAssertEqual(team.coordinate(at: 8, rotation: team.displayRotation(viewer: 1, flipped: false)),
                       .init(row: 9, column: 1))
    }

    func testLateEntryAndWaitingDisconnectDoNotInvalidateAMoveOrExposeJunqi() throws {
        for variant in JunqiVariant.allCases {
            let game = BoardTitle.junqi.newRound(variant: variant)
            var room = try Room.gathering(game, host: "Host")
            let players = (1..<variant.seatCount).map { _ in UUID() }
            for player in players { try room.join(name: "Guest", token: UUID(), connection: player) }
            let lineup = [0] + Array(1..<variant.seatCount)
            let group = try BoardGroup.unified(round: game, humans: lineup)
            try room.startUnifiedRound(group, expectedRevision: room.revision, computers: [])
            let before = room.revision
            let late = UUID(), token = UUID()
            let seat = try room.join(name: "Guest", token: token, connection: late)
            let waiting = try room.snapshot(for: late)
            XCTAssertNil(waiting.game?.position)
            XCTAssertNil(waiting.publicResult)
            XCTAssertFalse(waiting.canAct)
            XCTAssertEqual(waiting.game?.membersBySeat, lineup)
            let epoch = try XCTUnwrap(room.unified?.epoch)
            try room.setWish(.play(true), epoch: epoch, from: late)
            room.disconnect(late)
            XCTAssertEqual(room.phase, .playing)
            XCTAssertEqual(room.unified?.playRevision, before)
            XCTAssertEqual(try room.join(name: "Changed", token: token, connection: late), seat)
            XCTAssertEqual(room.seats[seat].name, "Guest")
            XCTAssertTrue(room.unified?.preferences[seat]?.wantsSeat == true)
            XCTAssertThrowsError(try BoardGroup.unified(round: game, humans: Array(1...variant.seatCount)))
            room.disconnect(players[0])
            XCTAssertEqual(room.phase, .paused)
            XCTAssertThrowsError(try room.openSeat(at: 1))
            try room.stopUnifiedRound(epoch: epoch)
            XCTAssertEqual(room.phase, .lobby)
            XCTAssertNil(room.hostSnapshot.game)
            XCTAssertNil(room.hostSnapshot.resultSeats)
            XCTAssertThrowsError(try room.stopUnifiedRound(epoch: epoch))
            XCTAssertThrowsError(try room.setWish(.rest(true), epoch: epoch, from: late))
            try room.openSeat(at: 1)
            let restored = try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room))
            XCTAssertTrue(restored.validCheckpoint)
            XCTAssertNil(restored.hostSnapshot.game)
            XCTAssertTrue(restored.unified?.stopped == true)
        }
    }

    func testSixMembershipsPlusComputerAndReturnAtCapacity() throws {
        var room = try Room.gathering(BoardTitle.star.newRound(players: 6), host: "A")
        let people = (1...5).map { _ in (token: UUID(), channel: UUID()) }
        for member in people { try room.join(name: "A", token: member.token, connection: member.channel) }
        let epoch = try XCTUnwrap(room.unified?.epoch)
        try room.setWish(.rest(true), epoch: epoch, from: people[4].channel)
        XCTAssertThrowsError(try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: []))
        let game = BoardTitle.star.newRound(players: 6, computers: 1)
        let lineup = try BoardGroup.unified(round: game, humans: [0, 1, 2, 3, 4])
        try room.startUnifiedRound(lineup, expectedRevision: room.revision, computers: ["CPU"])
        let member = people[4]
        let original = room.seats[5].membershipID
        room.disconnect(member.channel)
        XCTAssertThrowsError(try room.join(name: "A", token: UUID(), connection: UUID()))
        XCTAssertEqual(try room.join(name: "A", token: member.token, connection: UUID()), 5)
        XCTAssertEqual(room.seats[5].membershipID, original)
        XCTAssertEqual(room.seats[6].status, .computer)
        XCTAssertEqual(room.game.membersBySeat, [0, 1, 2, 3, 4, 6])
        let frozen = try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room))
        XCTAssertTrue(frozen.validCheckpoint)
        XCTAssertEqual(frozen.phase, .paused)
        XCTAssertEqual(frozen.unified?.members.count, 6)
        XCTAssertEqual(frozen.seats[6].status, .computer)
    }

    func testReusedNumberHasNoPreviousRoleAndCannotSilentlyRematch() throws {
        var room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        let player = UUID(), late = UUID()
        try room.join(name: "Bo", token: UUID(), connection: player)
        try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: [])
        let start = room.hostSnapshot
        let play = try XCTUnwrap(start.game?.move(.gomoku(.place(.init(row: 7, column: 7)))))
        try room.join(name: "Bo", token: UUID(), connection: late)
        try room.submitHost(.init(revision: start.revision, move: play))
        let resign = try XCTUnwrap(room.hostSnapshot.game?.move(.gomoku(.resign)))
        try room.submitHost(.init(revision: room.revision, move: resign))
        XCTAssertEqual(room.phase, .finished)
        XCTAssertEqual(room.returningPlayers, [0, 1])
        let result = room.hostSnapshot.boardPlayerLabel(at: 1)
        let original = room.seats[1].membershipID
        try room.leave(player)
        let replacement = UUID()
        XCTAssertEqual(try room.join(name: "Bo", token: UUID(), connection: replacement), 1)
        XCTAssertNotEqual(room.seats[1].membershipID, original)
        XCTAssertNil(room.returningPlayers)
        let view = try room.snapshot(for: replacement)
        XCTAssertEqual(view.unified?.outcome, .won([1]))
        XCTAssertNil(view.game?.position)
        XCTAssertEqual(view.boardPlayerLabel(at: 1), result)
        XCTAssertEqual(view.publicResult?.position?.moveCount, 1)
        XCTAssertEqual(room.unified?.preferences[2]?.waited, 1)
    }

    @MainActor
    func testRediscoveryBeforeFirstJoinKeepsReviewedGame() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let original = try XCTUnwrap(host.localAdvertisement)
        guard case .hostPort(_, let port) = original.endpoint else { return XCTFail("Expected loopback") }
        // Two addresses for the same loopback listener model a change of interface.
        let preview = try XCTUnwrap(BoardInvite.service.advertisement(
            from: original.record, endpoint: .hostPort(host: "localhost", port: port)))
        XCTAssertNotEqual(preview.endpoint, original.endpoint)
        try guest.join(preview, name: "B", token: UUID())
        guest.background() // Interrupt the first connection before the request is sent.
        try host.configureLobby(GroupSetup(.go, goSize: .thirteen), expected: room)
        guest.foreground()
        guest.discovered([try XCTUnwrap(host.localAdvertisement)])
        try await until { guest.status == .joined || guest.status == .failed }
        XCTAssertEqual(guest.status, .failed)
        XCTAssertEqual(guest.error, .joinRejected)
        XCTAssertNil(guest.snapshot?.lobbyTitle)
        XCTAssertEqual(host.hostRoom?.seats[1].status, .open)
    }

    @MainActor
    func testUnchangedLobbyRulesKeepGuestFirst() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "B", token: UUID())
        try await until { guest.status == .joined }
        let before = try XCTUnwrap(host.hostRoom)
        let draft = try XCTUnwrap(LineupDraft(room: before, mode: .players))
        XCTAssertEqual(draft.selected.map(\.number), [0, 1])
        let presentation = RoundPresentation()
        presentation.swapped = .init(room: before, draft: draft)

        // Saving the same rules must preserve the opening pair, but still reject stale editors.
        XCTAssertThrowsError(try host.configureLobby(draft.setup, expected: room))
        try host.configureLobby(draft.setup, expected: before)
        let after = try XCTUnwrap(host.hostRoom)
        let current = try XCTUnwrap(LineupDraft(room: after, mode: .players))
        XCTAssertEqual(after.revision, before.revision)
        let reverse = presentation.isSwapped(.init(room: after, draft: current))
        XCTAssertTrue(reverse)
        let members = current.selected.map(\.number)
        try host.startUnified(setup: current.setup, members: reverse ? Array(members.reversed()) : members, expected: after)
        try await until { guest.snapshot?.canAct == true }
        XCTAssertEqual(host.snapshot?.canAct, false)
        XCTAssertThrowsError(try host.configureLobby(current.setup, expected: XCTUnwrap(host.hostRoom)))
    }

    @MainActor
    func testConfigureWaitingRoomBeforeAndAfterJoinWithoutStarting() async throws {
        let store = Storage()
        let host = GroupSession.forGroups(recovery: .init(storage: store, rulesVersion: "1"))
        let guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        try host.host(room, name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let previousInvitation = try XCTUnwrap(host.localAdvertisement)
        let go = GroupSetup(.go, goSize: .thirteen)
        try host.configureLobby(go, expected: room)
        // An in-flight join must not silently accept a different game.
        try guest.join(previousInvitation, name: "B", token: UUID())
        try await until { guest.status == .failed }
        XCTAssertEqual(guest.error, .joinRejected)
        XCTAssertNil(guest.snapshot)
        XCTAssertEqual(host.hostRoom?.revision, try host.savedHost()?.revision)
        guest.makeBrowser = { _ in EmptyBrowser() }
        guest.cancelAndBrowse()
        XCTAssertEqual(guest.status, .browsing)
        XCTAssertEqual(host.localAdvertisement?.record["game"], go.unifiedTitle)
        XCTAssertEqual(host.snapshot?.phase, .lobby)
        let beforeJoin = try XCTUnwrap(host.hostRoom)
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "B", token: UUID())
        try await until { guest.status == .joined }
        let member = guest.snapshot?.seats[1].membershipID
        let four = GroupSetup(.star, players: 4)
        XCTAssertThrowsError(try host.configureLobby(four, expected: beforeJoin))
        let oldEpoch = try XCTUnwrap(guest.snapshot?.unified?.epoch)
        try guest.sendWish(.rest(true), epoch: oldEpoch)
        try await until { host.snapshot?.unified?.preferences[1]?.resting == true }
        try host.configureLobby(four, expected: XCTUnwrap(host.hostRoom))
        try await until { guest.snapshot?.lobbyTitle == four.unifiedTitle }
        XCTAssertEqual(guest.snapshot?.roomID, room.id)
        XCTAssertEqual(guest.snapshot?.seats[1].membershipID, member)
        XCTAssertEqual(guest.snapshot?.phase, .lobby)
        XCTAssertNil(guest.snapshot?.game)
        XCTAssertEqual(guest.snapshot?.lobbyDraft?.selected.map(\.number), [0])
        XCTAssertThrowsError(try guest.sendWish(.rest(false), epoch: oldEpoch))
        try guest.sendWish(.rest(false), epoch: XCTUnwrap(guest.snapshot?.unified?.epoch))
        try await until { host.snapshot?.unified?.preferences[1]?.resting == false }
        XCTAssertEqual(try host.savedHost()?.gameID, four.unifiedTitle)
        try host.configureLobby(go, expected: XCTUnwrap(host.hostRoom))
        try host.startUnified(setup: go, members: [1, 0], expected: XCTUnwrap(host.hostRoom))
        try await until { guest.snapshot?.canAct == true }
        XCTAssertThrowsError(try host.configureLobby(four, expected: XCTUnwrap(host.hostRoom)))
        XCTAssertEqual(host.snapshot?.phase, .playing)
    }

    @MainActor
    func testConnectedRoomSwitchesPlayersAndGamesWhileHostRunsComputers() async throws {
        let host = GroupSession.forGroups(), first = GroupSession.forGroups(), second = GroupSession.forGroups()
        defer { second.leave(); first.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        XCTAssertEqual(ad.record["game"], "room.gomoku")
        XCTAssertFalse(ad.roundInProgress)
        try first.join(ad, name: "B", token: UUID())
        try await until { first.status == .joined }
        let before = try XCTUnwrap(host.hostRoom)
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: before)
        XCTAssertThrowsError(try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: before))
        try await until { first.snapshot?.phase == .playing }
        XCTAssertEqual(host.localAdvertisement?.roundInProgress, true)
        try second.join(ad, name: "C", token: UUID())
        try await until { second.status == .joined }
        XCTAssertNil(second.snapshot?.game?.position)
        XCTAssertNotNil(second.snapshot?.watchableRound)
        XCTAssertEqual(second.snapshot?.game?.spectator?.title, .gomoku)
        XCTAssertThrowsError(try second.submitBoardMove(.gomoku(.resign)))
        let epoch = try XCTUnwrap(second.snapshot?.unified?.epoch)
        try second.sendWish(.play(true), epoch: epoch)
        try second.sendWish(.suggest("star"), epoch: epoch)
        try await until { host.snapshot?.unified?.preferences[2]?.suggestion == "star" }
        try host.submitBoardMove(.gomoku(.resign))
        let result = try XCTUnwrap(host.hostRoom)
        XCTAssertEqual(host.localAdvertisement?.roundInProgress, false)
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: result)
        try await until { first.snapshot?.canAct == true && second.snapshot?.unified?.epoch != epoch }
        XCTAssertTrue(host.snapshot?.unified?.preferences[2]?.wantsSeat == true)
        XCTAssertNil(host.snapshot?.unified?.preferences[2]?.suggestion)
        try first.submitBoardMove(.gomoku(.resign))
        try await until { host.snapshot?.phase == .finished }
        let stale = try XCTUnwrap(host.hostRoom)
        second.background()
        try await until { host.snapshot?.seats[2].status == .disconnected }
        XCTAssertFalse(host.canSwitchGame(to: "room.star.4.2"))
        second.foreground()
        try await until { second.status == .joined && host.snapshot?.seats[2].status == .connected }
        let setup = GroupSetup(.star, players: 4, computers: 2)
        XCTAssertThrowsError(try host.startUnified(setup: setup, members: [1, 2], expected: stale))
        try host.startUnified(setup: setup, members: [1, 2], expected: XCTUnwrap(host.hostRoom))
        try await until { first.snapshot?.game?.position?.title == .star && second.snapshot?.game?.position?.title == .star }
        XCTAssertNil(host.snapshot?.game?.position)
        XCTAssertEqual(host.snapshot?.game?.spectator?.title, .star)
        XCTAssertNotNil(host.snapshot?.watchableRound)
        XCTAssertEqual(host.snapshot?.roomID, ad.id)
        XCTAssertEqual(host.localAdvertisement?.record["game"], setup.unifiedTitle)
        for (index, human) in [first, second].enumerated() {
            try await until { human.snapshot?.canAct == true }
            try human.submitBoardMove(XCTUnwrap(host.hostRoom?.game.round.computerMove()))
            try await until { host.hostRoom?.game.round.view(for: 0).moveCount == index + 1 }
        }
        for seat in 2...3 {
            let revision = try XCTUnwrap(host.snapshot?.unified?.playRevision)
            let move = try XCTUnwrap(host.hostRoom?.game.round.computerMove())
            try host.submitBoardComputer(move, at: seat, revision: revision)
            XCTAssertThrowsError(try host.submitBoardComputer(move, at: seat, revision: revision))
        }
        try await until { first.snapshot?.canAct == true && second.snapshot?.game?.position?.moveCount == 4 }
        try host.stopUnifiedRound(epoch: XCTUnwrap(host.snapshot?.unified?.epoch))
        try await until { first.snapshot?.phase == .lobby && second.snapshot?.phase == .lobby }
        XCTAssertEqual(host.snapshot?.unified?.members.count, 3)
    }

    @MainActor
    func testPreviewIsReadOnlyAndForegroundCannotReclaimAReleasedReservation() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.chess.newRound(), host: "A"), name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = UUID()
        try guest.join(ad, name: "A", token: token)
        try await until { guest.status == .joined }
        let original = try XCTUnwrap(guest.snapshot?.seats[1].membershipID)
        guest.background()
        try await until { host.snapshot?.seats[1].status == .disconnected }
        let revision = host.snapshot?.revision
        var preview: RoomSeat?
        let channel = try GroupSession.inspectReservation(in: ad, token: token) { preview = $0 }
        defer { channel.close() }
        try await until { preview != nil }
        XCTAssertEqual(preview?.membershipID, original)
        XCTAssertEqual(preview?.name, "A")
        XCTAssertEqual(host.snapshot?.revision, revision)
        XCTAssertEqual(host.snapshot?.seats[1].status, .disconnected)
        try host.openSeat(at: 1)
        guest.foreground()
        try await until { guest.status == .failed || guest.status == .joined }
        XCTAssertEqual(guest.error, .joinRejected)
        XCTAssertEqual(host.snapshot?.seats[1].status, .open)
        // A manual return tapped after release is also stale, even while the room is still open.
        try guest.join(ad, name: "B", token: token, expectedMembership: original)
        try await until { guest.status == .failed || guest.status == .joined }
        XCTAssertEqual(guest.error, .joinRejected)
        XCTAssertEqual(host.snapshot?.seats[1].status, .open)
        try guest.join(ad, name: "B", token: token)
        try await until { guest.status == .joined }
        XCTAssertNotEqual(host.snapshot?.seats[1].membershipID, original)
        XCTAssertEqual(host.snapshot?.seats[1].name, "B")
    }

    private struct InviteFixture: View {
        let room: NearbyService.Advertisement
        let directory: URL
        let update: (BoardJoinPreview?) -> Void
        @State private var checked: BoardJoinPreview?

        var body: some View {
            BoardInviteIdentity(room: room, nickname: "Guest", checked: $checked, historyDirectory: directory)
                .onChange(of: checked?.seat?.status) { update(checked) }
        }
    }

    @MainActor
    func testOpenPreviewRecoversWhenOldConnectionClosesWithoutAdvertisementChange() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = try BoardReservation.token(room: ad.id, hostKey: ad.publicKey, directory: directory)
        try guest.join(ad, name: "B", token: token)
        try await until { guest.status == .joined }

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        var preview: BoardJoinPreview?
        window.rootViewController = UIHostingController(rootView: InviteFixture(room: ad, directory: directory) {
            preview = $0
        })
        window.isHidden = false
        try await until { preview?.seat?.status == .connected }
        XCTAssertFalse(try XCTUnwrap(preview).permits(ad, directory: directory))
        let member = try XCTUnwrap(preview?.seat?.membershipID)
        guest.background()
        try await until { preview?.seat?.status == .disconnected }
        XCTAssertEqual(host.localAdvertisement?.record, ad.record)
        XCTAssertEqual(preview?.seat?.membershipID, member)
        let returning = try XCTUnwrap(preview)
        XCTAssertTrue(returning.permits(ad, directory: directory))
        XCTAssertEqual(returning.joinName(newMember: "Changed"), "B")
        XCTAssertEqual(BoardJoinPreview(ad, seat: nil).joinName(newMember: "Changed"), "Changed")
    }

    @MainActor
    func testLostFirstSnapshotRetriesOnlyAnExistingReservation() async throws {
        for release in [false, true] {
            let host = GroupSession.forGroups(), guest = GroupSession.forGroups(), friend = GroupSession.forGroups()
            defer { guest.leave(); friend.leave(); host.leave() }
            try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
            try await until { host.localAdvertisement != nil }
            let ad = try XCTUnwrap(host.localAdvertisement)
            try friend.join(ad, name: "B", token: UUID())
            try await until { friend.status == .joined }
            let token = UUID()
            try guest.join(ad, name: "C", token: token)
            // Interrupt the guest after the host commits admission, before the membership ID arrives.
            let channel = try XCTUnwrap(guest.guest)
            channel.received = { [weak guest] _, _ in guest?.background() }
            try await until { host.snapshot?.seats[2].status == .disconnected }
            let member = try XCTUnwrap(host.snapshot?.seats[2].membershipID)
            XCTAssertNil(guest.snapshot)
            if release { try host.openSeat(at: 2) }
            try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: XCTUnwrap(host.hostRoom))
            guest.foreground()
            try await until { guest.status == .joined || guest.status == .failed }
            if release {
                XCTAssertEqual(guest.error, .joinRejected)
                XCTAssertEqual(host.snapshot?.seats[2].status, .open)
                try guest.join(XCTUnwrap(host.localAdvertisement), name: "C", token: token)
                try await until { guest.status == .joined }
                XCTAssertNotEqual(guest.snapshot?.seats[2].membershipID, member)
            } else {
                XCTAssertEqual(guest.status, .joined)
                XCTAssertEqual(guest.snapshot?.seats[2].membershipID, member)
            }
            XCTAssertNil(guest.snapshot?.game?.position)
            XCTAssertEqual(host.snapshot?.phase, .playing)
        }
    }

    @MainActor
    func testOfflineExitAndConnectedLeaveHaveDifferentConsequences() async throws {
        let host = GroupSession.forGroups(), guest = GroupSession.forGroups()
        defer { guest.leave(); host.leave() }
        let setup = GroupSetup(.junqi, variant: .hidden)
        try host.host(.gathering(setup.round, host: "A"), name: "A", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        let token = UUID()
        try guest.join(ad, name: "B", token: token)
        try await until { guest.status == .joined }
        XCTAssertEqual(RoomExit(host)?.action, .end)
        XCTAssertEqual(RoomExit(guest)?.action, .leave)
        try host.startUnified(setup: setup, members: [0, 1], expected: XCTUnwrap(host.hostRoom))
        try await until { guest.snapshot?.phase == .playing }
        let connected = try XCTUnwrap(RoomExit(guest))
        XCTAssertEqual(connected.action, .leavePlayer)
        let member = try XCTUnwrap(guest.snapshot?.seats[1].membershipID)
        guest.background()
        try await until { host.snapshot?.phase == .paused }
        let offline = try XCTUnwrap(RoomExit(guest))
        XCTAssertEqual(offline.action, .offline)
        XCTAssertNotEqual(connected, offline)

        // Hold back the first reply until the host has actually committed each return.
        guest.foreground()
        try XCTUnwrap(guest.guest).received = { _, _ in }
        try await until { host.snapshot?.phase == .playing }
        XCTAssertEqual(RoomExit(guest), offline)
        XCTAssertTrue(guest.leave())
        XCTAssertNil(guest.snapshot)
        try await until { host.snapshot?.phase == .paused }
        XCTAssertEqual(host.snapshot?.seats[1].membershipID, member)

        // Cancel a manual return from Home in the same window, with no local snapshot.
        guest.makeBrowser = { _ in EmptyBrowser() }
        try guest.join(ad, name: "B", token: token, expectedMembership: member)
        try XCTUnwrap(guest.guest).received = { _, _ in }
        try await until { host.snapshot?.phase == .playing }
        XCTAssertNil(guest.snapshot)
        guest.cancelAndBrowse()
        try await until { host.snapshot?.phase == .paused }
        XCTAssertEqual(host.snapshot?.seats[1].status, .disconnected)
        XCTAssertEqual(host.snapshot?.seats[1].membershipID, member)

        try guest.join(ad, name: "B", token: token, expectedMembership: member)
        try await until { guest.status == .joined && host.snapshot?.phase == .playing }
        XCTAssertEqual(host.snapshot?.seats[1].membershipID, member)
        XCTAssertNotEqual(RoomExit(guest), offline)
        XCTAssertTrue(guest.leave())
        try await until { host.snapshot?.activePlayerLeft == true }
        XCTAssertEqual(host.snapshot?.heldSeats.map(\.id), [1])
    }

    func testFullRoomShowsHeldSeatUntilHostEndsRound() throws {
        var room = try Room.gathering(BoardTitle.junqi.newRound(variant: .hidden), host: "A")
        let guests = (1...5).map { _ in UUID() }
        for guest in guests { try room.join(name: "B", token: UUID(), connection: guest) }
        try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: [])
        XCTAssertTrue(room.hostSnapshot.heldSeats.isEmpty)
        try room.leave(guests[0])
        let waiter = try room.snapshot(for: guests[4])
        XCTAssertEqual(waiter.heldSeats.map(\.id), [1])
        XCTAssertNil(waiter.game?.position)
        XCTAssertEqual(room.hostSnapshot.heldSeats.count + (room.unified?.members.count ?? 0), 6)
        XCTAssertThrowsError(try room.join(name: "New", token: UUID(), connection: UUID()))
        try room.stopUnifiedRound(epoch: XCTUnwrap(room.unified?.epoch))
        XCTAssertTrue(room.hostSnapshot.heldSeats.isEmpty)
        XCTAssertEqual(try room.join(name: "New", token: UUID(), connection: UUID()), 1)
    }

    func testActiveDepartureRequiresEndingTheRoundEvenAfterRejoining() throws {
        var room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        let guest = UUID(), token = UUID(), observer = UUID()
        try room.join(name: "B", token: token, connection: guest)
        try room.join(name: "C", token: UUID(), connection: observer)
        try room.startUnifiedRound(room.game, expectedRevision: room.revision, computers: [])
        XCTAssertTrue(try room.snapshot(for: guest).viewerIsPlaying)
        XCTAssertFalse(try room.snapshot(for: observer).viewerIsPlaying)
        try room.leave(observer)
        XCTAssertEqual(room.phase, .playing)
        room.disconnect(guest)
        XCTAssertEqual(room.phase, .paused)
        XCTAssertFalse(room.hostSnapshot.activePlayerLeft)
        try room.join(name: "B", token: token, connection: guest)
        XCTAssertEqual(room.phase, .playing)
        try room.leave(guest)
        XCTAssertTrue(room.hostSnapshot.activePlayerLeft)
        XCTAssertEqual(try room.join(name: "B", token: token, connection: guest), 2)
        let waiting = try room.snapshot(for: guest)
        XCTAssertFalse(waiting.viewerIsPlaying)
        XCTAssertTrue(waiting.activePlayerLeft)
        XCTAssertTrue(room.hostSnapshot.activePlayerLeft)
        try room.stopUnifiedRound(epoch: XCTUnwrap(room.unified?.epoch))
        XCTAssertFalse(room.hostSnapshot.activePlayerLeft)
        XCTAssertEqual(room.phase, .lobby)
        XCTAssertNil(room.hostSnapshot.resultSeats)
        XCTAssertEqual(room.seats[2].status, .connected)
    }

    @MainActor
    private final class Storage: NearbyHostStorage {
        let namespace = UUID().uuidString
        var data: Data?
        var failing = false
        var reads = 0
        var locked = false
        func read(gameID: String) throws -> Data? {
            reads += 1
            guard !locked else { throw NearbyRoomError.checkpointFailed }
            return data
        }
        func write(_ data: Data, gameID: String, creating: Bool) throws {
            if failing || (!creating && self.data == nil) { throw NearbyRoomError.checkpointFailed }
            if creating && self.data != nil { throw NearbyRoomError.checkpointExists }
            self.data = data
        }
        func remove(gameID: String) { data = nil }
    }

    @MainActor
    private final class EmptyBrowser: RoomBrowser {
        func start(stateChanged: @escaping @MainActor (NearbyBrowser.State) -> Void,
                   roomsChanged: @escaping @MainActor ([NearbyService.Advertisement]) -> Void) {
            stateChanged(.ready)
        }
        func cancel() {}
    }

    @MainActor
    func testJoiningDoesNotInspectOrChangeTheSavedHostRoom() async throws {
        let store = Storage()
        let recovery = NearbyHostRecovery(storage: store, rulesVersion: "1")
        var host: GroupSession? = .forGroups(recovery: recovery)
        let room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        try host?.host(room, name: "A", advertise: false)
        host = nil
        let session = GroupSession.forGroups(recovery: recovery)
        session.makeBrowser = { _ in EmptyBrowser() }
        defer { session.leave() }
        let reads = store.reads
        let lobby = BoardLobby(session: session, invitation: .constant(nil), authorizeHost: { false }, exit: {})
        // The test window is hosted outside the application's SwiftUI scene.
        try await capture(lobby.environment(\.scenePhase, .active), name: "join-saved-room")
        XCTAssertEqual(store.reads, reads)
        XCTAssertNil(session.snapshot)
        XCTAssertEqual(try session.savedHost()?.id, room.id)
    }

    @MainActor
    func testReplacementDoesNotDiscardSaveOnFailureOrOverrideLiveOwner() throws {
        let store = Storage()
        let recovery = NearbyHostRecovery(storage: store, rulesVersion: "1")
        var original: GroupSession? = .forGroups(recovery: recovery)
        let next = GroupSession.forGroups(recovery: recovery)
        defer { next.leave() }
        let first = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        let second = try Room.gathering(BoardTitle.chess.newRound(), host: "B")
        try original?.host(first, name: "A", advertise: false)
        let bytes = try XCTUnwrap(store.data)
        var state = BoardHostSave()
        state.refresh(next)
        XCTAssertThrowsError(try next.replaceSavedHost(second, name: "B", advertise: false)) {
            state.failed($0)
        }
        XCTAssertEqual(state.issue, .checkpointExists)
        XCTAssertFalse(state.canDiscard)
        XCTAssertEqual(bytes, store.data)
        original = nil
        let factory = next.listener.makeListener
        next.listener.makeListener = { _ in throw NearbyRoomError.unavailable }
        XCTAssertThrowsError(try next.replaceSavedHost(second, name: "B", advertise: false)) {
            XCTAssertEqual($0 as? NearbyRoomError, .unavailable)
        }
        XCTAssertEqual(bytes, store.data)
        next.listener.makeListener = factory
        store.failing = true
        XCTAssertThrowsError(try next.replaceSavedHost(second, name: "B", advertise: false)) {
            XCTAssertEqual($0 as? NearbyRoomError, .checkpointFailed)
        }
        XCTAssertNil(next.hostRoom)
        XCTAssertNil(next.snapshot)
        XCTAssertEqual(store.data, bytes)
        store.failing = false
        original = .forGroups(recovery: recovery)
        try original?.restoreHost(advertise: false)
        XCTAssertEqual(original?.snapshot?.roomID, first.id)
        original = nil
        try next.replaceSavedHost(second, name: "B", advertise: false)
        XCTAssertEqual(try next.savedHost()?.id, second.id)
        XCTAssertEqual(next.snapshot?.roomID, second.id)
    }

    @MainActor
    func testExpiredHostCanRecoverGamesAndResultsButCannotHostLobby() async throws {
        let recovery = NearbyHostRecovery(storage: Storage(), rulesVersion: "1")
        let host = GroupSession.forGroups(recovery: recovery)
        let reader = GroupSession.forGroups(recovery: recovery)
        defer { host.leave() }
        var state = BoardHostSave()
        state.refresh(reader)
        XCTAssertFalse(state.needsReview)
        let room = try Room.gathering(BoardTitle.gomoku.newRound(), host: "A")
        try host.host(room, name: "A", advertise: false)
        state.refresh(reader)
        XCTAssertTrue(state.needsReview)
        XCTAssertFalse(state.canResume { false })
        XCTAssertTrue(state.canResume { true })
        let guest = GroupSession.forGroups()
        defer { guest.leave() }
        try await until { host.localAdvertisement != nil }
        try guest.join(XCTUnwrap(host.localAdvertisement), name: "B", token: UUID())
        try await until { guest.status == .joined }
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: XCTUnwrap(host.hostRoom))
        state.refresh(reader)
        XCTAssertTrue(state.needsReview)
        XCTAssertTrue(state.canResume { XCTFail("Resume must skip purchase"); return false })
        try host.submitBoardMove(.gomoku(.resign))
        state.refresh(reader)
        XCTAssertEqual(state.saved?.phase, .finished)
        XCTAssertTrue(state.canResume { XCTFail("Viewing a result must skip purchase"); return false })
    }

    @MainActor
    func testRecoveryRejectsAnOutdatedConfirmationOrLockedSave() throws {
        let store = Storage()
        let recovery = NearbyHostRecovery(storage: store, rulesVersion: "1")
        let host = GroupSession.forGroups(recovery: recovery)
        let reader = GroupSession.forGroups(recovery: recovery)
        defer { host.leave() }
        var state = BoardHostSave()
        state.refresh(reader)
        XCTAssertFalse(state.canDiscard)
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
        state.refresh(reader)
        let first = state
        XCTAssertTrue(state.matches(first, in: reader))
        XCTAssertTrue(host.leave())
        let second = try Room.gathering(BoardTitle.chess.newRound(), host: "B")
        try host.host(second, name: "B", advertise: false)
        XCTAssertFalse(state.matches(first, in: reader))
        XCTAssertEqual(state.saved?.id, second.id)
        let updated = state
        store.locked = true
        XCTAssertFalse(state.matches(updated, in: reader))
        XCTAssertFalse(state.canDiscard)
        store.locked = false
        XCTAssertTrue(state.matches(updated, in: reader))
        XCTAssertThrowsError(try reader.discardSavedHost())
        XCTAssertEqual(try reader.savedHost()?.id, second.id)
        store.data = Data("unreadable".utf8)
        XCTAssertFalse(state.matches(updated, in: reader))
        XCTAssertEqual(state.issue, .invalidCheckpoint)
        XCTAssertTrue(state.canDiscard)
    }

    @MainActor
    func testUnifiedCheckpointRequiresNewReaderAndLegacyGamesKeepTheirFormat() throws {
        for unified in [false, true] {
            let store = Storage()
            let recovery = NearbyHostRecovery(storage: store, rulesVersion: "1")
            let host = GroupSession.forGroups(recovery: recovery)
            defer { host.leave() }
            let game = BoardTitle.gomoku.newRound()
            let room: Room = try unified ? .gathering(game, host: "A") : Room(game: .direct(game), hostName: "A")
            try host.host(room, name: "A", advertise: false)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(store.data)) as? [String: Any])
            let header = try XCTUnwrap(object["header"] as? [String: Any])
            XCTAssertEqual(header["format"] as? Int, unified ? 2 : 1)
            let reader = GroupSession.forGroups(recovery: recovery)
            XCTAssertEqual(try reader.savedHost()?.id, room.id)
        }
    }

    @MainActor
    func testSpectatingHostCanRetrySavingWithoutAcceptingTheFailedMove() async throws {
        let store = Storage()
        let host = GroupSession.forGroups(recovery: NearbyHostRecovery(storage: store, rulesVersion: "1"))
        let first = GroupSession.forGroups(), second = GroupSession.forGroups()
        defer { store.failing = false; second.leave(); first.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "Lin"), name: "Lin", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        try first.join(ad, name: "Kai", token: UUID())
        try await until { first.status == .joined }
        try second.join(ad, name: "Mina", token: UUID())
        try await until { second.status == .joined }
        try host.startUnified(setup: .init(.gomoku), members: [1, 2], expected: XCTUnwrap(host.hostRoom))
        try await until { first.snapshot?.canAct == true && host.snapshot?.watchableRound != nil }
        let identity = try XCTUnwrap(host.snapshot?.watchIdentity)
        let saved = try XCTUnwrap(store.data)
        store.failing = true
        try first.submitBoardMove(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { host.error == .checkpointFailed }
        XCTAssertEqual(host.snapshot?.watchIdentity, identity)
        XCTAssertTrue(host.canRetry)
        XCTAssertEqual(host.snapshot?.phase, .paused)
        XCTAssertEqual(store.data, saved)
        let board = try XCTUnwrap(host.snapshot?.watchedPosition(for: identity.round))
        XCTAssertEqual(board.moveCount, 0)
        let access = BoardAccess(defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)), keychainService: nil)
        try await capture(BoardSpectator(session: host, access: access, position: board, exit: {}),
                          name: "spectator-save-failed")
        store.failing = false
        host.retryConnection()
        try await until { host.status == .hosting && host.error == nil }
        XCTAssertEqual(host.snapshot?.watchIdentity, identity)
        XCTAssertEqual(host.snapshot?.watchedPosition(for: identity.round)?.moveCount, 0)
    }

    @MainActor
    func testFailedGameChangePreservesRecoverableResult() async throws {
        let store = Storage()
        let recovery = NearbyHostRecovery(storage: store, rulesVersion: "1")
        var original: GroupSession? = .forGroups(recovery: recovery)
        let guest = GroupSession.forGroups()
        defer { guest.leave(); original?.leave() }
        try original?.host(.gathering(BoardTitle.gomoku.newRound(), host: "A"), name: "A", advertise: false)
        try await until { original?.localAdvertisement != nil }
        let ad = try XCTUnwrap(original?.localAdvertisement)
        try guest.join(ad, name: "B", token: UUID())
        try await until { guest.status == .joined }
        try original?.startUnified(setup: .init(.gomoku), members: [0, 1], expected: XCTUnwrap(original?.hostRoom))
        try original?.submitBoardMove(.gomoku(.resign))
        try await until { guest.snapshot?.phase == .finished }
        let saved = try XCTUnwrap(store.data)
        let result = try XCTUnwrap(original?.hostRoom)
        store.failing = true
        XCTAssertThrowsError(try original?.startUnified(setup: .init(.go), members: [0, 1], expected: result))
        XCTAssertEqual(original?.error, .checkpointFailed)
        XCTAssertEqual(original?.snapshot?.phase, .finished)
        XCTAssertEqual(original?.snapshot?.unified?.outcome, .won([1]))
        XCTAssertEqual(store.data, saved)
        original = nil
        store.failing = false
        let reopened = GroupSession.forGroups(recovery: recovery)
        defer { reopened.leave() }
        try reopened.restoreHost(advertise: false)
        XCTAssertEqual(reopened.snapshot?.roomID, ad.id)
        XCTAssertEqual(reopened.snapshot?.unified?.outcome, .won([1]))
        XCTAssertEqual(reopened.snapshot?.boardPlayerLabel(at: 1), "B")
        XCTAssertEqual(reopened.snapshot?.seats[1].status, .disconnected)
        XCTAssertEqual(reopened.snapshot?.game?.position?.title, .gomoku)
    }


    /// Capture real room views and verify that presenting the editor cannot start a new round.
    @MainActor
    func testPrivateDraftKeepsTheSameResultOnGuestAndWaitingScreens() async throws {
        let suite = "RoomViews-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let access = BoardAccess(defaults: defaults, keychainService: nil)
        let host = GroupSession.forGroups(), playing = GroupSession.forGroups(), waiting = GroupSession.forGroups()
        defer { waiting.leave(); playing.leave(); host.leave() }
        try host.host(.gathering(BoardTitle.gomoku.newRound(), host: "小夏"), name: "小夏", advertise: false)
        try await until { host.localAdvertisement != nil }
        let ad = try XCTUnwrap(host.localAdvertisement)
        try playing.join(ad, name: "阿晨", token: UUID())
        try await until { playing.status == .joined }
        func hall(_ session: GroupSession) -> some View {
            UnifiedRoomHall(session: session, access: access, exit: {}, history: .constant(nil))
        }
        XCTAssertEqual(host.snapshot?.lobbyDraft?.selected.map(\.number), [0, 1])
        try await capture(hall(host), name: "host-ready")
        try await capture(hall(playing), name: "guest-ready")
        try waiting.join(ad, name: "阿晨", token: UUID())
        try await until { waiting.status == .joined }
        XCTAssertEqual(waiting.snapshot?.lobbyDraft?.selected.map(\.number), [0, 1])
        try await capture(hall(host), name: "host-lobby")
        let initialEpoch = try XCTUnwrap(waiting.snapshot?.unified?.epoch)
        try waiting.sendWish(.play(true), epoch: initialEpoch)
        try await until { waiting.snapshot?.unified?.preferences[2]?.wantsSeat == true }
        XCTAssertEqual(waiting.snapshot?.lobbyDraft?.selected.map(\.number), [0, 2])
        XCTAssertEqual(waiting.snapshot?.lobbyDraft?.canStartDirectly, false)
        try await capture(hall(waiting), name: "guest-withdraw-request")
        try waiting.sendWish(.play(false), epoch: initialEpoch)
        try await until { waiting.snapshot?.unified?.preferences[2]?.wantsSeat == false }
        XCTAssertEqual(host.snapshot?.lobbyDraft?.selected.map(\.number), [0, 1])
        try host.startUnified(setup: .init(.gomoku), members: [0, 1], expected: XCTUnwrap(host.hostRoom))
        try host.submitBoardMove(.gomoku(.place(.init(row: 7, column: 7))))
        try await until { playing.snapshot?.canAct == true && waiting.snapshot?.phase == .playing }
        try waiting.sendWish(.play(true), epoch: XCTUnwrap(waiting.snapshot?.unified?.epoch))
        try waiting.sendWish(.suggest("go"), epoch: XCTUnwrap(waiting.snapshot?.unified?.epoch))
        try await until { host.snapshot?.unified?.preferences[2]?.suggestion == "go" }
        try await capture(hall(waiting), name: "guest-waiting")
        try await until { waiting.snapshot?.game?.spectator?.moveCount == 1 }
        let board = try XCTUnwrap(waiting.snapshot?.game?.spectator)
        try await capture(BoardSpectator(session: waiting, access: access, position: board, exit: {}),
                          name: "guest-watching")
        try playing.submitBoardMove(.gomoku(.resign))
        try await until { waiting.snapshot?.phase == .finished && playing.snapshot?.phase == .finished }
        XCTAssertNil(waiting.snapshot?.watchableRound)
        XCTAssertNil(waiting.snapshot?.game?.spectator)
        let identity = try XCTUnwrap(waiting.snapshot?.watchIdentity)
        waiting.background()
        XCTAssertEqual(waiting.status, .reconnecting)
        XCTAssertEqual(waiting.snapshot?.watchIdentity, identity)
        try await until { host.snapshot?.seats[2].status == .disconnected }
        waiting.foreground()
        try await until { waiting.status == .joined && host.snapshot?.seats[2].status == .connected }
        XCTAssertEqual(waiting.snapshot?.watchIdentity, identity)
        XCTAssertEqual(waiting.snapshot?.watchedPosition(for: identity.round)?.moveCount, 1)
        let revision = try XCTUnwrap(host.hostRoom?.revision)
        try await capture(hall(waiting), name: "guest-result")
        try await capture(LineupEditor(session: host, mode: .players, authorize: { false }), name: "host-players")
        try await capture(LineupEditor(session: host, mode: .game, authorize: { false }), name: "host-game")
        for session in [host, playing, waiting] {
            XCTAssertEqual(session.snapshot?.revision, revision)
            XCTAssertEqual(session.snapshot?.unified?.outcome, .won([0]))
        }
        XCTAssertNil(waiting.snapshot?.game?.position)
        XCTAssertEqual(waiting.snapshot?.publicResult?.position?.moveCount, 1)
        let finishedID = try XCTUnwrap(waiting.snapshot?.game?.roundID)
        XCTAssertEqual(waiting.snapshot?.watchedPosition(for: finishedID)?.moveCount, 1)
        XCTAssertEqual(playing.snapshot?.game?.position?.moveCount, 1)
    }

    @MainActor
    private func capture(_ view: some View, name: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        window.rootViewController = UIHostingController(
            rootView: view.environment(\.locale, Locale(identifier: "zh-Hans")).tint(Color.jade)
        )
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(400))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
        }
        let shot = XCTAttachment(image: image)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func until(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Missing unified room update", file: file, line: line)
                throw NearbyRoomError.unavailable
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}
