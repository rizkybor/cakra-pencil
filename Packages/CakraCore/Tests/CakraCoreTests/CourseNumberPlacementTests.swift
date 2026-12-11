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
