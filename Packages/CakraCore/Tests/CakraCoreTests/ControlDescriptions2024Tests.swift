import PDFKit
import XCTest
@testable import CakraCore

/// IOF Control Descriptions 2024: catalog, migration of 2018 data, directional column G symbols, special rows,
/// thick lines, heading rules, and Codable compatibility.
final class ControlDescriptions2024Tests: XCTestCase {
    /// Start → 6 controls (100 m apart) → finish.
    private func course(_ configure: (inout Course) -> Void = { _ in }) -> (CourseSet, Course) {
        let s = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let cs = (1...6).map { i in ControlPoint(kind: .control, code: 30 + i, position: Point2D(x: Double(i) * 100, y: 0)) }
        let f = ControlPoint(kind: .finish, position: Point2D(x: 600, y: 250))
        var c = Course(name: "A", controlIDs: [s.id] + cs.map(\.id) + [f.id], climbM: 213)
        configure(&c)
        return (CourseSet(eventTitle: "Event", controls: [s] + cs + [f], courses: [c]), c)
    }

    // MARK: Catalog

    func testCatalogNames2024() {
        XCTAssertEqual(IOFSymbols.name("2.1"), "Cliff, crag")
        XCTAssertEqual(IOFSymbols.name("4.9"), "Prominent tree")
        XCTAssertEqual(IOFSymbols.name("5.8"), "Wall")
        XCTAssertEqual(IOFSymbols.name("5.21"), "Canopy")
        XCTAssertEqual(IOFSymbols.name("5.23"), "Out of bounds area")
        XCTAssertEqual(IOFSymbols.name("5.24"), "Railway")
        XCTAssertEqual(IOFSymbols.name("8.11"), "ruined")
        XCTAssertEqual(IOFSymbols.symbol("11.1")?.column, .f, "Bend belongs to column F")
        XCTAssertEqual(IOFSymbols.name("13.3"), "manned control")
        XCTAssertEqual(IOFSymbols.name("12.4NE"), "north east corner (inside)")
        XCTAssertEqual(IOFSymbols.name("12.6SW"), "south west tip")
        XCTAssertEqual(IOFSymbols.name("12.12NE"), "north east foot")
        XCTAssertEqual(IOFSymbols.name("12.11"), "foot")
        // Picker: no legacy symbols, column G once per base symbol, bend in F.
        XCTAssertFalse(IOFSymbols.pickerSymbols(in: .d).contains { $0.isLegacy })
        XCTAssertEqual(IOFSymbols.pickerSymbols(in: .g).map(\.id), (1...14).map { "12.\($0)" })
        XCTAssertTrue(IOFSymbols.pickerSymbols(in: .f).contains { $0.id == "11.1" })
        XCTAssertFalse(IOFSymbols.pickerSymbols(in: .h).contains { $0.id == IOFSymbols.Legacy.radio })
        // Every stored id (incl. all directions and legacy ids) draws a pictogram.
        XCTAssertEqual(IOFSymbols.all.filter { IOFPictogram.shapes($0.id) == nil }.map(\.id), [])
    }

    func testDirectionalLocationIDs() {
        XCTAssertTrue(IOFSymbols.splitDirection("12.4NE") == ("12.4", "NE"))
        XCTAssertTrue(IOFSymbols.splitDirection("12.12SW") == ("12.12", "SW"))
        XCTAssertTrue(IOFSymbols.splitDirection("12.1N") == ("12.1", "N"))
        XCTAssertTrue(IOFSymbols.splitDirection("12.10") == ("12.10", nil))
        XCTAssertTrue(IOFSymbols.splitDirection("x.bend") == ("x.bend", nil))
        for base in IOFSymbols.directionalLocations {
            for dir in IOFSymbols.directions { XCTAssertNotNil(IOFSymbols.symbol(base + dir), base + dir) }
        }
        XCTAssertNil(IOFSymbols.symbol("12.8N"), "Upper part has no direction")
        // Rotation: the corner (inside) dot points the way the corner points.
        func dot(_ id: String) -> Point2D? {
            IOFPictogram.shapes(id)?.compactMap { if case let .dots(p, _) = $0 { return p.first } else { return nil } }.first
        }
        let n = dot("12.4N")!, e = dot("12.4E")!, sw = dot("12.4SW")!
        XCTAssertGreaterThan(n.y, 0.5)
        XCTAssertGreaterThan(e.x, 0.5)
        XCTAssertEqual(e.y, 0.5, accuracy: 1e-9)
        XCTAssertLessThan(sw.x, 0.5)
        XCTAssertLessThan(sw.y, 0.5)
        XCTAssertEqual(IOFPictogram.shapes("12.4"), IOFPictogram.shapes("12.4N"), "Base id previews as north")
        XCTAssertEqual(ControlDescription(feature: "1.9", location: "12.12NE").text, "Hill, north east foot")
        XCTAssertEqual(ControlDescription(feature: "4.1", location: "12.4E").text, "Open land, east corner (inside)")
        XCTAssertEqual(ControlDescription(feature: "5.2", dimension: "11.1").text, "Track / path, bend")
        XCTAssertEqual(ControlDescription(feature: "2.1", dimension: "0.5/3").text, "Cliff, 0.5 m / 3 m")
        XCTAssertEqual(ControlDescription(feature: "1.5", dimension: "5x5").text, "Quarry, 5 m x 5 m")
        XCTAssertEqual(IOFPictogram.dimensionShapes("2/3")?.count, 3, "9.4 heights of two features: two numbers + diagonal")
    }

    // MARK: Migration

    private func migrated(_ d: ControlDescription) -> ControlDescription { d.migratedFrom2018() }

