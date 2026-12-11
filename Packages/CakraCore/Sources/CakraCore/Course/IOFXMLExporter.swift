import Foundation

/// Export courses to IOF XML 3.0 `CourseData` (read by MeOS, OE/SportSoftware, SI Config/SportIdent, Purple Pen,
/// OCAD): control positions (lat/lon + map mm), order, leg lengths, course length/climb, number of competitors.
public enum IOFXMLExporter {
    public static func courseData(_ set: CourseSet, frame: MapFrame, sheet: SheetSpec, zone: UTMZone,
                                  createTime: Date = Date(), creator: String = AppInfo.name) -> Data {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let e = frame.extent
        let mmPerM = 1000 / Double(sheet.scaleDenominator)
        func f(_ v: Double, _ d: Int = 2) -> String { GeoPDFExporter.n(v, d) }

        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        x += "<CourseData xmlns=\"http://www.orienteering.org/datastandard/3.0\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" "
        x += "iofVersion=\"3.0\" createTime=\"\(iso.string(from: createTime))\" creator=\"\(esc(creator))\">\n"
        x += "  <Event>\n    <Name>\(esc(set.eventTitle.isEmpty ? AppInfo.name : set.eventTitle))</Name>\n  </Event>\n"
        x += "  <RaceCourseData>\n"
        // Map: mm from the top-left corner of the map area, x right, y down (IOF XML 3.0 `MapPosition`:
        // "units below the center"; top-left "usually (0, 0)").
        x += "    <Map>\n      <Scale>\(sheet.scaleDenominator)</Scale>\n"
        x += "      <MapPositionTopLeft x=\"0\" y=\"0\" unit=\"mm\"/>\n"
        x += "      <MapPositionBottomRight x=\"\(f(frame.widthM * mmPerM))\" y=\"\(f(frame.heightM * mmPerM))\" unit=\"mm\"/>\n    </Map>\n"

        for c in set.controls {
            let ll = zone.unproject(c.position)
            x += "    <Control type=\"\(controlType(c.kind))\">\n"
            x += "      <Id>\(esc(c.iofID(in: set)))</Id>\n"
            x += "      <Position lng=\"\(f(ll.lon, 7))\" lat=\"\(f(ll.lat, 7))\"/>\n"
            x += "      <MapPosition x=\"\(f((c.position.x - e.minX) * mmPerM))\" y=\"\(f((e.maxY - c.position.y) * mmPerM))\" unit=\"mm\"/>\n"
            x += "    </Control>\n"
        }

        // A Course needs at least 2 CourseControls in the schema; empty or one-control courses are left out.
        let exported = set.courses.filter { set.controls(of: $0).count >= 2 }
        for course in exported {
            let list = set.controls(of: course)
            let competitors = course.competitors > 0 ? " numberOfCompetitors=\"\(course.competitors)\"" : ""
            x += "    <Course\(competitors)>\n      <Name>\(esc(course.name))</Name>\n"
            if course.kind == .normal { x += "      <Length>\(Int(set.length(of: course).rounded()))</Length>\n" }
            if let climb = course.climbM { x += "      <Climb>\(climb)</Climb>\n" }
            let instructions = specialInstructions(course, count: list.count)
            var previous: ControlPoint?
            for (i, c) in list.enumerated() {
                var attrs = " type=\"\(controlType(c.kind))\""
                if let (kind, length) = instructions[i] {
                    attrs += " specialInstruction=\"\(kind)\""
                    if let length { attrs += " tapedRouteLength=\"\(length)\"" }
                }
                x += "      <CourseControl\(attrs)>\n        <Control>\(esc(c.iofID(in: set)))</Control>\n"
                if course.kind == .normal, let p = previous {
                    x += "        <LegLength>\(Int(p.position.distance(to: c.position).rounded()))</LegLength>\n"
                }
                x += "      </CourseControl>\n"
                previous = c
            }
            x += "    </Course>\n"
        }
        // Classes running each course (Course "Classes" field, e.g. "M21E W21E" or "M21E, W21E").
        for course in exported {
            for name in classNames(course.classes) {
                x += "    <ClassCourseAssignment>\n      <ClassName>\(esc(name))</ClassName>\n"
                x += "      <CourseName>\(esc(course.name))</CourseName>\n    </ClassCourseAssignment>\n"
            }
        }
        x += "  </RaceCourseData>\n</CourseData>\n"
        return Data(x.utf8)
    }

    static func controlType(_ kind: ControlKind) -> String {
        switch kind {
        case .start: return "Start"
        case .control: return "Control"
        case .finish: return "Finish"
        }
    }

    /// Class names from the free-text "Classes" field: split on commas, semicolons and spaces.
    static func classNames(_ text: String?) -> [String] {
        var seen = Set<String>()
        return (text ?? "").components(separatedBy: CharacterSet(charactersIn: ",; \n\t"))
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// IOF `specialInstruction` per CourseControl index. An instruction "after control n" belongs to the leg
    /// n → n+1, so it goes on CourseControl n+1 (`tapedRouteLength` = the taped part when shorter than the leg).
    /// The finish route (16.1 / 16.2) goes on the finish. Map exchange / map flip have no IOF XML value.
    static func specialInstructions(_ course: Course, count: Int) -> [Int: (String, Int?)] {
        var out: [Int: (String, Int?)] = [:]
        for s in course.allSpecialInstructions {
            let value: String
            switch s.kind {
            case .tapedAway, .tapedBetween: value = "TapedRoute"
            case .crossingPoint: value = "MandatoryCrossingPoint"
            case .outOfBoundsPassage: value = "MandatoryOutOfBoundsAreaPassage"
            case .tapedToMapExchange, .mapFlip: continue
            }
            let i = min(max(s.afterControl, 0), count - 2) + 1
            guard i < count, out[i] == nil else { continue }
            out[i] = (value, s.kind == .tapedAway ? s.lengthM : nil)
        }
        if count >= 2 {
            switch course.effectiveFinishRoute {
            case .taped: out[count - 1] = ("TapedRoute", nil)
            case .funnel: out[count - 1] = ("FunnelTapedRoute", nil)
            case .navigate: break
            }
        }
        return out
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
