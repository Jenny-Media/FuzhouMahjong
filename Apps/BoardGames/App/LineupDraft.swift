import BoardKit
import Foundation
import GoCore
import JunqiCore
import PlayTogetherKit
import StarCore

enum LineupMode: String, Identifiable {
    case players, game
    var id: String { rawValue }
}

/// A room number can be reused. Only a membership identifies the same person after a reconnect.
struct LineupMember: Equatable, Identifiable {
    let id: UUID
    let number: Int
    let label: String
    var offline = false
    var resting = false
    var requested = false
    var waited = 0
    var suggestion: BoardTitle?

    var eligible: Bool { !offline && !resting }

    static func roster(_ room: GameRoom<BoardGroup>) -> [Self] {
        roster(seats: room.seats, state: room.unified)
    }

    static func roster(seats all: [RoomSeat], state: UnifiedRoomState?) -> [Self] {
        let seats = all.prefix(state?.capacity ?? 0).filter { $0.status != .open && $0.status != .computer }
        return seats.compactMap { seat in
            guard let id = seat.membershipID else { return nil }
            let preference = state?.preferences[seat.id]
            return Self(id: id, number: seat.id, label: BoardNickname.label(for: seat, among: seats),
                        offline: seat.status == .disconnected, resting: preference?.resting == true,
                        requested: preference?.wantsSeat == true, waited: preference?.waited ?? 0,
                        suggestion: preference?.suggestion.flatMap(BoardTitle.init(rawValue:)))
        }
    }
}

/// Owned exclusively by the editor. No session writes, game creation or preference updates while browsing.
struct LineupDraft: Equatable {
    enum Change: Equatable {
        case left, resting, disconnected, returned, joined, added
    }

    struct Notice: Identifiable, Equatable {
        let person: LineupMember
        let change: Change
        var id: UUID { person.id }
    }

    private var roomID: UUID?
    private var epoch: UUID?
    private(set) var mode: LineupMode
    private(set) var title: BoardTitle
    private(set) var starPlayers: Int
    private(set) var starComputers: Int
    private(set) var variant: JunqiVariant
    var goSize: GoSize
    var difficulty: BoardDifficulty = .medium
    private(set) var people: [LineupMember]
    private(set) var slots: [UUID?] = []
    private(set) var notices: [Notice] = []
    private var confirmedSlots: [UUID?]?
    var needsReview: Bool { !notices.isEmpty || (confirmedSlots != nil && confirmedSlots != slots) }

    // Preserve the exact hole in a team lineup. A replacement must be chosen by the host.
    private var protectedSlots: Set<Int> = []

    // Public duels share a pair. A different seat count or a Junqi variant can change
    // who must play, so keep the original order and deliberate gaps while browsing.
    private enum Layout: Hashable {
        case duel, star(Int), junqi(JunqiVariant)
    }

    private struct Seating: Equatable {
        var slots: [UUID?]
        var protectedSlots: Set<Int>

        mutating func remove(_ id: UUID) {
            guard let index = slots.firstIndex(of: id) else { return }
            slots[index] = nil
            protectedSlots.insert(index)
        }
    }

    private var saved: [Layout: Seating] = [:]

    private var layout: Layout {
        switch title {
        case .star: .star(starPlayers)
        case .junqi: .junqi(variant)
        default: .duel
        }
    }

    private mutating func rememberSeats() {
        saved[layout] = Seating(slots: slots, protectedSlots: protectedSlots)
    }

    init(setup: GroupSetup, mode: LineupMode, people: [LineupMember], previous: [UUID] = []) {
        self.mode = mode
        title = setup.title
        starPlayers = setup.title == .star ? setup.players : 2
        starComputers = min(setup.computers, starPlayers - 2)
        variant = setup.variant
        goSize = setup.goSize
        self.people = people
        fill(keeping: mode == .game ? previous : [])
    }