    func testMigrationColumnG() {
        let table: [String: String] = [
            "11.1N": "12.1N", "11.1NE": "12.1NE", "11.1SW": "12.1SW", "11.3": "12.8", "11.4": "12.9", "11.5": "12.10",
            "11.6": "12.13", "11.7": "12.11", "11.8": "12.4N", "11.9": "12.5N", "11.10": "12.6N", "11.12": "12.7N",
            "11.13": "12.3N", "11.15": "12.14", "11.2": IOFSymbols.Legacy.topEdge, "11.14": IOFSymbols.Legacy.beginning,
        ]
        for (old, new) in table {
            XCTAssertEqual(migrated(ControlDescription(feature: "2.4", location: old)).location, new, old)
        }
        // Bend: to column F when F is empty, otherwise kept as a legacy column G symbol.
        let bend = migrated(ControlDescription(feature: "5.2", location: "11.11"))
        XCTAssertEqual(bend.dimension, "11.1")
        XCTAssertNil(bend.location)
        let bendWithF = migrated(ControlDescription(feature: "5.2", dimension: "10.2", location: "11.11"))
        XCTAssertEqual(bendWithF.dimension, "10.2")
        XCTAssertEqual(bendWithF.location, IOFSymbols.Legacy.bend)
    }

    func testMigrationColumnsHAndD() {
        XCTAssertEqual(migrated(ControlDescription(other: "12.1")).other, "13.1")
        XCTAssertEqual(migrated(ControlDescription(other: "12.2")).other, "13.2")
        XCTAssertEqual(migrated(ControlDescription(other: "12.4")).other, "13.3")
        XCTAssertEqual(migrated(ControlDescription(other: "12.3")).other, IOFSymbols.Legacy.radio)
        XCTAssertEqual(migrated(ControlDescription(feature: "5.23")).feature, IOFSymbols.Legacy.barrier)
        XCTAssertEqual(migrated(ControlDescription(feature: "5.24")).feature, IOFSymbols.Legacy.rubbishBin)
        XCTAssertEqual(migrated(ControlDescription(feature: "5.21")).feature, "5.21", "Building pass through = canopy")
        // Per field: old H 12.x and new G 12.x never collide.
        let both = migrated(ControlDescription(feature: "2.4", location: "11.13", other: "12.1"))
        XCTAssertEqual(both.location, "12.3N")
        XCTAssertEqual(both.other, "13.1")
        XCTAssertEqual(migrated(ControlDescription(which: "0.1NE", feature: "2.4", appearance: "8.1", dimension: "1.5")),
                       ControlDescription(which: "0.1NE", feature: "2.4", appearance: "8.1", dimension: "1.5"), "Unchanged columns")
        // Legacy ids keep a name and pictogram, hidden from the picker.
        XCTAssertEqual(ControlDescription(feature: IOFSymbols.Legacy.barrier, other: IOFSymbols.Legacy.radio).text, "Barrier, radio / TV control")
    }

    func testMigrationRunsOnlyOnOldData() throws {
        var (set, _) = course()
        let i = 1
        set.controls[i].description = ControlDescription(feature: "5.24", location: "11.8", other: "12.4")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(set)) as! [String: Any]
        XCTAssertEqual(json["descriptionFormat"] as? Int, CourseSet.descriptionFormatCurrent)
        // New data: 5.24 is the 2024 railway, nothing changes.
        let same = try JSONDecoder().decode(CourseSet.self, from: JSONEncoder().encode(set))
        XCTAssertEqual(same.controls[i].description, set.controls[i].description)
        XCTAssertEqual(same, set)
        // Saved before the update (no format field): converted once.
        json.removeValue(forKey: "descriptionFormat")
        let old = try JSONDecoder().decode(CourseSet.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.controls[i].description, ControlDescription(feature: IOFSymbols.Legacy.rubbishBin, location: "12.4N", other: "13.3"))
        XCTAssertEqual(old.descriptionFormat, CourseSet.descriptionFormatCurrent)
        let again = try JSONDecoder().decode(CourseSet.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(again.controls[i].description, old.controls[i].description, "Round trip does not migrate twice")
    }

    func testTracedIOFArtwork() throws {
        // Non-directional symbols of columns C–H use the traced IOF 2024 artwork; each ring stays inside the cell.
        for id in ["0.3", "0.5", "1.1", "2.4", "3.10", "4.8", "5.24", "8.10", "10.2", "12.14", "13.3"] {
            guard case let .area(rings)? = IOFPictogram.shapes(id)?.first else { return XCTFail("\(id) not traced") }
            XCTAssertFalse(rings.isEmpty, id)
            for p in rings.joined() { XCTAssertTrue((-0.02...1.02).contains(p.x) && (-0.02...1.02).contains(p.y), id) }
        }
        // Holes: 1.9 hill (ellipse outline) is an outer and an inner ring, filled even-odd in the PDF.
        guard case let .area(hill)? = IOFPictogram.shapes("1.9")?.first else { return XCTFail("1.9") }
        XCTAssertEqual(hill.count, 2)
        XCTAssertTrue(IOFPictogram.pdf(IOFPictogram.shapes("1.9")!, x0: 0, y0: 0, size: 20, textWidth: { _, _ in 0 }).contains("f*"))
        // Directional symbols and the stairway are still drawn in code.
        if case .area? = IOFPictogram.shapes("12.4N")?.first { XCTFail("12.4 is rotated, not traced") }
        if case .area? = IOFPictogram.shapes("0.1NE")?.first { XCTFail("0.1 arrow is drawn in code") }
    }

