import XCTest
import FuzhouCore
import Network
@testable import FuzhouNearby

final class NearbyLoopbackTests: XCTestCase {
    @MainActor
    func testPrivateEditionsResumeTheSameCharlestonOverNearby() async throws {
        let american = try ListedMahjongHandList.read(Data("""
        {
          "edition":"nationalMahJonggLeague","printing":"Original NMJL loopback sample","handTemplates":[
            {"handID":"Private NMJL sample hand","points":25,"requiresConcealed":false,"groups":[
              {"faces":["{suit}2","{suit}2","{suit}2"],"canExpose":true,"allowsJokers":true},
              {"faces":["D4","D4","D4"],"canExpose":true,"allowsJokers":true},
              {"faces":["B2","B2","B2"],"canExpose":true,"allowsJokers":true},
              {"faces":["B4","B4","B4"],"canExpose":true,"allowsJokers":true},
              {"faces":["C6","C6"],"canExpose":false,"allowsJokers":false}
            ],"variations":[[{"suit":"D"},{"suit":"C"}]]}
          ]
        }
        """.utf8))
        let wrightPatterson = try ListedMahjongHandList.read(Data("""
        {
          "edition":"wrightPatterson","printing":"Original Wright-Patterson loopback sample",
          "wrightPattersonPoints":{
            "pung":[2,4,4,8],"kong":[8,16,16,32],
            "out":20,"selfDraw":2,"dragonPair":2,"seatPair":2,"prevailingPair":2,
            "flower":4,"seatFlowerDoubles":1,"dragonDoubles":1,"seatWindDoubles":1,
            "prevailingWindDoubles":1,"reserve":14,"maximumOrdinaryHand":500,
            "keepsDealerOnWin":true,"keepsDealerOnDraw":false,"drawsPrevailingWind":false
          },
          "hands":[
            {"handID":"Private Wright-Patterson sample hand","points":0,"declaredLimit":500,
             "shape":"concealedPungs","requiresConcealed":true,"groups":[]}
          ]
        }
        """.utf8))

        for (ruleset, list) in [(FuzhouRuleset.americanNMJL, american), (.wrightPatterson, wrightPatterson)] {
            let host = NearbySession(loopback: true)
            let guest = NearbySession(loopback: true)
            defer { guest.leave(); host.leave() }
            host.create(name: "Host", ruleset: ruleset, handList: list)
            try await until("\(ruleset) listener ready") { host.loopbackRoom != nil }
            let room = try XCTUnwrap(host.loopbackRoom)
            XCTAssertEqual(room.advertisedRuleset, ruleset)
            guest.join(room, name: "Guest")
            try await until("\(ruleset) guest seated") { guest.connected }
            XCTAssertEqual(guest.update?.handListPrinting, list.printing)

            host.startMatch()
            try await until("\(ruleset) first Charleston pass") { guest.table?.americanCharlestonStage == 1 }
            let deal = try XCTUnwrap(guest.table)
            XCTAssertEqual(deal.ruleset, ruleset)
            XCTAssertEqual(deal.hand.count, 13)
            let update = try XCTUnwrap(guest.update)
            let payload = String(decoding: try JSONEncoder().encode(update), as: UTF8.self)
            XCTAssertFalse(payload.contains("Private NMJL sample hand"))
            XCTAssertFalse(payload.contains("Private Wright-Patterson sample hand"))
            XCTAssertFalse(payload.contains("wrightPattersonPoints"))

            let exchange = try XCTUnwrap(deal.moves.first)
            XCTAssertTrue(guest.submit(exchange))
            try await until("\(ruleset) guest committed the pass") { guest.table?.moves.isEmpty == true }
            guest.setBackgrounded(true)
            try await until("\(ruleset) host waits for guest") { host.paused }
            guest.setBackgrounded(false)
            try await until("\(ruleset) guest resumed the committed pass") {
                guest.connected && !host.paused && guest.table?.moves.isEmpty == true
            }
            XCTAssertEqual(guest.table?.viewer, deal.viewer)
            XCTAssertEqual(guest.table?.hand, deal.hand)
            XCTAssertEqual(guest.table?.americanCharlestonStage, 1)

            let hostExchange = try XCTUnwrap(host.table?.moves.first)
            XCTAssertTrue(host.submit(hostExchange))
            for _ in 0..<2 { host.advanceComputer() }
            try await until("\(ruleset) second Charleston pass") { guest.table?.americanCharlestonStage == 2 }
            XCTAssertEqual(guest.table?.hand.count, 13)
            XCTAssertNotEqual(guest.table?.hand, deal.hand)
            XCTAssertNil(host.moveStatus)
            XCTAssertNil(guest.moveStatus)
            let secondHostPass = try XCTUnwrap(host.table?.moves.first)
            let secondGuestPass = try XCTUnwrap(guest.table?.moves.first)
            XCTAssertTrue(host.submit(secondHostPass))
            XCTAssertTrue(guest.submit(secondGuestPass))
            try await until("\(ruleset) guest committed the second pass") { guest.table?.moves.isEmpty == true }
            for _ in 0..<2 { host.advanceComputer() }
            try await until("\(ruleset) third Charleston pass") { guest.table?.americanCharlestonStage == 3 }
            XCTAssertNil(host.moveStatus)
            XCTAssertNil(guest.moveStatus)
        }
    }

    @MainActor
    func testOnlyCompatibleRulesAdvertiseToOriginalClients() throws {
        let key = Data(repeating: 1, count: 32)
        let id = UUID()
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let original: [FuzhouRuleset?] = [nil, .legacy, .pureSuit, .oldThree]
        for rules in original {
            let txt = NearbySession.roomTXTRecord(id: id, name: "Original", publicKey: key, ruleset: rules)
            XCTAssertEqual(txt["v"], "1")
            let room = try XCTUnwrap(NearbySession.discoveredRoom(from: txt, endpoint: endpoint))
            XCTAssertEqual(room.id, id)
            XCTAssertEqual(room.advertisedRuleset, rules)
        }
        for rules in FuzhouRuleset.regionalRulesets + FuzhouRuleset.importedRulesets where !original.contains(rules) {
            let txt = NearbySession.roomTXTRecord(id: id, name: "Expansion", publicKey: key, ruleset: rules)
            XCTAssertEqual(txt["v"], "2", rules.rawValue)
            XCTAssertEqual(NearbySession.discoveredRoom(from: txt, endpoint: endpoint)?.advertisedRuleset, rules)
        }
        let unknownRule = NWTXTRecord(["v": "2", "id": id.uuidString, "name": "Other",
                                       "key": key.base64EncodedString(), "rules": "unknown.ruleset"])
        XCTAssertNil(NearbySession.discoveredRoom(from: unknownRule, endpoint: endpoint))
    }

