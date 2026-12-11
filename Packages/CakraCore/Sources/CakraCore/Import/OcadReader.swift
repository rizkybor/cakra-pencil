import Foundation

/// Reader for OCAD (.ocd) files, versions 10–2018, for line and area objects, based on the file format
/// documentation published by OCAD AG. Reads: georeferencing (string 1039), color table (string 9), symbols
/// (number, name, color, line width), and objects with normal status.
///
/// Area holes are kept (parts starting at a point with the hole flag). Skipped (reported in `OcadImportReport`):
/// text, extra parts of line objects, and objects deleted/hidden in OCAD.
///
/// All reads are bounds-checked: a corrupt file produces an error, not a crash.
public struct OcadMap: Sendable {
    public struct Symbol: Sendable {
        public var number: Int        // ×1000, e.g. 101000 = 101.0
        public var kind: UInt8        // 1 point, 2 line, 3 area, 4 text, 5 line text, 6 line text, 7 rectangle
        public var name: String
        public var colorNumber: Int
        public var lineWidthMM: Double?
        /// Double line (road, path, railway): width between edges, edge width, fill color (nil = no fill) and edge color.
        var doubleLine: (widthMM: Double, edgeWidthMM: Double, fillColor: Int?, edgeColor: Int)?
        /// Main line that also has a double-line fill (e.g. 509.1 Railway: 0.55 mm black fill under a dashed
        /// 0.35 mm white line): that fill becomes the bottom layer, `widthMM` wide.
        var background: (widthMM: Double, color: Int)?
        /// TLineSym: LineStyle (0 flat, 1 round, 2 sharp), MainLength/MainGap and DblLength/DblGap (mm).
        var lineCapStyle = 1
        var dash: (length: Double, gap: Double)?
        var doubleDash: (length: Double, gap: Double)?
        /// Raw point symbol elements (color numbers not yet converted to hex); see `pointElements(of:)`.
        var rawPointElements: [RawElement] = []
        /// TAreaSym (OCAD 11+): fill color when the fill is on, hatch lines (mm, OCAD angle in degrees, 0 = east–west),
        /// and a dot structure (scattered trees, cultivated land, orchard).
        var areaFill: Int?? = nil
        var rawHatch: [(color: Int, lw: Double, dist: Double, angle: Double)] = []
        var rawStructure: (color: Int, diam: Double, width: Double, height: Double, angle: Double)?
        /// TAreaSym BorderSym when the border is on: the line symbol OCAD draws along the area outline (521 building
        /// outline, 522 canopy edge).
        public var borderSymbol: Int?
        /// TLineSym decoration (OCAD 11+): main/end segment length (mm), symbols per group and their distance (mm), and
        /// the raw elements of the repeated, start and end symbols. nil when nothing is drawn (nPrimSym 0, no start/end).
        var rawDecoration: RawDecoration?

        /// `flat`: line element with flat ends and mitred corners (TSymElt flag 4), e.g. 313 star, 524 tower, 701 start.
        typealias RawElement = (kind: Int, color: Int, lw: Double, diam: Double, pts: [Point2D], flat: Bool)
        struct RawDecoration: Sendable {
            var main: Double, end: Double, count: Int, within: Double
            var prim: [RawElement], start: [RawElement], last: [RawElement]
        }

        /// Code as in OCAD: 101000 → "101.0", 503001 → "503.1".
        public var code: String { "\(number / 1000).\(number % 1000)" }
    }

    public struct Object: Sendable {
        public var symbol: Int
        public var kind: UInt8
        /// Paper coordinates in mm (y axis up) + OCAD flags.
        public var points: [(x: Double, y: Double, xFlags: UInt8, yFlags: UInt8)]
        /// Object angle, degrees counter-clockwise (rotated point symbols).
        public var angleDeg: Double = 0
    }

    public var version: Int
    public var scale: Double
    /// Real-world offset (m) and grid rotation (degrees) from the scale parameter; nil if the map is not georeferenced.
    public var realWorldOffset: Point2D?
    public var gridAngleDeg: Double
    public var symbols: [Int: Symbol]
    /// CMYK color → sRGB hex per OCAD color number.
    public var colors: [Int: String]
    /// Color order in the color table (drawing priority; 0 = topmost).
    public var colorOrder: [Int: Int] = [:]
    public var objects: [Object]
}