    init?(room: GameRoom<BoardGroup>, mode: LineupMode) {
        guard room.unified != nil, room.phase == .lobby || room.phase == .finished,
              let setup = GroupSetup(advertisement: room.game.advertisedTitle) else { return nil }
        let result = room.hostSnapshot.resultSeats ?? []
        let previous = room.game.membersBySeat.compactMap { number in
            result.first { $0.id == number && $0.id < 6 }?.membershipID
        }
        self.init(setup: setup, mode: mode, people: LineupMember.roster(room), previous: previous)
        roomID = room.id
        epoch = room.unified?.epoch
        if title != .go, let size = GoSize(rawValue: UserDefaults.standard.integer(forKey: "go.size")) {
            goSize = size
        }
        if let value = UserDefaults.standard.string(forKey: BoardTitle.star.difficultyKey),
           let saved = BoardDifficulty(rawValue: value) { difficulty = saved }
    }

    func applies(to room: GameRoom<BoardGroup>) -> Bool {
        room.id == roomID && room.unified?.epoch == epoch && (room.phase == .lobby || room.phase == .finished)
    }

    var setup: GroupSetup {
        GroupSetup(title, players: starPlayers, computers: starComputers, group: true, variant: variant, goSize: goSize)
    }

    var teamGame: Bool { title == .junqi && variant.seatCount == 4 }
    var waiting: [LineupMember] { people.filter { !slots.contains($0.id) } }
    var selected: [LineupMember] { slots.compactMap { person(at: $0) } }
    var vacancies: Int { slots.filter { $0 == nil }.count }
    /// Skip the editor only when no choice of players, teams or computers is required.
    var canStartDirectly: Bool {
        !teamGame && setup.computers == 0 && !people.contains(where: \.offline)
            && people.filter(\.eligible).count == setup.players
            && readyMembers(current: people, compatible: true) != nil
    }

    var canAddComputer: Bool {
        title == .star && vacancies > 0 && selected.filter(\.eligible).count >= 2
    }

    func person(at slot: UUID?) -> LineupMember? {
        people.first { $0.id == slot }
    }

    /// Validate again at the action boundary, including the exact identities and order reviewed on screen.
    func readyMembers(current: [LineupMember], compatible: Bool) -> [Int]? {
        let members = selected.map(\.number)
        guard compatible, !needsReview, current == people, selected.allSatisfy(\.eligible),
              members.count >= 2, members.count + setup.computers == setup.players,
              Set(members).count == members.count, title != .junqi || members.contains(0) else { return nil }
        return members
    }

    private var candidates: [LineupMember] {
        people.filter(\.eligible).sorted { lhs, rhs in
            if lhs.number == 0 || rhs.number == 0 { return lhs.number < rhs.number }
            if lhs.requested != rhs.requested { return lhs.requested }
            if lhs.waited != rhs.waited { return lhs.waited > rhs.waited }
            return lhs.number < rhs.number
        }
    }

    private mutating func fill(keeping previous: [UUID], random: Bool = false) {
        let capacity = setup.players - setup.computers
        let eligible = candidates.map(\.id)
        let retained = previous.filter(eligible.contains)
        var order = retained.count <= capacity ? retained : []
        order += eligible.filter { !order.contains($0) }
        if random { order.shuffle() }
        if title == .junqi, let host = people.first(where: { $0.number == 0 }),
           !order.prefix(capacity).contains(host.id) {
            order.removeAll { $0 == host.id }
            order.insert(host.id, at: 0)
        }
        slots = Array(order.prefix(capacity))
        slots += Array(repeating: nil, count: capacity - slots.count)
        protectedSlots.removeAll()
    }

    mutating func recommend(random: Bool = false) {
        fill(keeping: [], random: random)
    }

    mutating func choose(_ game: BoardTitle) {
        mode = .game
        guard title != game else { return }
        rememberSeats()
        title = game
        adaptSeats()
    }