    func testColumnCCodesFollowIOF2024() throws {
        XCTAssertEqual(IOFSymbols.symbol("0.3")?.english, "Upper")
        XCTAssertEqual(IOFSymbols.symbol("0.4")?.english, "Lower")
        XCTAssertEqual(IOFSymbols.symbol("0.5")?.english, "Middle")
        XCTAssertNil(IOFSymbols.symbol("0.2"))
        // Saved with format 2024 (old codes): moved once, without chaining 0.2 → 0.3 → 0.4.
        var (set, _) = course()
        set.controls[0].description = ControlDescription(which: "0.2", feature: "1.9")
        set.controls[1].description = ControlDescription(which: "0.3", feature: "1.9")
        set.controls[2].description = ControlDescription(which: "0.4", feature: "1.9")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(set)) as! [String: Any]
        json["descriptionFormat"] = 2024
        let old = try JSONDecoder().decode(CourseSet.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.controls.prefix(3).map(\.description.which), ["0.3", "0.4", "0.5"])
        let again = try JSONDecoder().decode(CourseSet.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(again.controls.prefix(3).map(\.description.which), ["0.3", "0.4", "0.5"], "Not migrated twice")
    }

    // MARK: Sheet rows

    func testSpecialRowsAndThickLines() {
        let (set, c) = course { c in
            c.classes = " M45 M50 W21 "
            c.startDistanceM = 150
            c.finishRoute = .taped
            c.specialInstructions = [SpecialInstruction(kind: .tapedAway, afterControl: 2, lengthM: 60),
                                     SpecialInstruction(kind: .mapFlip, afterControl: 4),
                                     SpecialInstruction(kind: .crossingPoint, afterControl: 99, lengthM: 40)]
        }
        let d = DescriptionSheet(set, course: c)
        XCTAssertEqual(d.classes, "M45 M50 W21")
        XCTAssertEqual(d.headingRowCount, 2)
        XCTAssertEqual(d.climbText, "215 m", "Climb rounded to 5 m")
        let kinds = d.rows.map { r -> String in
            switch r.special {
            case .startDistance?: return "14.1"
            case let .instruction(k, _)?: return k.rawValue
            case nil: return r.kind == .control ? r.number : r.kind.rawValue
            }
        }
        XCTAssertEqual(kinds, ["14.1", "start", "1", "2", "15.1", "3", "4", "15.6", "5", "6", "15.3", "finish"])
        XCTAssertEqual(d.rows[0].text, "Distance to start triangle: 150 m")
        XCTAssertEqual(d.rows[4].text, "Follow taped route 60 m away from control")
        XCTAssertEqual(d.rows[10].text, "Mandatory crossing point", "No length for 15.3")
        XCTAssertEqual(d.rows.last?.finishRoute, .taped)
        XCTAssertEqual(d.rows.last?.text, "250 m from last control to finish, follow taped route")
        // Thick: below 14.1 and the start (IOF sample sheet), both sides of each special instruction, after every 3rd control,
        // above the finish.
        let thick = d.rows.indices.filter { d.rows[$0].thickBelow }
        XCTAssertEqual(thick, [0, 1, 3, 4, 5, 6, 7, 9, 10])
        XCTAssertNil(d.rows[0].controlIndex)
        XCTAssertEqual(d.rows[2].controlIndex, 1, "Control rows map to the course list")
        XCTAssertEqual(d.rows.filter { $0.isFullWidth(symbols: true) }.count, 5)
        XCTAssertEqual(d.rows.filter { $0.isFullWidth(symbols: false) }.count, 4, "Text mode: finish keeps columns A/B")
        // Continuation columns keep rows and thick lines.
        let cols = d.columns(maxRows: 5)
        XCTAssertEqual(cols.flatMap(\.rows), d.rows)
        XCTAssertEqual(cols[1].rows.first?.thickBelow, true)
        XCTAssertEqual(GeoPDFExporter.descriptionTableHeight(d, cell: 10), Double(d.rows.count + 2 + 1) * 10)
        // Every full-width row has a drawing; text rows have none.
        for r in d.rows where r.isFullWidth(symbols: true) { XCTAssertNotNil(IOFPictogram.rowShapes(r), r.text) }
        XCTAssertNil(IOFPictogram.rowShapes(d.rows[2]))
    }

    func testFinishVariantsAndDefaults() {
        for (route, text) in [(FinishRoute.taped, "250 m from last control to finish, follow taped route"),
                              (.funnel, "250 m from last control to finish, navigate to finish funnel, then follow tapes"),
                              (.navigate, "Navigate 250 m to finish")] {
            let (set, c) = course { $0.finishRoute = route }
            XCTAssertEqual(DescriptionSheet(set, course: c).rows.last?.text, text)
        }
        let (set, c) = course()
        XCTAssertEqual(c.effectiveFinishRoute, .navigate, "Default 16.3")
        let d = DescriptionSheet(set, course: c)
        XCTAssertEqual(d.rows.indices.filter { d.rows[$0].thickBelow }, [0, 3, 6], "Below the start and after every 3rd control")
        XCTAssertEqual(DescriptionSheet.climbText(212), "210 m")
        XCTAssertEqual(DescriptionSheet.climbText(2), "0 m")
        XCTAssertEqual(DescriptionSheet.climbText(nil), "")
    }