public struct OcadImportReport: Sendable {
    public var imported = 0
    public var skippedPoints = 0
    public var skippedText = 0
    /// Extra parts that could not be kept (holes are kept on areas; a line object keeps only its first part).
    public var droppedHoles = 0
    /// Lines with fewer than 2 points / areas with fewer than 3 (nothing to draw).
    public var skippedTooFewPoints = 0
    /// Outline lines added for areas whose OCAD symbol draws a border line (one per ring, holes included).
    public var borderLines = 0
}

public enum OcadReadError: Error, LocalizedError, Equatable {
    case notOcad
    case unsupportedVersion(Int)
    case corrupt(String)
    case notGeoreferenced

    public var errorDescription: String? {
        switch self {
        case .notOcad: return "Not an OCAD file (.ocd)."
        case let .unsupportedVersion(v): return "OCAD version \(v) is not supported yet. Re-save it in OCAD 10 or later."
        case let .corrupt(what): return "Corrupt OCAD file: \(what)."
        case .notGeoreferenced: return "This OCAD map is not georeferenced (real-world coordinates are off), so its position cannot be determined."
        }
    }
}

public enum OcadReader {
    // OCAD coordinate flags (low 8 bits of each int32).
    static let xFirstBezier: UInt8 = 1
    static let xSecondBezier: UInt8 = 2
    static let yHoleStart: UInt8 = 2

    static let maxBlocks = 4096

