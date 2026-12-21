import BoardKit
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import XCTest

final class BoardGeometryTests: XCTestCase {
    func testGomokuSpacingIncludesTheEntireRim() {
        let grid = BoardGrid(rows: 15, columns: 15, style: .intersections,
                             size: CGSize(width: 390, height: 390))
        let first = BoardPoint(row: 0, column: 0)
        let last = BoardPoint(row: 14, column: 14)
        XCTAssertEqual(grid.step, 25, accuracy: 0.0001)
        XCTAssertEqual(grid.inset, 20, accuracy: 0.0001)
        XCTAssertEqual(grid.center(first), CGPoint(x: 20, y: 20))
        XCTAssertEqual(grid.center(last), CGPoint(x: 370, y: 370))
        XCTAssertEqual(grid.hitTarget(first), CGRect(x: 0, y: 0, width: 32.5, height: 32.5))
        XCTAssertEqual(grid.hitTarget(last), CGRect(x: 357.5, y: 357.5, width: 32.5, height: 32.5))
        XCTAssertEqual(grid.hitTest(.zero), first)
        XCTAssertEqual(grid.hitTest(CGPoint(x: 390, y: 390)), last)
        XCTAssertEqual(grid.hitTest(CGPoint(x: 32.4, y: 10)), first)
        XCTAssertEqual(grid.hitTest(CGPoint(x: 32.6, y: 10)), BoardPoint(row: 0, column: 1))
        XCTAssertNil(grid.hitTest(CGPoint(x: -0.1, y: 5)))
        XCTAssertNil(grid.hitTest(CGPoint(x: 5, y: 391)))
    }

    func testRectangularGridsAndFlippedTargetsRoundTrip() {
        for (rows, columns, style) in [(10, 9, BoardGrid.Style.intersections), (8, 8, .squares), (1, 1, .squares)] {
            let size = CGSize(width: 773, height: 436)
            let grid = BoardGrid(rows: rows, columns: columns, style: style, size: size)
            let other = BoardGrid(rows: rows, columns: columns, style: style, size: size, flipped: true)
            XCTAssertEqual(grid.frame.midX, size.width / 2, accuracy: 0.0001)
            XCTAssertEqual(grid.frame.midY, size.height / 2, accuracy: 0.0001)
            XCTAssertNil(grid.hitTest(.zero))
            for row in 0..<rows {
                for column in 0..<columns {
                    let point = BoardPoint(row: row, column: column)
                    let opposite = BoardPoint(row: rows - row - 1, column: columns - column - 1)
                    XCTAssertEqual(other.oriented(point), opposite)
                    XCTAssertEqual(other.center(point), grid.center(opposite))
                    XCTAssertEqual(other.hitTarget(point), grid.hitTarget(opposite))
                    XCTAssertEqual(other.hitTest(other.center(point)), point)
                    XCTAssertEqual(grid.hitTest(grid.center(point)), point)
                    let target = other.hitTarget(point)
                    XCTAssertTrue(target.contains(other.center(point)))
                    if style == .squares {
                        XCTAssertEqual(target.width, grid.step, accuracy: 0.0001)
                        XCTAssertEqual(target.height, grid.step, accuracy: 0.0001)
                    }
                }
            }
        }
    }

    func testEmptyLayoutAndInvalidLocationsProduceNoSelection() {
        for size in [CGSize.zero, CGSize(width: -100, height: 10), CGSize(width: 50, height: CGFloat.nan)] {
            XCTAssertNil(BoardGrid(rows: 8, columns: 8, style: .squares, size: size).hitTest(.zero))
            XCTAssertNil(StarBoard(size: size).hitTest(.zero))
        }
        let size = CGSize(width: 300, height: 300)
        let invalid = CGPoint(x: CGFloat.infinity, y: CGFloat.nan)
        XCTAssertNil(BoardGrid(rows: 8, columns: 8, style: .squares, size: size).hitTest(invalid))
        XCTAssertNil(StarBoard(size: size).hitTest(invalid))
    }

    func testStarRotationsPreserveAll121PositionsAndHitTargets() throws {
        let holes = Set(StarPoint.all)
        XCTAssertEqual(StarPoint.all.count, 121)
        XCTAssertEqual(holes.count, 121)
        let top = try XCTUnwrap(StarPoint(q: 4, r: -8))
        XCTAssertEqual(top.rotated(by: 1), StarPoint(q: 8, r: -4))
        XCTAssertEqual(top.rotated(by: 3), StarPoint(q: -4, r: 8))
        XCTAssertEqual(top.rotated(by: 6), top)
        let size = CGSize(width: 567, height: 396)
        let base = StarBoard(size: size)
        for steps in -1...6 {
            let grid = StarBoard(size: size, clockwiseSteps: steps)
            XCTAssertEqual(Set(holes.map { $0.rotated(by: steps) }), holes)
            for point in holes {
                let location = grid.center(point)
                XCTAssertEqual(location, base.center(point.rotated(by: steps)))
                XCTAssertEqual(grid.hitTest(location), point)
                XCTAssertEqual(grid.hitTest(CGPoint(x: location.x + grid.step * 0.4, y: location.y)), point)
            }
        }
        XCTAssertNil(base.hitTest(.zero))
        let rim = base.center(top)
        XCTAssertNil(base.hitTest(CGPoint(x: rim.x + base.step, y: rim.y)))
    }

    func testStarCoordinatesCannotDecodeOutsideTheBoard() throws {
        XCTAssertNil(StarPoint(q: .max, r: .min))
        XCTAssertNil(StarPoint(q: 5, r: 0))
        let encoded = try JSONEncoder().encode(StarPoint.all)
        XCTAssertEqual(try JSONDecoder().decode([StarPoint].self, from: encoded), StarPoint.all)
        let invalid = Data(#"{"q":5,"r":0}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(StarPoint.self, from: invalid))
    }
}