    func testPDFPrintsSpecialRows() {
        let (set, c) = course { c in
            c.classes = "M45 W21"
            c.startDistanceM = 150
            c.finishRoute = .funnel
            c.specialInstructions = [SpecialInstruction(kind: .tapedBetween, afterControl: 1, lengthM: 300)]
        }
        let d = DescriptionSheet(set, course: c)
        let sheet = SheetSpec(scaleDenominator: 4000)
        let frame = MapFrame(origin: Point2D(x: -100, y: -100), widthM: sheet.groundWidthM, heightM: sheet.groundHeightM)
        func pdf(_ symbols: Bool) -> String {
            var layout = CoursePrintLayout()
            layout.descriptionSymbols = symbols
            layout.separateDescriptionPage = true
            let data = GeoPDFExporter.document(GeoPDFRequest(title: "Event", frame: frame, sheet: sheet, zone: UTMZone(epsg: 32748)!,
                                                             strokes: [], features: [], descriptions: d, printLayout: layout))
            XCTAssertNotNil(PDFDocument(data: data))
            return String(decoding: data, as: UTF8.self)
        }
        let symbols = pdf(true)
        XCTAssertTrue(symbols.contains("(M45 W21) Tj"), "Classes line")
        XCTAssertTrue(symbols.contains("(150 m) Tj"), "14.1 distance")
        XCTAssertTrue(symbols.contains("(300 m) Tj"), "15.2 length")
        XCTAssertTrue(symbols.contains("(250 m) Tj"), "16.2 finish distance")
        XCTAssertTrue(symbols.contains("IOF control descriptions 2024"))
        let text = pdf(false)
        XCTAssertTrue(text.contains("(Distance to start triangle: 150 m) Tj"))
        XCTAssertTrue(text.contains("(Follow taped route 300 m between controls) Tj"))
    }

    // MARK: Layout + Codable

    func testCellSizeClamp() throws {
        XCTAssertEqual(CoursePrintLayout.cellRangeMM, 5...7)
        var l = CoursePrintLayout()
        l.descriptionCellMM = 8
        let back = try JSONDecoder().decode(CoursePrintLayout.self, from: JSONEncoder().encode(l))
        XCTAssertEqual(back.descriptionCellMM, 7, "Old 8 mm boxes clamp to 7 mm")
        l.descriptionCellMM = 6.5
        XCTAssertEqual(try JSONDecoder().decode(CoursePrintLayout.self, from: JSONEncoder().encode(l)).descriptionCellMM, 6.5)
    }

    func testCourseFieldsRoundTripAndOldJSON() throws {
        let (set, _) = course { c in
            c.classes = "M21"
            c.startDistanceM = 120
            c.finishRoute = .funnel
            c.specialInstructions = [SpecialInstruction(kind: .tapedToMapExchange, afterControl: 3, lengthM: 50),
                                     SpecialInstruction(kind: .outOfBoundsPassage, afterControl: 1)]
        }
        let back = try JSONDecoder().decode(CourseSet.self, from: JSONEncoder().encode(set))
        XCTAssertEqual(back, set)
        XCTAssertEqual(back.courses[0].specialInstructions?.map(\.kind), [.tapedToMapExchange, .outOfBoundsPassage])
        // A course saved by an older version (no new keys) still decodes.
        let old = #"{"id":"6F2C1F7E-8B0B-4C8B-9A47-3E1F0D2B9C11","name":"Old","kind":"normal","controlIDs":[],"competitors":0}"#
        let c = try JSONDecoder().decode(Course.self, from: Data(old.utf8))
        XCTAssertNil(c.classes)
        XCTAssertNil(c.startDistanceM)
        XCTAssertNil(c.specialInstructions)
        XCTAssertEqual(c.effectiveFinishRoute, .navigate)
    }

    /// Distance rows (14.1, 15.1/15.2/15.5, finish 16.1/16.2): the dashes stop the same distance from the label on
    /// both sides, for any label length.
    func testDistanceRowDashesAreSymmetricAroundTheLabel() {
        let rows: [DescriptionSheet.Row] = [50, 150, 1250].flatMap { m in
            [DescriptionSheet.Row.special(.startDistance(m)),
             .special(.instruction(.tapedAway, meters: m)),
             .special(.instruction(.tapedBetween, meters: m)),
             .special(.instruction(.tapedToMapExchange, meters: m))]
        }
        for row in rows {
            guard let shapes = IOFPictogram.rowShapes(row) else { return XCTFail("no shapes for \(row.text)") }
            let runs: [[Point2D]] = shapes.compactMap { if case let .dashed(pts, _, _) = $0 { return pts } else { return nil } }
            XCTAssertEqual(runs.count, 2, row.text)
            guard runs.count == 2 else { continue }
            // Inner ends (next to the label centred at x = 4).
            let inner = runs.map { $0.max { abs($0.x - 4) > abs($1.x - 4) }! }
            XCTAssertEqual(abs(inner[0].x - 4), abs(inner[1].x - 4), accuracy: 1e-9, row.text)
            // Each run is filled exactly with whole dashes: the dash pattern fits the run length.
            for case let .dashed(pts, dash, gap) in shapes {
                let length = abs(pts[1].x - pts[0].x)
                let n = ((length + gap) / (dash + gap)).rounded()
                XCTAssertEqual(n * dash + (n - 1) * gap, length, accuracy: 1e-9, row.text)
            }
        }
    }
}

/// Line weights of the printed description sheet (IOF 2024 sample sheet) and filled course shapes.
final class DescriptionSheetPrintTests: XCTestCase {
    func testLineWeightsFollowTheBoxSize() {
        // 6 mm box: thin 0.125 mm, thick 0.30 mm.
        let cell = 6 * 72 / 25.4
        XCTAssertEqual(cell * GeoPDFExporter.descriptionThinLine * 25.4 / 72, 0.125, accuracy: 0.001)
        XCTAssertEqual(cell * GeoPDFExporter.descriptionThickLine * 25.4 / 72, 0.30, accuracy: 0.001)
        XCTAssertGreaterThan(GeoPDFExporter.descriptionThickLine / GeoPDFExporter.descriptionThinLine, 2)
    }