    public static func read(_ data: Data) throws -> OcadMap {
        let r = Bytes(data)
        guard data.count >= 48, try r.u16(0) == 0x0CAD else { throw OcadReadError.notOcad }
        let version = Int(try r.i16(4))
        guard (10...2018).contains(version) else { throw OcadReadError.unsupportedVersion(version) }
        // OCAD 10 has a 572-byte TBaseSym (31-character ShortString name) and a 40-byte TElement header (nItem at +8);
        // OCAD 11+ a 796-byte TBaseSym (64-character UTF-16 name) and a 56-byte TElement header (nItem at +44).
        // Type-specific symbol fields keep their order, so they are read relative to `b`.
        let b = version >= 11 ? 796 : 572
        let elementHeader = version >= 11 ? 56 : 40
        let nItemOffset = version >= 11 ? 44 : 8

        let symbolBlock = Int(try r.u32(8))
        let objectBlock = Int(try r.u32(12))
        let stringBlock = Int(try r.u32(32))

        // Parameter strings: colors (9) and scale/georeferencing (1039).
        var colors: [Int: String] = [:]
        var colorOrder: [Int: Int] = [:]
        var scalePar: String?
        try walk(blocks: stringBlock, r: r, entrySize: 16) { o in
            let pos = Int(try r.u32(o)), len = Int(try r.u32(o + 4)), type = try r.i32(o + 8)
            guard pos > 0, len > 0, type == 9 || type == 1039 else { return }
            let text = try r.string(pos, len)
            if type == 1039 {
                scalePar = text
            } else if let (n, hex) = parseColor(text) {
                colors[n] = hex
                colorOrder[n] = colorOrder.count
            }
        }
        let par = parseParams(scalePar ?? "")
        let scale = Double(par["m"] ?? "") ?? 0
        guard scale > 0 else { throw OcadReadError.corrupt("map scale missing") }
        var offset: Point2D?
        if par["r"] == "1", let x = Double(par["x"] ?? ""), let y = Double(par["y"] ?? "") {
            offset = Point2D(x: x, y: y)
        }

        // Symbols: TBaseSym → number (4), type (8), first color (28), 64-character UTF-16 name (56).
        // Line symbols: line color (796) and line width in 0.01 mm (798).
        var symbols: [Int: OcadMap.Symbol] = [:]
        try walk(blocks: symbolBlock, r: r, entrySize: 4) { o in
            let sp = Int(try r.u32(o))
            guard sp > 0 else { return }
            let size = Int(try r.i32(sp))
            guard size >= (version >= 11 ? 184 : 88) else { throw OcadReadError.corrupt("symbol too short") }
            let number = Int(try r.i32(sp + 4))
            let kind = try r.u8(sp + 8)
            var color = Int(try r.i16(sp + 28))
            let name = version >= 11 ? try r.utf16(sp + 56, maxChars: 64) : try r.shortString(sp + 56, capacity: 31)
            var width: Double?
            var double: (widthMM: Double, edgeWidthMM: Double, fillColor: Int?, edgeColor: Int)?
            var background: (widthMM: Double, color: Int)?
            if kind == 2, size >= b + 44 {
                let lineColor = Int(try r.i16(sp + b)), lw = Int(try r.i16(sp + b + 2))
                if lw > 0 {
                    width = Double(lw) / 100
                    color = lineColor
                }
                // TLineSym: DblMode 822, DblFlags 824 (bit 1 = fill), DblFillColor 826, DblLeftColor 828,
                // DblWidth 832, DblLeftWidth 834, DblRightWidth 836 (0.01 mm).
                let dblMode = Int(try r.i16(sp + b + 26)), dblFlags = Int(try r.i16(sp + b + 28))
                let dblWidth = Int(try r.i16(sp + b + 36))
                let edge = (Int(try r.i16(sp + b + 38)) + Int(try r.i16(sp + b + 40))) / 2
                if lw == 0, dblMode != 0, dblWidth > 0 {
                    double = (Double(dblWidth) / 100, Double(edge) / 100,
                              dblFlags & 1 != 0 ? Int(try r.i16(sp + b + 30)) : nil, Int(try r.i16(sp + b + 32)))
                } else if lw > 0, dblMode != 0, dblFlags & 1 != 0, dblWidth > lw {
                    background = (Double(dblWidth) / 100, Int(try r.i16(sp + b + 30)))
                }
                // Frame (FrColor 58, FrWidth 60): a wider line under the main line. Only shows when wider than it.
                if background == nil, double == nil, lw > 0, size >= b + 62 {
                    let frWidth = Int(try r.i16(sp + b + 60))
                    if frWidth > lw { background = (Double(frWidth) / 100, Int(try r.i16(sp + b + 58))) }
                }
            }
            /// Symbol elements from `o`, `cords` TCords (8 bytes) long. Each element: 16-byte header (type, flags, color,
            /// width, diameter, point count) followed by its points.
            func readElements(at start: Int, cords: Int) throws -> [OcadMap.Symbol.RawElement] {
                var out: [OcadMap.Symbol.RawElement] = []
                var o = start
                let end = min(o + max(cords, 0) * 8, sp + size)
                while o + 16 <= end {
                    let type = Int(try r.i16(o)), flags = Int(try r.u16(o + 2)), col = Int(try r.i16(o + 4))
                    let lw = Double(try r.i16(o + 6)) / 100, diam = Double(try r.i16(o + 8)) / 100
                    let n = Int(try r.i16(o + 10))
                    guard (1...4).contains(type), (0...10_000).contains(n), o + 16 + n * 8 <= end else { break }
                    var pts: [Point2D] = []
                    for k in 0..<n {
                        let x = try r.i32(o + 16 + k * 8), y = try r.i32(o + 20 + k * 8)
                        pts.append(Point2D(x: Double(x >> 8) / 100, y: Double(y >> 8) / 100))
                    }
                    out.append((type, col, lw, diam, pts, type == 1 && flags & 4 != 0))
                    o += 16 + n * 8
                }
                return out
            }
            var elements: [OcadMap.Symbol.RawElement] = []
            if kind == 1, size >= b + 4 {
                // TPointSym: DataSize (number of TCords) at 796, elements start at 800.
                elements = try readElements(at: sp + b + 4, cords: Int(try r.u16(sp + b)))
            }
            var sym = OcadMap.Symbol(number: number, kind: kind, name: name, colorNumber: color, lineWidthMM: width)
            // TAreaSym (OCAD 11+): BorderSym 0, FillColor 4, HatchMode 6, HatchColor 8, HatchLineWidth 10, HatchDist 12,
            // HatchAngle1 14, HatchAngle2 16 (0.1°), FillOn 18, StructMode 20, StructWidth 22, StructHeight 24,
            // StructAngle 26 (0.1°), DataSize 34, structure elements from 36 (same layout as point symbol elements).
            if kind == 3, version >= 11, size >= b + 36 {
                // BorderOn (b + 19): the border line symbol is drawn along the outline.
                let border = Int(try r.i32(sp + b))
                if border > 0, try r.u8(sp + b + 19) != 0 { sym.borderSymbol = border }
                let fillOn = try r.u8(sp + b + 18) != 0
                sym.areaFill = .some(fillOn ? Int(try r.i16(sp + b + 4)) : nil)
                let hatchMode = Int(try r.i16(sp + b + 6)), hcol = Int(try r.i16(sp + b + 8))
                let hlw = Double(try r.i16(sp + b + 10)) / 100, hdist = Double(try r.i16(sp + b + 12)) / 100
                let a1 = Double(try r.i16(sp + b + 14)) / 10, a2 = Double(try r.i16(sp + b + 16)) / 10
                if hatchMode >= 1, hlw > 0, hdist > 0 { sym.rawHatch.append((hcol, hlw, hdist, a1)) }
                if hatchMode == 2, hlw > 0, hdist > 0 { sym.rawHatch.append((hcol, hlw, hdist, a2)) }
                let structMode = Int(try r.i16(sp + b + 20))
                let sw = Double(try r.i16(sp + b + 22)) / 100, sh = Double(try r.i16(sp + b + 24)) / 100
                if structMode >= 1, sw > 0, sh > 0, size >= b + 52 {
                    let o = sp + b + 36
                    let type = Int(try r.i16(o)), col = Int(try r.i16(o + 4)), diam = Double(try r.i16(o + 8)) / 100
                    // Dot (4) or filled circle element: one dot per cell. Line structures (indistinct marsh) aren't read.
                    if type == 4, diam > 0 { sym.rawStructure = (col, diam, sw, sh, Double(try r.i16(sp + b + 26)) / 10) }
                }
            }
            sym.rawPointElements = elements
            sym.doubleLine = double
            sym.background = background
            if kind == 2, size >= b + 46 {
                sym.lineCapStyle = Int(try r.i16(sp + b + 4))
                let main = Int(try r.i16(sp + b + 10)), gap = Int(try r.i16(sp + b + 14))
                if main > 0, gap > 0 { sym.dash = (Double(main) / 100, Double(gap) / 100) }
                let dblLength = Int(try r.i16(sp + b + 42)), dblGap = Int(try r.i16(sp + b + 44))
                if double != nil, dblLength > 0, dblGap > 0 { sym.doubleDash = (Double(dblLength) / 100, Double(dblGap) / 100) }
            }
            // TLineSym decoration (OCAD 11+): EndLength 12, nPrimSym 22, PrimSymDist 24; element sizes in TCords:
            // PrimDSize 64, SecDSize 66, CornerDSize 68, StartDSize 70, EndDSize 72; elements from 76 in that order.
            // Secondary and corner symbols and the frame line aren't read.
            if kind == 2, version >= 11, size >= b + 76 {
                let dsize = try (0..<5).map { Int(try r.i16(sp + b + 64 + $0 * 2)) }
                if dsize.allSatisfy({ $0 >= 0 }) {
                    var o = sp + b + 76
                    var lists: [[OcadMap.Symbol.RawElement]] = []
                    for n in dsize {
                        lists.append(try readElements(at: o, cords: n))
                        o += n * 8
                    }
                    let count = Int(try r.i16(sp + b + 22))
                    let main = Double(try r.i16(sp + b + 10)) / 100, end = Double(try r.i16(sp + b + 12)) / 100
                    let prim = count > 0 && main > 0 ? lists[0] : []
                    if !prim.isEmpty || !lists[3].isEmpty || !lists[4].isEmpty {
                        sym.rawDecoration = .init(main: main, end: max(end, 0), count: prim.isEmpty ? 0 : count,
                                                  within: Double(try r.i16(sp + b + 24)) / 100,
                                                  prim: prim, start: lists[3], last: lists[4])
                    }
                }
            }
            symbols[number] = sym
        }

        // Objects: 40-byte TObjectIndex → position, symbol, type, status (1 = normal).
        // TElement: header (56 bytes in OCAD 11+, 40 in OCAD 10), then TCord coordinates (2 × int32).
        var objects: [OcadMap.Object] = []
        try walk(blocks: objectBlock, r: r, entrySize: 40) { o in
            let pos = Int(try r.u32(o + 16))
            let status = try r.u8(o + 30)
            guard pos > 0, status == 1 else { return }
            let sym = Int(try r.i32(pos)), kind = try r.u8(pos + 4), angle = Double(try r.i16(pos + 6)) / 10
            let n = Int(try r.u32(pos + nItemOffset))
            guard n <= 1_000_000 else { throw OcadReadError.corrupt("implausible object point count") }
            var pts: [(x: Double, y: Double, xFlags: UInt8, yFlags: UInt8)] = []
            pts.reserveCapacity(n)
            for k in 0..<n {
                let rx = try r.i32(pos + elementHeader + k * 8), ry = try r.i32(pos + elementHeader + 4 + k * 8)
                pts.append((Double(rx >> 8) / 100, Double(ry >> 8) / 100, UInt8(truncatingIfNeeded: rx), UInt8(truncatingIfNeeded: ry)))
            }
            objects.append(OcadMap.Object(symbol: sym, kind: kind, points: pts, angleDeg: angle))
        }

        return OcadMap(version: version, scale: scale, realWorldOffset: offset, gridAngleDeg: Double(par["a"] ?? "") ?? 0,
                       symbols: symbols, colors: colors, colorOrder: colorOrder, objects: objects)
    }