    mutating func choosePlayers(_ count: Int) {
        guard mode == .game, title == .star, StarGame.supportedSeatCounts.contains(count),
              starPlayers != count else { return }
        rememberSeats()
        starPlayers = count
        starComputers = 0
        adaptSeats()
    }

    mutating func chooseVariant(_ choice: JunqiVariant) {
        guard mode == .game, title == .junqi, variant != choice else { return }
        rememberSeats()
        variant = choice
        adaptSeats()
    }

    private mutating func adaptSeats() {
        if let previous = saved.removeValue(forKey: layout) {
            slots = previous.slots
            protectedSlots = previous.protectedSlots
            if title == .star { starComputers = starPlayers - slots.count }
            return
        }
        let capacity = setup.players - setup.computers
        if slots.count > capacity {
            fill(keeping: slots.compactMap { $0 })
            return
        }
        // Only newly opened seats may be filled automatically. Keep deliberate gaps and seat order.
        let additions = candidates.map(\.id).filter { !slots.contains($0) }
        slots += additions.prefix(capacity - slots.count).map(Optional.some)
        slots += Array(repeating: nil, count: capacity - slots.count)
        if title == .junqi, let host = people.first(where: { $0.number == 0 }), !slots.contains(host.id) {
            let index = slots.firstIndex(of: nil) ?? (capacity - 1)
            slots[index] = host.id
            protectedSlots.remove(index)
        }
    }

    mutating func toggle(_ id: UUID) {
        guard let member = person(at: id), title != .junqi || member.number != 0 else { return }
        if let index = slots.firstIndex(of: id) {
            slots[index] = nil
            protectedSlots.insert(index)
        } else if member.eligible {
            if let index = slots.firstIndex(of: nil) {
                slots[index] = id
                protectedSlots.remove(index)
            } else if setup.computers > 0 {
                starComputers -= 1
                slots.append(id)
            }
        }
    }

    mutating func moveUp(_ id: UUID) {
        guard let index = slots.firstIndex(of: id), index > 0 else { return }
        slots.swapAt(index, index - 1)
        if protectedSlots.remove(index - 1) != nil { protectedSlots.insert(index) }
    }

    mutating func setComputers(_ count: Int) {
        guard title == .star else { return }
        if count == starComputers + 1, canAddComputer, let index = slots.lastIndex(of: nil) {
            slots.remove(at: index)
            protectedSlots.remove(index)
            starComputers = count
        } else if count == starComputers - 1, count >= 0 {
            slots.append(nil)
            starComputers = count
        }
    }

    private mutating func report(_ person: LineupMember, _ change: Change) {
        notices.removeAll { $0.id == person.id }
        notices.append(Notice(person: person, change: change))
    }

    mutating func reconcile(_ latest: [LineupMember]) {
        let previous = people
        people = latest
        for old in previous {
            let new = person(at: old.id)
            if new == nil || (new?.resting == true && !old.resting) {
                for key in saved.keys { saved[key]?.remove(old.id) }
                if let index = slots.firstIndex(of: old.id) {
                    slots[index] = nil
                    protectedSlots.insert(index)
                }
                report(old, new == nil ? .left : .resting)
            } else if let new, old.offline != new.offline || old.resting != new.resting {
                // A disconnected player keeps their place until removed, unlike someone taking a break.
                report(new, new.offline ? .disconnected : .returned)
            }
        }
        for new in latest where !previous.contains(where: { $0.id == new.id }) {
            if new.eligible, let index = slots.indices.first(where: { slots[$0] == nil && !protectedSlots.contains($0) }) {
                slots[index] = new.id
                report(new, .added)
            } else {
                report(new, .joined)
            }
        }
    }

    mutating func confirm() {
        guard vacancies == 0, selected.allSatisfy(\.eligible) else { return }
        confirmedSlots = slots
        notices.removeAll()
    }
}
