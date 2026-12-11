@testable import CakraCore
import Foundation
import XCTest

/// Groups: the group id is saved with the object, and a group turns around one common pivot.
final class FeatureGroupTests: XCTestCase {
    func testGroupIDRoundTripsAndOldFilesDecode() throws {
        var f = Feature(kind: .line, colorHex: "#000000", widthMM: 0.3,
                        nodes: [BezierNode(point: Point2D(x: 0, y: 0)), BezierNode(point: Point2D(x: 10, y: 0))])
        let g = UUID()
        f.groupID = g
        let back = try JSONDecoder().decode(Feature.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back.groupID, g)
        f.groupID = nil
        let old = try JSONDecoder().decode(Feature.self, from: JSONEncoder().encode(f))
        XCTAssertNil(old.groupID)
    }

    func testRotatedAroundACommonPivot() {
        let line = Feature(kind: .line, colorHex: "#000000", widthMM: 0.3,
                           nodes: [BezierNode(point: Point2D(x: 10, y: 0)), BezierNode(point: Point2D(x: 20, y: 0))])
        let point = Feature.point(at: Point2D(x: 0, y: 10), elements: [PointElement(kind: .dot, colorHex: "#000000", priority: 0,
                                                                                   lineWidthMM: 0, diameterMM: 1, points: [Point2D(x: 0, y: 0)])])
        // 90° clockwise around the origin: east → south, north → east.
        let l = line.rotated(by: 90, around: Point2D(x: 0, y: 0))
        XCTAssertEqual(l.nodes[0].point.x, 0, accuracy: 1e-9)
        XCTAssertEqual(l.nodes[0].point.y, -10, accuracy: 1e-9)
        XCTAssertEqual(l.rotationDeg, 90)
        let p = point.rotated(by: 90, around: Point2D(x: 0, y: 0))
        XCTAssertEqual(p.nodes[0].point.x, 10, accuracy: 1e-9)
        XCTAssertEqual(p.nodes[0].point.y, 0, accuracy: 1e-9)
        XCTAssertEqual(p.rotationDeg, 90, "The point symbol turns with the group")
        XCTAssertNil(p.rotated(by: 270, around: Point2D(x: 0, y: 0)).rotationDeg, "Back to 0°")
    }
}