    /// Follow the index block chain (4-byte pointer to the next block + 256 entries). Guards against circular blocks.
    static func walk(blocks first: Int, r: Bytes, entrySize: Int, _ body: (Int) throws -> Void) throws {
        var pos = first
        var seen = Set<Int>()
        while pos > 0 {
            guard seen.insert(pos).inserted, seen.count <= maxBlocks else { throw OcadReadError.corrupt("circular index chain") }
            let next = Int(try r.u32(pos))
            for i in 0..<256 { try body(pos + 4 + i * entrySize) }
            pos = next
        }
    }

    /// "Name\tn152\tc0\tm60\ty90\tk20..." → (152, "#RRGGBB").
    static func parseColor(_ s: String) -> (Int, String)? {
        let p = parseParams(s)
        guard let n = Int(p["n"] ?? "") else { return nil }
        func v(_ k: String) -> Double { min(max((Double(p[k] ?? "") ?? 0) / 100, 0), 1) }
        let (c, m, y, k) = (v("c"), v("m"), v("y"), v("k"))
        let rgb = [(1 - c) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k)].map { Int(($0 * 255).rounded()) }
        return (n, String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2]))
    }

    /// OCAD parameter: leading text, then pairs "\t<1-letter code><value>". The first occurrence of a code wins.
    static func parseParams(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        // components (not split): the leading text may be empty, e.g. "\tm10000\tx680000".
        for part in s.components(separatedBy: "\t").dropFirst() {
            guard let key = part.first else { continue }
            let k = String(key)
            if out[k] == nil { out[k] = String(part.dropFirst()) }
        }
        return out
    }
}