    func testSolidAndTransparentShapeFill() {
        var r = CourseItem(kind: .rectangle, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 10)])
        XCTAssertFalse(r.marks(sheet: SheetSpec(scaleDenominator: 4000)).contains { if case .fill = $0 { return true } else { return false } })
        r.filled = true
        XCTAssertTrue(r.marks(sheet: SheetSpec(scaleDenominator: 4000)).contains { if case let .fill(_, o) = $0 { return o == CourseItem.transparentFillOpacity } else { return false } })
        r.fillOpacity = 1
        XCTAssertTrue(r.isSolidFill)
        XCTAssertTrue(r.marks(sheet: SheetSpec(scaleDenominator: 4000)).contains { if case let .fill(_, o) = $0 { return o == 1 } else { return false } })
        // Older objects without the key decode as transparent.
        let old = try! JSONDecoder().decode(CourseItem.self, from: JSONEncoder().encode(CourseItem(kind: .ellipse, points: r.points, filled: true)))
        XCTAssertNil(old.fillOpacity)
        XCTAssertEqual(old.effectiveFillOpacity, CourseItem.transparentFillOpacity)
    }
}

/// Course object borders and layer order.
final class CourseItemLayerAndBorderTests: XCTestCase {
    private let sheet = SheetSpec(scaleDenominator: 4000)

    func testBorderNoneDefaultAndCustom() {
        var r = CourseItem(kind: .rectangle, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 10)])
        func strokes(_ i: CourseItem) -> Int { i.marks(sheet: sheet).filter { if case .polyline = $0 { return true } else { return false } }.count }
        func widths(_ i: CourseItem) -> [Double] { i.marks(sheet: sheet).compactMap { if case let .width(w?) = $0 { return w } else { return nil } } }
        XCTAssertEqual(strokes(r), 1)
        XCTAssertTrue(widths(r).isEmpty, "Default = course line width")
        r.borderWidthMM = 0
        XCTAssertEqual(strokes(r), 0, "No border")
        XCTAssertFalse(r.hasBorder)
        r.borderWidthMM = 1
        XCTAssertEqual(strokes(r), 1)
        XCTAssertEqual(widths(r).first ?? 0, sheet.groundMeters(forPaperMM: 1), accuracy: 1e-9)
        var l = CourseItem(kind: .line, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 0)])
        l.borderWidthMM = 0.5
        XCTAssertEqual(widths(l).first ?? 0, sheet.groundMeters(forPaperMM: 0.5), accuracy: 1e-9)
    }

    func testObjectsDrawnInLayerOrderAboveTheCourse() {
        let s = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let f = ControlPoint(kind: .finish, position: Point2D(x: 100, y: 0))
        var set = CourseSet(controls: [s, f], courses: [Course(name: "A", controlIDs: [s.id, f.id])])
        var panel = CourseItem(kind: .rectangle, points: [Point2D(x: 0, y: 0), Point2D(x: 10, y: 10)])
        panel.filled = true; panel.fillOpacity = 1
        let logo = CourseItem(kind: .image, points: [Point2D(x: 5, y: 5)], imageName: "logo.png", imageAspect: 1)
        set.items = [panel, logo]
        let marks = CourseOverprint.make(set, course: set.courses[0], sheet: sheet).marks
        let fill = marks.firstIndex { if case .fill = $0 { return true } else { return false } }!
        let image = marks.firstIndex { if case .image = $0 { return true } else { return false } }!
        let course = marks.firstIndex { if case .polyline = $0 { return true } else { return false } }!
        XCTAssertLessThan(course, fill, "Objects above the course")
        XCTAssertLessThan(fill, image, "Logo above the panel (list order)")
        set.items = [logo, panel]
        let again = CourseOverprint.make(set, course: set.courses[0], sheet: sheet).marks
        XCTAssertLessThan(again.firstIndex { if case .image = $0 { return true } else { return false } }!,
                          again.firstIndex { if case .fill = $0 { return true } else { return false } }!)
    }
}

/// On-screen preview (multiply blending): layout objects keep their own colours, white included.
final class CourseLayoutBlendTests: XCTestCase {
    func testWhiteShapeOnBlueStaysWhiteUnderMultiply() {
        let sheet = SheetSpec(scaleDenominator: 1000)   // 1 mm = 1 m
        var blue = CourseItem(kind: .rectangle, points: [Point2D(x: 0, y: 0), Point2D(x: 20, y: 20)])
        blue.filled = true; blue.fillOpacity = 1; blue.colorHex = "#0072CE"
        var white = CourseItem(kind: .rectangle, points: [Point2D(x: 5, y: 5), Point2D(x: 15, y: 15)])
        white.filled = true; white.fillOpacity = 1; white.colorHex = "#FFFFFF"
        var set = CourseSet()
        set.items = [blue, white]
        let o = CourseOverprint.make(set, course: nil, sheet: sheet)
        let ctx = CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 80,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        CourseOverprintRenderer.draw(o, in: ctx, unitsPerMeter: 1, flipped: false, blendMode: .multiply) { CGPoint(x: $0.x, y: $0.y) }
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let center = (10 * 20 + 10) * 4
        XCTAssertGreaterThan(px[center], 240, "White object stays white on top of the blue one")
        XCTAssertGreaterThan(px[center + 2], 240)
        XCTAssertTrue(o.marks.contains(.layout(true)))
    }
}

