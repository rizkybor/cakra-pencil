import Foundation

/// Extra object on the course map (like Purple Pen / OCAD Course Setting "special items"): text,
/// shapes (rectangle, ellipse, line), and JPG/PNG images (logos, sponsors, notes). Positioned in UTM, so it moves with
/// the map; text/image size in paper mm.
public struct CourseItem: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case text, rectangle, ellipse, line, image
        /// IOF course symbols (ISOM 2017-2 §3.7 / ISSprOM 2019-2 §4.7), drawn like OCCA's course symbol set.
        case mapIssue, markedRoute, outOfBoundsBoundary, outOfBoundsArea, crossingPoint, outOfBoundsRoute, firstAid,
             refreshment, mapExchange

        public enum Placement: Sendable { case tap, line, area }

        /// The IOF course symbols, in code order (for menus).
        public static let iofSymbols: [Kind] = [.mapIssue, .markedRoute, .outOfBoundsBoundary, .outOfBoundsArea, .crossingPoint,
                                                .outOfBoundsRoute, .firstAid, .refreshment, .mapExchange]

        public var label: String {
            switch self {
            case .text: return "Text"
            case .rectangle: return "Rectangle"
            case .ellipse: return "Ellipse"
            case .line: return "Line"
            case .image: return "Image"
            case .mapIssue: return "702 Map issue point"
            case .markedRoute: return "707 Marked route"
            case .outOfBoundsBoundary: return "708 Out-of-bounds boundary"
            case .outOfBoundsArea: return "709 Out-of-bounds area"
            case .crossingPoint: return "710 Crossing point"
            case .outOfBoundsRoute: return "711 Out-of-bounds route"
            case .firstAid: return "712 First aid post"
            case .refreshment: return "713 Refreshment point"
            case .mapExchange: return "715 Map exchange"
            }
        }

        public var systemImage: String {
            switch self {
            case .text: return "textformat"
            case .rectangle: return "rectangle"
            case .ellipse: return "circle"
            case .line: return "line.diagonal"
            case .image: return "photo"
            case .mapIssue: return "flag"
            case .markedRoute: return "line.diagonal.arrow"
            case .outOfBoundsBoundary: return "minus"
            case .outOfBoundsArea: return "square.slash"
            case .crossingPoint: return "equal"
            case .outOfBoundsRoute: return "xmark"
            case .firstAid: return "cross"
            case .refreshment: return "cup.and.saucer"
            case .mapExchange: return "arrow.triangle.2.circlepath"
            }
        }

        /// How a new object is placed: tap (point symbols), drag a line, drag a rectangle.
        public var placement: Placement {
            switch self {
            case .text, .image, .mapIssue, .crossingPoint, .firstAid, .refreshment, .mapExchange: return .tap
            case .line, .markedRoute, .outOfBoundsBoundary, .outOfBoundsRoute: return .line
            case .rectangle, .ellipse, .outOfBoundsArea: return .area
            }
        }

        public var isIOFSymbol: Bool { Self.iofSymbols.contains(self) }

        /// IOF course symbols placed as a point, which can be rotated.
        public var isRotatable: Bool { isIOFSymbol && placement == .tap }
    }

    public var id: UUID
    public var kind: Kind
    /// Text/image: [center]. Rectangle/ellipse: [corner, opposite corner]. Line: points (≥ 2).
    public var points: [Point2D]
    public var text: String?
    /// Letter height on paper (mm).
    public var textHeightMM: Double?
    /// Rectangle/ellipse filled (e.g. out-of-bounds area).
    public var filled: Bool?
    /// Fill opacity when `filled` (nil = transparent, `transparentFillOpacity`; 1 = solid).
    public var fillOpacity: Double?
    /// Rectangle / ellipse border and line width on paper (mm): nil = the course line width, 0 = no border.
    public var borderWidthMM: Double?
    /// File name in the project package's image folder.
    public var imageName: String?
    /// Image height / width.
    public var imageAspect: Double?
    /// Image width on paper (mm).
    public var widthMM: Double?
    /// Old version: a single course. Used when `courseIDs` is empty.
    public var courseID: UUID?
    /// Shown only on these courses; nil (and `courseID` nil) = all courses.
    public var courseIDs: [UUID]?
    /// Object color "#RRGGBB"; nil = course color (purple).
    public var colorHex: String?
    /// Text: bold / italic (nil = regular).
    public var bold: Bool?
    public var italic: Bool?
    /// Text: lines aligned left / center / right inside the text block (nil = center). The block stays centred on the point.
    public var textAlignment: CoursePrintLayout.HeadingAlignment?
    /// Text: distance between lines as a multiple of the letter height (nil = `defaultLineSpacing`).
    public var lineSpacing: Double?
    /// IOF point course symbols (702, 710, 712, 713, 715): rotation in degrees, clockwise (nil = as drawn, pointing north).
    /// E.g. 710 along the crossing, 715's triangle towards the next control.
    public var rotationDegrees: Double?

    public init(id: UUID = UUID(), kind: Kind, points: [Point2D], text: String? = nil, textHeightMM: Double? = nil,
                filled: Bool? = nil, imageName: String? = nil, imageAspect: Double? = nil, widthMM: Double? = nil, courseID: UUID? = nil) {
        self.id = id
        self.kind = kind
        self.points = points
        self.text = text
        self.textHeightMM = textHeightMM
        self.filled = filled
        self.imageName = imageName
        self.imageAspect = imageAspect
        self.widthMM = widthMM
        self.courseID = courseID
    }

    public static let defaultTextHeightMM = 4.0
    /// Content of new text before the user types.
    public static let placeholderText = "Text"
    public static let textHeightRangeMM: ClosedRange<Double> = 1.5...20
    public static let defaultImageWidthMM = 30.0
    public static let imageWidthRangeMM: ClosedRange<Double> = 5...200

    public var effectiveTextHeightMM: Double { textHeightMM ?? Self.defaultTextHeightMM }

    public static let defaultLineSpacing = 1.25
    public static let lineSpacingRange: ClosedRange<Double> = 1.0...3.0
    public var effectiveLineSpacing: Double {
        min(max(lineSpacing ?? Self.defaultLineSpacing, Self.lineSpacingRange.lowerBound), Self.lineSpacingRange.upperBound)
    }
    public var effectiveTextAlignment: CoursePrintLayout.HeadingAlignment { textAlignment ?? .center }

    /// Text lines and their widths on the ground (m), measured with the Helvetica widths every renderer uses.
    private func textLines(heightM h: Double) -> [(text: String, width: Double)] {
        let size = h / 0.72
        return (text ?? "").split(separator: "\n", omittingEmptySubsequences: false).map { line in
            (String(line), GeoPDFExporter.textWidth(String(line), size: size, bold: bold == true))
        }
    }

    /// Font size (pt) for letter height `mm` (cap height ≈ 0.72 em, 1 pt = 0.3528 mm).
    public static func points(forTextHeightMM mm: Double) -> Double { mm / 0.72 / (25.4 / 72) }

    /// Courses on which the object is shown; nil = all courses.
    public var scope: [UUID]? {
        if let ids = courseIDs, !ids.isEmpty { return ids }
        return courseID.map { [$0] }
    }

    /// Set the courses on which the object is shown (nil or empty = all courses).
    public mutating func setScope(_ ids: [UUID]?) {
        courseID = nil
        courseIDs = (ids?.isEmpty ?? true) ? nil : ids
    }

    /// Shown on `course`? nil = the "All controls" view and master map: only objects shown on all courses, so the
    /// per-course objects (e.g. each course's title) don't pile up there.
    public func shows(in course: Course?) -> Bool {
        guard let scope else { return true }
        guard let course else { return false }
        return scope.contains(course.id)
    }

    /// Quick colors for layout design (besides the free color picker).
    public static let swatches = ["#A626FF", "#000000", "#E8202A", "#0072CE", "#00A651", "#F7941D", "#FFFFFF"]
    public var isFilled: Bool { filled ?? false }
    public static let transparentFillOpacity = 0.35
    /// Border / line widths offered in the editor (mm); 0 = none (shapes only).
    public static let borderPresetsMM: [Double] = [0, 0.1, 0.15, 0.2, 0.25, 0.35, 0.5, 0.7, 1, 1.5, 2, 3]
    public static let borderRangeMM: ClosedRange<Double> = 0...5
    public var hasBorder: Bool { (borderWidthMM ?? 1) > 0 }

    /// Outline as marks: the course line width (nil), a custom width, or nothing (0).
    private func strokeMarks(_ pts: [Point2D], closed: Bool, sheet: SheetSpec) -> [CourseMark] {
        guard let w = borderWidthMM else { return [.polyline(pts, closed: closed)] }
        guard w > 0 else { return [] }
        let mm = min(w, Self.borderRangeMM.upperBound)
        return [.width(sheet.groundMeters(forPaperMM: mm)), .polyline(pts, closed: closed), .width(nil)]
    }
    public var effectiveFillOpacity: Double { min(max(fillOpacity ?? Self.transparentFillOpacity, 0), 1) }
    public var isSolidFill: Bool { isFilled && effectiveFillOpacity >= 0.999 }

    public var displayName: String {
        switch kind {
        case .text: return (text?.isEmpty == false ? text! : "Text")
        default: return kind.label
        }
    }

    /// A copy with a new id, moved by `d` (same kind, text, style, rotation, courses and image file).
    public func duplicated(offset d: Point2D) -> CourseItem {
        var c = moved(by: d)
        c.id = UUID()
        return c
    }

    public func moved(by d: Point2D) -> CourseItem {
        var c = self
        c.points = points.map { $0 + d }
        return c
    }

    /// Text/image box size on the ground (m): (width, height).
    public func boxSizeM(sheet: SheetSpec) -> (w: Double, h: Double) {
        switch kind {
        case .text:
            let h = sheet.groundMeters(forPaperMM: effectiveTextHeightMM)
            let lines = textLines(heightM: h)
            let widest = lines.map(\.width).max() ?? 0
            // Lines `effectiveLineSpacing` apart, plus room for the first line (1.25 × letter height).
            return (max(widest, h * 0.6), h * effectiveLineSpacing * Double(max(lines.count - 1, 0)) + h * 1.25)
        case .image:
            let w = sheet.groundMeters(forPaperMM: widthMM ?? Self.defaultImageWidthMM)
            return (w, w * (imageAspect ?? 1))
        default:
            return (0, 0)
        }
    }

    /// Outline points of a rectangle/ellipse/line (ellipse: 72 points).
    public var outline: [Point2D] {
        switch kind {
        case .rectangle:
            // ≥ 3 points: reshaped with the Node Tool into a polygon.
            if points.count >= 3 { return points }
            guard points.count >= 2 else { return [] }
            let a = points[0], b = points[1]
            return [a, Point2D(x: b.x, y: a.y), b, Point2D(x: a.x, y: b.y)]
        case .ellipse:
            guard points.count >= 2 else { return [] }
            let a = points[0], b = points[1]
            let c = Point2D(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let rx = abs(b.x - a.x) / 2, ry = abs(b.y - a.y) / 2
            return (0..<72).map { i in
                let t = Double(i) / 72 * 2 * .pi
                return Point2D(x: c.x + rx * cos(t), y: c.y + ry * sin(t))
            }
        case .line, .markedRoute, .outOfBoundsBoundary, .outOfBoundsRoute:
            return points
        case .outOfBoundsArea:
            if points.count >= 3 { return points }
            guard points.count >= 2 else { return [] }
            let a = points[0], b = points[1]
            return [a, Point2D(x: b.x, y: a.y), b, Point2D(x: a.x, y: b.y)]
        default:
            return []
        }
    }

    // MARK: Node Tool

    /// Points the Node Tool shows and drags: line vertices, polygon corners (a rectangle / 709 area shows its 4
    /// corners), the two corners of an ellipse. Empty for text, images and point symbols.
    public var nodes: [Point2D] {
        switch kind {
        case .line, .markedRoute, .outOfBoundsBoundary, .outOfBoundsRoute, .rectangle, .outOfBoundsArea: return outline
        case .ellipse: return points.count >= 2 ? Array(points.prefix(2)) : []
        default: return []
        }
    }

    /// Nodes form a closed ring (polygon) rather than an open line.
    public var nodesClosed: Bool { kind == .rectangle || kind == .outOfBoundsArea }

    /// Nodes can be added and removed (lines and polygons; an ellipse only has its two corners).
    public var canAddNodes: Bool { !nodes.isEmpty && kind != .ellipse }

    /// Minimum number of nodes (line 2, polygon 3).
    public var minNodes: Int { nodesClosed ? 3 : 2 }

    /// Node `i` moved to `p`; a rectangle or 709 area becomes a polygon of its corners first.
    public func movingNode(_ i: Int, to p: Point2D) -> CourseItem {
        var c = self
        c.points = nodes
        guard c.points.indices.contains(i) else { return self }
        c.points[i] = p
        return c
    }

    /// New node at `p` after node `i` (on the segment i → i + 1).
    public func insertingNode(after i: Int, at p: Point2D) -> CourseItem {
        guard canAddNodes else { return self }
        var c = self
        c.points = nodes
        c.points.insert(p, at: min(max(i + 1, 0), c.points.count))
        return c
    }

    /// Node `i` removed (kept at the minimum: line 2, polygon 3 nodes).
    public func removingNode(_ i: Int) -> CourseItem {
        let n = nodes
        guard canAddNodes, n.count > minNodes, n.indices.contains(i) else { return self }
        var c = self
        c.points = n
        c.points.remove(at: i)
        return c
    }

    /// Segment of the node path nearest `p`: index of its first node, distance, and the nearest point on it.
    public func nearestSegment(to p: Point2D) -> (index: Int, distance: Double, point: Point2D)? {
        let n = nodes
        guard n.count >= 2 else { return nil }
        var best: (Int, Double, Point2D)?
        for i in 0..<(nodesClosed ? n.count : n.count - 1) {
            let a = n[i], b = n[(i + 1) % n.count]
            let dx = b.x - a.x, dy = b.y - a.y
            let len2 = dx * dx + dy * dy
            let t = len2 > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2, 0), 1) : 0
            let q = Point2D(x: a.x + dx * t, y: a.y + dy * t)
            let d = p.distance(to: q)
            if best == nil || d < best!.1 { best = (i, d, q) }
        }
        return best.map { (index: $0.0, distance: $0.1, point: $0.2) }
    }

    public func bounds(sheet: SheetSpec) -> Rect2D? {
        switch kind {
        case .text, .image:
            guard let c = points.first else { return nil }
            let s = boxSizeM(sheet: sheet)
            return Rect2D(minX: c.x - s.w / 2, minY: c.y - s.h / 2, maxX: c.x + s.w / 2, maxY: c.y + s.h / 2)
        case .mapIssue, .crossingPoint, .firstAid, .refreshment, .mapExchange:
            guard let c = points.first else { return nil }
            let r = iofSymbolRadiusM(sheet: sheet)
            return Rect2D(minX: c.x - r, minY: c.y - r, maxX: c.x + r, maxY: c.y + r)
        default:
            return Rect2D(points: outline)
        }
    }

    /// Hit distance (m): 0 inside text/images/filled shapes, otherwise the distance to the outline.
    public func hitDistance(to p: Point2D, sheet: SheetSpec) -> Double {
        switch kind {
        case .text, .image:
            guard let b = bounds(sheet: sheet) else { return .infinity }
            let dx = max(b.minX - p.x, 0, p.x - b.maxX), dy = max(b.minY - p.y, 0, p.y - b.maxY)
            return hypot(dx, dy)
        case .mapIssue, .crossingPoint, .firstAid, .refreshment, .mapExchange:
            guard let c = points.first else { return .infinity }
            return max(0, p.distance(to: c) - iofSymbolRadiusM(sheet: sheet))
        case .rectangle, .ellipse, .line, .markedRoute, .outOfBoundsBoundary, .outOfBoundsRoute, .outOfBoundsArea:
            let pts = outline
            guard pts.count >= 2 else { return .infinity }
            let closed = kind.placement == .area
            if closed, isFilled || kind == .outOfBoundsArea, Self.contains(pts, p) { return 0 }
            var best = Double.infinity
            for i in 0..<(closed ? pts.count : pts.count - 1) {
                best = min(best, p.distance(toSegment: pts[i], pts[(i + 1) % pts.count]))
            }
            return best
        }
    }

    static func contains(_ poly: [Point2D], _ p: Point2D) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// Overprint shapes of this object (with its own color if set). IOF course symbols carry their own upper / lower
    /// purple levels; text, shapes and images are layout objects drawn on top of the map (upper level).
    public func marks(sheet: SheetSpec) -> [CourseMark] {
        var body = shapeMarks(sheet: sheet)
        if !body.isEmpty, !kind.isIOFSymbol { body = [.level(.upper), .layout(true)] + body + [.layout(false), .level(nil)] }
        if kind == .text, !body.isEmpty, bold == true || italic == true {
            body = [.font(bold: bold == true, italic: italic == true)] + body + [.font(bold: false, italic: false)]
        }
        // IOF course symbols are part of the course overprint: always IOF purple (35/85/0/0), never a custom colour.
        guard let colorHex, !body.isEmpty, kind != .image, !kind.isIOFSymbol else { return body }
        return [.color(colorHex)] + body + [.color(nil)]
    }

    private func shapeMarks(sheet: SheetSpec) -> [CourseMark] {
        switch kind {
        case .text:
            guard let c = points.first, let t = text, !t.isEmpty else { return [] }
            let h = sheet.groundMeters(forPaperMM: effectiveTextHeightMM)
            let lines = textLines(heightM: h)
            // Block centred on the point; lines `effectiveLineSpacing` × letter height apart, aligned inside the block.
            let step = h * effectiveLineSpacing
            let top = c.y + Double(lines.count - 1) * step / 2
            let half = (lines.map(\.width).max() ?? 0) / 2
            let align = effectiveTextAlignment
            let x = align == .left ? c.x - half : align == .right ? c.x + half : c.x
            let body: [CourseMark] = lines.enumerated().compactMap { i, line in
                line.text.isEmpty ? nil : .text(line.text, center: Point2D(x: x, y: top - Double(i) * step), heightM: h)
            }
            return align == .center || body.isEmpty ? body : [.textAlign(align)] + body + [.textAlign(.center)]
        case .image:
            guard let c = points.first, let name = imageName else { return [] }
            let s = boxSizeM(sheet: sheet)
            return [.image(name, center: c, widthM: s.w, heightM: s.h)]
        case .rectangle, .ellipse:
            let pts = outline
            guard pts.count >= 3 else { return [] }
            return (isFilled ? [.fill(pts, opacity: effectiveFillOpacity)] : []) + strokeMarks(pts, closed: true, sheet: sheet)
        case .line:
            return points.count >= 2 ? strokeMarks(points, closed: false, sheet: sheet) : []
        case .mapIssue, .markedRoute, .outOfBoundsBoundary, .outOfBoundsArea, .crossingPoint, .outOfBoundsRoute, .firstAid,
             .refreshment, .mapExchange:
            return iofMarks(sheet: sheet)
        }
    }
}