extension OcadMap {
    /// IOF line style from the symbol: single line, or double line (edges + fill) with total width.
    public func lineStyle(of s: Symbol) -> LineStyle? {
        if let d = s.doubleLine {
            // Rounded to 0.01 mm (the OCAD file unit) so 0.35 + 0.10 = exactly 0.45.
            func mm(_ v: Double) -> Double { (v * 100).rounded() / 100 }
            return LineStyle(colorHex: d.fillColor.flatMap { colors[$0] } ?? "#FFFFFF", widthMM: mm(d.widthMM + d.edgeWidthMM),
                             casing: LineStyle.Casing(colorHex: colors[d.edgeColor] ?? "#000000", innerWidthMM: max(mm(d.widthMM - d.edgeWidthMM), 0.01)),
                             dashMM: s.doubleDash.map { [$0.length, $0.gap] }, roundCaps: s.lineCapStyle == 1)
        }
        guard let w = s.lineWidthMM else { return nil }
        if let bg = s.background {
            // Bottom layer (double-line fill) at full width; main line on top with its dash pattern.
            func mm(_ v: Double) -> Double { (v * 100).rounded() / 100 }
            return LineStyle(colorHex: colors[s.colorNumber] ?? "#000000", widthMM: mm(bg.widthMM),
                             casing: LineStyle.Casing(colorHex: colors[bg.color] ?? "#000000", innerWidthMM: mm(w)),
                             dashMM: nil, innerDashMM: s.dash.map { [$0.length, $0.gap] }, roundCaps: s.lineCapStyle == 1)
        }
        return LineStyle(colorHex: colors[s.colorNumber] ?? "#000000", widthMM: w, casing: nil,
                         dashMM: s.dash.map { [$0.length, $0.gap] }, roundCaps: s.lineCapStyle == 1)
    }