final class CourseIOFSymbolColourTests: XCTestCase {
    func testIOFCourseSymbolsIgnoreCustomColours() {
        var oob = CourseItem(kind: .outOfBoundsArea, points: [Point2D(x: 0, y: 0), Point2D(x: 50, y: 50)])
        oob.colorHex = "#E8202A"
        let marks = oob.marks(sheet: SheetSpec(scaleDenominator: 4000))
        XCTAssertFalse(marks.contains(.color("#E8202A")), "709 stays IOF purple")
        XCTAssertFalse(marks.contains(.layout(true)), "IOF symbols keep the course overprint blending and colour order")
        var text = CourseItem(kind: .text, points: [Point2D(x: 0, y: 0)], text: "Info")
        text.colorHex = "#FFFFFF"
        XCTAssertTrue(text.marks(sheet: SheetSpec(scaleDenominator: 4000)).contains(.color("#FFFFFF")), "Layout text: any colour")
    }
}

final class DescriptionHeadingWrapTests: XCTestCase {
    private func sheet(title: String, organizer: String) -> DescriptionSheet {
        let s = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let c = ControlPoint(kind: .control, code: 31, position: Point2D(x: 100, y: 0))
        let f = ControlPoint(kind: .finish, position: Point2D(x: 0, y: 100))
        let course = Course(name: "U18MW", controlIDs: [s.id, c.id, f.id])
        var set = CourseSet(eventTitle: title, controls: [s, c, f], courses: [course])
        set.organizer = organizer
        return DescriptionSheet(set, course: course)
    }

    func testLongTitleWrapsAndRowGrows() {
        let cell = 6 * GeoPDFExporter.ptPerMM
        let short = sheet(title: "Sprint", organizer: "FONI DKI JAKARTA")
        let long = sheet(title: "Pra Seleksi I - Road to FORNAS IX 2027 Universitas Budi Luhur", organizer: "FONI DKI JAKARTA")
        let rows = GeoPDFExporter.headingRows(long, cell: cell)
        XCTAssertGreaterThan(rows[0].lines.count, 1, "Long title wraps")
        XCTAssertEqual(rows[0].lines.joined(separator: " "), long.title, "Nothing cut off")
        XCTAssertGreaterThan(GeoPDFExporter.descriptionTableHeight(long, cell: cell), GeoPDFExporter.descriptionTableHeight(short, cell: cell))
        XCTAssertEqual(GeoPDFExporter.descriptionTableHeight(short, cell: cell), Double(2 + 1 + short.rows.count) * cell, "Short text: one box per row")
        let (pdf, _) = GeoPDFExporter.descriptionTable(long, x0: 100, yTop: 700, cell: cell, background: true)
        XCTAssertFalse(pdf.contains("..."))
        // Organizer: bold (F2) and left-aligned at the same x as the title.
        let x = GeoPDFExporter.n(100 + GeoPDFExporter.headingInset(cell))
        XCTAssertTrue(pdf.contains("/F2"), "bold")
        XCTAssertTrue(pdf.range(of: "Tf \(x) [0-9.]+ Td \\(FONI DKI JAKARTA\\)", options: .regularExpression) != nil, "organizer left, bold")
        XCTAssertTrue(pdf.range(of: "/F2 [0-9.]+ Tf \(x) [0-9.]+ Td \\(FONI DKI JAKARTA\\)", options: .regularExpression) != nil)
    }
}

final class DescriptionFinishLineTests: XCTestCase {
    /// Thick line below the start, after every 3rd control and above the finish row (16.x).
    func testThickLineAboveFinishOnly() {
        let s = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let cs = (0..<4).map { ControlPoint(kind: .control, code: 31 + $0, position: Point2D(x: Double($0 + 1) * 100, y: 0)) }
        let f = ControlPoint(kind: .finish, position: Point2D(x: 0, y: 100))
        let course = Course(name: "A", controlIDs: [s.id] + cs.map(\.id) + [f.id])
        let d = DescriptionSheet(CourseSet(eventTitle: "T", controls: [s] + cs + [f], courses: [course]), course: course)
        XCTAssertEqual(d.rows.map(\.kind), [.start, .control, .control, .control, .control, .finish])
        XCTAssertEqual(d.rows.indices.filter { d.rows[$0].thickBelow }, [0, 3, 4],
                       "Below the start, after the 3rd control, and above the finish")
    }
}

final class DescriptionOnlyPDFAndAlignmentTests: XCTestCase {
    private func set(alignment: CoursePrintLayout.HeadingAlignment = .left) -> (CourseSet, Course) {
        let s = ControlPoint(kind: .start, position: Point2D(x: 0, y: 0))
        let cs = (0..<8).map { ControlPoint(kind: .control, code: 31 + $0, position: Point2D(x: Double($0 + 1) * 50, y: 0)) }
        let f = ControlPoint(kind: .finish, position: Point2D(x: 0, y: 100))
        let course = Course(name: "U18MW", controlIDs: [s.id] + cs.map(\.id) + [f.id])
        var set = CourseSet(eventTitle: "Pra Seleksi I", controls: [s] + cs + [f], courses: [course])
        set.organizer = "FONI DKI JAKARTA"
        var layout = CoursePrintLayout()
        layout.descriptionCellMM = 6
        layout.descriptionMaxRows = 5
        layout.organizerAlignment = alignment
        set.printLayout = layout
        return (set, course)
    }