    @MainActor
    func testHostReadinessBelongsToTheRoomThatActuallyBecameReady() async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }

        host.setBackgrounded(true)
        host.create(name: "Canceled", ruleset: .sichuanBloodBattle)
        let canceledRoomID = try XCTUnwrap(host.roomID)
        XCTAssertNil(host.readyHostedRoomID)
        host.leave()
        host.setBackgrounded(false)
        XCTAssertNil(host.readyHostedRoomID)

        host.create(name: "Ready", ruleset: .taiwanese16)
        let readyRoomID = try XCTUnwrap(host.roomID)
        XCTAssertNotEqual(readyRoomID, canceledRoomID)
        XCTAssertNil(host.readyHostedRoomID)
        try await until("host is ready") { host.readyHostedRoomID == readyRoomID }
        XCTAssertEqual(host.update?.ruleset, .taiwanese16)

        host.setBackgrounded(true)
        XCTAssertEqual(host.readyHostedRoomID, readyRoomID)
        host.leave()
        XCTAssertNil(host.readyHostedRoomID)
    }

    @MainActor
    func testReadyHostKeepsTheStandardSelectionWhenCustomRulesChangeTheMatchRuleset() async throws {
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        var preset = FuzhouHouseRules(name: "No flush bonus")
        preset.flush = .disabled

        host.create(name: "Host", ruleset: .pureSuit, houseRules: preset)
        try await until("custom host is ready") { host.readyHostedRoomID != nil }
        XCTAssertEqual(host.hostedRulesetSelection, .pureSuit)
        XCTAssertEqual(host.update?.ruleset, .oldThree)
        XCTAssertEqual(host.update?.houseRules, preset)
    }

    @MainActor
    func testRegionalRulesAreAdvertisedAndResumeOnTheSameSeat() async throws {
        for ruleset in FuzhouRuleset.regionalRulesets {
            let host = NearbySession(loopback: true)
            let guest = NearbySession(loopback: true)
            defer { guest.leave(); host.leave() }
            host.create(name: "Host", ruleset: ruleset)
            try await until("regional listener ready") { host.loopbackRoom != nil }
            let room = try XCTUnwrap(host.loopbackRoom)
            XCTAssertEqual(room.advertisedRuleset, ruleset)
            let txt = NearbySession.roomTXTRecord(id: room.id, name: room.name, publicKey: room.publicKey, ruleset: ruleset)
            XCTAssertEqual(txt["rules"], ruleset.rawValue)
            guest.join(room, name: "Guest")
            try await until("regional guest seated") { guest.connected }
            XCTAssertEqual(guest.update?.ruleset, ruleset)
            host.startMatch()
            try await until("guest receives the regional deal") { guest.table != nil }
            let guestView = try XCTUnwrap(guest.table)
            let hostView = try XCTUnwrap(host.table)
            XCTAssertEqual(guestView.ruleset, ruleset)
            XCTAssertEqual(guestView.hand.count, ruleset.rackSize)
            XCTAssertNil(guestView.gold)
            XCTAssertEqual(guestView.drawn != nil, guestView.viewer == guestView.dealer)
            XCTAssertTrue(Set(guestView.hand.map(\.id)).isDisjoint(with: hostView.hand.map(\.id)))
            guest.setBackgrounded(true)
            try await until("host waits for a regional guest") { host.paused }
            guest.setBackgrounded(false)
            try await until("regional guest reconnects") { guest.connected && !host.paused }
            XCTAssertEqual(guest.table, guestView)
            if ruleset == .sichuanBloodFlow {
                XCTAssertEqual(guestView.step, .exchangeTiles)
                let exchange = try XCTUnwrap(guestView.moves.first)
                XCTAssertTrue(guest.submit(exchange))
                try await until("host stores the guest's exchange") { guest.table?.moves.isEmpty == true }
                guest.setBackgrounded(true)
                try await until("host waits for the guest during exchange") { host.paused }
                guest.setBackgrounded(false)
                try await until("guest's exchange remains committed after rejoining") {
                    guest.connected && !host.paused && guest.table?.moves.isEmpty == true
                }
                XCTAssertEqual(guest.table?.hand, guestView.hand)
                let hostExchange = try XCTUnwrap(host.table?.moves.first)
                XCTAssertTrue(host.submit(hostExchange))
                for _ in 0..<2 { host.advanceComputer() }
                try await until("all players receive their new tiles") { guest.table?.step == .chooseMissingSuit }
                XCTAssertEqual(guest.table?.hand.count, 13)
                XCTAssertNotEqual(guest.table?.hand, guestView.hand)
            }
        }
    }

    @MainActor
    func testRegionalInviteWaitsForExplicitRuleConfirmation() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        host.create(name: "Host", ruleset: .hongKongClassical)
        try await until("regional host ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)

        guest.joinInvite(room.id, name: { "Guest" }, previewsRules: true)
        XCTAssertEqual(guest.inviteSearch, .searching)
        guest.discoveredRoomsChanged([room.id: room])
        let firstDelivery = try XCTUnwrap(guest.latestInvitationID)
        XCTAssertEqual(guest.inviteSearch, .confirmJoin)
        XCTAssertEqual(guest.inviteDestination?.advertisedRuleset, .hongKongClassical)
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(host.players.count, 1)

        guest.cancelInviteSearch()
        guest.confirmInvite(firstDelivery, previewedRoom: room)
        XCTAssertFalse(guest.isInRoom)
        guest.joinInvite(room.id, name: { "Guest" }, previewsRules: true)
        let secondDelivery = try XCTUnwrap(guest.latestInvitationID)
        guest.confirmInvite(firstDelivery, previewedRoom: room)
        XCTAssertFalse(guest.isInRoom)
        guest.confirmInvite(secondDelivery, previewedRoom: room)
        try await until("guest accepted reviewed rules") { guest.connected }
        XCTAssertEqual(guest.update?.ruleset, .hongKongClassical)
    }

    @MainActor
    func testCustomFuzhouInviteRequiresTheAdvertisedCustomFlagAtConfirmation() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        let custom = FuzhouHouseRules(name: "Weekend Rules", discardPayment: .allOpponents)
        host.create(name: "Host", houseRules: custom)
        try await until("custom host listener ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        XCTAssertEqual(room.advertisedRuleset, .pureSuit)
        XCTAssertTrue(room.advertisesCustomRules)
        let builtInTXT = NearbySession.roomTXTRecord(id: room.id, name: room.name, publicKey: room.publicKey,
                                                    ruleset: .pureSuit)
        XCTAssertNil(builtInTXT["custom"])
        let customTXT = NearbySession.roomTXTRecord(id: room.id, name: room.name, publicKey: room.publicKey,
                                                   ruleset: .pureSuit, usesCustomRules: true)
        XCTAssertEqual(customTXT["custom"], "1")
        XCTAssertFalse(customTXT.dictionary.values.contains(custom.name))

        guest.joinInvite(room.id, name: { "Guest" }, previewsRules: true)
        guest.discoveredRoomsChanged([room.id: room])
        let delivery = try XCTUnwrap(guest.latestInvitationID)
        XCTAssertEqual(guest.inviteSearch, .confirmJoin)
        var builtIn = room
        builtIn.advertisesCustomRules = false
        guest.confirmInvite(delivery, previewedRoom: builtIn)
        XCTAssertFalse(guest.isInRoom)
        guest.confirmInvite(delivery, previewedRoom: room)
        try await until("guest joins after confirming the custom room") { guest.connected }
        XCTAssertEqual(guest.update?.houseRules, custom)
    }

    @MainActor
    func testRegionalSwitchWaitsForThePreviewedDestination() async throws {
        let host = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        defer { host.leave(); destination.leave() }
        host.create(name: "Original")
        destination.create(name: "Destination", ruleset: .taiwanese16)
        try await until("both hosts ready") { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let room = try XCTUnwrap(destination.loopbackRoom)
        host.joinInvite(room.id, name: { "Host" }, previewsRules: true)
        let offer = try XCTUnwrap(host.roomSwitch)
        host.respond(to: offer, switchTables: true)
        XCTAssertTrue(host.isHost)
        host.discoveredRoomsChanged([room.id: room])

        var outdated = room
        outdated.advertisedRuleset = .sichuanBloodBattle
        host.respond(to: offer, switchTables: true, previewedRoom: outdated)
        XCTAssertTrue(host.isHost)
        XCTAssertEqual(host.inviteDestination?.advertisedRuleset, .taiwanese16)

        host.respond(to: offer, switchTables: true, previewedRoom: room)
        try await until("host switched after viewing destination rules") { host.connected && host.roomID == room.id }
        XCTAssertEqual(host.update?.ruleset, .taiwanese16)
    }

    @MainActor
    func testInviteDeliveredDuringLeavePublishesTheQueuedIdentity() async throws {
        for hasOldInvite in [false, true] {
            let host = NearbySession(loopback: true), destination = NearbySession(loopback: true)
            let guest = NearbySession(loopback: true)
            defer { guest.leave(); host.leave(); destination.leave() }
            host.create(name: "Original")
            destination.create(name: "Destination", ruleset: .taiwanese16)
            try await until("both listeners ready") { host.loopbackRoom != nil && destination.loopbackRoom != nil }
            let original = try XCTUnwrap(host.loopbackRoom)
            let invited = try XCTUnwrap(destination.loopbackRoom)
            if hasOldInvite {
                guest.joinInvite(UUID(), name: { "Guest" }, previewsRules: true)
                guest.cancelInviteSearch()
            }
            let oldID = guest.latestInvitationID
            XCTAssertEqual(oldID != nil, hasOldInvite)
            guest.join(original, name: "Guest")
            try await until("guest seated") { guest.connected }
            guest.discoveredRoomsChanged([invited.id: invited])

            guest.leave()
            guest.joinInvite(invited.id, name: { "Guest" }, previewsRules: true)
            guest.joinInvite(UUID(), name: { "Different guest" }, previewsRules: true)
            try await until("queued invitation can be confirmed") { guest.inviteSearch == .confirmJoin }
            XCTAssertEqual(guest.inviteDestination?.id, invited.id)
            let queuedID = try XCTUnwrap(guest.latestInvitationID)
            XCTAssertNotEqual(queuedID, oldID)
            if let oldID {
                guest.confirmInvite(oldID, previewedRoom: invited)
                XCTAssertFalse(guest.isInRoom)
            }
            guest.confirmInvite(queuedID, previewedRoom: invited)
            try await until("guest joins the confirmed destination") { guest.connected && guest.roomID == invited.id }
        }
    }

    @MainActor
    func testSwitchInviteTimesOutAndRetriesWithoutLeavingCurrentTable() async throws {
        let host = NearbySession(loopback: true, inviteTimeout: .milliseconds(100))
        let destination = NearbySession(loopback: true)
        defer { host.leave(); destination.leave() }
        host.create(name: "Original")
        destination.create(name: "Destination", ruleset: .taiwanese16)
        try await until("destination listener ready") { destination.loopbackRoom != nil }
        let room = try XCTUnwrap(destination.loopbackRoom)
        let original = try XCTUnwrap(host.roomID)
        host.joinInvite(room.id, name: { "Host" }, previewsRules: true)
        let offer = try XCTUnwrap(host.roomSwitch)

        try await until("current-table invitation reaches a bounded result") { host.inviteSearch == .switchUnavailable }
        XCTAssertEqual(host.roomSwitch, offer)
        XCTAssertEqual(host.roomID, original)
        XCTAssertTrue(host.isHost)
        host.retryInviteSearch()
        host.retryInviteSearch()
        XCTAssertEqual(host.inviteSearch, .confirmSwitch)
        XCTAssertEqual(host.roomSwitch, offer)
        host.discoveredRoomsChanged([room.id: room])
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(host.inviteSearch, .confirmSwitch)
        XCTAssertEqual(host.roomID, original)

        host.respond(to: offer, switchTables: true, previewedRoom: room)
        try await until("host switches after explicit confirmation") { host.connected && host.roomID == room.id }
    }

    @MainActor
    func testInvitationShowsAChoiceBeforeClosingTheHostedRoom() async throws {
        let host = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { host.leave(); destination.leave(); guest.leave() }
        host.create(name: "Original")
        destination.create(name: "Invited")
        try await until("both hosts ready") { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let original = try XCTUnwrap(host.loopbackRoom), invited = try XCTUnwrap(destination.loopbackRoom)
        guest.join(original, name: "Alex")
        try await until("Alex seated") { guest.connected }
        host.discoveredRoomsChanged([invited.id: invited])

        host.joinInvite(invited.id, name: "Host")
        XCTAssertEqual(host.roomID, original.id)
        XCTAssertNotNil(host.inviteSearch, "Opening another room's invitation must offer the current host a choice.")
        let offer = try XCTUnwrap(host.roomSwitch)
        XCTAssertEqual(offer.from, original.id)
        XCTAssertEqual(offer.to, invited.id)
        host.respond(to: offer, switchTables: false)
        XCTAssertTrue(host.isHost && guest.connected)
        XCTAssertNil(host.inviteSearch)
        host.joinInvite(original.id, name: "Host")
        XCTAssertNil(host.roomSwitch)

        host.joinInvite(UUID(), name: "Host")
        let outdated = try XCTUnwrap(host.roomSwitch)
        host.joinInvite(invited.id, name: "Host")
        host.respond(to: outdated, switchTables: true)
        XCTAssertTrue(host.isHost)
        let firstDelivery = try XCTUnwrap(host.roomSwitch)
        host.joinInvite(invited.id, name: "Host")
        let secondDelivery = try XCTUnwrap(host.roomSwitch)
        host.respond(to: firstDelivery, switchTables: false)
        XCTAssertEqual(host.roomSwitch, secondDelivery, "An old Stay action must leave the second invitation unanswered")
        host.respond(to: firstDelivery, switchTables: true)
        XCTAssertTrue(host.isHost, "An old Switch action must leave the hosted table open")
        host.respond(to: secondDelivery, switchTables: true)
        try await until("original table closed and host switched") {
            guest.notice == .hostClosed && host.connected && host.roomID == invited.id
        }
    }

    @MainActor
    func testHostedTableStaysOpenUntilSeatStorageRecoversAndSwitchIsConfirmed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat.json")
        let corrupt = Data("{".utf8)
        try corrupt.write(to: file)
        let original = NearbySession(loopback: true, seatFile: file), destination = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { original.leave(); destination.leave(); guest.leave() }
        original.create(name: "Original")
        destination.create(name: "Invited")
        try await until("hosts ready") { original.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        guest.join(a, name: "Alex")
        try await until("guest seated") { guest.connected }
        original.startMatch()
        try await until("guest received the hosted hand") { guest.table != nil }
        original.discoveredRoomsChanged([b.id: b])
        original.joinInvite(b.id, name: "Host")
        let offer = try XCTUnwrap(original.roomSwitch)
        original.respond(to: offer, switchTables: true)
        original.retrySeatStorage()
        XCTAssertEqual(original.seatStorageIssue, .readFailed)
        XCTAssertEqual(original.roomID, a.id)
        XCTAssertTrue(original.isHost && guest.connected)
        XCTAssertNotNil(original.table)
        XCTAssertEqual(original.roomSwitch, offer)
        XCTAssertEqual(try Data(contentsOf: file), corrupt)

        try FileManager.default.removeItem(at: file)
        original.retrySeatStorage()
        XCTAssertNil(original.seatStorageIssue)
        XCTAssertEqual(original.roomID, a.id)
        original.respond(to: try XCTUnwrap(original.roomSwitch), switchTables: true)
        try await until("original table closed and host joined the invitation") {
            guest.notice == .hostClosed && original.connected && original.roomID == b.id
        }
    }

    @MainActor
    func testHostedSwitchRequiresWritableStorageAndDoesNotRememberAnUnjoinedRoom() async throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? fm.removeItem(at: directory) }
        let host = NearbySession(loopback: true, seatFile: file), guest = NearbySession(loopback: true)
        let destination = NearbySession(loopback: true)
        defer { host.leave(); guest.leave(); destination.leave() }
        XCTAssertNil(host.seatStorageIssue)
        host.create(name: "Original")
        destination.create(name: "Invited")
        try await until("hosts ready") { host.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(host.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        guest.join(a, name: "Alex")
        try await until("guest seated") { guest.connected }
        host.startMatch()
        try await until("guest is playing") { guest.table != nil }

        for destinationVisible in [true, false] {
            host.discoveredRoomsChanged(destinationVisible ? [b.id: b] : [:])
            host.joinInvite(b.id, name: "Host")
            let offer = try XCTUnwrap(host.roomSwitch)
            // The initial seat read succeeded, but its parent no longer permits writes.
            try Data().write(to: directory)
            host.respond(to: offer, switchTables: true)
            XCTAssertEqual(host.seatStorageIssue, .saveFailed)
            host.retrySeatStorage()
            XCTAssertEqual(host.seatStorageIssue, .saveFailed)
            XCTAssertEqual(host.roomSwitch, offer)
            XCTAssertEqual(host.roomID, a.id)
            XCTAssertTrue(host.isHost && guest.connected)
            XCTAssertNotNil(host.table)
            XCTAssertNil(host.lastRoomName)

            try fm.removeItem(at: directory)
            host.retrySeatStorage()
            XCTAssertNil(host.seatStorageIssue)
            XCTAssertEqual(host.roomSwitch, offer)
            XCTAssertNil(host.lastRoomName)
            XCTAssertFalse(fm.fileExists(atPath: file.path))
            host.respond(to: offer, switchTables: !destinationVisible)
            if destinationVisible {
                XCTAssertTrue(host.isHost && guest.connected)
                XCTAssertNil(host.lastRoomName)
                if fm.fileExists(atPath: directory.path) { try fm.removeItem(at: directory) }
            }
        }

        XCTAssertEqual(host.inviteSearch, .searching)
        try await until("guest sees the confirmed closure") { guest.notice == .hostClosed }
        host.discoveredRoomsChanged([b.id: b])
        try await until("host connected once the invited table appeared") { host.connected && host.roomID == b.id }
        XCTAssertEqual(NearbySession(loopback: true, seatFile: file).lastRoomName, b.name)
    }

    @MainActor
    func testHostedSwitchValidatesPinnedHostBeforeClosingTheCurrentHand() async throws {
        try await verifyHostedSwitchWithChangedKey(archiveAppearedWhileHosting: false)
    }

    @MainActor
    func testHostedSwitchReadsNewlyAppearedSeatArchiveBeforeCheckingPinnedHost() async throws {
        try await verifyHostedSwitchWithChangedKey(archiveAppearedWhileHosting: true)
    }

    @MainActor
    private func verifyHostedSwitchWithChangedKey(archiveAppearedWhileHosting: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat.json")
        let destination = NearbySession(loopback: true)
        destination.create(name: "Invited")
        defer { destination.leave() }
        try await until("destination ready") { destination.loopbackRoom != nil }
        let b = try XCTUnwrap(destination.loopbackRoom)
        let pinned = ["roomID": b.id.uuidString, "hostKey": b.publicKey.base64EncodedString(), "hostName": b.name,
                      "seatKey": UUID().uuidString, "guestName": "Returning"]
        let encoded = try JSONEncoder().encode(pinned)
        if !archiveAppearedWhileHosting { try encoded.write(to: file) }
        let host = NearbySession(loopback: true, seatFile: file), guest = NearbySession(loopback: true)
        defer { host.leave(); guest.leave() }
        host.create(name: "Original")
        try await until("host ready") { host.loopbackRoom != nil }
        let a = try XCTUnwrap(host.loopbackRoom)
        guest.join(a, name: "Alex")
        try await until("guest seated") { guest.connected }
        host.startMatch()
        try await until("guest is playing") { guest.table != nil }
        if archiveAppearedWhileHosting {
            XCTAssertNil(host.lastRoomName)
            try encoded.write(to: file)
        }
        let changedKey = DiscoveredRoom(id: b.id, name: b.name, endpoint: b.endpoint, publicKey: a.publicKey)
        host.discoveredRoomsChanged([b.id: changedKey])
        host.joinInvite(b.id, name: "Host")
        let offer = try XCTUnwrap(host.roomSwitch)
        host.respond(to: offer, switchTables: true)
        XCTAssertEqual(host.notice, .hostUnverified)
        XCTAssertEqual(host.lastRoomName, b.name)
        XCTAssertEqual(host.roomSwitch, offer)
        XCTAssertEqual(host.roomID, a.id)
        XCTAssertTrue(host.isHost && guest.connected)
        XCTAssertEqual(try Data(contentsOf: file), encoded)
        host.joinInvite(b.id, name: "Host")
        let replacement = try XCTUnwrap(host.roomSwitch)
        XCTAssertNotEqual(replacement, offer)
        XCTAssertNil(host.notice)
        host.respond(to: replacement, switchTables: true)
        XCTAssertEqual(host.notice, .hostUnverified)
        host.respond(to: replacement, switchTables: false)
        XCTAssertNil(host.notice)
        XCTAssertEqual(host.lastRoomName, b.name)
        XCTAssertTrue(host.earlierRooms.isEmpty)
    }

    @MainActor
    func testGuestSwitchWithMismatchedHostKeyKeepsTheCurrentSeatAndInvitation() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat.json")
        let original = NearbySession(loopback: true), invited = NearbySession(loopback: true)
        defer { original.leave(); invited.leave() }
        original.create(name: "Original", ruleset: .oldThree)
        invited.create(name: "Invited")
        try await until("both rooms ready") { original.loopbackRoom != nil && invited.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(invited.loopbackRoom)
        let pinned = ["roomID": b.id.uuidString, "hostKey": b.publicKey.base64EncodedString(), "hostName": b.name,
                      "seatKey": UUID().uuidString, "guestName": "Returning"]
        try JSONEncoder().encode(pinned).write(to: file)
        let guest = NearbySession(loopback: true, seatFile: file)
        defer { guest.leave() }
        guest.join(a, name: "Alex")
        try await until("Alex joins A") { guest.connected }
        var random = FixtureRandom(seed: 341)
        original.startMatch(using: &random)
        try await until("Alex receives the hand at A") { guest.table != nil }
        let hand = try XCTUnwrap(guest.table)
        let seats = original.players
        XCTAssertTrue(seats.contains { $0.seat == hand.viewer && $0.name == "Alex" && $0.connected })
        let saved = try Data(contentsOf: file)

        let changedKey = DiscoveredRoom(id: b.id, name: b.name, endpoint: b.endpoint, publicKey: a.publicKey)
        guest.discoveredRoomsChanged([b.id: changedKey])
        guest.joinInvite(b.id, name: "Alex")
        let offer = try XCTUnwrap(guest.roomSwitch)
        guest.respond(to: offer, switchTables: true)
        try await until("guest sees the host verification failure") { guest.notice == .hostUnverified }
        XCTAssertEqual(guest.roomID, a.id)
        XCTAssertEqual(guest.table, hand)
        XCTAssertEqual(original.players, seats)
        XCTAssertEqual(invited.players.map(\.seat), [.east])
        XCTAssertEqual(try Data(contentsOf: file), saved)
        XCTAssertEqual(try XCTUnwrap(guest.roomSwitch), offer)

        let discard = try XCTUnwrap(original.table?.moves.first { if case .discard = $0 { true } else { false } })
        XCTAssertTrue(original.submit(discard))
        try await until("Alex receives the host's discard while deciding") { guest.table?.latestDiscard != nil }
        XCTAssertEqual(guest.notice, .hostUnverified)
        guest.discoveredRoomsChanged([b.id: b])
        XCTAssertEqual(guest.roomSwitch, offer)
        guest.respond(to: offer, switchTables: false)
        XCTAssertNil(guest.roomSwitch)
        XCTAssertNil(guest.notice)
        XCTAssertTrue(guest.connected)
        XCTAssertEqual(guest.roomID, a.id)
        XCTAssertEqual(guest.table?.viewer, hand.viewer)
        XCTAssertEqual(original.players, seats)
        XCTAssertEqual(invited.players.map(\.seat), [.east])
    }

    @MainActor
    func testGuestSwitchKeepsTheCurrentSeatUntilStorageRecoversAndSwitchIsConfirmed() async throws {
        let fm = FileManager.default
        let fixture = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: fixture) }
        let directory = fixture.appending(path: "nearby"), saved = fixture.appending(path: "saved")
        let file = directory.appending(path: "seat.json")
        let original = NearbySession(loopback: true), invited = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, seatFile: file)
        defer { original.leave(); invited.leave(); guest.leave() }
        original.create(name: "Original", ruleset: .oldThree)
        invited.create(name: "Invited")
        try await until("both rooms ready") { original.loopbackRoom != nil && invited.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(invited.loopbackRoom)
        guest.join(a, name: "Alex")
        try await until("Alex joins A") { guest.connected }
        var random = FixtureRandom(seed: 341)
        original.startMatch(using: &random)
        try await until("Alex receives the hand at A") { guest.table != nil }
        let hand = try XCTUnwrap(guest.table)
        let seats = original.players
        XCTAssertTrue(seats.contains { $0.seat == hand.viewer && $0.name == "Alex" && $0.connected })
        guest.discoveredRoomsChanged([b.id: b])
        guest.joinInvite(b.id, name: "Alex")
        let offer = try XCTUnwrap(guest.roomSwitch)
        func assertStillAtA(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(guest.roomSwitch, offer, file: file, line: line)
            XCTAssertTrue(guest.connected, file: file, line: line)
            XCTAssertEqual(guest.roomID, a.id, file: file, line: line)
            XCTAssertEqual(guest.table, hand, file: file, line: line)
            XCTAssertEqual(original.players, seats, file: file, line: line)
            XCTAssertEqual(invited.players.map(\.seat), [.east], file: file, line: line)
        }

        try fm.moveItem(at: directory, to: saved)
        try Data().write(to: directory) // Block even atomic writes under this path.
        guest.respond(to: offer, switchTables: true)
        try await until("guest sees the failed seat write") { guest.seatStorageIssue == .saveFailed }
        assertStillAtA()
        guest.retrySeatStorage()
        XCTAssertEqual(guest.seatStorageIssue, .saveFailed)
        assertStillAtA()

        try fm.removeItem(at: directory)
        try fm.moveItem(at: saved, to: directory)
        guest.retrySeatStorage()
        XCTAssertNil(guest.seatStorageIssue)
        assertStillAtA()
        let restored = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(restored.lastRoomName, a.name)
        XCTAssertTrue(restored.earlierRooms.isEmpty)

        guest.respond(to: try XCTUnwrap(guest.roomSwitch), switchTables: true)
        try await until("A releases Alex and B seats Alex after explicit confirmation") {
            guest.connected && guest.roomID == b.id && original.players.map(\.seat) == [.east] &&
                invited.players.contains { $0.seat != .east && $0.name == "Alex" && $0.connected }
        }
        XCTAssertNil(guest.roomSwitch)
        XCTAssertNil(guest.unconfirmedDeparture)
        let switched = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(switched.lastRoomName, b.name)
        XCTAssertTrue(switched.earlierRooms.isEmpty)
    }

    @MainActor
    func testUnansweredInvitationKeepsBothChoicesAfterTheHostCloses() async throws {
        let original = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true), staying = NearbySession(loopback: true)
        defer { original.leave(); destination.leave(); guest.leave(); staying.leave() }
        original.create(name: "Original")
        destination.create(name: "Invited")
        try await until("both rooms ready") { original.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        guest.discoveredRoomsChanged([b.id: b])
        guest.join(a, name: "Alex")
        staying.join(a, name: "Morgan")
        try await until("both guests are seated at A") { guest.connected && staying.connected }
        guest.joinInvite(b.id, name: "Alex")
        staying.joinInvite(b.id, name: "Morgan")
        let offer = try XCTUnwrap(guest.roomSwitch)
        let declined = try XCTUnwrap(staying.roomSwitch)
        original.leave()
        try await until("original host closed the table") { guest.notice == .hostClosed && staying.notice == .hostClosed }
        staying.respond(to: declined, switchTables: false)
        XCTAssertNil(staying.roomSwitch)
        XCTAssertEqual(staying.notice, .hostClosed)
        XCTAssertNil(staying.unconfirmedDeparture)
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.roomSwitch, offer, "The unanswered invitation must still be actionable in the lobby.")
        guest.respond(to: offer, switchTables: true)
        try await until("guest joins B after choosing it") { guest.roomID == b.id && guest.connected }
        XCTAssertNil(guest.unconfirmedDeparture)
    }

    @MainActor
    func testUnansweredInvitationCanStillBeDeclinedAfterInitialJoinFails() async throws {
        let original = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { original.leave(); guest.leave() }
        original.create(name: "Original")
        try await until("room ready") { original.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: a, blockFirstReply: true)
        defer { proxy.stop() }
        try await until("proxy ready") { proxy.room != nil }
        let room = try XCTUnwrap(proxy.room)
        guest.join(room, name: "Alex")
        try await until("host has reserved the seat but has not acknowledged it to the guest") { original.canStart }
        original.startMatch()
        guest.joinInvite(UUID(), name: "Alex")
        let offer = try XCTUnwrap(guest.roomSwitch)
        proxy.stop()
        try await until("unconfirmed connection failed and host paused") { guest.notice == .joinFailed && original.paused }
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.roomSwitch, offer, "Failed initial join must not strand a hidden confirmation.")
        guest.respond(to: offer, switchTables: false)
        XCTAssertNil(guest.inviteSearch)
        XCTAssertEqual(guest.notice, .joinFailed)
        XCTAssertEqual(guest.unconfirmedDeparture, "\(a.name) · \(a.code)")
        XCTAssertEqual(guest.lastRoomName, a.name)
    }

    @MainActor
    func testInterruptedHostSwitchWarnsAndCanReclaimTheDealtSeat() async throws {
        enum Interruption { case cancel, background, disconnect }
        for interruption in [Interruption.cancel, .background, .disconnect] {
            let host = NearbySession(loopback: true), destination = NearbySession(loopback: true)
            defer { host.leave(); destination.leave() }
            host.create(name: "Origin")
            destination.create(name: "Destination")
            try await until("both hosts are ready") { host.loopbackRoom != nil && destination.loopbackRoom != nil }
            let original = host.roomID, room = try XCTUnwrap(destination.loopbackRoom)
            let proxy = try MoveTimeoutProxy(target: room, blockFirstReply: true)
            defer { proxy.stop() }
            try await until("proxy ready") { proxy.room != nil }

            func switchTo(_ preview: DiscoveredRoom) throws {
                host.discoveredRoomsChanged([room.id: preview])
                host.joinInvite(room.id, name: { "Guest" }, previewsRules: true)
                host.respond(to: try XCTUnwrap(host.roomSwitch), switchTables: true, previewedRoom: preview)
            }
            try switchTo(XCTUnwrap(proxy.room))
            try await until("destination reserved the seat") { destination.canStart && host.switchingHost }
            destination.startMatch()
            switch interruption {
            case .cancel: host.cancelHostSwitch()
            case .background:
                host.setBackgrounded(true)
                host.setBackgrounded(false)
            case .disconnect: proxy.stop()
            }
            try await until("interrupted while waiting for first update") { !host.switchingHost && destination.paused }
            XCTAssertTrue(host.isHost)
            XCTAssertEqual(host.roomID, original)
            XCTAssertEqual(host.unconfirmedDeparture, "\(room.name) · \(room.code)")

            try switchTo(room)
            try await until("reclaimed the dealt seat") { host.connected && host.table != nil && !destination.paused }
            XCTAssertEqual(host.roomID, room.id)
            XCTAssertNil(host.unconfirmedDeparture)
        }
    }

    @MainActor
    func testAcceptingInvitationAfterLostFirstReplyWarnsAboutTheReservedSeat() async throws {
        let original = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { original.leave(); destination.leave(); guest.leave() }
        original.create(name: "Original")
        destination.create(name: "Invited")
        try await until("both hosts are ready") { original.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: a, blockFirstReply: true)
        defer { proxy.stop() }
        try await until("proxy ready") { proxy.room != nil }
        guest.discoveredRoomsChanged([b.id: b])
        guest.join(try XCTUnwrap(proxy.room), name: "Alex")
        try await until("A has reserved the unacknowledged seat") { original.canStart }
        original.startMatch()
        guest.joinInvite(b.id, name: "Alex")
        let offer = try XCTUnwrap(guest.roomSwitch)
        proxy.stop()
        try await until("A is paused waiting for the guest") { original.paused && guest.notice == .joinFailed }
        XCTAssertFalse(guest.isInRoom)
        guest.respond(to: offer, switchTables: true)
        try await until("guest joins B") { guest.connected && guest.roomID == b.id }
        XCTAssertEqual(guest.unconfirmedDeparture, "\(a.name) · \(a.code)")
        XCTAssertEqual(guest.earlierRooms.map(\.id), [a.id])
    }

    @MainActor
    func testRepeatedInvitationAfterLostFirstReplyStillRequiresAChoice() async throws {
        let original = NearbySession(loopback: true), destination = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { original.leave(); destination.leave(); guest.leave() }
        original.create(name: "Original")
        destination.create(name: "Invited")
        try await until("hosts ready") { original.loopbackRoom != nil && destination.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(destination.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: a, blockFirstReply: true)
        defer { proxy.stop() }
        try await until("proxy ready") { proxy.room != nil }
        guest.discoveredRoomsChanged([b.id: b])
        guest.join(try XCTUnwrap(proxy.room), name: "Alex")
        try await until("A reserved Alex's seat") { original.canStart }
        original.startMatch()
        guest.joinInvite(b.id, name: "Alex")
        let first = try XCTUnwrap(guest.roomSwitch)
        proxy.stop()
        try await until("A is paused and the guest is back in the lobby") { original.paused && guest.notice == .joinFailed }

        guest.joinInvite(b.id, name: "Alex")
        let repeated = try XCTUnwrap(guest.roomSwitch, "Opening B again must still offer Stay or Join")
        XCTAssertNotEqual(repeated.id, first.id)
        XCTAssertEqual(repeated.from, a.id)
        XCTAssertEqual(repeated.to, b.id)
        XCTAssertEqual(guest.notice, .joinFailed)
        guest.respond(to: first, switchTables: true)
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.roomSwitch, repeated)
        guest.respond(to: repeated, switchTables: true)
        try await until("B joined by explicit choice") { guest.connected && guest.roomID == b.id }
        XCTAssertEqual(guest.unconfirmedDeparture, "\(a.name) · \(a.code)")
        XCTAssertEqual(guest.earlierRooms.map(\.id), [a.id])
    }

    @MainActor
    func testReplacingInvitationAfterHostClosesStillAllowsStayingInLobby() async throws {
        let original = NearbySession(loopback: true), replacement = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { original.leave(); replacement.leave(); guest.leave() }
        original.create(name: "Original")
        replacement.create(name: "Replacement")
        try await until("hosts ready") { original.loopbackRoom != nil && replacement.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), c = try XCTUnwrap(replacement.loopbackRoom)
        guest.discoveredRoomsChanged([c.id: c])
        guest.join(a, name: "Alex")
        try await until("guest seated at A") { guest.connected }
        guest.joinInvite(UUID(), name: "Alex")
        let first = try XCTUnwrap(guest.roomSwitch)
        original.leave()
        try await until("the original host closed A") { guest.notice == .hostClosed }

        guest.joinInvite(c.id, name: "Alex")
        let latest = try XCTUnwrap(guest.roomSwitch, "Replacing B with C must still offer Stay or Join")
        XCTAssertEqual(latest.from, a.id)
        XCTAssertEqual(latest.to, c.id)
        guest.respond(to: first, switchTables: true)
        XCTAssertEqual(guest.roomSwitch, latest)
        XCTAssertFalse(guest.isInRoom)
        guest.respond(to: latest, switchTables: false)
        XCTAssertNil(guest.roomSwitch)
        XCTAssertEqual(guest.notice, .hostClosed)
        XCTAssertNil(guest.unconfirmedDeparture)
        guest.joinInvite(c.id, name: "Alex")
        try await until("a new invitation with no outstanding choice joins C") { guest.connected && guest.roomID == c.id }
    }

    @MainActor
    func testSwitchingAwayBeforeHandReviewConsentDropsTheUnclaimedSeat() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat.json")
        let original = NearbySession(loopback: true), invited = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, seatFile: file)
        defer { original.leave(); invited.leave(); guest.leave() }
        original.create(name: "Original", revealsSettledHands: true)
        invited.create(name: "Invited")
        try await until("both rooms ready") { original.loopbackRoom != nil && invited.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(invited.loopbackRoom)
        guest.discoveredRoomsChanged([b.id: b])
        guest.join(a, name: "Alex")
        try await until("A requests consent before reserving a seat") { guest.needsHandReviewConfirmation }
        XCTAssertEqual(original.players.count, 1)
        XCTAssertFalse(guest.connected)
        guest.joinInvite(b.id, name: "Alex")
        guest.respond(to: try XCTUnwrap(guest.roomSwitch), switchTables: true)
        try await until("guest joins B") { guest.connected && guest.roomID == b.id }
        XCTAssertNil(guest.unconfirmedDeparture, "A never assigned a seat.")
        XCTAssertTrue(guest.earlierRooms.isEmpty, "The unclaimed seat must not appear as a table the guest can resume.")
        XCTAssertTrue(NearbySession(loopback: true, seatFile: file).earlierRooms.isEmpty)
        XCTAssertEqual(original.players.count, 1)
    }

    @MainActor
    func testGuestSwitchesAfterReleasingTheOldSeatAndKeepsAnUnconfirmedSeat() async throws {
        let original = NearbySession(loopback: true), invited = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { original.leave(); invited.leave(); guest.leave() }
        original.create(name: "Original")
        invited.create(name: "Invited")
        try await until("both rooms ready") { original.loopbackRoom != nil && invited.loopbackRoom != nil }
        let a = try XCTUnwrap(original.loopbackRoom), b = try XCTUnwrap(invited.loopbackRoom)
        guest.discoveredRoomsChanged([a.id: a, b.id: b])
        guest.join(a, name: "Alex")
        try await until("joined A") { guest.connected }
        guest.joinInvite(b.id, name: "Alex")
        guest.respond(to: try XCTUnwrap(guest.roomSwitch), switchTables: true)
        guest.joinInvite(UUID(), name: "Alex")
        try await until("joined B after A released seat") { guest.connected && guest.roomID == b.id && !original.canStart }
        XCTAssertTrue(guest.earlierRooms.isEmpty)
        XCTAssertNil(guest.unconfirmedDeparture)

        invited.startMatch()
        try await until("B hand delivered") { guest.table != nil }
        guest.setBackgrounded(true)
        try await until("seat reserved at B") { invited.paused && !guest.connected }
        guest.joinInvite(a.id, name: "Alex")
        guest.respond(to: try XCTUnwrap(guest.roomSwitch), switchTables: true)
        let unconfirmed = "\(b.name) · \(b.code)"
        XCTAssertEqual(guest.unconfirmedDeparture, unconfirmed, "Host B may still be paused and the departure must remain visible.")
        guest.discoveredRoomsChanged([a.id: a])
        guest.setBackgrounded(false)
        try await until("joined A from recovery") { guest.connected && guest.roomID == a.id }
        XCTAssertTrue(invited.paused)
        XCTAssertEqual(guest.earlierRooms.map(\.id), [b.id])
        XCTAssertEqual(guest.unconfirmedDeparture, unconfirmed)
        guest.dismissUnconfirmedDeparture()
        XCTAssertNil(guest.unconfirmedDeparture)
        XCTAssertEqual(guest.earlierRooms.map(\.id), [b.id])
    }

    @MainActor
    func testFreeGuestCanJoinHostButCannotCreateOrAdvanceItsOwnRoom() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, hostingAllowed: { false })
        defer { host.leave(); guest.leave() }
        guest.create(name: "Free")
        XCTAssertFalse(guest.isHost)
        let houseRules = FuzhouHouseRules(name: "周末", keepDealerOnDraw: true, discardPayment: .allOpponents,
                                         flush: .disabled, goldIndicators: .includeWinds)
        host.create(name: "Paid", houseRules: houseRules)
        for _ in 0..<100 where host.loopbackRoom == nil { try await Task.sleep(for: .milliseconds(20)) }
        guest.join(try XCTUnwrap(host.loopbackRoom), name: "Free")
        for _ in 0..<100 where guest.players.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(guest.players.count, 2)
        XCTAssertEqual(guest.update?.ruleset, .oldThree)
        XCTAssertEqual(guest.update?.houseRules, houseRules)
        XCTAssertFalse(guest.canAdvance)
        var random = FixtureRandom(seed: 341)
        host.startMatch(using: &random)
        for _ in 0..<100 where guest.table == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(guest.table?.ruleset, .oldThree)
        XCTAssertEqual(guest.table?.houseRules, houseRules)
        let hostTable = try XCTUnwrap(host.table)
        let guestTable = try XCTUnwrap(guest.table)
        XCTAssertEqual(guestTable.players.map(\.exposedFlowers), hostTable.players.map(\.exposedFlowers))
        let exposed = guestTable.players.flatMap { $0.exposedFlowers ?? [] }
        XCTAssertFalse(exposed.isEmpty)
        XCTAssertTrue(exposed.allSatisfy { $0.kind.isFlower && !guestTable.isGold($0) })
    }

    @MainActor
    func testHostTrialExpiringBeforeStartCannotDealButRoomCanRemainOpen() async throws {
        var allowed = true
        let host = NearbySession(loopback: true, hostingAllowed: { allowed })
        let guest = NearbySession(loopback: true)
        defer { host.leave(); guest.leave() }
        host.create(name: "Trial")
        for _ in 0..<100 where host.loopbackRoom == nil { try await Task.sleep(for: .milliseconds(20)) }
        guest.join(try XCTUnwrap(host.loopbackRoom), name: "Guest")
        for _ in 0..<100 where host.players.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        allowed = false
        host.startMatch()
        XCTAssertTrue(host.isHost)
        XCTAssertNil(host.table)
        allowed = true
        host.startMatch()
        XCTAssertNotNil(host.table)
    }

    @MainActor
    func testDiscoveryResumesAfterForegroundOnlyWhileRequested() {
        let session = NearbySession(hostingAllowed: { false })
        defer { session.stopBrowsing() }
        session.browse()
        XCTAssertTrue(session.isBrowsing)
        session.setBackgrounded(true)
        XCTAssertFalse(session.isBrowsing)
        session.setBackgrounded(false)
        XCTAssertTrue(session.isBrowsing)

        session.stopBrowsing()
        session.setBackgrounded(true)
        session.setBackgrounded(false)
        XCTAssertFalse(session.isBrowsing)
    }

    @MainActor
    func testFreshGuestReturnsToTheSameSeatAndForgetsItOnDeparture() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "房主", revealsSettledHands: true)
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)

        var original: NearbySession? = NearbySession(loopback: true, seatFile: file, hostingAllowed: { false })
        original?.join(room, name: "小林")
        try await until("guest is asked before taking a seat") { original?.needsHandReviewConfirmation == true }
        XCTAssertFalse(host.canStart)
        host.startMatch()
        XCTAssertNil(host.table)
        XCTAssertNil(original?.update)
        original?.declineHandReview()
        XCTAssertFalse(original?.isInRoom == true)
        XCTAssertNil(original?.lastRoomName)
        original?.join(room, name: "小林")
        try await until("guest can reconsider when joining again") { original?.needsHandReviewConfirmation == true }
        original?.confirmHandReview()
        try await until("host accepted the saved seat") { original?.connected == true }
        host.startMatch()
        try await until("initial hand received") { original?.table != nil }
        let hand = try XCTUnwrap(original?.table)
        original?.setBackgrounded(true)
        try await until("host pauses for the absent guest") { host.paused }
        original?.setBackgrounded(false)
        XCTAssertEqual(original?.recovery, .reconnecting)
        original?.returnToLobby()
        XCTAssertFalse(original?.isInRoom == true)
        XCTAssertTrue(host.paused)
        original = nil

        let guest = NearbySession(loopback: true, seatFile: file, hostingAllowed: { false })
        XCTAssertEqual(guest.lastRoomName, "房主")
        guest.resumeLastRoom()
        XCTAssertEqual(guest.inviteSearch, .searching)
        let otherKey = DiscoveredRoom(id: room.id, name: room.name, endpoint: room.endpoint,
                                      publicKey: Data(repeating: 1, count: 32))
        guest.discoveredRoomsChanged([room.id: otherKey])
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.lastRoomName, "房主")
        guest.discoveredRoomsChanged([:])
        guest.joinInvite(room.id, name: { "新昵称" })
        guest.discoveredRoomsChanged([room.id: room])
        try await until("original seat resumes without purchase") { guest.connected && !host.paused }
        XCTAssertFalse(guest.needsHandReviewConfirmation)
        XCTAssertEqual(guest.table, hand)
        XCTAssertNil(guest.openingRound)
        XCTAssertEqual(host.players.count, 2)
        XCTAssertEqual(guest.players.first(where: { $0.seat == hand.viewer })?.name, "小林")
        guest.leave()
        try await until("explicit exit releases the seat") { !guest.isInRoom && host.players.count == 1 }
        XCTAssertNil(NearbySession(loopback: true, seatFile: file).lastRoomName)
    }

    @MainActor
    func testGuestRestoresTheExactHandAfterInterruptionBeforeFirstReply() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: room, blockFirstReply: true)
        defer { proxy.stop() }
        try await until("proxy is ready") { proxy.room != nil }
        var initial: NearbySession? = NearbySession(loopback: true, seatFile: file)
        initial?.join(try XCTUnwrap(proxy.room), name: "小林")
        try await until("host accepted guest without the reply") { host.canStart }
        XCTAssertFalse(initial?.connected == true)
        host.startMatch()
        initial?.setBackgrounded(true)
        proxy.stop()
        initial = nil
        try await until("host reserves the seat") { host.paused }
        let held = try XCTUnwrap(host.players.first { $0.name == "小林" }?.seat)
        let full = NearbySession(loopback: true), other = NearbySession(loopback: true)
        full.create(name: "已开局")
        defer { full.leave() }
        try await until("other table ready") { full.loopbackRoom != nil }
        let b = try XCTUnwrap(full.loopbackRoom)
        other.join(b, name: "另一位")
        try await until("other guest connected") { other.connected }
        full.startMatch()
        let fresh = NearbySession(loopback: true, seatFile: file)
        fresh.join(b, name: "小林")
        try await until("second host rejected the attempt") { !fresh.isInRoom }
        XCTAssertEqual(fresh.lastRoomName, "房主")
        fresh.resumeLastRoom()
        fresh.discoveredRoomsChanged([room.id: room])
        try await until("fresh session recovers outstanding join") { fresh.connected && !host.paused }
        XCTAssertEqual(fresh.table?.viewer, held)
        XCTAssertEqual(fresh.table?.hand.count, 16)
        let restored = try XCTUnwrap(fresh.table)
        fresh.setBackgrounded(true)
        try await until("host pauses again") { host.paused }
        fresh.setBackgrounded(false)
        fresh.returnToLobby()
        fresh.resumeLastRoom()
        fresh.discoveredRoomsChanged([room.id: room])
        try await until("same private snapshot") { fresh.connected && !host.paused }
        XCTAssertEqual(fresh.table, restored)
    }

    @MainActor
    func testExplicitLobbyChoicesSupersedeSavedSearchAndRejectionRetainsPriorSeat() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = NearbySession(loopback: true), second = NearbySession(loopback: true)
        first.create(name: "原桌")
        second.create(name: "扫码桌")
        defer { first.leave(); second.leave() }
        try await until("both tables ready") { first.loopbackRoom != nil && second.loopbackRoom != nil }
        let a = try XCTUnwrap(first.loopbackRoom), b = try XCTUnwrap(second.loopbackRoom)
        let original = NearbySession(loopback: true, seatFile: file)
        original.join(a, name: "牌友")
        try await until("original guest connected") { original.connected }
        let archive = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        // Install the previous app version's single-seat file ahead of relaunch.
        var legacy = try XCTUnwrap((archive["rooms"] as? [[String: Any]])?.first)
        legacy.removeValue(forKey: "confirmed")
        try JSONSerialization.data(withJSONObject: legacy).write(to: file)
        first.startMatch()
        try await until("original hand received") { original.table != nil }
        original.setBackgrounded(true)
        try await until("first host waits") { first.paused }
        let reopened = NearbySession(loopback: true, seatFile: file)
        reopened.resumeLastRoom()
        XCTAssertEqual(reopened.inviteSearch, .searching)
        reopened.cancelInviteSearch()
        reopened.discoveredRoomsChanged([a.id: a])
        XCTAssertFalse(reopened.isInRoom)
        reopened.create(name: "新桌")
        XCTAssertTrue(reopened.isHost)
        reopened.leave()

        reopened.discoveredRoomsChanged([:])
        reopened.resumeLastRoom()
        reopened.cancelInviteSearch()
        reopened.discoveredRoomsChanged([a.id: a, b.id: b])
        // Once B is in progress, a new guest should get the rejection from B.
        let other = NearbySession(loopback: true)
        other.join(b, name: "另一位")
        try await until("B can start") { second.canStart }
        second.startMatch()
        reopened.joinInvite(b.id, name: "牌友")
        try await until("B rejected new guest") { !reopened.isInRoom }
        XCTAssertEqual(reopened.notice, .roomFullOrStarted)
        let retry = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(retry.lastRoomName, "原桌")
        retry.discoveredRoomsChanged([a.id: a])
        retry.resumeLastRoom()
        try await until("confirmed seat survived failed new join") { retry.connected && !first.paused }
    }

    @MainActor
    func testExplicitInviteWhileAutomaticJoinAwaitsHostKeepsBothSeats() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "/seat.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = NearbySession(loopback: true), second = NearbySession(loopback: true)
        first.create(name: "原桌")
        second.create(name: "新桌")
        defer { first.leave(); second.leave() }
        try await until("both ready") { first.loopbackRoom != nil && second.loopbackRoom != nil }
        let a = try XCTUnwrap(first.loopbackRoom), b = try XCTUnwrap(second.loopbackRoom)
        let initial = NearbySession(loopback: true, seatFile: file)
        initial.join(a, name: "小林")
        try await until("initial guest seated") { initial.connected }
        first.startMatch()
        try await until("first hand received") { initial.table != nil }
        let original = try XCTUnwrap(initial.table)
        initial.setBackgrounded(true)
        try await until("first host paused") { first.paused }

        let guest = NearbySession(loopback: true, seatFile: file)
        guest.resumeLastRoom(automatically: true)
        guest.beginLobbyChoice() // Focusing the code field cancels a pending discovery.
        guest.discoveredRoomsChanged([a.id: a])
        XCTAssertFalse(guest.isInRoom)

        let proxy = try MoveTimeoutProxy(target: a, blockFirstReply: true)
        defer { proxy.stop() }
        try await until("proxy ready") { proxy.room != nil }
        guest.discoveredRoomsChanged([a.id: try XCTUnwrap(proxy.room), b.id: b])
        guest.resumeLastRoom(automatically: true)
        try await until("A accepted but its reply is held") { !first.paused }
        XCTAssertFalse(guest.connected)
        XCTAssertTrue(guest.automaticallyReturning)
        guest.joinInvite(b.id, name: "小林")
        try await until("explicit invite won") { guest.connected && guest.roomID == b.id }
        try await until("superseded link disconnected from A") { first.paused }
        XCTAssertEqual(guest.earlierRooms.map(\.id), [a.id])
        XCTAssertEqual(guest.unconfirmedDeparture, "\(a.name) · \(a.code)")
        guest.joinInvite(a.id, name: "小林")
        XCTAssertEqual(guest.roomID, b.id) // A confirmed connection stays put.
        guest.leave()
        try await until("B confirmed departure") { !guest.isInRoom }
        let reopened = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(reopened.lastRoomName, "原桌")
        reopened.discoveredRoomsChanged([a.id: a])
        reopened.resumeLastRoom()
        try await until("rejoined original hand") { reopened.connected && !first.paused }
        XCTAssertEqual(reopened.table, original)
    }

    @MainActor
    func testUnreadableAndCorruptSeatFilesSurviveRetryAndManualJoin() async throws {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appending(path: UUID().uuidString + "/seat.json")
        defer { try? fm.removeItem(at: file.deletingLastPathComponent()) }
        let host = NearbySession(loopback: true)
        host.create(name: "原桌")
        defer { host.leave() }
        try await until("host ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let original = NearbySession(loopback: true, seatFile: file)
        original.join(room, name: "牌友")
        try await until("seat saved") { original.connected }
        host.startMatch()
        try await until("hand dealt") { original.table != nil }
        let hand = try XCTUnwrap(original.table)
        let valid = try Data(contentsOf: file)
        original.setBackgrounded(true)
        try await until("seat reserved") { host.paused }

        for bytes in [Data("{".utf8), Data(#"{"unknown":true}"#.utf8)] {
            try bytes.write(to: file)
            let guest = NearbySession(loopback: true, seatFile: file)
            guest.join(room, name: "新名")
            guest.retrySeatStorage()
            XCTAssertNotNil(guest.seatStorageIssue)
            XCTAssertFalse(guest.isInRoom)
            XCTAssertEqual(try Data(contentsOf: file), bytes)
            try valid.write(to: file)
            guest.retrySeatStorage()
            XCTAssertNil(guest.seatStorageIssue)
            XCTAssertEqual(guest.lastRoomName, "原桌")
        }

        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let retry = NearbySession(loopback: true, seatFile: file)
        XCTAssertNotNil(retry.seatStorageIssue)
        retry.join(room, name: "新名")
        XCTAssertFalse(retry.isInRoom)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        retry.join(room, name: "新名")
        try await until("manual join reuses recovered key") { retry.connected && !host.paused }
        XCTAssertNil(retry.seatStorageIssue)
        XCTAssertEqual(retry.table, hand)
        XCTAssertEqual(try Data(contentsOf: file), valid)
    }

    @MainActor
    func testLegacyConfirmedAndPendingRoomsMigrateTogether() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "seat.json")
        func legacy(_ name: String) -> [String: String] {
            ["roomID": UUID().uuidString, "hostName": name, "guestName": "牌友",
             "seatKey": UUID().uuidString, "hostKey": Data(repeating: 1, count: 32).base64EncodedString()]
        }
        let a = legacy("甲"), b = legacy("乙")
        try JSONEncoder().encode(["confirmed": a, "pending": b]).write(to: file)
        let guest = NearbySession(loopback: true, seatFile: file)
        XCTAssertNil(guest.seatStorageIssue)
        XCTAssertEqual(guest.lastRoomName, "乙")
        XCTAssertEqual(guest.earlierRooms.map(\.name), ["甲"])
        guest.forgetLastRoom()
        let migrated = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(migrated.lastRoomName, "甲")
        let archive = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let rooms = try XCTUnwrap(archive["rooms"] as? [[String: Any]])
        XCTAssertEqual(rooms.first?["seatKey"] as? String, a["seatKey"])
        XCTAssertEqual(rooms.first?["hostKey"] as? String, a["hostKey"])
    }

    @MainActor
    func testLostLeaveConfirmationKeepsTheCredentialUntilTheHostResolvesIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true, seatFile: file)
        host.create(name: "房主")
        defer { host.leave() }
        try await until("room is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: room)
        defer { proxy.stop() }
        try await until("guest proxy is ready") { proxy.room != nil }
        guest.join(try XCTUnwrap(proxy.room), name: "牌友")
        try await until("guest seated") { guest.connected }
        host.startMatch()
        try await until("guest has active hand") { guest.table != nil }
        proxy.block(.hostToGuest)
        guest.leave()
        try await until("host released guest") { host.players.count == 1 }
        proxy.stop()
        try await until("unconfirmed exit returns to lobby") { !guest.isInRoom }
        XCTAssertNotNil(guest.notice)
        let fresh = NearbySession(loopback: true, seatFile: file)
        XCTAssertEqual(fresh.lastRoomName, "房主")
        fresh.discoveredRoomsChanged([room.id: room])
        fresh.resumeLastRoom()
        try await until("host confirms the seat is gone") { fresh.lastRoomName == nil }
        XCTAssertNil(NearbySession(loopback: true, seatFile: file).lastRoomName)
    }

    @MainActor
    func testRetryAfterCancelledDisclosureDoesNotSaveUncommittedConsent() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true, seatFile: file)
        defer { host.leave() }
        host.create(name: "Host")
        try await until("host ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        guest.join(room, name: "Guest")
        try await until("original seat confirmed") { guest.connected }
        guest.setBackgrounded(true)
        try await until("guest away") { !host.canStart && !guest.connected }
        XCTAssertTrue(host.propose(TableRules(.sanma, reveal: true), roomID: room.id,
                                   revision: try XCTUnwrap(host.update?.revision)))
        try await until("new rules advertised") { host.loopbackRoom != nil }
        let changed = try XCTUnwrap(host.loopbackRoom)

        func returnToTable() async throws -> NearbySession {
            let returning = NearbySession(loopback: true, seatFile: file)
            returning.resumeLastRoom()
            returning.discoveredRoomsChanged([room.id: changed])
            try await until("changed rules require approval") { returning.inviteSearch == .confirmJoin || returning.connected }
            XCTAssertFalse(returning.connected)
            XCTAssertEqual(returning.inviteSearch, .confirmJoin)
            returning.confirmInvite(try XCTUnwrap(returning.latestInvitationID), previewedRoom: changed)
            try await until("must opt in to disclosure") { returning.needsHandReviewConfirmation }
            return returning
        }

        let first = try await returnToTable()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        first.confirmHandReview()
        XCTAssertEqual(first.seatStorageIssue, .saveFailed)
        XCTAssertTrue(first.needsHandReviewConfirmation)
        first.declineHandReview()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        first.retrySeatStorage()
        XCTAssertNil(first.seatStorageIssue)

        let second = try await returnToTable()
        second.confirmHandReview()
        try await until("explicit consent joins") { second.connected && second.update?.revealsSettledHands == true }
    }

    @MainActor
    func testSeatStorageFailuresStayVisibleAndCanBeRetried() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true, seatFile: file)
        try Data().write(to: directory) // The directory becomes unwritable after the initial read.
        defer { host.leave() }
        host.create(name: "房主")
        try await until("listener ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        guest.join(room, name: "牌友")
        try await until("seat write failed before sending join") { guest.seatStorageIssue != nil }
        XCTAssertFalse(guest.isInRoom)
        XCTAssertFalse(host.canStart)
        try FileManager.default.removeItem(at: directory)
        guest.retrySeatStorage()
        XCTAssertNil(guest.seatStorageIssue)
        guest.join(room, name: "牌友")
        try await until("guest joined after storage recovered") { guest.connected }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        guest.leave()
        try await until("host confirms release") { !guest.isInRoom && !host.canStart }
        XCTAssertNotNil(guest.seatStorageIssue)
        XCTAssertNotNil(NearbySession(loopback: true, seatFile: file).lastRoomName)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        guest.retrySeatStorage()
        XCTAssertNil(guest.seatStorageIssue)
        XCTAssertNil(NearbySession(loopback: true, seatFile: file).lastRoomName)
    }

    @MainActor
    func testReturningGuestIsToldWhenTheHostHasReplacedTheirSeat() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "seat.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = NearbySession(loopback: true)
        defer { host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let original = NearbySession(loopback: true, seatFile: file)
        original.join(room, name: "牌友")
        try await until("guest is seated") { original.connected }
        host.startMatch()
        try await until("guest receives a seat") { original.table != nil }
        let seat = try XCTUnwrap(original.table?.viewer)
        original.setBackgrounded(true)
        try await until("host can substitute") { host.paused }
        original.setBackgrounded(false)
        try await until("guest reconnects before the host confirms replacement") { original.connected && !host.paused }
        host.substitute(seat)
        XCTAssertTrue(host.players.contains { $0.seat == seat && $0.connected })
        original.setBackgrounded(true)
        try await until("guest disconnects again") { host.paused }
        host.substitute(seat)
        let guest = NearbySession(loopback: true, seatFile: file)
        original.setBackgrounded(false)
        try await until("same guest receives the reason for losing its seat") { !original.isInRoom }
        XCTAssertEqual(original.notice, .seatReleased)
        guest.discoveredRoomsChanged([room.id: room])
        guest.resumeLastRoom()
        try await until("the original host rejected the released seat") { guest.lastRoomName == nil }
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.notice, .seatReleased)
        XCTAssertNil(NearbySession(loopback: true, seatFile: file).lastRoomName)
    }

    @MainActor
    func testMissingInviteTimesOutAndCanRetryOrCancel() async throws {
        let session = NearbySession(loopback: true, inviteTimeout: .milliseconds(160))
        defer { session.stopBrowsing() }
        session.joinInvite(UUID(), name: "牌友")
        XCTAssertEqual(session.inviteSearch, .searching)
        try await until("missing invite reaches a bounded result") { session.inviteSearch == .unavailable }
        XCTAssertFalse(session.isInRoom)

        session.retryInviteSearch()
        XCTAssertEqual(session.inviteSearch, .searching)
        session.setBackgrounded(true)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(session.inviteSearch, .searching)
        session.setBackgrounded(false)
        try await until("invite search resumes its deadline") { session.inviteSearch == .unavailable }

        session.retryInviteSearch()
        session.cancelInviteSearch()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(session.inviteSearch)
        XCTAssertNil(session.notice)
    }

    @MainActor
    func testPendingInviteUsesLatestNicknameWhenHostAppears() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)

        let nickname = NicknamePreference()
        guest.joinInvite(room.id, name: { nickname.value })
        XCTAssertEqual(guest.inviteSearch, .searching)
        nickname.value = "新昵称"
        guest.discoveredRoomsChanged([room.id: room])
        try await until("guest joins when the host is discovered") { guest.connected }
        XCTAssertEqual(host.players.first(where: { $0.seat != .east })?.name, "新昵称")
    }

    @MainActor
    func testInviteWaitsForNicknameSaveWhileHostIsAvailable() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, inviteTimeout: .milliseconds(160))
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let nickname = NicknamePreference()

        guest.joinInvite(room.id, name: { nickname.value })
        guest.setInviteJoiningDeferred(true)
        guest.discoveredRoomsChanged([room.id: room])
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(guest.inviteSearch, .searching)
        XCTAssertFalse(guest.isInRoom)

        nickname.value = "新昵称"
        guest.setInviteJoiningDeferred(false)
        try await until("guest joins after saving their nickname") { guest.connected }
        XCTAssertEqual(host.players.first(where: { $0.seat != .east })?.name, "新昵称")
    }

    @MainActor
    func testCancelingNicknameEditWaitsForHostToReappear() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let nickname = NicknamePreference()

        guest.discoveredRoomsChanged([room.id: room])
        guest.setInviteJoiningDeferred(true)
        guest.joinInvite(room.id, name: { nickname.value })
        XCTAssertFalse(guest.isInRoom)
        guest.discoveredRoomsChanged([:])
        guest.setInviteJoiningDeferred(false)
        XCTAssertFalse(guest.isInRoom)
        XCTAssertEqual(guest.inviteSearch, .searching)

        guest.discoveredRoomsChanged([room.id: room])
        try await until("guest joins when the host returns") { guest.connected }
        XCTAssertEqual(host.players.first(where: { $0.seat != .east })?.name, "旧昵称")
    }

    @MainActor
    func testInviteRetryUsesLatestNicknameAfterSearchTimeout() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, inviteTimeout: .milliseconds(160))
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)

        let nickname = NicknamePreference()
        guest.joinInvite(room.id, name: { nickname.value })
        try await until("missing invite reaches a bounded result") { guest.inviteSearch == .unavailable }
        nickname.value = "新昵称"
        guest.discoveredRoomsChanged([room.id: room])
        XCTAssertFalse(guest.isInRoom)
        guest.retryInviteSearch()
        try await until("guest joins after retrying the invite") { guest.connected }
        XCTAssertEqual(host.players.first(where: { $0.seat != .east })?.name, "新昵称")
    }

    @MainActor
    func testBonjourRoomLabelFitsWhenRosterNameContainsLongEmoji() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        let family = "👨‍👩‍👧‍👦"
        let fullName = String(repeating: family, count: 12)
        host.create(name: fullName)
        try await until("host is ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)

        let txt = NearbySession.roomTXTRecord(id: room.id, name: room.name, publicKey: room.publicKey)
        let label = try XCTUnwrap(txt["name"])
        XCTAssertEqual(label, String(repeating: family, count: 9))
        XCTAssertEqual(txt["id"], room.id.uuidString)
        XCTAssertEqual(txt["key"], room.publicKey.base64EncodedString())

        let oversizedCharacter = "a" + String(repeating: "\u{0301}", count: 120)
        XCTAssertEqual(oversizedCharacter.count, 1)
        let fallback = NearbySession.roomTXTRecord(id: room.id, name: oversizedCharacter, publicKey: room.publicKey)
        XCTAssertEqual(fallback["name"], "牌友")

        let advertisedRoom = DiscoveredRoom(id: room.id, name: label, endpoint: room.endpoint, publicKey: room.publicKey)
        guest.join(advertisedRoom, name: "牌友")
        try await until("guest joins the advertised room") { guest.connected }
        XCTAssertEqual(guest.players.first(where: { $0.seat == .east })?.name, fullName)
    }

    @MainActor
    func testHostedComputersProgressWithoutAViewAndPauseForAnOfflineGuest() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("listener ready") { host.loopbackRoom != nil }
        guest.join(try XCTUnwrap(host.loopbackRoom), name: "牌友")
        try await until("guest joined") { guest.connected }
        host.startMatch()
        try await until("guest receives the hand") { guest.table != nil }
        host.finishOpening(1)
        guest.finishOpening(1)
        XCTAssertTrue(host.managesComputerTurns)

        for _ in 0..<20 {
            let revision = try XCTUnwrap(host.update?.revision)
            try await until("guest is up to date") { guest.update?.revision == revision }
            if host.computerHasMove {
                guest.setBackgrounded(true)
                try await until("offline guest pauses the host") { host.paused }
                let pausedTable = host.table
                try await Task.sleep(for: .milliseconds(1500))
                XCTAssertEqual(host.table, pausedTable)
                guest.setBackgrounded(false)
                try await until("guest reconnects") { guest.connected && !host.paused }
                let resumedRevision = host.update?.revision
                try await until("computer acts without a MatchView") { host.update?.revision != resumedRevision }
                return
            }
            let actor = try XCTUnwrap([host, guest].first { $0.table?.moves.isEmpty == false })
            let moves = try XCTUnwrap(actor.table?.moves)
            let move = moves.contains(.pass) ? Move.pass : try XCTUnwrap(moves.last)
            XCTAssertTrue(actor.submit(move))
            try await until("human action accepted") { host.update?.revision != revision }
        }
        XCTFail("No computer response reached")
    }

    @MainActor
    func testSanmaGuestKeepsTheLastSeatAfterDecliningAnotherTableAndReconnecting() async throws {
        let host = NearbySession(loopback: true), south = NearbySession(loopback: true)
        let west = NearbySession(loopback: true), fourth = NearbySession(loopback: true)
        defer { south.leave(); west.leave(); fourth.leave(); host.leave() }
        host.create(name: "Original", ruleset: .sanma)
        try await until("three-seat room ready") { host.loopbackRoom != nil }
        let original = try XCTUnwrap(host.loopbackRoom)
        south.join(original, name: "South")
        try await until("South seated") { south.connected }
        west.join(original, name: "West")
        try await until("West seated") { west.connected }
        fourth.join(original, name: "Fourth")
        try await until("full lobby declines fourth player") { fourth.notice == .roomFullOrStarted }
        XCTAssertEqual(host.players.map(\.seat), [.east, .south, .west])

        var random = FixtureRandom(seed: 52)
        host.startMatch(using: &random)
        try await until("both Sanma guests receive their hands") { south.table != nil && west.table != nil }
        let deal = try XCTUnwrap(west.table)
        XCTAssertEqual(deal.viewer, .west)
        XCTAssertEqual(deal.ruleset, .sanma)
        XCTAssertEqual(deal.players.map(\.seat), [.east, .south, .west])
        let order = deal.hand.reversed().map(\.id)
        west.rackOrder = order

        fourth.create(name: "Alternative", ruleset: .taiwanese16)
        try await until("alternative room ready") { fourth.loopbackRoom != nil }
        let invited = try XCTUnwrap(fourth.loopbackRoom)
        west.joinInvite(invited.id, name: { "West" }, previewsRules: true)
        west.discoveredRoomsChanged([original.id: original, invited.id: invited])
        let offer = try XCTUnwrap(west.roomSwitch)
        XCTAssertEqual(west.inviteDestination?.advertisedRuleset, .taiwanese16)
        west.respond(to: offer, switchTables: false)
        XCTAssertNil(west.inviteSearch)
        XCTAssertEqual(west.roomID, original.id)
        XCTAssertEqual(west.table, deal)

        west.setBackgrounded(true)
        try await until("original table waits for West") { host.paused && south.paused }
        west.setBackgrounded(false)
        try await until("West returns to the original table") { west.connected && !host.paused && !south.paused }
        XCTAssertEqual(west.lastRoomName, original.name)
        XCTAssertEqual(west.rackOrder, order)
        XCTAssertEqual(west.table, deal)
        XCTAssertEqual(west.players.map(\.seat), [.east, .south, .west])
        XCTAssertEqual(fourth.players.map(\.seat), [.east])
    }

    @MainActor
    func testFourClientsPlayAndReconnectAcrossRealEncryptedSockets() async throws {
        let host = NearbySession(loopback: true)
        let guests = (0..<3).map { _ in NearbySession(loopback: true) }
        defer {
            guests.forEach { $0.setBackgrounded(true); $0.leave() }
            host.leave()
        }

        host.create(name: "阿榕", ruleset: .oldThree, revealsSettledHands: true)
        try await until("loopback listener ready") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        for (index, guest) in guests.enumerated() {
            guest.join(room, name: "Guest \(index + 1)")
            try await until("guest sees the rule before being seated") { guest.needsHandReviewConfirmation }
            XCTAssertEqual(host.players.count, index + 1)
            XCTAssertFalse(guest.connected)
            guest.confirmHandReview()
            try await until("guest joined") { guest.connected }
            XCTAssertEqual(guest.update?.revealsSettledHands, true)
        }
        XCTAssertTrue(host.canStart)
        host.startMatch()
        try await until("all seats receive a table") { guests.allSatisfy { $0.table != nil } }

        let clients = [host] + guests
        let states = try clients.map { try XCTUnwrap($0.table) }
        XCTAssertTrue(states.allSatisfy { $0.ruleset == .oldThree && $0.houseRules == nil })
        XCTAssertTrue(states.allSatisfy { $0.settledHands == nil })
        XCTAssertTrue(clients.allSatisfy { $0.openingRound == 1 })
        guests[0].finishOpening(1)
        XCTAssertNil(guests[0].openingRound)
        XCTAssertTrue(([host] + guests.dropFirst()).allSatisfy { $0.openingRound == 1 })
        let reconnectingDuringDeal = guests[2]
        reconnectingDuringDeal.setBackgrounded(true)
        try await until("host pauses during the opening deal") { host.paused }
        reconnectingDuringDeal.setBackgrounded(false)
        try await until("guest returns during the opening deal") {
            reconnectingDuringDeal.connected && !host.paused
        }
        XCTAssertEqual(reconnectingDuringDeal.table, states[3])
        XCTAssertNil(reconnectingDuringDeal.openingRound)
        clients.forEach { $0.finishOpening(1) }
        XCTAssertEqual(Set(states.map(\.viewer)), Set(Seat.allCases))
        let privateIDs = states.flatMap { $0.hand.map(\.id) }
        XCTAssertEqual(Set(privateIDs).count, 64)

        // Decline opening Rob Gold offers so the dealer can make a regular discard.
        for client in clients where client.table?.step == .opening && client.table?.moves.contains(.pass) == true {
            XCTAssertTrue(client.submit(.pass))
        }
        try await until("dealer can discard") { host.table?.step == .turn }
        let openingDraw = try XCTUnwrap(host.table?.lastDraw)
        try await until("all clients see the draw source without seeing the drawn tile") {
            guests.allSatisfy { $0.table?.lastDraw == openingDraw && $0.table?.drawn == nil }
        }
        let discard = try XCTUnwrap(host.table?.moves.first { if case .discard = $0 { true } else { false } })
        guard case .discard(let id) = discard else { return XCTFail("expected a discard") }
        XCTAssertTrue(host.submit(discard))
        try await until("discard reaches all four seats") {
            clients.allSatisfy { $0.table?.latestDiscard?.id == id && $0.table?.latestDiscard?.seat == .east }
        }

        let returning = guests[1]
        let previous = try XCTUnwrap(returning.table)
        returning.setBackgrounded(true)
        try await until("host pauses while a guest is offline") { host.paused }
        returning.setBackgrounded(false)
        try await until("guest rejoins the same active game") { returning.connected && !host.paused }
        XCTAssertEqual(returning.table, previous)
        XCTAssertTrue(clients.allSatisfy { $0.openingRound == nil })

        for _ in 0..<250 where host.table?.result == nil {
            let revision = try XCTUnwrap(host.update?.revision)
            try await until("clients see the current revision") {
                clients.allSatisfy { $0.update?.revision == revision }
            }
            let actor = try XCTUnwrap(clients.first { $0.table?.moves.isEmpty == false })
            let before = try XCTUnwrap(actor.table)
            XCTAssertTrue(clients.allSatisfy { $0.table?.settledHands == nil })
            let moves = before.moves
            let move = moves.contains(.win) ? Move.win : moves.contains(.pass) ? .pass : try XCTUnwrap(moves.last)
            XCTAssertTrue(actor.submit(move))
            if actor !== host { XCTAssertEqual(actor.moveStatus, .sending) }
            XCTAssertFalse(actor.submit(move))
            try await until("host accepts a legal move") { host.update?.revision != revision }
            let after = try XCTUnwrap(host.table)
            let waitsForAnotherPlayer = moves.contains(.pass) && after.step == before.step &&
                after.roundNumber == before.roundNumber && after.current == before.current && after.offeredTile == before.offeredTile
            let resolvedRevision = try XCTUnwrap(host.update?.revision)
            if waitsForAnotherPlayer {
                try await until("receipt arrives while other players can still respond") {
                    actor.update?.revision == resolvedRevision && actor.moveStatus == .waitingForResolution
                }
                XCTAssertFalse(actor.submit(move))
            } else {
                try await until("completed move unlocks the controls") {
                    actor.update?.revision == resolvedRevision && actor.moveStatus == nil
                }
            }
        }
        let result = try XCTUnwrap(host.table?.result)
        try await until("the same final settlement reaches all four clients") {
            clients.allSatisfy { $0.table?.result == result }
        }
        let settledHands = try XCTUnwrap(host.table?.settledHands)
        XCTAssertEqual(Set(settledHands.keys), Set(Seat.allCases))
        XCTAssertTrue(clients.allSatisfy { $0.table?.settledHands == settledHands })
        XCTAssertTrue(clients.allSatisfy { $0.moveStatus == nil })
        XCTAssertEqual(Seat.allCases.map(result.delta).reduce(0, +), 0)
        let departedSeat = try XCTUnwrap(returning.table?.viewer)
        let settledNames = try XCTUnwrap(host.table?.settledPlayerNames)
        XCTAssertEqual(settledNames[departedSeat], "Guest 2")
        returning.leave()
        try await until("intentional departure releases the seat") {
            !returning.isInRoom && clients.filter { $0 !== returning }.allSatisfy { $0.players.count == 3 }
        }
        let remaining = clients.filter { $0 !== returning }
        XCTAssertTrue(remaining.allSatisfy { $0.table?.settledPlayerNames == settledNames })
        XCTAssertTrue(remaining.allSatisfy { $0.table?.settledHands == settledHands })
        XCTAssertFalse(host.paused)
        guests[0].nextHand()
        XCTAssertEqual(host.table?.result, result)
        host.nextHand()
        try await until("remaining clients advance to the next hand") {
            remaining.allSatisfy { $0.table?.roundNumber == 2 && $0.table?.result == nil }
        }
        XCTAssertTrue(remaining.allSatisfy { $0.table?.settledHands == nil && $0.table?.settledPlayerNames == nil })
        XCTAssertEqual(host.openingRound, 2)
        XCTAssertTrue(guests.allSatisfy { $0.openingRound == nil })

        host.leave()
        try await until("the host ending the table dismisses the other guests") {
            guests.allSatisfy { !$0.isInRoom }
        }
    }

    @MainActor
    func testGuestGetsPrivateFeedbackWhenWinSettlesBeforeChowArrives() async throws {
        try await assertLateChowFeedback(seed: 341, firstDiscard: true, moves: 2, claimant: .north, winner: .win)
    }

    @MainActor
    func testGuestGetsPrivateFeedbackWhenPungSettlesBeforeChowArrives() async throws {
        try await assertLateChowFeedback(seed: 3, firstDiscard: false, moves: 49,
                                         claimant: .west, winner: .meld(.pung, [52, 54]))
    }

    @MainActor
    private func assertLateChowFeedback(seed: UInt64, firstDiscard: Bool, moves: Int,
                                       claimant seat: Seat, winner: Move) async throws {
        let host = NearbySession(loopback: true)
        let guests = (0..<3).map { _ in NearbySession(loopback: true) }
        let clients = [host] + guests
        defer { host.leave(); guests.forEach { $0.setBackgrounded(true); $0.leave() } }
        host.create(name: "Host", ruleset: .oldThree)
        try await until("host listens") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        for guest in guests {
            guest.join(room, name: "Guest")
            try await until("guest joins") { guest.connected }
        }

        var random = FixtureRandom(seed: seed)
        host.startMatch(using: &random)
        try await until("all seats receive the deal") { clients.allSatisfy { $0.table != nil } }
        clients.forEach { $0.finishOpening(1) }
        func play(_ move: Move, by actor: NearbySession) async throws {
            let revision = try XCTUnwrap(host.update?.revision)
            XCTAssertTrue(actor.submit(move))
            try await until("all clients receive the next move") {
                host.update?.revision != revision && clients.allSatisfy { $0.update?.revision == host.update?.revision }
            }
        }
        if firstDiscard {
            let move = try XCTUnwrap(host.table?.moves.first { if case .discard = $0 { true } else { false } })
            try await play(move, by: host)
        }
        for _ in 0..<moves {
            let actor = try XCTUnwrap(clients.first { $0.table?.moves.isEmpty == false })
            let moves = try XCTUnwrap(actor.table?.moves)
            let move = moves.contains(.win) ? .win : moves.contains(.pass) ? .pass : try XCTUnwrap(moves.last)
            try await play(move, by: actor)
        }

        let claimant = clients[seat.id]
        let offered = try XCTUnwrap(claimant.table)
        let chow = try XCTUnwrap(offered.moves.first { if case .meld(.chow, _) = $0 { true } else { false } })
        XCTAssertEqual(offered.viewer, seat)
        XCTAssertEqual(offered.offeredTile, host.table?.offeredTile)
        XCTAssertTrue(host.submit(winner))
        XCTAssertEqual(host.table?.step, winner == .win ? .finished : .turn)
        // Both calls are synchronous. The guest can still tap the offer before the host update arrives.
        XCTAssertEqual(claimant.table, offered)
        XCTAssertTrue(claimant.submit(chow))
        XCTAssertEqual(claimant.moveStatus, .sending)
        try await until("late move receipt arrives") { claimant.update?.moveReceipt?.accepted == false }
        XCTAssertNil(claimant.moveStatus)
        XCTAssertEqual(claimant.table?.discardClaimFeedback, .overridden(chow, by: winner))
        XCTAssertTrue(clients.filter { $0 !== claimant }.allSatisfy { $0.table?.discardClaimFeedback == nil })

        if winner == .win {
            XCTAssertEqual(host.table?.result?.winner, .east)
            host.nextHand()
            try await until("claimant opens the next hand") { claimant.table?.roundNumber == 2 }
        } else {
            let next = try XCTUnwrap(host.table?.moves.first { if case .discard = $0 { true } else { false } })
            try await play(next, by: host)
        }
        XCTAssertNil(claimant.table?.discardClaimFeedback)
    }

    @MainActor
    func testLostReceiptKeepsACommittedMissingSuitPrivateUntilEveryoneChooses() async throws {
        let host = NearbySession(loopback: true), guest = NearbySession(loopback: true)
        defer { guest.leave(); host.leave() }
        host.create(name: "Host", ruleset: .sichuanBloodBattle)
        try await until("Sichuan room ready") { host.loopbackRoom != nil }
        let proxy = try MoveTimeoutProxy(target: XCTUnwrap(host.loopbackRoom))
        defer { proxy.stop() }
        try await until("proxy ready") { proxy.room != nil }
        guest.join(try XCTUnwrap(proxy.room), name: "South")
        try await until("South seated") { guest.connected }
        var random = FixtureRandom(seed: 52)
        host.startMatch(using: &random)
        try await until("South can choose a missing suit") { guest.table?.step == .chooseMissingSuit }
        let revision = try XCTUnwrap(host.update?.revision)
        proxy.block(.hostToGuest)
        XCTAssertTrue(guest.submit(.chooseMissingSuit(.bamboo)))
        try await until("host records the choice") { host.update?.revision != revision }
        XCTAssertEqual(guest.moveStatus, .sending)
        guest.setBackgrounded(true)
        try await until("host waits for South") { host.paused }
        guest.setBackgrounded(false)
        try await until("South reconnects without a receipt") { guest.connected && !host.paused }

        // The fresh table acknowledges South's move, but East has not chosen yet.
        XCTAssertEqual(guest.moveStatus, .waitingForResolution)
        XCTAssertFalse(guest.submit(.chooseMissingSuit(.characters)))
        XCTAssertEqual(guest.table?.players[Seat.south.id].missingSuit, .bamboo)
        XCTAssertNil(host.table?.players[Seat.south.id].missingSuit)
        XCTAssertTrue(host.submit(.chooseMissingSuit(.circles)))
        for _ in 0..<2 { host.advanceComputer() }
        try await until("all choices are public") { guest.table?.step == .turn }
        XCTAssertNil(guest.moveStatus)
        XCTAssertEqual(host.table?.players[Seat.south.id].missingSuit, .bamboo)
        XCTAssertEqual(guest.table?.players[Seat.east.id].missingSuit, .circles)
    }

    @MainActor
    func testTimedOutGuestWaitsForFreshTableBeforeSubmittingAgain() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, moveReplyTimeout: .milliseconds(400))
        let others = (0..<2).map { _ in NearbySession(loopback: true) }
        let clients = [host, guest] + others
        host.create(name: "Host")
        try await until("host listens") { host.loopbackRoom != nil }
        let room = try XCTUnwrap(host.loopbackRoom)
        let proxy = try MoveTimeoutProxy(target: room)
        defer {
            for guest in clients.dropFirst() { guest.setBackgrounded(true); guest.leave() }
            host.leave()
            proxy.stop()
        }

        try await until("proxy listens") { proxy.room != nil }
        guest.join(try XCTUnwrap(proxy.room), name: "Guest")
        try await until("proxied guest joins") { guest.connected }
        for other in others {
            other.join(room, name: "Other")
            try await until("other guest joins") { other.connected }
        }
        host.startMatch()
        try await until("all seats have a table") { clients.allSatisfy { $0.table != nil } }
        clients.forEach { $0.finishOpening(1) }

        // Pass opening and discard claims until the first guest draws.
        for _ in 0..<10 {
            let revision = try XCTUnwrap(host.update?.revision)
            try await until("all seats see the latest revision") { clients.allSatisfy { $0.update?.revision == revision } }
            if guest.table?.step == .turn, guest.table?.current == guest.table?.viewer { break }
            let actor = try XCTUnwrap(clients.first { $0.table?.moves.isEmpty == false })
            let moves = try XCTUnwrap(actor.table?.moves)
            let move = moves.contains(.pass) ? Move.pass : try XCTUnwrap(moves.first { if case .discard = $0 { true } else { false } })
            XCTAssertTrue(actor.submit(move))
            try await until("host applies the move") { host.update?.revision != revision }
        }
        let turn = try XCTUnwrap(guest.table)
        XCTAssertEqual(turn.step, .turn)
        XCTAssertEqual(turn.current, turn.viewer)
        let discards = turn.moves.compactMap { if case .discard(let id) = $0 { id } else { nil } }
        let first = Move.discard(try XCTUnwrap(discards.first))
        let alternative = Move.discard(try XCTUnwrap(discards.dropFirst().first))

        proxy.block(.guestToHost)
        XCTAssertTrue(guest.submit(first))
        try await until("missing request triggers reconnect") { guest.recovery == .reconnecting }
        XCTAssertEqual(guest.moveStatus, .sending)
        XCTAssertFalse(guest.submit(alternative))
        try await until("fresh table restores the same move") { guest.connected && guest.moveStatus == nil }
        XCTAssertEqual(guest.table, turn)

        proxy.block(.hostToGuest)
        XCTAssertTrue(guest.submit(first))
        try await until("host records the discard before the guest receives a reply") {
            host.table?.latestDiscard?.id == discards.first
        }
        XCTAssertFalse(guest.submit(alternative))
        try await until("missing receipt triggers reconnect") { guest.recovery == .reconnecting }
        XCTAssertEqual(guest.moveStatus, .sending)
        XCTAssertFalse(guest.submit(alternative))
        try await until("fresh table shows the committed move") { guest.connected && guest.moveStatus == nil }
        XCTAssertEqual(guest.table?.latestDiscard, host.table?.latestDiscard)
        XCTAssertFalse(guest.submit(alternative))
    }

    @MainActor
    func testOfflineGuestCanEscapeAClosedRoomAfterBoundedRecovery() async throws {
        let host = NearbySession(loopback: true)
        let guest = NearbySession(loopback: true, recoveryTimeout: .milliseconds(1400))
        defer { guest.leave(); host.leave() }
        host.create(name: "房主")
        try await until("loopback listener ready") { host.loopbackRoom != nil }
        guest.join(try XCTUnwrap(host.loopbackRoom), name: "牌友")
        try await until("guest joined") { guest.connected }
        host.startMatch()
        try await until("guest sees the table") { guest.table != nil }

        guest.setBackgrounded(true)
        try await until("host sees disconnected guest") { host.paused }
        host.leave()
        guest.setBackgrounded(false)
        XCTAssertEqual(guest.recovery, .reconnecting)
        try await until("automatic reconnect stops") { guest.recovery == .unavailable }
        XCTAssertFalse(guest.connected)
        XCTAssertTrue(guest.paused)

        guest.retryRecovery()
        XCTAssertEqual(guest.recovery, .reconnecting)
        guest.leave()
        XCTAssertFalse(guest.isInRoom)
        XCTAssertNil(guest.table)
        XCTAssertNil(guest.recovery)
    }

    @MainActor
    private func until(_ reason: String, _ condition: () -> Bool) async throws {
        let max = ContinuousClock.now + .seconds(10)
        while !condition() && ContinuousClock.now < max {
            try await Task.sleep(for: .milliseconds(30))
        }
        guard condition() else { throw Failure.timeout(reason) }
    }

    @MainActor
    private final class NicknamePreference {
        var value = "旧昵称"
    }

    private enum Failure: Error { case timeout(String) }

    private struct FixtureRandom: RandomNumberGenerator {
        var seed: UInt64

        mutating func next() -> UInt64 {
            seed &+= 0x9E3779B97F4A7C15
            var value = seed
            value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
            value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
            return value ^ (value >> 31)
        }
    }
}