    /// Point symbol elements with hex colors and priorities from this file's color table.
    public func pointElements(of s: Symbol) -> [PointElement] { elements(s.rawPointElements) }

    /// The symbols OCAD repeats along the line and draws at its ends (fence tags, bridge ends); nil = none.
    public func lineDecoration(of s: Symbol) -> LineDecoration? {
        guard let d = s.rawDecoration else { return nil }
        let prim = elements(d.prim), start = elements(d.start), last = elements(d.last)
        guard !prim.isEmpty || !start.isEmpty || !last.isEmpty else { return nil }
        // Reach from the line (for redraw bounds): the farthest element.
        let reach = (prim + start + last).map(\.extentMM).max() ?? 0
        var deco = LineDecoration(kind: .symbols, sizeMM: (reach * 100).rounded() / 100, spacingMM: d.main,
                                  pairMM: d.within > 0 ? d.within : nil,
                                  hidesLine: s.lineWidthMM == nil && s.doubleLine == nil ? true : nil)
        deco.elements = prim.isEmpty ? nil : prim
        deco.count = prim.isEmpty ? nil : d.count
        deco.endMM = prim.isEmpty ? nil : d.end
        deco.startElements = start.isEmpty ? nil : start
        deco.endElements = last.isEmpty ? nil : last
        return deco
    }

    private func elements(_ raw: [Symbol.RawElement]) -> [PointElement] {
        raw.compactMap { e in
            guard let kind = PointElement.Kind(rawValue: e.kind) else { return nil }
            return PointElement(kind: kind, colorHex: colors[e.color] ?? "#000000", priority: colorOrder[e.color] ?? 0,
                                lineWidthMM: e.lw, diameterMM: e.diam, points: e.pts.isEmpty ? [Point2D(x: 0, y: 0)] : e.pts,
                                flatEnds: e.flat ? true : nil)
        }
    }

