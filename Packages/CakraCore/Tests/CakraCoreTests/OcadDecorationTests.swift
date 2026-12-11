@testable import CakraCore
import Foundation
import XCTest

/// OCAD line symbol decorations (repeated symbols, start/end symbols) and area border lines.
final class OcadDecorationTests: XCTestCase {
    /// A tag from the line to 0.5 mm on its right (OCAD y < 0 = right of the drawing direction).
    let tag = PointElement(kind: .line, colorHex: "#000000", priority: 0, lineWidthMM: 0.1, diameterMM: 0,
                           points: [Point2D(x: 0, y: 0), Point2D(x: 0, y: -0.5)])

    func testGroupsAtSegmentJointsStretchedToFit() {
        var deco = LineDecoration(kind: .symbols, sizeMM: 0.5, spacingMM: 2, pairMM: 0.4)
        deco.elements = [tag]
        deco.count = 2
        deco.endMM = 1
        // 10 mm: end segments of 1 mm, then 4 main segments of 2 mm → joints at 1, 3, 5, 7, 9; two tags each.
        let marks = SymbolOrnaments.decorationMarks(deco, along: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 0)], unitsPerMM: 1,
                                                    lineWidthMM: 0.14, colorHex: "#FF0000", yUp: true)
        let xs = marks.compactMap { m -> Double? in
            guard case let .polyline(pts, w, c) = m else { return nil }
            XCTAssertEqual(w, 0.1)
            XCTAssertEqual(c, "#000000", "Element colour, not the line colour")
            XCTAssertEqual(pts[1].y, -0.5, accuracy: 1e-9, "Right of west → east in a north-up space = south")
            return pts[0].x
        }
        XCTAssertEqual(xs.count, 10)
        for (x, want) in zip(xs, [0.8, 1.2, 2.8, 3.2, 4.8, 5.2, 6.8, 7.2, 8.8, 9.2]) { XCTAssertEqual(x, want, accuracy: 1e-9) }

        // 9 mm: (9 − 2) / 2 = 3.5 → 4 segments stretched to 1.75 mm.
        let stretched = SymbolOrnaments.decorationMarks(deco, along: [Point2D(x: 0, y: 0), Point2D(x: 9, y: 0)], unitsPerMM: 1,
                                                        lineWidthMM: 0.14, colorHex: "#000000", yUp: true)
        XCTAssertEqual(stretched.count, 10)
    }

    func testStartAndEndSymbolsFollowTheLine() {
        var deco = LineDecoration(kind: .symbols, sizeMM: 0.5, spacingMM: 0)
        deco.startElements = [PointElement(kind: .line, colorHex: "#000000", priority: 0, lineWidthMM: 0.2, diameterMM: 0,
                                           points: [Point2D(x: 0.2, y: 0), Point2D(x: 0.2, y: 0.4)])]
        deco.endElements = [PointElement(kind: .dot, colorHex: "#000000", priority: 0, lineWidthMM: 0, diameterMM: 0.3,
                                         points: [Point2D(x: 0, y: 0)])]
        // South → north: the start tick is 0.2 mm along the line, 0.4 mm to its left (west).
        let marks = SymbolOrnaments.decorationMarks(deco, along: [Point2D(x: 0, y: 0), Point2D(x: 0, y: 5)], unitsPerMM: 1,
                                                    lineWidthMM: 0.14, colorHex: "#000000", yUp: true)
        XCTAssertEqual(marks.count, 2)
        guard case let .polyline(pts, _, _) = marks[0], case let .dot(p, d, _) = marks[1] else { return XCTFail("\(marks)") }
        XCTAssertEqual(pts[0].y, 0.2, accuracy: 1e-9)
        XCTAssertEqual(pts[1].x, -0.4, accuracy: 1e-9)
        XCTAssertEqual(p.y, 5, accuracy: 1e-9)
        XCTAssertEqual(d, 0.3)
    }

    func testScaledDecorationScalesElements() {
        var deco = LineDecoration(kind: .symbols, sizeMM: 0.5, spacingMM: 2)
        deco.elements = [tag]
        deco.endMM = 1
        let big = deco.scaled(by: 1.5)
        XCTAssertEqual(big.spacingMM, 3)
        XCTAssertEqual(big.endMM, 1.5)
        XCTAssertEqual(big.elements?.first?.points.last?.y ?? 0, -0.75, accuracy: 1e-9)
        XCTAssertEqual(big.elements?.first?.lineWidthMM ?? 0, 0.15, accuracy: 1e-9)
    }

    func testSwitchingSymbolDropsTheFileSymbol() {
        var f = Feature(kind: .line, colorHex: "#000000", widthMM: 0.4, nodes: [BezierNode(point: Point2D(x: 0, y: 0)), BezierNode(point: Point2D(x: 1, y: 0))],
                        symbolCode: "518.4", symbolName: "Fence")
        f.fileSymbol = true
        f.colorPriority = 3
        f.decoration = LineDecoration(kind: .symbols, sizeMM: 0.5, spacingMM: 2)
        let s = MapSymbol(number: 516_000, name: "Passable fence", kind: .line, colorHex: "#000000", lineWidthMM: 0.14, isEnabled: true)
        XCTAssertTrue(f.switchSymbol(to: s))
        XCTAssertNil(f.fileSymbol)
        XCTAssertNil(f.decoration)
        XCTAssertNil(f.colorPriority)
    }

    /// OCAD element flag 4 = flat ends + mitred corners: the start triangle is sharp, the slope line tag is round.
    func testBuiltInSetFlatEndedElements() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../CakraPencil/Resources/SymbolSets/BOF O_Map 4000 O12 v1_ISSprOM2019-2.ocd").standardized
        guard let data = FileManager.default.contents(atPath: url.path) else { throw XCTSkip("BOF set not found") }
        let set = try OcadReader.read(data).symbolSet(name: "BOF", sourceFile: "bof.ocd")
        let start = try XCTUnwrap(set.symbols.first { $0.code == "701.0" }?.pointElements)
        XCTAssertTrue(start.contains { $0.kind == .line && $0.flatEnds == true })
        let slope = try XCTUnwrap(set.symbols.first { $0.code == "101.1" }?.pointElements)
        XCTAssertTrue(slope.allSatisfy { $0.flatEnds == nil })
    }

    func testDecodesOldSymbolsWithoutTheNewFields() throws {
        let json = #"{"kind":"tags","sizeMM":0.5,"widthMM":0.1,"spacingMM":1,"angleDeg":90}"#
        let d = try JSONDecoder().decode(LineDecoration.self, from: Data(json.utf8))
        XCTAssertNil(d.elements)
        XCTAssertNil(d.count)
    }

    /// A real OCAD 12 map (sprint, buildings with border lines, fences, bridges). Set OCCA_OCD_SAMPLE to its path.
    func testSampleMapBordersAndDecorations() throws {
        guard let path = ProcessInfo.processInfo.environment["OCCA_OCD_SAMPLE"],
              let data = FileManager.default.contents(atPath: path) else { throw XCTSkip("OCCA_OCD_SAMPLE not set") }
        let map = try OcadReader.read(data)
        let (features, report) = try map.features()
        print("OCD sample: imported \(report.imported), border lines \(report.borderLines), too few points \(report.skippedTooFewPoints)")
        XCTAssertGreaterThan(report.borderLines, 0)
        func decorated(_ code: String) -> [Feature] { features.filter { $0.symbolCode == code && $0.decoration != nil } }
        let counts = Dictionary(grouping: features.filter { $0.decoration != nil }, by: { $0.symbolCode ?? "" }).mapValues(\.count)
        print("OCD sample decorated:", counts.sorted { $0.key < $1.key })
        let borders = Dictionary(grouping: features.filter { $0.kind == .line && ["521.2", "522.3", "522.1", "301.2", "501.100", "520.2"].contains($0.symbolCode ?? "") },
                                 by: { $0.symbolCode ?? "" }).mapValues(\.count)
        print("OCD sample border-symbol lines:", borders.sorted { $0.key < $1.key })
        if let fence = map.symbols.values.first(where: { $0.code == "518.4" }) {
            let d = try XCTUnwrap(map.lineDecoration(of: fence))
            XCTAssertEqual(d.count, 2)
            XCTAssertFalse(decorated("518.4").isEmpty)
        }
        if let wall = map.symbols.values.first(where: { $0.code == "515.0" }) {
            XCTAssertNil(map.lineDecoration(of: wall), "nPrimSym 0: OCAD draws no symbols")
        }
        if let bridge = map.symbols.values.first(where: { $0.code == "512.100" }) {
            let d = try XCTUnwrap(map.lineDecoration(of: bridge))
            XCTAssertNotNil(d.startElements)
            XCTAssertNotNil(d.endElements)
        }
        // Every object keeps the map's own symbol: a symbol set's 518.4 without tags (or another symbol's colour level)
        // doesn't replace it.
        XCTAssertTrue(features.allSatisfy { $0.fileSymbol == true })
        XCTAssertTrue(features.allSatisfy { $0.colorPriority != nil })
        let plain = MapSymbol(number: 518_004, name: "Other", kind: .line, colorHex: "#000000", lineWidthMM: 0.3, isEnabled: true)
        let layered = features.withColorPriorities { _, _ in plain }
        XCTAssertEqual(layered.filter { $0.decoration != nil }.count, features.filter { $0.decoration != nil }.count)
        XCTAssertEqual(layered.map(\.colorPriority), features.map(\.colorPriority))
        // Rotated point object (521.15) and flat-ended point elements (313.0 water feature).
        XCTAssertFalse(features.filter { $0.kind == .point && $0.rotationDeg != nil }.isEmpty)
        if let star = features.first(where: { $0.symbolCode == "313.0" }) {
            XCTAssertTrue(star.pointElements?.allSatisfy { $0.kind != .line || $0.flatEnds == true } ?? false)
        }
        // The symbol set read from the same file carries the decorations too.
        let set = map.symbolSet(name: "sample", sourceFile: "sample.ocd")
        XCTAssertNotNil(set.symbols.first { $0.code == "518.4" }?.decoration)
    }
}