    func testDescriptionsOnlyPDFPageIsBlockSize() throws {
        let (set, course) = set()
        let layout = set.effectivePrintLayout
        let sheets = [DescriptionSheet(set, course: course), DescriptionSheet(set, course: nil)]
        let data = GeoPDFExporter.descriptionsDocument(sheets, layout: layout, title: "Uji")
        let pdf = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(pdf.contains("/Count 2"), "One page per course")
        let block = GeoPDFExporter.descriptionBlockSizeMM(sheets[0], layout: layout)
        let w = GeoPDFExporter.n(block.w * GeoPDFExporter.ptPerMM), h = GeoPDFExporter.n(block.h * GeoPDFExporter.ptPerMM)
        XCTAssertTrue(pdf.contains("/MediaBox [0 0 \(w) \(h)]"), "Page = description block at print size")
        XCTAssertEqual(block.w, 2 * (48 + 3) + 1, accuracy: 1e-9, "2 columns of 6 mm boxes + white borders + gap")
        XCTAssertTrue(pdf.contains("(FONI DKI JAKARTA) Tj"))
        XCTAssertTrue(pdf.hasSuffix("%%EOF\n"))
    }

    func testHeadingAlignment() {
        let cell = 6 * GeoPDFExporter.ptPerMM
        func organizerX(_ a: CoursePrintLayout.HeadingAlignment) -> Double {
            let (set, course) = set(alignment: a)
            XCTAssertEqual(DescriptionSheet(set, course: course).organizerAlignment, a)
            let (pdf, _) = GeoPDFExporter.descriptionTable(DescriptionSheet(set, course: course), x0: 0, yTop: 500, cell: cell, background: false)
            let r = pdf.range(of: "Tf ([0-9.]+) [0-9.]+ Td \\(FONI DKI JAKARTA\\)", options: .regularExpression)!
            return Double(pdf[r].split(separator: " ")[1])!
        }
        let width = cell * 8, inset = GeoPDFExporter.headingInset(cell)
        let textW = GeoPDFExporter.textWidth("FONI DKI JAKARTA", size: 7.5 * cell / (7 * GeoPDFExporter.ptPerMM), bold: true)
        XCTAssertEqual(organizerX(.left), inset, accuracy: 0.01)
        XCTAssertEqual(organizerX(.center), (width - textW) / 2, accuracy: 0.01)
        XCTAssertEqual(organizerX(.right), width - inset - textW, accuracy: 0.01)
    }

    func testHelveticaWidths() {
        XCTAssertEqual(GeoPDFExporter.textWidth("W", size: 10), 9.44, accuracy: 1e-9)
        XCTAssertEqual(GeoPDFExporter.textWidth("il", size: 10), 4.44, accuracy: 1e-9)
        XCTAssertEqual(GeoPDFExporter.textWidth("m", size: 10, bold: true), 8.89, accuracy: 1e-9)
    }
}

final class SecondFeatureTextTests: XCTestCase {
    func testBetweenCrossingJunctionAndFreeSecondFeature() {
        // IOF 2024 examples: two features in D and E.
        XCTAssertEqual(ControlDescription(feature: "5.11", appearance: "5.11", location: "12.14").text, "Between buildings")
        XCTAssertEqual(ControlDescription(feature: "4.5", appearance: "4.5", location: "12.14").text, "Between thickets")
        XCTAssertEqual(ControlDescription(feature: "2.4", appearance: "1.10", location: "12.14").text, "Between boulder and knoll")
        XCTAssertEqual(ControlDescription(feature: "5.21", appearance: "5.21", location: "12.14").text, "Between canopies")
        XCTAssertEqual(ControlDescription(feature: "5.1", appearance: "5.9", dimension: "10.2").text, "Road, fence junction")
        XCTAssertTrue(ControlDescription(feature: "5.11", appearance: "5.11", location: "12.14").secondFeatureFollowsIOF)
        XCTAssertTrue(ControlDescription(feature: "5.1", dimension: "10.1").allowsSecondFeature)
        XCTAssertFalse(ControlDescription(feature: "5.12").allowsSecondFeature, "Only with between, crossing, junction")
        // Left over after G / F changed: flagged in the editor, the text still names both.
        let paved = ControlDescription(feature: "5.12", appearance: "4.9")
        XCTAssertEqual(paved.text, "Paved area, prominent tree")
        XCTAssertFalse(paved.secondFeatureFollowsIOF)
        // Appearance symbols are unchanged.
        XCTAssertNil(ControlDescription(feature: "2.4", appearance: "8.1").secondFeature)
        XCTAssertEqual(ControlDescription(which: "0.1N", feature: "2.4", appearance: "8.1").text, "Northern low boulder")
        XCTAssertEqual(ControlDescription.plural("firm ground in marsh"), "firm grounds in marsh")
        XCTAssertEqual(ControlDescription.plural("marsh"), "marshes")
        // The second feature draws its pictogram in column E.
        XCTAssertNotNil(IOFPictogram.shapes(ControlDescription(feature: "5.12", appearance: "4.9").appearance))
    }
}