    /// Convert line/area objects into `Feature`s in project UTM coordinates.
    /// Paper (mm) → meters: × scale / 1000, rotated by the grid angle, then shifted by the real-world offset.
    public func features() throws -> (features: [Feature], report: OcadImportReport) {
        guard let offset = realWorldOffset else { throw OcadReadError.notGeoreferenced }
        let a = gridAngleDeg * .pi / 180
        let (ca, sa) = (cos(a), sin(a))
        func world(_ x: Double, _ y: Double) -> Point2D {
            let mx = x / 1000 * scale, my = y / 1000 * scale
            return Point2D(x: offset.x + mx * ca - my * sa, y: offset.y + mx * sa + my * ca)
        }

        // The map's own symbols in OCCA's IOF colour order, so its objects layer like OCAD draws them and next to
        // objects drawn with OCCA's sets.
        let standard = MapStandard.for(scale: Int(scale.rounded()))
        let own = Dictionary(symbolSet(name: "", sourceFile: "").symbols.map { ($0.number, $0.withIOFColorOrder(standard: standard)) },
                             uniquingKeysWith: { a, _ in a })
        func useOwnSymbol(_ f: inout Feature, _ number: Int) {
            guard let s = own[number] else { return }
            f.fileSymbol = true
            f.colorPriority = s.colorPriority
            f.casingPriority = s.casingPriority
            switch f.kind {
            case .area:
                f.patterns = s.patterns
                f.colorHex = s.colorHex   // white for pattern-only areas (fill off in OCAD)
            case .point:
                if let se = s.pointElements, var fe = f.pointElements, se.count == fe.count {
                    for k in fe.indices { fe[k].priority = se[k].priority }
                    f.pointElements = fe
                }
            default:
                break
            }
        }

        var report = OcadImportReport()
        var out: [Feature] = []
        for obj in objects {
            switch obj.kind {
            case 2, 3, 7: break
            case 1:
                // Point object: symbol with its standard elements at the first point's position.
                guard let sym = symbols[obj.symbol], let first = obj.points.first else { report.skippedPoints += 1; continue }
                let elements = pointElements(of: sym)
                guard !elements.isEmpty else { report.skippedPoints += 1; continue }
                var p = Feature.point(at: world(first.x, first.y), elements: elements, name: "\(sym.code) \(sym.name)",
                                      symbolCode: sym.code, symbolName: sym.name)
                useOwnSymbol(&p, sym.number)
                // OCAD angle (counter-clockwise, on paper) + grid rotation → OCCA rotation (clockwise from north).
                let rot = ((-(obj.angleDeg + gridAngleDeg)).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
                if rot > 1e-6, 360 - rot > 1e-6 { p.rotationDeg = (rot * 10).rounded() / 10 }
                out.append(p)
                report.imported += 1
                continue
            default: report.skippedText += 1; continue
            }
            // OCAD: the first point of each hole carries the hole flag; everything before the first one is the outer ring.
            let isArea = obj.kind == 3 || obj.kind == 7
            var parts: [ArraySlice<(x: Double, y: Double, xFlags: UInt8, yFlags: UInt8)>] = []
            var partStart = 0
            for k in obj.points.indices.dropFirst() where obj.points[k].yFlags & OcadReader.yHoleStart != 0 {
                parts.append(obj.points[partStart..<k])
                partStart = k
            }
            parts.append(obj.points[partStart...])
            func ring(_ pts: ArraySlice<(x: Double, y: Double, xFlags: UInt8, yFlags: UInt8)>) -> [BezierNode] {
                let pts = Array(pts)
                var nodes: [BezierNode] = []
                var i = 0
                while i < pts.count {
                    let p = pts[i]
                    if p.xFlags & OcadReader.xFirstBezier != 0, i + 2 < pts.count, !nodes.isEmpty {
                        // c1, c2, end point.
                        nodes[nodes.count - 1].outHandle = world(p.x, p.y)
                        let c2 = pts[i + 1], end = pts[i + 2]
                        nodes.append(BezierNode(point: world(end.x, end.y), inHandle: world(c2.x, c2.y)))
                        i += 3
                    } else {
                        nodes.append(BezierNode(point: world(p.x, p.y)))
                        i += 1
                    }
                }
                // OCAD areas repeat the start point at the end; Feature closes itself.
                if isArea, nodes.count > 1, nodes.first!.point.distance(to: nodes.last!.point) < 1e-6 {
                    let last = nodes.removeLast()
                    nodes[0].inHandle = last.inHandle
                }
                return nodes
            }
            let nodes = ring(parts[0])
            guard nodes.count >= (isArea ? 3 : 2) else { report.skippedTooFewPoints += 1; continue }
            let holes = isArea ? parts.dropFirst().map(ring).filter { $0.count >= 3 } : []
            if !isArea, parts.count > 1 { report.droppedHoles += parts.count - 1 }

            let sym = symbols[obj.symbol]
            let code = sym?.code ?? "\(obj.symbol / 1000).\(obj.symbol % 1000)"
            let style = isArea ? nil : sym.flatMap(lineStyle(of:))
            var f = Feature(name: [code, sym?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " "),
                            kind: isArea ? .area : .line,
                            colorHex: style?.colorHex ?? sym.flatMap { colors[$0.colorNumber] } ?? "#000000",
                            widthMM: style?.widthMM ?? sym?.lineWidthMM ?? 0.14,
                            nodes: nodes,
                            symbolCode: code,
                            symbolName: sym?.name)
            if let style { f.apply(style) }
            if !isArea, let sym { f.decoration = lineDecoration(of: sym) }
            useOwnSymbol(&f, obj.symbol)
            if !holes.isEmpty {
                f.holes = holes
                f.normalizeHoles()
            }
            out.append(f)
            report.imported += 1

            // Area border (OCAD BorderSym): OCCA areas have no outline, so the border becomes closed lines of the border
            // symbol, one per ring, drawn like any other line object with that symbol.
            if isArea, let bn = sym?.borderSymbol, let border = symbols[bn], border.kind == 2, let bstyle = lineStyle(of: border) {
                for r in [f.nodes] + (f.holes ?? []) where r.count >= 3 {
                    var line = r
                    line.append(BezierNode(point: r[0].point, inHandle: r[0].inHandle))
                    line[0].inHandle = nil
                    var g = Feature(name: [border.code, border.name].filter { !$0.isEmpty }.joined(separator: " "), kind: .line,
                                    colorHex: bstyle.colorHex, widthMM: bstyle.widthMM, nodes: line,
                                    symbolCode: border.code, symbolName: border.name)
                    g.apply(bstyle)
                    g.decoration = lineDecoration(of: border)
                    useOwnSymbol(&g, bn)
                    out.append(g)
                    report.borderLines += 1
                }
            }
        }
        return (out, report)
    }
}

/// Little-endian byte reader with bounds checking.
struct Bytes {
    let data: Data

