import XCTest
@testable import JunqiCore

struct Repeatable: RandomNumberGenerator {
    var seed: UInt64 = 73
    mutating func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed
    }
}

final class JunqiBoardTests: XCTestCase {
    func testStationsAndRailwayConnections() {
        for variant in [JunqiVariant.hidden, .teamHidden] {
            let board = JunqiBoard(variant: variant)
            let cells = Set(board.points)
            XCTAssertEqual(cells.count, variant == .hidden ? 60 : 129)
            XCTAssertEqual(cells.count, board.points.count)
            XCTAssertEqual(board.camps.count, variant.seatCount * 5)
            XCTAssertEqual(board.headquarters.count, variant.seatCount * 2)
            let home = (0..<variant.seatCount).flatMap { board.home(for: $0) }
            XCTAssertEqual(Set(home).count, 25 * variant.seatCount)
            XCTAssertTrue(board.camps.isDisjoint(with: home))
            XCTAssertTrue(board.headquarters.isSubset(of: home))
            var unique = Set<[Int]>()
            for link in board.links {
                XCTAssertTrue(cells.contains(link.from) && cells.contains(link.to))
                XCTAssertNotEqual(link.from, link.to)
                XCTAssertTrue(unique.insert([link.from, link.to].sorted()).inserted)
            }
        }
        let team = JunqiBoard(variant: .teamHidden)
        XCTAssertEqual((0..<4).map { team.rotation(for: $0) }, [0, 3, 2, 1])
        XCTAssertEqual((0..<4).map { team.home(for: $0)[2] }, [280, 136, 8, 152])
    }

    func testDeploymentCompositionAndLocationRestrictions() {
        var random = Repeatable()
        let board = JunqiBoard(variant: .teamOpen)
        for seat in 0...3 {
            for _ in 0..<20 {
                let ranks = board.deployment(for: seat, using: &random)
                XCTAssertTrue(board.valid(ranks, for: seat))
                for (rank, illegal) in [(JunqiRank.flag, 4), (.mine, 11), (.bomb, 22)] {
                    var invalid = ranks
                    invalid.swapAt(invalid.firstIndex(of: rank)!, illegal)
                    XCTAssertFalse(board.valid(invalid, for: seat))
                }
                var invalid = ranks
                invalid[invalid.firstIndex(of: .commander)!] = .army
                XCTAssertFalse(board.valid(invalid, for: seat))
                XCTAssertFalse(board.valid(Array(ranks.dropLast()), for: seat))
            }
        }
        XCTAssertTrue(board.deployment(for: -1).isEmpty)
        XCTAssertTrue(board.home(for: 4).isEmpty)
    }

    func testEngineersCanTurnButCannotJumpBlockersOrHiddenPieces() {
        let board = JunqiBoard(variant: .hidden)
        var position = [JunqiPiece?](repeating: nil, count: 60)
        position[50] = JunqiPiece(owner: 0, rank: .platoon)
        XCTAssertTrue(board.targets(from: 50, for: 0, pieces: position).contains(5))
        XCTAssertFalse(board.targets(from: 50, for: 0, pieces: position).contains(9))
        position[50] = JunqiPiece(owner: 0, rank: .engineer)
        XCTAssertTrue(board.targets(from: 50, for: 0, pieces: position).contains(9))
        position[45] = JunqiPiece(owner: 1, rank: nil)
        position[51] = JunqiPiece(owner: nil, rank: nil)
        XCTAssertEqual(board.targets(from: 50, for: 0, pieces: position), [45, 46, 55])
        position[45] = JunqiPiece(owner: 0, rank: .commander)
        XCTAssertEqual(board.targets(from: 50, for: 0, pieces: position), [46, 55])
    }

    func testSafeCampsImmobileHeadquartersAndCentralCrossings() {
        let board = JunqiBoard(variant: .open)
        var position = [JunqiPiece?](repeating: nil, count: 60)
        let attacker = JunqiPiece(owner: 0, rank: .brigade)
        position[30] = attacker
        // An occupied camp blocks attacks, including diagonal ones.
        XCTAssertTrue(board.targets(from: 30, for: 0, pieces: position).contains(36))
        position[36] = JunqiPiece(owner: 1, rank: .engineer)
        XCTAssertFalse(board.targets(from: 30, for: 0, pieces: position).contains(36))
        position[56] = attacker
        XCTAssertEqual(board.targets(from: 56, for: 0, pieces: position), [])
        position[31] = attacker
        XCTAssertFalse(board.targets(from: 31, for: 0, pieces: position).contains(26))
        XCTAssertTrue(board.targets(from: 30, for: 0, pieces: position).contains(25))
        for rank in [JunqiRank.flag, .mine] {
            position[30] = JunqiPiece(owner: 0, rank: rank)
            XCTAssertTrue(board.targets(from: 30, for: 0, pieces: position).isEmpty)
        }
    }

    func testFourSeatCenterSupportsRailsAndBlocksFriendlyFire() {
        let board = JunqiBoard(variant: .teamOpen)
        var position = [JunqiPiece?](repeating: nil, count: 17 * 17)
        let front = 11 * 17 + 8, far = 5 * 17 + 8, left = 8 * 17 + 5
        position[front] = JunqiPiece(owner: 0, rank: .company)
        XCTAssertTrue(board.targets(from: front, for: 0, pieces: position).contains(far))
        XCTAssertFalse(board.targets(from: front, for: 0, pieces: position).contains(left))
        position[front] = JunqiPiece(owner: 0, rank: .engineer)
        position[left] = JunqiPiece(owner: 1, rank: nil)
        position[far] = JunqiPiece(owner: 2, rank: nil)
        let targets = board.targets(from: front, for: 0, pieces: position)
        XCTAssertTrue(targets.contains(left))
        XCTAssertFalse(targets.contains(far))
    }

    func testCombatTable() {
        for attacker in JunqiRank.allCases where attacker.mobile {
            XCTAssertEqual(JunqiBattle.resolve(attacker, against: .flag), .flagCaptured)
            XCTAssertEqual(JunqiBattle.resolve(attacker, against: .bomb), .bothRemoved)
            XCTAssertEqual(JunqiBattle.resolve(attacker, against: attacker), .bothRemoved)
            if attacker != .engineer && attacker != .bomb {
                XCTAssertEqual(JunqiBattle.resolve(attacker, against: .mine), .defenderWins)
            }
        }
        XCTAssertEqual(JunqiBattle.resolve(.engineer, against: .mine), .attackerWins)
        XCTAssertEqual(JunqiBattle.resolve(.bomb, against: .mine), .bothRemoved)
        XCTAssertEqual(JunqiBattle.resolve(.commander, against: .army), .attackerWins)
        XCTAssertEqual(JunqiBattle.resolve(.company, against: .battalion), .defenderWins)
    }
}