final class CourseTextLayoutTests: XCTestCase {
    func testAlignmentAndLineHeight() {
        let sheet = SheetSpec()
        var item = CourseItem(kind: .text, points: [Point2D(x: 1000, y: 2000)], text: "Wide first line\nAb", textHeightMM: 2)
        func texts(_ i: CourseItem) -> [(String, Point2D)] {
            i.marks(sheet: sheet).compactMap { if case let .text(t, c, _) = $0 { return (t, c) } else { return nil } }
        }
        // Default: centred, 1.25 × letter height.
        let h = sheet.groundMeters(forPaperMM: 2)
        var t = texts(item)
        XCTAssertEqual(t[0].1.x, 1000, accuracy: 1e-9)
        XCTAssertEqual(t[1].1.x, 1000, accuracy: 1e-9)
        XCTAssertEqual(t[0].1.y - t[1].1.y, h * 1.25, accuracy: 1e-9)
        XCTAssertFalse(item.marks(sheet: sheet).contains(.textAlign(.left)))
        // Left: every line starts at the block's left edge; block stays centred on the point.
        item.textAlignment = .left
        item.lineSpacing = 2
        t = texts(item)
        let width = GeoPDFExporter.textWidth("Wide first line", size: h / 0.72)
        XCTAssertEqual(t[0].1.x, 1000 - width / 2, accuracy: 1e-6)
        XCTAssertEqual(t[1].1.x, t[0].1.x, accuracy: 1e-9)
        XCTAssertEqual(t[0].1.y - t[1].1.y, h * 2, accuracy: 1e-9)
        XCTAssertEqual((t[0].1.y + t[1].1.y) / 2, 2000, accuracy: 1e-9, "Block centred vertically")
        XCTAssertTrue(item.marks(sheet: sheet).contains(.textAlign(.left)))
        XCTAssertEqual(item.boxSizeM(sheet: sheet).h, h * 2 + h * 1.25, accuracy: 1e-9)
        // Right: lines end at the right edge; the PDF starts the short line further right.
        item.textAlignment = .right
        t = texts(item)
        XCTAssertEqual(t[0].1.x, 1000 + width / 2, accuracy: 1e-6)
        let o = CourseOverprint(marks: item.marks(sheet: sheet), lineWidthM: 1, colorHex: "#A626FF")
        let pdf = GeoPDFExporter.overprintContent(o, pt: { "\($0.x) \($0.y)" }, k: 1, cmyk: { _ in "0 0 0 1" })
        let xs = pdf.split(separator: "\n").filter { $0.contains(" Tj ET") }.compactMap { line -> Double? in
            let parts = line.split(separator: " "); guard let i = parts.firstIndex(of: "Tf") else { return nil }; return Double(parts[i + 1])
        }
        XCTAssertEqual(xs.count, 2)
        XCTAssertGreaterThan(xs[1], xs[0] + 1, "Short line starts further right")
        // Old data (no fields) decodes as centred, 1.25.
        XCTAssertEqual(CourseItem(kind: .text, points: [], text: "x").effectiveLineSpacing, 1.25)
    }
}

final class CourseSymbolRotationTests: XCTestCase {
    private func polylines(_ item: CourseItem, _ sheet: SheetSpec) -> [[Point2D]] {
        item.marks(sheet: sheet).compactMap { if case let .polyline(p, _) = $0 { return p } else { return nil } }
    }

    func testPointSymbolsRotateClockwise() {
        let sheet = SheetSpec()
        let c = Point2D(x: 500, y: 500)
        var cross = CourseItem(kind: .crossingPoint, points: [c])
        XCTAssertTrue(cross.kind.isRotatable)
        XCTAssertFalse(CourseItem.Kind.markedRoute.isRotatable)
        // As drawn: the two lines run north–south.
        let upright = polylines(cross, sheet)[0]
        XCTAssertGreaterThan(abs(upright.last!.y - upright.first!.y), abs(upright.last!.x - upright.first!.x))
        // 90° clockwise: east–west, the first (left) line ends up above the centre.
        cross.rotationDegrees = 90
        let turned = polylines(cross, sheet)[0]
        XCTAssertGreaterThan(abs(turned.last!.x - turned.first!.x), abs(turned.last!.y - turned.first!.y))
        XCTAssertGreaterThan(turned.map(\.y).reduce(0, +) / Double(turned.count), c.y)
        // 715: the triangle tip (north at 0°) points east at 90°.
        var exchange = CourseItem(kind: .mapExchange, points: [c], text: nil)
        exchange.rotationDegrees = 90
        let tri = polylines(exchange, sheet).max { $0.count < $1.count }!
        let tip = tri.max { $0.x < $1.x }!
        XCTAssertEqual(tip.y, c.y, accuracy: 1e-6)
    }

    func testCrossingPointOuterLength() {
        // ISSprOM 710.1: lines 0.5 wide, 4.5 mm long overall (round ends), 1.0 apart inside.
        guard let s = CourseItem.iofSymbol(["710.0", "710.1"], standard: .issprom), let e = s.pointElements?.first else { return XCTFail() }
        let ys = e.points.map(\.y)
        XCTAssertEqual((ys.max()! - ys.min()!) + e.lineWidthMM, 4.5, accuracy: 1e-9)
        guard let iso = CourseItem.iofSymbol(["710.0", "710.1"], standard: .isom), let ie = iso.pointElements?.first else { return XCTFail() }
        XCTAssertEqual((ie.points.map(\.y).max()! - ie.points.map(\.y).min()!) + ie.lineWidthMM, 3.0, accuracy: 1e-9)
    }
}

final class CourseItemDuplicateTests: XCTestCase {
    func testDuplicateKeepsEverythingButIDAndPosition() {
        var item = CourseItem(kind: .text, points: [Point2D(x: 10, y: 20)], text: "U18MW", textHeightMM: 6)
        item.colorHex = "#0072CE"; item.bold = true; item.textAlignment = .left; item.lineSpacing = 1.5
        item.setScope([UUID()])
        let copy = item.duplicated(offset: Point2D(x: 6, y: -6))
        XCTAssertNotEqual(copy.id, item.id)
        XCTAssertEqual(copy.points, [Point2D(x: 16, y: 14)])
        var same = copy; same.id = item.id; same.points = item.points
        XCTAssertEqual(same, item, "Text, style, alignment and courses copied")
        var cross = CourseItem(kind: .crossingPoint, points: [Point2D(x: 0, y: 0)]); cross.rotationDegrees = 30
        XCTAssertEqual(cross.duplicated(offset: Point2D(x: 1, y: 1)).rotationDegrees, 30)
    }
}