    init(_ data: Data) { self.data = data }

    private func check(_ o: Int, _ n: Int) throws {
        guard o >= 0, n >= 0, o <= data.count - n else { throw OcadReadError.corrupt("pointer outside file (\(o))") }
    }

    private func load<T: FixedWidthInteger>(_ o: Int, _: T.Type) throws -> T {
        try check(o, MemoryLayout<T>.size)
        return data.withUnsafeBytes { raw in
            T(littleEndian: raw.loadUnaligned(fromByteOffset: o, as: T.self))
        }
    }

    func u8(_ o: Int) throws -> UInt8 { try load(o, UInt8.self) }
    func u16(_ o: Int) throws -> UInt16 { try load(o, UInt16.self) }
    func i16(_ o: Int) throws -> Int16 { try load(o, Int16.self) }
    func u32(_ o: Int) throws -> UInt32 { try load(o, UInt32.self) }
    func i32(_ o: Int) throws -> Int32 { try load(o, Int32.self) }

    /// 8-bit string (Latin-1/UTF-8) up to the first zero byte.
    func string(_ o: Int, _ len: Int) throws -> String {
        try check(o, len)
        let bytes = data[data.startIndex + o ..< data.startIndex + o + len].prefix { $0 != 0 }
        return String(data: Data(bytes), encoding: .utf8) ?? String(decoding: bytes, as: Unicode.ASCII.self)
    }

    /// Pascal ShortString (length byte + Windows-1252 characters), as used for OCAD 10 symbol names.
    func shortString(_ o: Int, capacity: Int) throws -> String {
        let n = min(Int(try u8(o)), capacity)
        try check(o + 1, n)
        let bytes = Data(data[data.startIndex + o + 1 ..< data.startIndex + o + 1 + n])
        return String(data: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    func utf16(_ o: Int, maxChars: Int) throws -> String {
        try check(o, maxChars * 2)
        var units: [UInt16] = []
        for i in 0..<maxChars {
            let u = try u16(o + i * 2)
            if u == 0 { break }
            units.append(u)
        }
        return String(decoding: units, as: UTF16.self)
    }
}
