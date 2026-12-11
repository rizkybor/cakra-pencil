import XCTest
@testable import CakraCore

/// A control shared by several courses keeps its number in the same spot on every course.
final class CourseNumberPlacementTests: XCTestCase {
    private func number(_ label: String, in o: CourseOverprint) -> Point2D? {
        o.marks.compactMap { m -> (String, Point2D)? in
            if case let .text(t, c, _) = m { return (t, c) } else { return nil }
        }.first { $0.0 == label }?.1
    }

    func testSharedControlNumberSitsInTheSameSpotOnEveryCourse() {
        let start = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let a = ControlPoint(kind: .control, code: 31, position: Point2D(x: 200, y: 0))
        let b = ControlPoint(kind: .control, code: 32, position: Point2D(x: 200, y: 200))
        let finish = ControlPoint(kind: .finish, position: Point2D(x: 0, y: 200))
        var set = CourseSet(controls: [start, a, b, finish])
        // Course 1 goes S → 31 → 32 → F, course 2 S → 31 → F: their legs at 31 differ.
        let long = Course(name: "Long", controlIDs: [start.id, a.id, b.id, finish.id])
        let short = Course(name: "Short", controlIDs: [start.id, a.id, finish.id])
        set.courses = [long, short]
        let sheet = SheetSpec(scaleDenominator: 10000)

        // Control 31 is number 1 on both courses.
        let p1 = number("1", in: CourseOverprint.make(set, course: long, sheet: sheet))
        let p2 = number("1", in: CourseOverprint.make(set, course: short, sheet: sheet))
        let pAll = number("31", in: CourseOverprint.make(set, course: nil, sheet: sheet))
        XCTAssertNotNil(p1)
        XCTAssertEqual(p1?.x ?? 0, p2?.x ?? 1, accuracy: 1e-6)
        XCTAssertEqual(p1?.y ?? 0, p2?.y ?? 1, accuracy: 1e-6)
        // Same direction in "All controls" (only the text width may differ: "31" vs "1").
        if let p1, let pAll {
            let d1 = atan2(p1.y - a.position.y, p1.x - a.position.x)
            let dAll = atan2(pAll.y - a.position.y, pAll.x - a.position.x)
            XCTAssertEqual(d1, dAll, accuracy: 0.2)
        }
    }

    func testUnusedControlsShowInGreyOnlyWhenAsked() {
        let start = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let a = ControlPoint(kind: .control, code: 31, position: Point2D(x: 200, y: 0))
        let b = ControlPoint(kind: .control, code: 32, position: Point2D(x: 200, y: 200))
        let finish = ControlPoint(kind: .finish, position: Point2D(x: 0, y: 200))
        var set = CourseSet(controls: [start, a, b, finish])
        let empty = Course(name: "U18", controlIDs: [])
        set.courses = [empty]
        let sheet = SheetSpec(scaleDenominator: 10000)

        let plain = CourseOverprint.make(set, course: empty, sheet: sheet)
        XCTAssertFalse(plain.marks.contains { if case .text = $0 { return true } else { return false } })

        let editor = CourseOverprint.make(set, course: empty, sheet: sheet, showUnused: true)
        XCTAssertTrue(editor.marks.contains(.color(CourseOverprint.unusedColorHex)))
        let texts = editor.marks.compactMap { m -> String? in if case let .text(t, _, _) = m { return t } else { return nil } }
        XCTAssertEqual(Set(texts), ["31", "32"])
        XCTAssertEqual(editor.marks.last { if case .color = $0 { return true } else { return false } }, .color(nil))
    }
}

/// Node Tool on course objects (lines, rectangles / 709 areas as polygons, ellipse corners).
final class CourseItemNodeTests: XCTestCase {
    func testRectangleBecomesAPolygonWhenANodeMoves() {
        let r = CourseItem(kind: .rectangle, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 10)])
        XCTAssertEqual(r.nodes.count, 4)
        let moved = r.movingNode(1, to: Point2D(x: 15, y: -5))
        XCTAssertEqual(moved.points.count, 4)
        XCTAssertEqual(moved.outline[1], Point2D(x: 15, y: -5))
        XCTAssertEqual(moved.outline[0], Point2D(x: 0, y: 0))
        // Add, then remove; never below 3 corners.
        let five = moved.insertingNode(after: 0, at: Point2D(x: 7, y: -3))
        XCTAssertEqual(five.nodes.count, 5)
        XCTAssertEqual(five.nodes[1], Point2D(x: 7, y: -3))
        var tri = five.removingNode(0).removingNode(0)
        XCTAssertEqual(tri.nodes.count, 3)
        tri = tri.removingNode(0)
        XCTAssertEqual(tri.nodes.count, 3)
    }

    func testLineNodesAndSegments() {
        let l = CourseItem(kind: .outOfBoundsBoundary, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 0)])
        let hit = l.nearestSegment(to: Point2D(x: 4, y: 1))
        XCTAssertEqual(hit?.index, 0)
        XCTAssertEqual(hit?.distance ?? 0, 1, accuracy: 1e-9)
        let three = l.insertingNode(after: 0, at: hit!.point)
        XCTAssertEqual(three.points, [Point2D(x: 0, y: 0), Point2D(x: 4, y: 0), Point2D(x: 10, y: 0)])
        XCTAssertEqual(three.removingNode(1).points.count, 2)
        XCTAssertEqual(three.removingNode(1).removingNode(0).points.count, 2)   // a line keeps 2 nodes
    }

    func testEllipseOnlyMovesItsCorners() {
        let e = CourseItem(kind: .ellipse, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 6)])
        XCTAssertEqual(e.nodes.count, 2)
        XCTAssertFalse(e.canAddNodes)
        XCTAssertEqual(e.movingNode(1, to: Point2D(x: 20, y: 6)).points[1], Point2D(x: 20, y: 6))
        XCTAssertTrue(CourseItem(kind: .text, points: [Point2D(x: 0, y: 0)]).nodes.isEmpty)
    }
}