/// Drops one direction on the current link while allowing the replacement link to resync normally.
@MainActor
private final class MoveTimeoutProxy {
    enum Direction { case guestToHost, hostToGuest }

    private let listener: NWListener
    private let target: DiscoveredRoom
    private var links: [UUID: (guest: NearbyWire, host: NearbyWire)] = [:]
    private var currentLink: UUID?
    private var blocked: (id: UUID, direction: Direction)?

    private var blockFirstReply: Bool

    init(target: DiscoveredRoom, blockFirstReply: Bool = false) throws {
        self.blockFirstReply = blockFirstReply
        self.target = target
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.forward(connection) }
        }
        listener.start(queue: .main)
    }

    var room: DiscoveredRoom? {
        guard let port = listener.port, port != .any else { return nil }
        return DiscoveredRoom(id: target.id, name: target.name, endpoint: .hostPort(host: "127.0.0.1", port: port),
                              publicKey: target.publicKey)
    }

    func block(_ direction: Direction) {
        blocked = currentLink.map { ($0, direction) }
    }

    private func forward(_ connection: NWConnection) {
        let guest = NearbyWire(connection)
        let host = NearbyWire(NWConnection(to: target.endpoint, using: .tcp))
        let id = guest.id
        currentLink = id
        if blockFirstReply {
            block(.hostToGuest)
            blockFirstReply = false
        }
        links[id] = (guest, host)
        guest.opened = { $0.accepted() }
        host.opened = { $0.accepted() }
        guest.received = { [weak self, weak host] _, frame in
            if self?.isBlocked(id, direction: .guestToHost) == false { host?.send(frame) }
        }
        host.received = { [weak self, weak guest] _, frame in
            if self?.isBlocked(id, direction: .hostToGuest) == false { guest?.send(frame) }
        }
        guest.ended = { [weak self] _ in
            self?.links.removeValue(forKey: id)?.host.close()
        }
        host.ended = { [weak guest] _ in guest?.close() }
        host.start()
        guest.start()
    }

    private func isBlocked(_ id: UUID, direction: Direction) -> Bool {
        blocked?.id == id && blocked?.direction == direction
    }

    func stop() {
        listener.cancel()
        for link in Array(links.values) { link.guest.close(); link.host.close() }
    }
}
